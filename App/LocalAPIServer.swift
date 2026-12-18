import Foundation
import Network
import UIKit

struct LocalAPIChatRequest: Sendable {
    var model: String
    var messages: [LocalAPIMessage]
    var temperature: Double
    var maxTokens: Int
    var stream: Bool
}

struct LocalAPIMessage: Sendable {
    var role: String
    var content: String
    var imageData: Data?
}

enum LocalAPIError: LocalizedError {
    case busy
    case noModel
    case badRequest(String)
    var errorDescription: String? {
        switch self {
        case .busy: return "本地模型正在生成，请稍后再试。"
        case .noModel: return "本地模型尚未下载或加载。"
        case .badRequest(let message): return message
        }
    }
}

struct LocalAPIKeyEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var key: String
    var quotaTokens: Int = 0 // 0 = 不限额
    var usedTokens: Int = 0
    var isEnabled: Bool = true
    var remainingTokens: Int? { quotaTokens > 0 ? max(0, quotaTokens - usedTokens) : nil }
}

struct LocalAPILogEntry: Identifiable, Equatable {
    var id: UUID = UUID()
    var date: Date = Date()
    var method: String
    var path: String
    var status: Int
    var model: String = ""
    var keyName: String = ""
    var promptTokens: Int = 0
    var completionTokens: Int = 0
    var durationSeconds: Double = 0
    var message: String = ""
    var summary: String {
        let time = DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .medium)
        var parts = ["[\(time)] \(method) \(path) -> \(status)"]
        if !model.isEmpty { parts.append("model=\(model)") }
        if !keyName.isEmpty { parts.append("key=\(keyName)") }
        if promptTokens + completionTokens > 0 { parts.append("tokens=\(promptTokens)+\(completionTokens)") }
        parts.append(String(format: "%.2fs", durationSeconds))
        if !message.isEmpty { parts.append(message) }
        return parts.joined(separator: " · ")
    }
}

/// 局域网 OpenAI 兼容服务：手机常驻加载模型后，同一 Wi-Fi 下的电脑/平板/手机
/// 可通过 http://<iPhone局域网IP>:8080/v1 调用。
@MainActor
final class LocalAPIServer: ObservableObject {
    typealias Handler = @MainActor (LocalAPIChatRequest, @escaping @Sendable (String) -> Void) async throws -> String
    typealias ModelNameProvider = @MainActor () -> String

    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String?
    @Published private(set) var requestCount = 0
    @Published var port: Int {
        didSet { UserDefaults.standard.set(port, forKey: "localAPIPort") }
    }
    @Published var apiKeys: [LocalAPIKeyEntry] = [] {
        didSet { saveAPIKeys() }
    }
    @Published private(set) var logs: [LocalAPILogEntry] = []
    @Published private(set) var totalPromptTokens = 0
    @Published private(set) var totalCompletionTokens = 0

    var handler: Handler?
    var modelNameProvider: ModelNameProvider?
    var modelNamesProvider: (@MainActor () -> [String])?
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.jing.pocketmind.local-api", qos: .userInitiated)

    init() {
        let savedPort = UserDefaults.standard.integer(forKey: "localAPIPort")
        port = savedPort == 0 ? 8080 : savedPort
        if let data = UserDefaults.standard.data(forKey: "localAPIKeys"),
           let decoded = try? JSONDecoder().decode([LocalAPIKeyEntry].self, from: data) {
            apiKeys = decoded
        } else if let legacy = UserDefaults.standard.string(forKey: "localAPIKey"), !legacy.isEmpty {
            apiKeys = [LocalAPIKeyEntry(name: "默认 Key", key: legacy)]
        }
    }

    private func saveAPIKeys() {
        if let data = try? JSONEncoder().encode(apiKeys) {
            UserDefaults.standard.set(data, forKey: "localAPIKeys")
        }
    }

    func addAPIKey(name: String = "新 Key", quotaTokens: Int = 0) {
        apiKeys.append(LocalAPIKeyEntry(
            name: name,
            key: "sk-pocket-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            quotaTokens: max(0, quotaTokens)
        ))
    }

    func updateAPIKey(_ entry: LocalAPIKeyEntry) {
        if let index = apiKeys.firstIndex(where: { $0.id == entry.id }) { apiKeys[index] = entry }
    }

    func deleteAPIKey(_ entry: LocalAPIKeyEntry) {
        apiKeys.removeAll(where: { $0.id == entry.id })
    }

    func clearLogs() { logs.removeAll() }

    private func appendLog(_ entry: LocalAPILogEntry) {
        logs.insert(entry, at: 0)
        if logs.count > 200 { logs = Array(logs.prefix(200)) }
    }

