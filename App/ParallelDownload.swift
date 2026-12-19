import Foundation

/// 多线程分片下载 + 断点续传：
/// 文件切成 N 个分片并行 Range 请求，各写 .partN 临时文件；
/// 暂停/断网/App 重启后，已下载分片保留，再次下载从各分片已有字节处续传；
/// 全部完成后按序合并为目标文件。源不支持 Range 时自动退回单连接。
enum ParallelDownloader {
    static let threadCount = 12 // 12 线程并行分片，断点续传

    final class ProgressBox: @unchecked Sendable {
        private let lock = NSLock()
        private var bytes: [Int64]
        private let onProgress: @Sendable (Int64) -> Void
        init(count: Int, initial: [Int64], onProgress: @escaping @Sendable (Int64) -> Void) {
            bytes = initial
            self.onProgress = onProgress
        }
        func add(chunk: Int, delta: Int64) {
            lock.lock()
            bytes[chunk] += delta
            let total = bytes.reduce(0, +)
            lock.unlock()
            onProgress(total)
        }
        func set(chunk: Int, value: Int64) {
            lock.lock()
            bytes[chunk] = value
            let total = bytes.reduce(0, +)
            lock.unlock()
            onProgress(total)
        }
    }

    static func partURL(destination: URL, index: Int) -> URL {
        destination.appendingPathExtension("part\(index)")
    }

