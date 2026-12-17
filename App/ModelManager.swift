import Foundation

struct ModelFile: Identifiable, Hashable {
    let fileName: String
    let downloadURL: URL
    let sizeBytes: Int64
    var id: String { fileName }
}

struct ModelOption: Identifiable, Hashable {
    enum Category: String, CaseIterable {
        case recommended = "推荐"
        case vision = "多模态"
        case text = "文本"
        case reasoning = "推理"
    }

    let id: String
    let name: String
    let detail: String
    let category: Category
    let files: [ModelFile]
    let vision: Bool
    let memoryNote: String
    let tags: [String]

    var totalSizeBytes: Int64 { files.reduce(0) { $0 + $1.sizeBytes } }
    var approximateSize: String { ByteCountFormatter.string(fromByteCount: totalSizeBytes, countStyle: .file) }
    var modelFile: ModelFile { files[0] }
    var mmprojFile: ModelFile? { files.count > 1 ? files[1] : nil }

    private static func hf(_ repo: String, _ file: String, _ size: Int64, localName: String? = nil) -> ModelFile {
        ModelFile(
            fileName: localName ?? file,
            downloadURL: URL(string: "https://huggingface.co/\(repo)/resolve/main/\(file)")!,
            sizeBytes: size
        )
    }

    static let all: [ModelOption] = [
        ModelOption(
            id: "qwen25-vl-3b-q4", name: "Qwen2.5-VL 3B",
            detail: "多模态首选 · 可分析图片、截图、文档照片，中文理解强",
            category: .vision,
            files: [
                hf("ggml-org/Qwen2.5-VL-3B-Instruct-GGUF", "Qwen2.5-VL-3B-Instruct-Q4_K_M.gguf", 1_929_901_056),
                hf("ggml-org/Qwen2.5-VL-3B-Instruct-GGUF", "mmproj-Qwen2.5-VL-3B-Instruct-Q8_0.gguf", 844_757_728)
            ],
            vision: true, memoryNote: "8GB 可运行", tags: ["图片分析", "中文", "推荐"]
        ),
        ModelOption(
            id: "gemma3-4b-vision-q4", name: "Gemma 3 4B Vision",
            detail: "多模态 · 图片理解与多语言对话，质量均衡",
            category: .vision,
            files: [
                hf("ggml-org/gemma-3-4b-it-GGUF", "gemma-3-4b-it-Q4_K_M.gguf", 2_489_757_856),
                hf("ggml-org/gemma-3-4b-it-GGUF", "mmproj-model-f16.gguf", 851_251_104, localName: "mmproj-gemma-3-4b-it-f16.gguf")
            ],
            vision: true, memoryNote: "8GB 可运行", tags: ["图片分析", "多语言"]
        ),
        ModelOption(
            id: "qwen3-4b-q4", name: "Qwen3 4B Instruct",
            detail: "文本质量优先 · 中文、代码与日常问答",
            category: .recommended,
            files: [hf("unsloth/Qwen3-4B-Instruct-2507-GGUF", "Qwen3-4B-Instruct-2507-Q4_K_M.gguf", 2_497_281_120)],
            vision: false, memoryNote: "8GB 推荐", tags: ["中文", "代码", "推荐"]
        ),
        ModelOption(
            id: "qwen3-1.7b-q8", name: "Qwen3 1.7B",
            detail: "速度优先 · 发热更低，适合快速聊天",
            category: .text,
            files: [hf("Qwen/Qwen3-1.7B-GGUF", "Qwen3-1.7B-Q8_0.gguf", 1_834_426_016)],
            vision: false, memoryNote: "非常流畅", tags: ["快速", "中文"]
        ),
        ModelOption(
            id: "qwen3-0.6b-q8", name: "Qwen3 0.6B",
            detail: "超轻量 · 下载快、耗电低，适合简单问答",
            category: .text,
            files: [hf("Qwen/Qwen3-0.6B-GGUF", "Qwen3-0.6B-Q8_0.gguf", 639_446_688)],
            vision: false, memoryNote: "极速", tags: ["轻量", "省电"]
        ),
        ModelOption(
            id: "llama32-3b-q4", name: "Llama 3.2 3B",
            detail: "英文与通用对话均衡，生态成熟",
            category: .text,
            files: [hf("bartowski/Llama-3.2-3B-Instruct-GGUF", "Llama-3.2-3B-Instruct-Q4_K_M.gguf", 2_019_377_696)],
            vision: false, memoryNote: "8GB 可运行", tags: ["英文", "通用"]
        ),
        ModelOption(
            id: "phi4-mini-q4", name: "Phi-4 Mini 3.8B",
            detail: "逻辑、数学与代码能力突出",
            category: .reasoning,
            files: [hf("bartowski/microsoft_Phi-4-mini-instruct-GGUF", "microsoft_Phi-4-mini-instruct-Q4_K_M.gguf", 2_491_874_688)],
            vision: false, memoryNote: "8GB 可运行", tags: ["逻辑", "代码"]
        ),
        ModelOption(
            id: "deepseek-r1-1.5b-q4", name: "DeepSeek R1 Distill 1.5B",
            detail: "轻量推理模型 · 会先思考再回答，速度较慢",
            category: .reasoning,
            files: [hf("bartowski/DeepSeek-R1-Distill-Qwen-1.5B-GGUF", "DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf", 1_117_320_800)],
            vision: false, memoryNote: "流畅", tags: ["推理", "DeepSeek"]
        )
    ]
}

