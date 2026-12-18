import Combine
import Foundation
import LlamaKit
import UIKit

struct PendingAttachment: Identifiable {
    let id = UUID()
    var fileName: String
    var data: Data
    var kind: ChatAttachment.Kind
    var textContent: String?
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var sessions: [ChatSession] = []
    @Published var currentSessionID: UUID?
    @Published var input: String = ""
    @Published var pendingAttachment: PendingAttachment?
    @Published var isGenerating = false
    @Published var tokensPerSecond: Double = 0
    @Published var generatedTokenCount: Int = 0
    private var generationStartedAt: Date?
    private var lastSpeedUpdateAt: Date?
    @Published var webSearchEnabled: Bool { didSet { UserDefaults.standard.set(webSearchEnabled, forKey: "webSearchEnabled") } }
    @Published var isSearchingWeb = false
    @Published var deepThinkEnabled: Bool { didSet { UserDefaults.standard.set(deepThinkEnabled, forKey: "deepThinkEnabled") } }
    private var userUnloaded = false // 用户手动卸载后禁止自动预加载，直到主动加载/选模型/发送
    private var pendingSearchContext = ""
    private var engineBusy = false // 仅本地引擎真正生成时为 true，与界面 isGenerating 分开，避免远程调用本机服务时自判忙碌
    @Published var isLoadingModel = false
    @Published var errorMessage: String?
    @Published var remoteProfiles: [RemoteProfile] = []
    @Published var selectedRemoteProfileID: UUID? {
        didSet {
            UserDefaults.standard.set(selectedRemoteProfileID?.uuidString, forKey: "selectedRemoteProfileID")
        }
    }

    @Published var systemPrompt: String {
        didSet { UserDefaults.standard.set(systemPrompt, forKey: "systemPrompt") }
    }
    @Published var temperature: Double {
        didSet { UserDefaults.standard.set(temperature, forKey: "temperature") }
    }
    @Published var maxTokens: Double {
        didSet { UserDefaults.standard.set(maxTokens, forKey: "maxTokens") }
    }