    static func existingPartBytes(destination: URL) -> Int64 {
        (0..<threadCount).reduce(0) { sum, i in
            let size = (try? partURL(destination: destination, index: i).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
    }

    static func removeParts(destination: URL) {
        for i in 0..<threadCount {
            try? FileManager.default.removeItem(at: partURL(destination: destination, index: i))
        }
    }

    /// 依次尝试每个下载源；任一源成功即返回。
    static func download(
        urls: [URL],
        destination: URL,
        totalSize: Int64,
        onProgress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        var lastError: Error = NSError(domain: "PocketMind", code: -1, userInfo: [NSLocalizedDescriptionKey: "没有可用下载源"])
        for url in urls {
            do {
                try await downloadFrom(url: url, destination: destination, totalSize: totalSize, onProgress: onProgress)
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                continue
            }
        }
        throw lastError
    }

    /// 先用 Range: bytes=0-0 探测服务器上的真实文件大小。
    /// 目录里标注的大小可能不准（估算值），分片边界必须按真实大小切，
    /// 否则标小了会截断文件、标大了末尾分片会越界报错。
    /// 返回 (真实大小, 是否支持 Range)；探测失败时返回 nil，退回目录标注大小。
    private static func probe(url: URL) async -> (size: Int64, supportsRange: Bool)? {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD" // 只拿响应头，避免源忽略 Range 时把整个文件下进内存
        request.timeoutInterval = 30
        request.setValue("PocketMind/2.6 iOS", forHTTPHeaderField: "User-Agent")
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 206,
           let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
           let totalText = contentRange.split(separator: "/").last,
           let total = Int64(totalText), total > 0 {
            return (total, true)
        }
        if http.statusCode == 200, http.expectedContentLength > 0 {
            return (http.expectedContentLength, false)
        }
        return nil
    }

    private static func downloadFrom(
        url: URL,
        destination: URL,
        totalSize catalogSize: Int64,
        onProgress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        // 按服务器真实大小分片；与目录标注不一致时旧分片边界作废，清掉重下。
        var totalSize = catalogSize
        var supportsRange = true
        if let probed = await probe(url: url) {
            if probed.size != catalogSize {
                removeParts(destination: destination)
            }
            totalSize = probed.size
            supportsRange = probed.supportsRange
            if !supportsRange {
                removeParts(destination: destination) // 单连接整文件下，旧分片不能续
            }
        }
        // 源不支持 Range 时退回单连接整文件下载（不能断点续传，但能下完）。
        let chunks = !supportsRange ? 1
            : totalSize > 256 * 1024 * 1024 ? threadCount
            : (totalSize > 32 * 1024 * 1024 ? 8 : 1)
        let chunkSize = (totalSize + Int64(chunks) - 1) / Int64(chunks)
        var initial: [Int64] = []
        for i in 0..<chunks {
            let part = partURL(destination: destination, index: i)
            let existing = Int64((try? part.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            let expected = min(chunkSize, totalSize - Int64(i) * chunkSize)
            if existing > expected {
                try? FileManager.default.removeItem(at: part)
                initial.append(0)
            } else {
                initial.append(existing)
            }
        }
        let progress = ProgressBox(count: chunks, initial: initial, onProgress: onProgress)
        onProgress(initial.reduce(0, +))

        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<chunks {
                let start = Int64(i) * chunkSize
                let end = min(totalSize, start + chunkSize) - 1
                let already = initial[i]
                if start + already > end { continue }
                group.addTask {
                    try await downloadChunk(
                        url: url,
                        destination: partURL(destination: destination, index: i),
                        rangeStart: start + already,
                        rangeEnd: end,
                        isWholeFile: chunks == 1 && already == 0,
                        onBytes: { delta in progress.add(chunk: i, delta: delta) }
                    )
                }
            }
            try await group.waitForAll()
        }

        // 合并前校验每个分片字节数，短了就当这个源失败、切备用源，
        // 不能把截断的文件当完整模型交付。
        for i in 0..<chunks {
            let expected = min(chunkSize, totalSize - Int64(i) * chunkSize)
            let actual = Int64((try? partURL(destination: destination, index: i)
                .resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            if actual != expected {
                throw NSError(domain: "PocketMind", code: -3, userInfo: [
                    NSLocalizedDescriptionKey: "下载不完整（分片 \(i + 1)/\(chunks) 应为 \(expected) 字节，实际 \(actual)），已切换备用源"
                ])
            }
        }

        // 合并分片
        let merged = destination.appendingPathExtension("merged")
        try? FileManager.default.removeItem(at: merged)
        FileManager.default.createFile(atPath: merged.path, contents: nil)
        let handle = try FileHandle(forWritingTo: merged)
        defer { try? handle.close() }
        for i in 0..<chunks {
            let data = try Data(contentsOf: partURL(destination: destination, index: i))
            try handle.write(contentsOf: data)
        }
        try handle.close()
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: merged, to: destination)
        removeParts(destination: destination)
    }

    private static func downloadChunk(
        url: URL,
        destination: URL,
        rangeStart: Int64,
        rangeEnd: Int64,
        isWholeFile: Bool,
        onBytes: @escaping @Sendable (Int64) -> Void
    ) async throws {
        var request = URLRequest(url: url)
        request.timeoutInterval = 120
        request.setValue("PocketMind/2.5 iOS", forHTTPHeaderField: "User-Agent")
        if !isWholeFile {
            request.setValue("bytes=\(rangeStart)-\(rangeEnd)", forHTTPHeaderField: "Range")
        }
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 6 * 60 * 60
        config.waitsForConnectivity = true
        config.httpMaximumConnectionsPerHost = threadCount

        let delegate = ChunkDelegate(destination: destination, expectRange: !isWholeFile, onBytes: onBytes)
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await delegate.run(task: task)
        } onCancel: {
            task.cancel()
        }
    }

    final class ChunkDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let destination: URL
        private let expectRange: Bool
        private let onBytes: @Sendable (Int64) -> Void
        private var continuation: CheckedContinuation<Void, Error>?
        private var handle: FileHandle?
        private var failed: Error?

        init(destination: URL, expectRange: Bool, onBytes: @escaping @Sendable (Int64) -> Void) {
            self.destination = destination
            self.expectRange = expectRange
            self.onBytes = onBytes
        }

        func run(task: URLSessionDataTask) async throws {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                continuation = cont
                task.resume()
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard let http = response as? HTTPURLResponse else {
                failed = NSError(domain: "PocketMind", code: -2, userInfo: [NSLocalizedDescriptionKey: "下载响应无效"])
                completionHandler(.cancel)
                return
            }
            if expectRange && http.statusCode == 200 {
                failed = NSError(domain: "PocketMind", code: 200, userInfo: [NSLocalizedDescriptionKey: "下载源不支持断点续传，已切换备用源"])
                completionHandler(.cancel)
                return
            }
            guard http.statusCode == 200 || http.statusCode == 206 else {
                failed = NSError(domain: "PocketMind", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "下载源返回 HTTP \(http.statusCode)"])
                completionHandler(.cancel)
                return
            }
            if !FileManager.default.fileExists(atPath: destination.path) {
                FileManager.default.createFile(atPath: destination.path, contents: nil)
            }
            handle = try? FileHandle(forWritingTo: destination)
            try? handle?.seekToEnd()
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            try? handle?.write(contentsOf: data)
            onBytes(Int64(data.count))
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            try? handle?.close()
            if let failed {
                continuation?.resume(throwing: failed)
            } else if let error {
                if (error as NSError).code == NSURLErrorCancelled {
                    continuation?.resume(throwing: CancellationError())
                } else {
                    continuation?.resume(throwing: error)
                }
            } else {
                continuation?.resume()
            }
            continuation = nil
        }
    }
}