struct ModelDownloadState: Equatable {
    enum Status: Equatable {
        case idle
        case downloading
        case paused
        case completed
        case failed(String)
    }
    var status: Status = .idle
    var progress: Double = 0
    var downloadedBytes: Int64 = 0
    var totalBytes: Int64 = 0
    var currentFileName: String = ""
    var speedBytesPerSecond: Double = 0
}

@MainActor
final class ModelManager: NSObject, ObservableObject {
    @Published var selectedModelID: String {
        didSet { UserDefaults.standard.set(selectedModelID, forKey: "selectedModelID") }
    }
    @Published var importedModelName: String? {
        didSet { UserDefaults.standard.set(importedModelName, forKey: "importedModelName") }
    }
    @Published var downloadStates: [String: ModelDownloadState] = [:]
    @Published var statusText: String = ""
    @Published private(set) var refreshToken = 0

    private var session: URLSession?
    private var currentTask: URLSessionDownloadTask?
    private var currentOption: ModelOption?
    private var currentFileIndex = 0
    private var completedBytesBeforeCurrentFile: Int64 = 0
    private var lastProgressDate = Date()
    private var lastProgressBytes: Int64 = 0
    private var resumeDataByFile: [String: Data] = [:]
    private var downloadContinuation: CheckedContinuation<Void, Error>?

    override init() {
        selectedModelID = UserDefaults.standard.string(forKey: "selectedModelID") ?? ModelOption.all[0].id
        importedModelName = UserDefaults.standard.string(forKey: "importedModelName")
        super.init()
        refreshStates()
    }

    var selectedOption: ModelOption {
        ModelOption.all.first(where: { $0.id == selectedModelID }) ?? ModelOption.all[0]
    }

    var modelsDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func localURL(for file: ModelFile) -> URL {
        modelsDirectory.appendingPathComponent(file.fileName)
    }

    func fileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    func isFileDownloaded(_ file: ModelFile) -> Bool {
        fileSize(at: localURL(for: file)) >= Int64(Double(file.sizeBytes) * 0.92)
    }

    func isDownloaded(_ option: ModelOption) -> Bool {
        option.files.allSatisfy(isFileDownloaded)
    }

    func downloadedBytes(for option: ModelOption) -> Int64 {
        option.files.reduce(0) { $0 + min(fileSize(at: localURL(for: $1)), $1.sizeBytes) }
    }