    static func estimateTokens(_ text: String) -> Int {
        var tokens = 0.0
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x4E00 && scalar.value <= 0x9FFF { tokens += 1 }
            else if scalar.properties.isWhitespace { tokens += 0.1 }
            else { tokens += 0.28 }
        }
        return max(1, Int(tokens.rounded(.up)))
    }

    var lanAddresses: [String] {
        var addresses: [String] = []
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return [] }
        defer { freeifaddrs(interfaces) }
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            if interface.ifa_addr.pointee.sa_family == UInt8(AF_INET),
               let name = interface.ifa_name,
               String(cString: name).hasPrefix("en") {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                               &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if ip != "127.0.0.1" { addresses.append(ip) }
                }
            }
            pointer = interface.ifa_next
        }
        return Array(Set(addresses)).sorted()
    }

    /// 当前 Wi-Fi 局域网 IP（en0 优先），未连 Wi-Fi 时为 nil。
    var wifiIPAddress: String? { lanAddresses.first }
    var wifiEndpoint: String? { wifiIPAddress.map { "http://\($0):\(port)/v1" } }

    var endpointDescriptions: [String] {
        var values = ["http://127.0.0.1:\(port)/v1"]
        values += lanAddresses.map { "http://\($0):\(port)/v1" }
        return values
    }

    func regenerateAPIKey(for entry: LocalAPIKeyEntry) {
        var copy = entry
        copy.key = "sk-pocket-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        updateAPIKey(copy)
    }

    func start() {
        guard !isRunning else { return }
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            lastError = "端口无效，请使用 1024–65535。"
            return
        }
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            parameters.includePeerToPeer = true
            let newListener = try NWListener(using: parameters, on: nwPort)
            newListener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.handle(connection) }
            }
            newListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.lastError = nil
                        UIApplication.shared.isIdleTimerDisabled = true
                    case .failed(let error):
                        self.isRunning = false
                        self.lastError = "端口启动失败：\(error.localizedDescription)。可换一个端口重试。"
                        UIApplication.shared.isIdleTimerDisabled = false
                    case .cancelled:
                        self.isRunning = false
                        UIApplication.shared.isIdleTimerDisabled = false
                    default:
                        break
                    }
                }
            }
            listener = newListener
            newListener.start(queue: queue)
        } catch {
            lastError = "端口启动失败：\(error.localizedDescription)"
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection: connection, buffer: Data())
    }

    private func receive(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1_048_576) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var next = buffer
            if let data { next.append(data) }
            if next.count > 24 * 1024 * 1024 {
                Task { @MainActor in self.sendJSON(connection, status: 413, object: ["error": ["message": "请求体过大"]]) }
                return
            }
            if let request = Self.parseHTTP(next) {
                Task { @MainActor in await self.route(request, connection: connection) }
                return
            }
            if isComplete || error != nil {
                connection.cancel()
                return
            }
            Task { @MainActor in self.receive(connection: connection, buffer: next) }
        }
    }

    private struct HTTPRequest {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data
    }

    private nonisolated static func parseHTTP(_ data: Data) -> HTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let range = data.range(of: separator) else { return nil }
        let headerData = data[..<range.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                headers[String(line[..<colon]).lowercased()] = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = range.upperBound
        guard data.count - bodyStart >= contentLength else { return nil }
        return HTTPRequest(
            method: String(parts[0]),
            path: String(parts[1]),
            headers: headers,
            body: Data(data[bodyStart..<(bodyStart + contentLength)])
        )
    }

    private func route(_ request: HTTPRequest, connection: NWConnection) async {
        let started = Date()
        requestCount += 1
        let path = request.path.split(separator: "?").first.map(String.init) ?? request.path
        if request.method == "OPTIONS" {
            send(connection, status: 204, contentType: "text/plain", body: Data())
            return
        }
        var authorizedKey: LocalAPIKeyEntry?
        if !apiKeys.isEmpty {
            let auth = request.headers["authorization"] ?? ""
            let presented = auth.hasPrefix("Bearer ") ? String(auth.dropFirst(7)) : auth
            authorizedKey = apiKeys.first(where: { $0.isEnabled && $0.key == presented })
            if authorizedKey == nil {
                appendLog(LocalAPILogEntry(method: request.method, path: path, status: 401, durationSeconds: Date().timeIntervalSince(started), message: "API Key 不正确或已停用"))
                sendJSON(connection, status: 401, object: ["error": ["message": "API Key 不正确或已停用", "type": "invalid_request_error"]])
                return
            }
        }
        switch (request.method, path) {
        case ("GET", "/"), ("GET", "/health"):
            appendLog(LocalAPILogEntry(method: request.method, path: path, status: 200, model: modelNameProvider?() ?? "local", keyName: authorizedKey?.name ?? "免密", durationSeconds: Date().timeIntervalSince(started)))
            sendJSON(connection, status: 200, object: [
                "status": "ok", "service": "口袋AI Local API",
                "model": modelNameProvider?() ?? "local",
                "models": modelNamesProvider?() ?? [],
                "openai_base_url": "/v1"
            ])
        case ("GET", "/v1/models"):
            let models = modelNamesProvider?() ?? [modelNameProvider?() ?? "local"]
            appendLog(LocalAPILogEntry(method: request.method, path: path, status: 200, keyName: authorizedKey?.name ?? "免密", durationSeconds: Date().timeIntervalSince(started), message: "返回 \(models.count) 个已下载模型"))
            sendJSON(connection, status: 200, object: [
                "object": "list",
                "data": models.map { ["id": $0, "object": "model", "owned_by": "pocketmind"] }
            ])
        case ("POST", "/v1/chat/completions"):
            await chat(request, connection: connection, authorizedKey: authorizedKey, started: started)
        default:
            appendLog(LocalAPILogEntry(method: request.method, path: path, status: 404, keyName: authorizedKey?.name ?? "免密", durationSeconds: Date().timeIntervalSince(started)))
            sendJSON(connection, status: 404, object: ["error": ["message": "未找到接口 \(path)"]])
        }
    }

    private func chat(_ request: HTTPRequest, connection: NWConnection, authorizedKey: LocalAPIKeyEntry?, started: Date) async {
        guard let handler else {
            sendJSON(connection, status: 503, object: ["error": ["message": "本地模型服务尚未就绪"]])
            return
        }
        var streamingStarted = false
        do {
            let parsed = try Self.parseChatRequest(request.body)
            let promptTokens = parsed.messages.reduce(0) { $0 + Self.estimateTokens($1.content) + ($1.imageData == nil ? 0 : 256) }
            if let key = authorizedKey, key.quotaTokens > 0, key.usedTokens + promptTokens >= key.quotaTokens {
                appendLog(LocalAPILogEntry(method: "POST", path: "/v1/chat/completions", status: 429, model: parsed.model, keyName: key.name, promptTokens: promptTokens, durationSeconds: Date().timeIntervalSince(started), message: "token 额度不足，剩余 \(key.remainingTokens ?? 0)"))
                sendJSON(connection, status: 429, object: ["error": ["message": "API Key token 额度不足，剩余 \(key.remainingTokens ?? 0) tokens", "type": "insufficient_quota"]])
                return
            }
            if parsed.stream {
                streamingStarted = true
                sendStreamHeaders(connection)
                let model = modelNameProvider?() ?? parsed.model
                let id = "chatcmpl-\(UUID().uuidString.lowercased())"
                Self.sendChunk(connection, Self.sseChunk(id: id, model: model, content: "", role: "assistant"))
                let full = try await handler(parsed) { chunk in
                    Self.sendChunk(connection, Self.sseChunk(id: id, model: model, content: chunk, role: nil))
                }
                let completionTokens = Self.estimateTokens(full)
                recordUsage(key: authorizedKey, promptTokens: promptTokens, completionTokens: completionTokens, model: parsed.model, started: started)
                Self.sendChunk(connection, Self.sseChunk(id: id, model: model, content: "", role: nil, finish: "stop"))
                Self.sendChunk(connection, "data: [DONE]\n\n")
                sendRaw(connection, "0\r\n\r\n", close: true)
            } else {
                let reply = try await handler(parsed) { _ in }
                let model = parsed.model
                let completionTokens = Self.estimateTokens(reply)
                recordUsage(key: authorizedKey, promptTokens: promptTokens, completionTokens: completionTokens, model: model, started: started)
                sendJSON(connection, status: 200, object: [
                    "id": "chatcmpl-\(UUID().uuidString.lowercased())",
                    "object": "chat.completion",
                    "created": Int(Date().timeIntervalSince1970),
                    "model": model,
                    "choices": [[
                        "index": 0,
                        "message": ["role": "assistant", "content": reply],
                        "finish_reason": "stop"
                    ]],
                    "usage": [
                        "prompt_tokens": promptTokens,
                        "completion_tokens": completionTokens,
                        "total_tokens": promptTokens + completionTokens
                    ]
                ])
            }
        } catch {
            appendLog(LocalAPILogEntry(method: "POST", path: "/v1/chat/completions", status: 500, keyName: authorizedKey?.name ?? "免密", durationSeconds: Date().timeIntervalSince(started), message: error.localizedDescription))
            if streamingStarted {
                // 已发出 SSE 头后不能再发第二个 HTTP 响应，否则客户端报 cannot parse response。
                let object: [String: Any] = ["error": ["message": error.localizedDescription, "type": "server_error"]]
                let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
                Self.sendChunk(connection, "data: \(String(decoding: data, as: UTF8.self))\n\n")
                Self.sendChunk(connection, "data: [DONE]\n\n")
                sendRaw(connection, "0\r\n\r\n", close: true)
            } else {
                sendJSON(connection, status: 500, object: ["error": ["message": error.localizedDescription]])
            }
        }
    }

    private func recordUsage(key: LocalAPIKeyEntry?, promptTokens: Int, completionTokens: Int, model: String, started: Date) {
        totalPromptTokens += promptTokens
        totalCompletionTokens += completionTokens
        if let key, let index = apiKeys.firstIndex(where: { $0.id == key.id }) {
            apiKeys[index].usedTokens += promptTokens + completionTokens
        }
        appendLog(LocalAPILogEntry(
            method: "POST", path: "/v1/chat/completions", status: 200,
            model: model, keyName: key?.name ?? "免密",
            promptTokens: promptTokens, completionTokens: completionTokens,
            durationSeconds: Date().timeIntervalSince(started)
        ))
    }

    private nonisolated static func parseChatRequest(_ body: Data) throws -> LocalAPIChatRequest {
        guard let object = try JSONSerialization.jsonObject(with: body) as? [String: Any],
              let rawMessages = object["messages"] as? [[String: Any]] else {
            throw LocalAPIError.badRequest("请求 JSON 需要包含 messages 数组。")
        }
        var messages: [LocalAPIMessage] = []
        for raw in rawMessages {
            let role = raw["role"] as? String ?? "user"
            if let content = raw["content"] as? String {
                messages.append(LocalAPIMessage(role: role, content: content, imageData: nil))
            } else if let parts = raw["content"] as? [[String: Any]] {
                var text = ""
                var imageData: Data?
                for part in parts {
                    if part["type"] as? String == "text" { text += part["text"] as? String ?? "" }
                    if part["type"] as? String == "image_url",
                       let imageURL = part["image_url"] as? [String: Any],
                       let url = imageURL["url"] as? String,
                       let comma = url.firstIndex(of: ",") {
                        imageData = Data(base64Encoded: String(url[url.index(after: comma)...]))
                    }
                }
                messages.append(LocalAPIMessage(role: role, content: text, imageData: imageData))
            }
        }
        guard !messages.isEmpty else { throw LocalAPIError.badRequest("messages 不能为空。") }
        return LocalAPIChatRequest(
            model: object["model"] as? String ?? "local",
            messages: messages,
            temperature: (object["temperature"] as? NSNumber)?.doubleValue ?? 0.7,
            maxTokens: (object["max_tokens"] as? NSNumber)?.intValue ?? 1024,
            stream: (object["stream"] as? NSNumber)?.boolValue ?? false
        )
    }

    private nonisolated static func sseChunk(id: String, model: String, content: String, role: String?, finish: String? = nil) -> String {
        var delta: [String: Any] = [:]
        if let role { delta["role"] = role }
        if !content.isEmpty || role == nil { delta["content"] = content }
        let object: [String: Any] = [
            "id": id, "object": "chat.completion.chunk",
            "created": Int(Date().timeIntervalSince1970), "model": model,
            "choices": [["index": 0, "delta": delta, "finish_reason": finish as Any? ?? NSNull()]]
        ]
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return "data: \(String(decoding: data, as: UTF8.self))\n\n"
    }

    private func sendJSON(_ connection: NWConnection, status: Int, object: [String: Any]) {
        let body = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        send(connection, status: status, contentType: "application/json; charset=utf-8", body: body)
    }

    private func send(_ connection: NWConnection, status: Int, contentType: String, body: Data) {
        let header = "HTTP/1.1 \(status) \(Self.reason(status))\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Headers: Authorization, Content-Type\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nConnection: close\r\n\r\n"
        var data = Data(header.utf8); data.append(body)
        connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func sendStreamHeaders(_ connection: NWConnection) {
        let header = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-cache\r\nTransfer-Encoding: chunked\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(header.utf8), completion: .contentProcessed { _ in })
    }

    private nonisolated static func sendChunk(_ connection: NWConnection, _ text: String) {
        let body = Data(text.utf8)
        var data = Data(String(body.count, radix: 16).utf8)
        data.append(Data("\r\n".utf8)); data.append(body); data.append(Data("\r\n".utf8))
        connection.send(content: data, completion: .contentProcessed { _ in })
    }

    private func sendRaw(_ connection: NWConnection, _ text: String, close: Bool) {
        connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in
            if close { connection.cancel() }
        })
    }

    private nonisolated static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"; case 204: return "No Content"; case 401: return "Unauthorized"
        case 404: return "Not Found"; case 413: return "Payload Too Large"; case 500: return "Internal Server Error"
        case 429: return "Too Many Requests"; case 503: return "Service Unavailable"; default: return "OK"
        }
    }
}
