import Foundation
import Security

enum ChatMode: String, Codable, CaseIterable {
    case local = "本地"
    case remote = "远程"
}

struct ChatAttachment: Identifiable, Codable, Equatable {
    enum Kind: String, Codable {
        case image
        case text
        case file
    }
    var id: UUID = UUID()
    var fileName: String
    var storedFileName: String
    var kind: Kind
    var textContent: String?
}

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable {
        case user
        case assistant
        case system
    }
    var id: UUID = UUID()
    var role: Role
    var content: String
    var createdAt: Date = Date()
    var attachment: ChatAttachment?
}

struct ChatSession: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String = "新对话"
    var mode: ChatMode = .local
    var remoteProfileID: UUID?
    var localModelID: String?
    var messages: [ChatMessage] = []
    var isPinned: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var preview: String {
        messages.last(where: { !$0.content.isEmpty })?.content
            .replacingOccurrences(of: "\n", with: " ") ?? "还没有消息"
    }
}

struct RemoteProfile: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var baseURL: String
    var model: String
    var preset: String

    static let presets: [RemoteProfile] = [
        RemoteProfile(name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", model: "deepseek-chat", preset: "deepseek"),
        RemoteProfile(name: "OpenAI", baseURL: "https://api.openai.com/v1", model: "gpt-4.1-mini", preset: "openai"),
        RemoteProfile(name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", model: "openai/gpt-4.1-mini", preset: "openrouter"),
        RemoteProfile(name: "口袋AI 本机服务", baseURL: "http://127.0.0.1:8080/v1", model: "local", preset: "pocketmind"),
        RemoteProfile(name: "Ollama 局域网", baseURL: "http://192.168.1.100:11434/v1", model: "qwen3:4b", preset: "ollama"),
        RemoteProfile(name: "llama-server 局域网", baseURL: "http://192.168.1.100:8080/v1", model: "local", preset: "llama-server"),
        RemoteProfile(name: "DSH / 自定义网关", baseURL: "http://127.0.0.1:11434/v1", model: "qwen3:4b", preset: "custom")
    ]
}

enum KeychainStore {
    private static let service = "com.jing.pocketmind.remote"

    static func set(_ value: String, for account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func get(_ account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