    var activeModelURL: URL? {
        if let importedModelName {
            let url = modelsDirectory.appendingPathComponent(importedModelName)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        let option = selectedOption
        return isFileDownloaded(option.modelFile) ? localURL(for: option.modelFile) : nil
    }

    var activeMMProjURL: URL? {
        guard importedModelName == nil, let file = selectedOption.mmprojFile,
              isFileDownloaded(file) else { return nil }
        return localURL(for: file)
    }

    var activeSupportsVision: Bool {
        selectedOption.vision && activeModelURL != nil && activeMMProjURL != nil && importedModelName == nil
    }

    var activeModelDisplayName: String {
        if let importedModelName, activeModelURL != nil { return importedModelName }
        return selectedOption.name
    }

    var totalDownloadedBytes: Int64 {
        ModelOption.all.reduce(0) { $0 + downloadedBytes(for: $1) }
    }

    func state(for option: ModelOption) -> ModelDownloadState {
        downloadStates[option.id] ?? ModelDownloadState(
            status: isDownloaded(option) ? .completed : .idle,
            progress: option.totalSizeBytes > 0 ? Double(downloadedBytes(for: option)) / Double(option.totalSizeBytes) : 0,
            downloadedBytes: downloadedBytes(for: option),
            totalBytes: option.totalSizeBytes
        )
    }

    func refreshStates() {
        for option in ModelOption.all where downloadStates[option.id]?.status != .downloading {
            let bytes = downloadedBytes(for: option)
            downloadStates[option.id] = ModelDownloadState(
                status: isDownloaded(option) ? .completed : .idle,
                progress: option.totalSizeBytes > 0 ? Double(bytes) / Double(option.totalSizeBytes) : 0,
                downloadedBytes: bytes,
                totalBytes: option.totalSizeBytes
            )
        }
        refreshToken += 1
    }

    func download(_ option: ModelOption) async throws {
        if isDownloaded(option) {
            selectedModelID = option.id
            useBuiltInModel()
            refreshStates()
            return
        }
        guard currentTask == nil else {
            throw NSError(domain: "PocketMind", code: 1, userInfo: [NSLocalizedDescriptionKey: "已有模型正在下载，请先暂停或等待完成。"])
        }
        selectedModelID = option.id
        useBuiltInModel()
        currentOption = option
        currentFileIndex = option.files.firstIndex(where: { !isFileDownloaded($0) }) ?? option.files.count
        completedBytesBeforeCurrentFile = option.files.prefix(currentFileIndex).reduce(0) { $0 + $1.sizeBytes }
        lastProgressDate = Date()
        lastProgressBytes = completedBytesBeforeCurrentFile
        updateState(option, status: .downloading, downloaded: completedBytesBeforeCurrentFile)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            downloadContinuation = continuation
            startCurrentFile()
        }
        currentOption = nil
        refreshStates()
        statusText = "下载完成：\(option.name)"
    }

