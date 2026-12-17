import Foundation
import LlamaKit

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable {
        case user
        case assistant
    }

    var id: UUID = UUID()
    var role: Role
    var content: String
    var createdAt: Date = Date()
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var input: String = ""
    @Published var isGenerating = false
    @Published var isLoadingModel = false
    @Published var errorMessage: String?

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
    private var engine: LlamaEngine?
    private var engineModelURL: URL?
    private var generationTask: Task<Void, Never>?

    private var historyURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("chat-history.json")
    }

    init() {
        systemPrompt = UserDefaults.standard.string(forKey: "systemPrompt")
            ?? "你是一个乐于助人的中文 AI 助手。回答简洁、准确；不确定时明确说明。"
        let savedTemperature = UserDefaults.standard.double(forKey: "temperature")
        temperature = savedTemperature == 0 ? 0.7 : savedTemperature
        let savedMaxTokens = UserDefaults.standard.double(forKey: "maxTokens")
        maxTokens = savedMaxTokens == 0 ? 1024 : savedMaxTokens
        loadHistory()
    }

    var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isGenerating
            && modelManager.activeModelURL != nil
    }

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isGenerating else { return }
        guard let modelURL = modelManager.activeModelURL else {
            errorMessage = "请先下载或导入一个 GGUF 模型。"
            return
        }

        input = ""
        errorMessage = nil
        messages.append(ChatMessage(role: .user, content: text))
        let assistantID = UUID()
        messages.append(ChatMessage(id: assistantID, role: .assistant, content: ""))
        saveHistory()

        isGenerating = true
        generationTask = Task {
            do {
                let engine = try await prepareEngine(modelURL: modelURL)
                let history = Array(messages.dropLast().suffix(12))
                var promptMessages = [LlamaChatMessage(role: "system", content: systemPrompt)]
                promptMessages += history.map {
                    LlamaChatMessage(role: $0.role.rawValue, content: $0.content)
                }

                let options = LlamaGenerationOptions(
                    maxTokens: Int(maxTokens),
                    temperature: Float(temperature),
                    topP: 0.9,
                    topK: 40
                )

                let reply = try await engine.generate(messages: promptMessages, options: options) { chunk in
                    Task { @MainActor in
                        self.appendChunk(chunk, to: assistantID)
                    }
                }

                if let index = messages.firstIndex(where: { $0.id == assistantID }) {
                    messages[index].content = reply.isEmpty ? messages[index].content : reply
                }
            } catch LlamaEngineError.cancelled {
                if let index = messages.firstIndex(where: { $0.id == assistantID }),
                   messages[index].content.isEmpty {
                    messages[index].content = "（已停止）"
                }
            } catch {
                errorMessage = error.localizedDescription
                if let index = messages.firstIndex(where: { $0.id == assistantID }),
                   messages[index].content.isEmpty {
                    messages.remove(at: index)
                }
            }
            isGenerating = false
            isLoadingModel = false
            saveHistory()
        }
    }

    func stop() {
        engine?.cancel()
    }

    func clearChat() {
        guard !isGenerating else { return }
        messages = []
        saveHistory()
    }

    func downloadModel() {
        Task {
            do {
                try await modelManager.downloadSelectedModel()
            } catch {
                errorMessage = "模型下载失败：\(error.localizedDescription)"
            }
        }
    }

    func importModel(from url: URL) {
        do {
            try modelManager.importModel(from: url)
            engine?.unload()
            engine = nil
            engineModelURL = nil
        } catch {
            errorMessage = "模型导入失败：\(error.localizedDescription)"
        }
    }

    func selectBuiltInModel(_ option: ModelOption) {
        modelManager.selectedModelID = option.id
        modelManager.useBuiltInModel()
        engine?.unload()
        engine = nil
        engineModelURL = nil
    }

    private func prepareEngine(modelURL: URL) async throws -> LlamaEngine {
        if let engine, engineModelURL == modelURL {
            return engine
        }
        engine?.unload()
        isLoadingModel = true
        let newEngine = LlamaEngine(modelURL: modelURL, contextLength: 4096)
        try await newEngine.load()
        engine = newEngine
        engineModelURL = modelURL
        isLoadingModel = false
        return newEngine
    }

    private func appendChunk(_ chunk: String, to id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].content += chunk
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([ChatMessage].self, from: data) else {
            return
        }
        messages = decoded
    }

    private func saveHistory() {
        guard let data = try? JSONEncoder().encode(messages) else { return }
        try? data.write(to: historyURL, options: [.atomic])
    }
}