    let modelManager = ModelManager()
    let localAPIServer = LocalAPIServer()
    @Published var keepModelResident: Bool {
        didSet { UserDefaults.standard.set(keepModelResident, forKey: "keepModelResident") }
    }
    @Published private(set) var modelStatusText = "模型未加载"
    @Published private(set) var isModelResident = false
    @Published var selectedPersonaID: String {
        didSet { UserDefaults.standard.set(selectedPersonaID, forKey: "selectedPersonaID") }
    }
    var selectedPersona: ModelPersona { ModelPersona.all.first(where: { $0.id == selectedPersonaID }) ?? ModelPersona.all[0] }
    private var cancellables = Set<AnyCancellable>()
    private var engine: LlamaEngine?
    private var engineKey: String?
    private var generationTask: Task<Void, Never>?

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var sessionsURL: URL { documentsURL.appendingPathComponent("sessions.json") }
    private var profilesURL: URL { documentsURL.appendingPathComponent("remote-profiles.json") }
    private var legacyHistoryURL: URL { documentsURL.appendingPathComponent("chat-history.json") }
    var attachmentsDirectory: URL {
        let url = documentsURL.appendingPathComponent("Attachments", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    init() {
        systemPrompt = UserDefaults.standard.string(forKey: "systemPrompt")
            ?? "你是一个乐于助人的中文 AI 助手。回答简洁、准确；不确定时明确说明。"
        let savedTemperature = UserDefaults.standard.double(forKey: "temperature")
        temperature = savedTemperature == 0 ? 0.7 : savedTemperature
        let savedMaxTokens = UserDefaults.standard.double(forKey: "maxTokens")
        maxTokens = savedMaxTokens == 0 ? 1024 : savedMaxTokens
        keepModelResident = UserDefaults.standard.object(forKey: "keepModelResident") as? Bool ?? true
        webSearchEnabled = UserDefaults.standard.bool(forKey: "webSearchEnabled")
        deepThinkEnabled = UserDefaults.standard.bool(forKey: "deepThinkEnabled")
        selectedPersonaID = UserDefaults.standard.string(forKey: "selectedPersonaID") ?? ModelPersona.all[0].id
        if let raw = UserDefaults.standard.string(forKey: "selectedRemoteProfileID") {
            selectedRemoteProfileID = UUID(uuidString: raw)
        }
        modelManager.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        localAPIServer.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        localAPIServer.modelNameProvider = { [weak self] in self?.modelManager.selectedOption.id ?? "local" }
        localAPIServer.modelNamesProvider = { [weak self] in self?.modelManager.serviceModelIDs ?? [] }
        localAPIServer.handler = { [weak self] request, onChunk in
            guard let self else { throw LocalAPIError.noModel }
            return try await self.generateForLocalAPI(request, onChunk: onChunk)
        }
        loadProfiles()
        loadSessions()
        if keepModelResident { preloadActiveModel() }
    }

    var currentSession: ChatSession? {
        sessions.first(where: { $0.id == currentSessionID })
    }

    var messages: [ChatMessage] {
        currentSession?.messages ?? []
    }

    var currentMode: ChatMode {
        currentSession?.mode ?? .local
    }

    var selectedRemoteProfile: RemoteProfile? {
        remoteProfiles.first(where: { $0.id == selectedRemoteProfileID }) ?? remoteProfiles.first
    }

    var canSend: Bool {
        let hasText = !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (hasText || pendingAttachment != nil) && !isGenerating
    }

    // MARK: - Sessions (DSH-style named chats)

    func newSession(mode: ChatMode) {
        let session = ChatSession(
            title: mode == .local ? "本地新对话" : "远程新对话",
            mode: mode,
            remoteProfileID: mode == .remote ? selectedRemoteProfile?.id : nil,
            localModelID: mode == .local ? modelManager.selectedModelID : nil
        )
        sessions.insert(session, at: 0)
        currentSessionID = session.id
        input = ""
        pendingAttachment = nil
        saveSessions()
    }

    func selectSession(_ session: ChatSession) {
        currentSessionID = session.id
        if session.mode == .remote, let profileID = session.remoteProfileID {
            selectedRemoteProfileID = profileID
        }
        if session.mode == .local, let modelID = session.localModelID,
           ModelOption.all.contains(where: { $0.id == modelID }) {
            modelManager.selectedModelID = modelID
            modelManager.useBuiltInModel()
            unloadEngine()
            if keepModelResident { preloadActiveModel() }
        }
        input = ""
        pendingAttachment = nil
    }

    func deleteSession(_ session: ChatSession) {
        sessions.removeAll(where: { $0.id == session.id })
        if currentSessionID == session.id {
            currentSessionID = sessions.first?.id
        }
        if sessions.isEmpty {
            let fresh = ChatSession(title: "本地新对话", mode: .local)
            sessions = [fresh]
            currentSessionID = fresh.id
        }
        saveSessions()
    }

    func renameSession(_ session: ChatSession, title: String) {
        updateSession(session.id) { $0.title = title }
    }

    func togglePin(_ session: ChatSession) {
        updateSession(session.id) { $0.isPinned.toggle() }
        sortSessions()
        saveSessions()
    }

    func setCurrentMode(_ mode: ChatMode) {
        guard let id = currentSessionID else { return }
        updateSession(id) {
            $0.mode = mode
            if mode == .remote { $0.remoteProfileID = selectedRemoteProfile?.id }
            if mode == .local { $0.localModelID = modelManager.selectedModelID }
        }
    }

    func clearCurrentChat() {
        guard let id = currentSessionID, !isGenerating else { return }
        updateSession(id) { $0.messages = [] }
    }

    // MARK: - Remote profiles

    func apiKey(for profile: RemoteProfile) -> String {
        KeychainStore.get(profile.id.uuidString)
    }

    func saveProfile(_ profile: RemoteProfile, apiKey: String) {
        if let index = remoteProfiles.firstIndex(where: { $0.id == profile.id }) {
            remoteProfiles[index] = profile
        } else {
            remoteProfiles.append(profile)
        }
        KeychainStore.set(apiKey, for: profile.id.uuidString)
        selectedRemoteProfileID = profile.id
        saveProfiles()
    }

    func addPreset(_ preset: RemoteProfile) {
        var profile = preset
        profile.id = UUID()
        remoteProfiles.append(profile)
        selectedRemoteProfileID = profile.id
        saveProfiles()
    }

    func deleteProfile(_ profile: RemoteProfile) {
        remoteProfiles.removeAll(where: { $0.id == profile.id })
        KeychainStore.delete(profile.id.uuidString)
        if selectedRemoteProfileID == profile.id {
            selectedRemoteProfileID = remoteProfiles.first?.id
        }
        saveProfiles()
    }

    func testRemote(_ profile: RemoteProfile, apiKey: String) async throws -> String {
        try await RemoteClient(profile: profile, apiKey: apiKey).testConnection()
    }

    func fetchRemoteModels(_ profile: RemoteProfile, apiKey: String) async throws -> [String] {
        try await RemoteClient(profile: profile, apiKey: apiKey).fetchModels()
    }

    func applyPersona(_ persona: ModelPersona) {
        selectedPersonaID = persona.id
        systemPrompt = persona.prompt
        temperature = persona.temperature
        maxTokens = persona.maxTokens
    }

    // MARK: - Attachments

    func setPendingImage(data: Data, fileName: String = "图片.jpg") {
        let jpegData = UIImage(data: data)?.jpegData(compressionQuality: 0.82) ?? data
        pendingAttachment = PendingAttachment(fileName: fileName, data: jpegData, kind: .image)
    }

    func setPendingFile(data: Data, fileName: String) {
        let textExtensions = ["txt", "md", "json", "csv", "swift", "py", "js", "ts", "html", "css", "xml", "log"]
        let ext = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        if textExtensions.contains(ext), let text = String(data: data, encoding: .utf8) {
            pendingAttachment = PendingAttachment(
                fileName: fileName,
                data: data,
                kind: .text,
                textContent: String(text.prefix(30_000))
            )
        } else if ["jpg", "jpeg", "png", "heic", "webp"].contains(ext) {
            setPendingImage(data: data, fileName: fileName)
        } else {
            pendingAttachment = PendingAttachment(fileName: fileName, data: data, kind: .file)
        }
    }

    func attachmentURL(for attachment: ChatAttachment) -> URL {
        attachmentsDirectory.appendingPathComponent(attachment.storedFileName)
    }

    // MARK: - Sending

    func send() {
        guard let sessionID = currentSessionID, !isGenerating else { return }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || pendingAttachment != nil else { return }

        let mode = currentMode
        if mode == .local { userUnloaded = false }
        if mode == .local, modelManager.activeModelURL == nil {
            errorMessage = "请先到「模型」页下载一个本地模型，或切换到远程对话。"
            return
        }
        if mode == .local, pendingAttachment?.kind == .image, !modelManager.activeSupportsVision {
            errorMessage = "当前本地模型不支持图片。请到「模型」页下载 Qwen3-VL 2B、Qwen2.5-VL 3B 或 MiniCPM-V 4，或切换到支持视觉的远程模型。"
            return
        }
        if mode == .remote, selectedRemoteProfile == nil {
            errorMessage = "请先到「远程」页添加远程服务。"
            return
        }

        var storedAttachment: ChatAttachment?
        if let pendingAttachment {
            let ext = URL(fileURLWithPath: pendingAttachment.fileName).pathExtension
            let storedName = UUID().uuidString + (ext.isEmpty ? "" : ".\(ext)")
            do {
                try pendingAttachment.data.write(
                    to: attachmentsDirectory.appendingPathComponent(storedName),
                    options: [.atomic]
                )
                storedAttachment = ChatAttachment(
                    fileName: pendingAttachment.fileName,
                    storedFileName: storedName,
                    kind: pendingAttachment.kind,
                    textContent: pendingAttachment.textContent
                )
            } catch {
                errorMessage = "附件保存失败：\(error.localizedDescription)"
                return
            }
        }

        let displayText = text.isEmpty ? defaultPrompt(for: storedAttachment) : text
        let userMessage = ChatMessage(role: .user, content: displayText, attachment: storedAttachment)
        let assistantID = UUID()
        updateSession(sessionID) { session in
            session.messages.append(userMessage)
            session.messages.append(ChatMessage(id: assistantID, role: .assistant, content: ""))
            if session.messages.filter({ $0.role == .user }).count == 1 {
                session.title = String(displayText.prefix(24))
            }
            session.updatedAt = Date()
        }
        input = ""
        pendingAttachment = nil
        errorMessage = nil
        isGenerating = true
        generatedTokenCount = 0
        tokensPerSecond = 0
        generationStartedAt = nil
        lastSpeedUpdateAt = nil

        generationTask = Task {
            do {
                pendingSearchContext = ""
                if webSearchEnabled && !displayText.isEmpty {
                    isSearchingWeb = true
                    let results = await WebSearch.search(displayText)
                    pendingSearchContext = WebSearch.contextText(query: displayText, results: results)
                    isSearchingWeb = false
                }
                var currentAssistantID = assistantID
                for round in 0..<4 {
                    if mode == .local {
                        try await generateLocal(sessionID: sessionID, assistantID: currentAssistantID)
                    } else {
                        try await generateRemote(sessionID: sessionID, assistantID: currentAssistantID)
                    }
                    guard round < 3,
                          let reply = sessions.first(where: { $0.id == sessionID })?.messages.first(where: { $0.id == currentAssistantID })?.content,
                          let call = ToolRegistry.parseCall(from: reply) else { break }
                    let result = await ToolRegistry.execute(call)
                    let nextID = UUID()
                    updateSession(sessionID) { session in
                        session.messages.append(ChatMessage(role: .assistant, content: "🔧 工具调用 · \(call.name)\n```tool-result\n\(result)\n```"))
                        session.messages.append(ChatMessage(id: nextID, role: .assistant, content: ""))
                    }
                    currentAssistantID = nextID
                }
            } catch is CancellationError {
                markStopped(sessionID: sessionID, assistantID: assistantID)
            } catch LlamaEngineError.cancelled {
                markStopped(sessionID: sessionID, assistantID: assistantID)
            } catch {
                errorMessage = error.localizedDescription
                updateSession(sessionID) { session in
                    if let index = session.messages.firstIndex(where: { $0.id == assistantID }),
                       session.messages[index].content.isEmpty {
                        session.messages.remove(at: index)
                    }
                }
            }
            isGenerating = false
            isSearchingWeb = false
            pendingSearchContext = ""
            isLoadingModel = false
            sortSessions()
            saveSessions()
        }
    }

    func stop() {
        engine?.cancel()
        generationTask?.cancel()
    }

    private var effectiveSystemPrompt: String {
        var prompt = systemPrompt
        if deepThinkEnabled {
            prompt += "\n\n【深度思考模式】回答前先深入思考：拆解问题、列出关键约束、比较不同方案、检查边界与错误。把思考过程完整写在 <think> 和 </think> 之间，思考结束后在标签外给出最终答案。思考要具体，不要空话；最终答案不要重复思考过程。"
        }
        if !pendingSearchContext.isEmpty { prompt += "\n\n" + pendingSearchContext }
        prompt += ToolRegistry.promptDescription
        return prompt
    }

    private var effectiveMaxTokens: Int {
        deepThinkEnabled ? min(4096, max(Int(maxTokens) * 2, 2048)) : Int(maxTokens)
    }

    private func defaultPrompt(for attachment: ChatAttachment?) -> String {
        switch attachment?.kind {
        case .image: return "请分析这张图片，描述内容并指出重要细节。"
        case .text: return "请分析这个附件文件，并总结重点。"
        case .file: return "请分析这个附件。"
        case nil: return ""
        }
    }

    private func generateLocal(sessionID: UUID, assistantID: UUID) async throws {
        guard !engineBusy else { throw LocalAPIError.busy }
        engineBusy = true
        defer { engineBusy = false }
        guard let modelURL = modelManager.activeModelURL else {
            throw NSError(domain: "PocketMind", code: 2, userInfo: [NSLocalizedDescriptionKey: "本地模型尚未下载。"])
        }
        let mmprojURL = modelManager.activeMMProjURL
        let engine = try await prepareEngine(modelURL: modelURL, mmprojURL: mmprojURL)
        guard let session = sessions.first(where: { $0.id == sessionID }) else { return }
        let history = Array(session.messages.dropLast().suffix(40))
        var promptMessages = [LlamaChatMessage(role: "system", content: effectiveSystemPrompt)]
        promptMessages += history.map { message in
            LlamaChatMessage(role: message.role.rawValue, content: promptContent(for: message))
        }
        let imagePaths = history.last?.attachment?.kind == .image
            ? [attachmentURL(for: history.last!.attachment!).path]
            : []
        let options = LlamaGenerationOptions(
            maxTokens: effectiveMaxTokens,
            temperature: Float(deepThinkEnabled ? min(temperature, 0.6) : temperature),
            topP: 0.9,
            topK: 40
        )
        let reply = try await engine.generate(
            messages: promptMessages,
            imagePaths: imagePaths,
            options: options
        ) { chunk in
            Task { @MainActor in
                self.appendChunk(chunk, sessionID: sessionID, assistantID: assistantID)
            }
        }
        if !reply.isEmpty {
            updateSession(sessionID) { session in
                if let index = session.messages.firstIndex(where: { $0.id == assistantID }) {
                    session.messages[index].content = reply
                }
            }
        }
    }

    private func generateRemote(sessionID: UUID, assistantID: UUID) async throws {
        guard let profile = selectedRemoteProfile else {
            throw NSError(domain: "PocketMind", code: 3, userInfo: [NSLocalizedDescriptionKey: "尚未配置远程服务。"])
        }
        guard let session = sessions.first(where: { $0.id == sessionID }) else { return }
        let history = Array(session.messages.dropLast().suffix(40))
        var remoteMessages = [RemoteChatMessage(role: "system", content: effectiveSystemPrompt, imageData: nil)]
        remoteMessages += history.map { message in
            var imageData: Data?
            if message.attachment?.kind == .image, let attachment = message.attachment {
                imageData = try? Data(contentsOf: attachmentURL(for: attachment))
            }
            return RemoteChatMessage(
                role: message.role.rawValue,
                content: promptContent(for: message),
                imageData: imageData
            )
        }
        let client = RemoteClient(profile: profile, apiKey: apiKey(for: profile))
        let reply = try await client.streamChat(
            messages: remoteMessages,
            temperature: temperature,
            maxTokens: effectiveMaxTokens
        ) { chunk in
            Task { @MainActor in
                self.appendChunk(chunk, sessionID: sessionID, assistantID: assistantID)
            }
        }
        if !reply.isEmpty {
            updateSession(sessionID) { session in
                if let index = session.messages.firstIndex(where: { $0.id == assistantID }) {
                    session.messages[index].content = reply
                }
            }
        }
    }

    private func promptContent(for message: ChatMessage) -> String {
        guard let attachment = message.attachment else { return message.content }
        if attachment.kind == .text, let text = attachment.textContent {
            return message.content + "\n\n[附件：\(attachment.fileName)]\n" + text
        }
        if attachment.kind == .file {
            return message.content + "\n\n[附件文件：\(attachment.fileName)。当前模型不能直接读取该二进制文件，请根据文件名和用户说明回答，并明确限制。]"
        }
        return message.content
    }

    private func appendChunk(_ chunk: String, sessionID: UUID, assistantID: UUID) {
        // 实时 tok/s：本地每 chunk 约 1 token，远程按字符估算。
        if generationStartedAt == nil { generationStartedAt = Date() }
        generatedTokenCount += max(1, chunk.unicodeScalars.count / 2)
        let now = Date()
        if lastSpeedUpdateAt == nil || now.timeIntervalSince(lastSpeedUpdateAt!) >= 0.25 {
            lastSpeedUpdateAt = now
            if let started = generationStartedAt {
                let elapsed = max(now.timeIntervalSince(started), 0.01)
                tokensPerSecond = Double(generatedTokenCount) / elapsed
            }
        }
        updateSession(sessionID, save: false) { session in
            if let index = session.messages.firstIndex(where: { $0.id == assistantID }) {
                session.messages[index].content += chunk
            }
        }
    }

    private func markStopped(sessionID: UUID, assistantID: UUID) {
        updateSession(sessionID) { session in
            if let index = session.messages.firstIndex(where: { $0.id == assistantID }),
               session.messages[index].content.isEmpty {
                session.messages[index].content = "（已停止）"
            }
        }
    }

    // MARK: - Model actions

    func downloadModel(_ option: ModelOption) {
        userUnloaded = false
        Task {
            do {
                try await modelManager.download(option)
                unloadEngine()
                preloadActiveModel()
            } catch is CancellationError {
                // Pause/cancel is reflected in download state.
            } catch {
                errorMessage = "模型下载失败：\(error.localizedDescription)"
            }
        }
    }

    func selectModel(_ option: ModelOption) {
        userUnloaded = false
        modelManager.selectedModelID = option.id
        modelManager.useBuiltInModel()
        if let id = currentSessionID {
            updateSession(id) { $0.localModelID = option.id }
        }
        unloadEngine()
        if modelManager.isDownloaded(option) { preloadActiveModel() }
    }

    func importModel(from url: URL) {
        userUnloaded = false
        do {
            try modelManager.importModel(from: url)
            unloadEngine()
            preloadActiveModel()
        } catch {
            errorMessage = "模型导入失败：\(error.localizedDescription)"
        }
    }

    func preloadActiveModel(force: Bool = false) {
        if force { userUnloaded = false }
        guard !userUnloaded else {
            modelStatusText = "模型已卸载（不会自动重载）"
            isModelResident = false
            return
        }
        guard let modelURL = modelManager.activeModelURL else {
            modelStatusText = "模型未下载"
            isModelResident = false
            return
        }
        let mmprojURL = modelManager.activeMMProjURL
        Task {
            do {
                _ = try await prepareEngine(modelURL: modelURL, mmprojURL: mmprojURL)
            } catch {
                modelStatusText = "预加载失败：\(error.localizedDescription)"
            }
        }
    }

    func unloadResidentModel() {
        userUnloaded = true
        unloadEngine()
        modelStatusText = "模型已卸载（不会自动重载）"
    }

    func startLocalAPIServer() {
        userUnloaded = false
        preloadActiveModel()
        localAPIServer.start()
    }

    private func generateForLocalAPI(
        _ request: LocalAPIChatRequest,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        guard !engineBusy else { throw LocalAPIError.busy }
        // 请求里的 model 可填已下载模型 ID/名称/文件名，自动切换到该模型提供服务。
        let requestedOption = modelManager.option(forServiceModelID: request.model)
        let modelURL: URL
        let mmprojURL: URL?
        let supportsVision: Bool
        if let requestedOption {
            let urls = modelManager.urls(for: requestedOption)
            modelURL = urls.model
            mmprojURL = requestedOption.vision ? urls.mmproj : nil
            supportsVision = requestedOption.vision && urls.mmproj != nil
        } else if request.model == "local" || request.model.isEmpty || request.model == modelManager.activeModelDisplayName {
            guard let active = modelManager.activeModelURL else { throw LocalAPIError.noModel }
            modelURL = active
            mmprojURL = modelManager.activeMMProjURL
            supportsVision = modelManager.activeSupportsVision
        } else {
            throw LocalAPIError.badRequest("模型 \(request.model) 未下载。可提供服务的模型：\(modelManager.serviceModelIDs.joined(separator: "、"))")
        }
        engineBusy = true
        defer { engineBusy = false }
        let engine = try await prepareEngine(modelURL: modelURL, mmprojURL: mmprojURL)
        var imagePaths: [String] = []
        var temporaryImages: [URL] = []
        defer { temporaryImages.forEach { try? FileManager.default.removeItem(at: $0) } }
        for message in request.messages {
            if let data = message.imageData {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("api-\(UUID().uuidString).jpg")
                try data.write(to: url, options: [.atomic])
                temporaryImages.append(url)
                imagePaths = [url.path]
            }
        }
        if !imagePaths.isEmpty && !supportsVision {
            throw LocalAPIError.badRequest("当前本地模型不支持图片，请在口袋AI中切换到多模态模型。")
        }
        let messages = request.messages.map { LlamaChatMessage(role: $0.role, content: $0.content) }
        return try await engine.generate(
            messages: messages,
            imagePaths: imagePaths,
            options: LlamaGenerationOptions(
                maxTokens: max(1, min(request.maxTokens, 4096)),
                temperature: Float(max(0, min(request.temperature, 2))),
                topP: 0.9, topK: 40
            ),
            onChunk: onChunk
        )
    }

    private func prepareEngine(modelURL: URL, mmprojURL: URL?) async throws -> LlamaEngine {
        let key = modelURL.path + "|" + (mmprojURL?.path ?? "")
        if let engine, engineKey == key, engine.isLoaded {
            isModelResident = true
            modelStatusText = "模型常驻中 · \(modelManager.activeModelDisplayName)"
            return engine
        }
        engine?.unload()
        isLoadingModel = true
        modelStatusText = "正在加载并预热 \(modelManager.activeModelDisplayName)…"
        let started = Date()
        let fileSize = modelManager.fileSize(at: modelURL)
        // 小模型给更大上下文；大模型保守一些，避免 KV Cache 挤爆内存。
        let contextLength: Int32 = mmprojURL != nil ? 6144 : (fileSize <= 1_200_000_000 ? 16384 : (fileSize <= 2_800_000_000 ? 12288 : 8192)) // KV Q8 量化后内存减半，上下文翻倍
        let newEngine = LlamaEngine(modelURL: modelURL, mmprojURL: mmprojURL, contextLength: contextLength)
        do {
            try await newEngine.load()
        } catch {
            isLoadingModel = false
            isModelResident = false
            modelStatusText = "模型加载失败"
            throw error
        }
        engine = newEngine
        engineKey = key
        isLoadingModel = false
        isModelResident = true
        modelStatusText = "模型常驻中 · \(modelManager.activeModelDisplayName) · 上下文 \(contextLength) · 加载 \(String(format: "%.1f", Date().timeIntervalSince(started))) 秒"
        return newEngine
    }

    private func unloadEngine() {
        engine?.unload()
        engine = nil
        engineKey = nil
        isModelResident = false
    }

    // MARK: - Persistence

    private func updateSession(_ id: UUID, save: Bool = true, mutate: (inout ChatSession) -> Void) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        mutate(&sessions[index])
        sessions[index].updatedAt = Date()
        if save { saveSessions() }
    }

    private func sortSessions() {
        sessions.sort {
            if $0.isPinned != $1.isPinned { return $0.isPinned && !$1.isPinned }
            return $0.updatedAt > $1.updatedAt
        }
    }

    private func loadSessions() {
        if let data = try? Data(contentsOf: sessionsURL),
           let decoded = try? JSONDecoder().decode([ChatSession].self, from: data),
           !decoded.isEmpty {
            sessions = decoded
        } else if let data = try? Data(contentsOf: legacyHistoryURL),
                  let legacy = try? JSONDecoder().decode([ChatMessage].self, from: data),
                  !legacy.isEmpty {
            sessions = [ChatSession(title: "之前的对话", mode: .local, messages: legacy)]
        } else {
            sessions = [ChatSession(title: "本地新对话", mode: .local)]
        }
        sortSessions()
        currentSessionID = sessions.first?.id
        saveSessions()
    }

    private func saveSessions() {
        guard let data = try? JSONEncoder().encode(sessions) else { return }
        try? data.write(to: sessionsURL, options: [.atomic])
    }

    private func loadProfiles() {
        if let data = try? Data(contentsOf: profilesURL),
           let decoded = try? JSONDecoder().decode([RemoteProfile].self, from: data),
           !decoded.isEmpty {
            remoteProfiles = decoded
        } else {
            remoteProfiles = RemoteProfile.presets
        }
        if selectedRemoteProfileID == nil || !remoteProfiles.contains(where: { $0.id == selectedRemoteProfileID }) {
            selectedRemoteProfileID = remoteProfiles.first?.id
        }
        saveProfiles()
    }

    private func saveProfiles() {
        guard let data = try? JSONEncoder().encode(remoteProfiles) else { return }
        try? data.write(to: profilesURL, options: [.atomic])
    }
}