    func pauseDownload(_ option: ModelOption) {
        guard currentOption?.id == option.id, let task = currentTask else { return }
        let fileName = option.files[currentFileIndex].fileName
        task.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor in
                guard let self else { return }
                if let data { self.resumeDataByFile[fileName] = data }
                self.currentTask = nil
                var state = self.state(for: option)
                state.status = .paused
                state.speedBytesPerSecond = 0
                self.downloadStates[option.id] = state
                self.downloadContinuation?.resume(throwing: CancellationError())
                self.downloadContinuation = nil
                self.currentOption = nil
            }
        })
    }

    func cancelDownload(_ option: ModelOption) {
        if currentOption?.id == option.id {
            currentTask?.cancel()
            currentTask = nil
            currentOption = nil
            downloadContinuation?.resume(throwing: CancellationError())
            downloadContinuation = nil
        }
        for file in option.files {
            resumeDataByFile[file.fileName] = nil
            if !isFileDownloaded(file) {
                try? FileManager.default.removeItem(at: localURL(for: file))
            }
        }
        refreshStates()
    }

    func delete(_ option: ModelOption) {
        if currentOption?.id == option.id { cancelDownload(option) }
        for file in option.files {
            try? FileManager.default.removeItem(at: localURL(for: file))
            resumeDataByFile[file.fileName] = nil
        }
        statusText = "已删除 \(option.name)"
        refreshStates()
    }

    func importModel(from sourceURL: URL) throws {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }
        let destination = modelsDirectory.appendingPathComponent(sourceURL.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        importedModelName = destination.lastPathComponent
        statusText = "已导入模型：\(destination.lastPathComponent)"
        refreshStates()
    }

    func useBuiltInModel() {
        importedModelName = nil
    }

    private func startCurrentFile() {
        guard let option = currentOption else { return }
        guard currentFileIndex < option.files.count else {
            downloadContinuation?.resume()
            downloadContinuation = nil
            return
        }
        let file = option.files[currentFileIndex]
        if session == nil {
            session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        }
        let task: URLSessionDownloadTask
        if let resumeData = resumeDataByFile[file.fileName] {
            task = session!.downloadTask(withResumeData: resumeData)
        } else {
            task = session!.downloadTask(with: file.downloadURL)
        }
        currentTask = task
        updateState(option, status: .downloading, downloaded: completedBytesBeforeCurrentFile, fileName: file.fileName)
        task.resume()
    }

    private func updateState(
        _ option: ModelOption,
        status: ModelDownloadState.Status,
        downloaded: Int64,
        fileName: String = "",
        speed: Double = 0
    ) {
        downloadStates[option.id] = ModelDownloadState(
            status: status,
            progress: option.totalSizeBytes > 0 ? min(1, Double(downloaded) / Double(option.totalSizeBytes)) : 0,
            downloadedBytes: downloaded,
            totalBytes: option.totalSizeBytes,
            currentFileName: fileName,
            speedBytesPerSecond: speed
        )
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
        Task { @MainActor in
            guard let option = self.currentOption else { return }
            let downloaded = self.completedBytesBeforeCurrentFile + totalBytesWritten
            let now = Date()
            let elapsed = now.timeIntervalSince(self.lastProgressDate)
            var speed = self.state(for: option).speedBytesPerSecond
            if elapsed >= 0.7 {
                speed = Double(max(0, downloaded - self.lastProgressBytes)) / elapsed
                self.lastProgressDate = now
                self.lastProgressBytes = downloaded
            }
            self.updateState(
                option,
                status: .downloading,
                downloaded: downloaded,
                fileName: option.files[self.currentFileIndex].fileName,
                speed: speed
            )
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let temporaryCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("pocketmind-\(UUID().uuidString).gguf")
        do {
            try FileManager.default.copyItem(at: location, to: temporaryCopy)
        } catch {
            Task { @MainActor in
                self.downloadContinuation?.resume(throwing: error)
                self.downloadContinuation = nil
            }
            return
        }

        Task { @MainActor in
            guard let option = self.currentOption else { return }
            let file = option.files[self.currentFileIndex]
            let destination = self.localURL(for: file)
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: temporaryCopy, to: destination)
            } catch {
                self.downloadContinuation?.resume(throwing: error)
                self.downloadContinuation = nil
                self.currentTask = nil
                self.currentOption = nil
                return
            }
            self.resumeDataByFile[file.fileName] = nil
            self.completedBytesBeforeCurrentFile += file.sizeBytes
            self.currentFileIndex += 1
            self.currentTask = nil
            if self.currentFileIndex >= option.files.count {
                self.updateState(option, status: .completed, downloaded: option.totalSizeBytes)
                self.downloadContinuation?.resume()
                self.downloadContinuation = nil
            } else {
                self.startCurrentFile()
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        Task { @MainActor in
            if let option = self.currentOption {
                var state = self.state(for: option)
                state.status = .failed(error.localizedDescription)
                state.speedBytesPerSecond = 0
                self.downloadStates[option.id] = state
            }
            self.downloadContinuation?.resume(throwing: error)
            self.downloadContinuation = nil
            self.currentTask = nil
            self.currentOption = nil
        }
    }
}
