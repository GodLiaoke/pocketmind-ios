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
    @Published var apiKey: String {
        didSet { UserDefaults.standard.set(apiKey, forKey: "localAPIKey") }
    }

    var handler: Handler?
    var modelNameProvider: ModelNameProvider?
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.jing.pocketmind.local-api", qos: .userInitiated)

    init() {
        let savedPort = UserDefaults.standard.integer(forKey: "localAPIPort")
        port = savedPort == 0 ? 8080 : savedPort
        apiKey = UserDefaults.standard.string(forKey: "localAPIKey") ?? ""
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

    var endpointDescriptions: [String] {
        var values = ["http://127.0.0.1:\(port)/v1"]
        values += lanAddresses.map { "http://\($0):\(port)/v1" }
        return values
    }

    func regenerateAPIKey() {
        apiKey = "sk-pocket-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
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
        requestCount += 1
        let path = request.path.split(separator: "?").first.map(String.init) ?? request.path
        if request.method == "OPTIONS" {
            send(connection, status: 204, contentType: "text/plain", body: Data())
            return
        }
        if !apiKey.isEmpty {
            let auth = request.headers["authorization"] ?? ""
            if auth != "Bearer \(apiKey)" {
                sendJSON(connection, status: 401, object: ["error": ["message": "API Key 不正确", "type": "invalid_request_error"]])
                return
            }
        }
        switch (request.method, path) {
        case ("GET", "/"), ("GET", "/health"):
            sendJSON(connection, status: 200, object: [
                "status": "ok", "service": "口袋AI Local API",
                "model": modelNameProvider?() ?? "local",
                "openai_base_url": "/v1"
            ])
        case ("GET", "/v1/models"):
            let model = modelNameProvider?() ?? "local"
            sendJSON(connection, status: 200, object: [
                "object": "list",
                "data": [["id": model, "object": "model", "owned_by": "pocketmind"]]
            ])
        case ("POST", "/v1/chat/completions"):
            await chat(request, connection: connection)
        default:
            sendJSON(connection, status: 404, object: ["error": ["message": "未找到接口 \(path)"]])
        }
    }

    private func chat(_ request: HTTPRequest, connection: NWConnection) async {
        guard let handler else {
            sendJSON(connection, status: 503, object: ["error": ["message": "本地模型服务尚未就绪"]])
            return
        }
        do {
            let parsed = try Self.parseChatRequest(request.body)
            if parsed.stream {
                sendStreamHeaders(connection)
                let model = modelNameProvider?() ?? parsed.model
                let id = "chatcmpl-\(UUID().uuidString.lowercased())"
                sendChunk(connection, Self.sseChunk(id: id, model: model, content: "", role: "assistant"))
                let full = try await handler(parsed) { [weak self] chunk in
                    Task { @MainActor in
                        self?.sendChunk(connection, Self.sseChunk(id: id, model: model, content: chunk, role: nil))
                    }
                }
                _ = full
                sendChunk(connection, Self.sseChunk(id: id, model: model, content: "", role: nil, finish: "stop"))
                sendChunk(connection, "data: [DONE]\n\n")
                sendRaw(connection, "0\r\n\r\n", close: true)
            } else {
                let reply = try await handler(parsed) { _ in }
                let model = modelNameProvider?() ?? parsed.model
                sendJSON(connection, status: 200, object: [
                    "id": "chatcmpl-\(UUID().uuidString.lowercased())",
                    "object": "chat.completion",
                    "created": Int(Date().timeIntervalSince1970),
                    "model": model,
                    "choices": [[
                        "index": 0,
                        "message": ["role": "assistant", "content": reply],
                        "finish_reason": "stop"
                    ]]
                ])
            }
        } catch {
            sendJSON(connection, status: 500, object: ["error": ["message": error.localizedDescription]])
        }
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

    private func sendChunk(_ connection: NWConnection, _ text: String) {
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
        case 503: return "Service Unavailable"; default: return "OK"
        }
    }
}
