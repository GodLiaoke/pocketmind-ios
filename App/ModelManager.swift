import Foundation

struct ModelOption: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    let fileName: String
    let downloadURL: URL
    let approximateSize: String

    static let qwen4B = ModelOption(
        id: "qwen3-4b-q4",
        name: "Qwen3 4B Instruct",
        detail: "Q4_K_M · 中文与代码质量优先，适合 iPhone 17（8GB）",
        fileName: "Qwen3-4B-Instruct-2507-Q4_K_M.gguf",
        downloadURL: URL(string: "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q4_K_M.gguf")!,
        approximateSize: "约 2.5 GB"
    )

    static let qwen17B = ModelOption(
        id: "qwen3-1.7b-q8",
        name: "Qwen3 1.7B",
        detail: "Q8_0 · 速度优先、发热更低",
        fileName: "Qwen3-1.7B-Q8_0.gguf",
        downloadURL: URL(string: "https://huggingface.co/Qwen/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q8_0.gguf")!,
        approximateSize: "约 1.8 GB"
    )

    static let all: [ModelOption] = [.qwen4B, .qwen17B]
}

@MainActor
final class ModelManager: NSObject, ObservableObject {
    @Published var selectedModelID: String {
        didSet { UserDefaults.standard.set(selectedModelID, forKey: "selectedModelID") }
    }
    @Published var downloadProgress: Double?
    @Published var statusText: String = ""
    @Published var importedModelName: String? {
        didSet { UserDefaults.standard.set(importedModelName, forKey: "importedModelName") }
    }

    private var downloadTask: URLSessionDownloadTask?
    private var downloadContinuation: CheckedContinuation<URL, Error>?
    private var downloadingOption: ModelOption?

    override init() {
        selectedModelID = UserDefaults.standard.string(forKey: "selectedModelID") ?? ModelOption.qwen4B.id
        importedModelName = UserDefaults.standard.string(forKey: "importedModelName")
        super.init()
    }

    var selectedOption: ModelOption {
        ModelOption.all.first(where: { $0.id == selectedModelID }) ?? .qwen4B
    }

    var modelsDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func localURL(for option: ModelOption) -> URL {
        modelsDirectory.appendingPathComponent(option.fileName)
    }

    func isDownloaded(_ option: ModelOption) -> Bool {
        let url = localURL(for: option)
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize else {
            return false
        }
        return size > 100_000_000
    }

    var activeModelURL: URL? {
        if let importedModelName {
            let url = modelsDirectory.appendingPathComponent(importedModelName)
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        let option = selectedOption
        return isDownloaded(option) ? localURL(for: option) : nil
    }

    var activeModelDisplayName: String {
        if let importedModelName, activeModelURL != nil {
            return importedModelName
        }
        return selectedOption.name
    }

    func downloadSelectedModel() async throws {
        let option = selectedOption
        if isDownloaded(option) {
            statusText = "模型已下载"
            return
        }
        guard downloadTask == nil else { return }

        statusText = "正在下载 \(option.name)（\(option.approximateSize)）…"
        downloadProgress = 0
        downloadingOption = option

        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        let url: URL = try await withCheckedThrowingContinuation { continuation in
            downloadContinuation = continuation
            let task = session.downloadTask(with: option.downloadURL)
            downloadTask = task
            task.resume()
        }

        downloadTask = nil
        downloadingOption = nil
        downloadProgress = nil
        statusText = "下载完成：\(url.lastPathComponent)"
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadProgress = nil
        statusText = "已取消下载"
    }

    func importModel(from sourceURL: URL) throws {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessing { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let destination = modelsDirectory.appendingPathComponent(sourceURL.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        importedModelName = destination.lastPathComponent
        statusText = "已导入模型：\(destination.lastPathComponent)"
    }

    func useBuiltInModel() {
        importedModelName = nil
        statusText = ""
    }

    func deleteSelectedModel() {
        let url = localURL(for: selectedOption)
        try? FileManager.default.removeItem(at: url)
        statusText = "已删除 \(selectedOption.name)"
        objectWillChange.send()
    }
}

extension ModelManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            self.downloadProgress = progress
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        Task { @MainActor in
            guard let option = self.downloadingOption else {
                self.downloadContinuation?.resume(throwing: URLError(.unknown))
                self.downloadContinuation = nil
                return
            }
            let destination = self.localURL(for: option)
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: location, to: destination)
                self.downloadContinuation?.resume(returning: destination)
            } catch {
                self.downloadContinuation?.resume(throwing: error)
            }
            self.downloadContinuation = nil
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        Task { @MainActor in
            self.downloadContinuation?.resume(throwing: error)
            self.downloadContinuation = nil
            self.downloadTask = nil
            self.downloadProgress = nil
            self.statusText = "下载失败：\(error.localizedDescription)"
        }
    }
}
