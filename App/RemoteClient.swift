import Foundation

struct RemoteChatMessage {
    let role: String
    let content: String
    let imageData: Data?
}

enum RemoteClientError: LocalizedError {
    case invalidURL
    case http(Int, String)
    case invalidResponse
    case cannotParse(String)
    case serverMessage(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "远程地址无效，请检查 Base URL。"
        case .http(let code, let body):
            return "远程服务返回 \(code)：\(body.prefix(300))"
        case .invalidResponse:
            return "远程服务返回了无法识别的数据。"
        case .serverMessage(let message):
            return message
        case .cannotParse(let url):
            return "无法解析远程服务响应（cannot parse response）。常见原因：Base URL 的 http/https 写反了、端口不对，或该地址不是 OpenAI 兼容接口。请检查：\(url)"
        }
    }
}

struct RemoteClient {
    let profile: RemoteProfile
    let apiKey: String

    var normalizedBaseURL: String {
        var value = profile.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        if value.hasSuffix("/chat/completions") { value = String(value.dropLast("/chat/completions".count)) }
        if value.hasSuffix("/models") { value = String(value.dropLast("/models".count)) }
        if !value.contains("://") {
            let lower = value.lowercased()
            let isLocal = lower.hasPrefix("127.") || lower.hasPrefix("192.168.") || lower.hasPrefix("10.") || lower.hasPrefix("172.") || lower.hasPrefix("localhost")
            value = (isLocal ? "http://" : "https://") + value
        }
        // 用户只填主机:端口时自动补 OpenAI 兼容路径。
        if let url = URL(string: value), url.path.isEmpty || url.path == "/" {
            value += "/v1"
        }
        return value
    }

    func fetchModels() async throws -> [String] {
        guard let url = URL(string: normalizedBaseURL + "/models") else { throw RemoteClientError.invalidURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw RemoteClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw RemoteClientError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
        if let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            return Array(Set(list.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) ?? ($0["model"] as? String) })).sorted()
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw RemoteClientError.invalidResponse
        }
        var ids: [String] = []
        if let list = json["data"] as? [[String: Any]] {
            ids = list.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
        } else if let list = json["models"] as? [[String: Any]] {
            ids = list.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) ?? ($0["model"] as? String) }
        }
        return Array(Set(ids)).sorted()
    }

    func testConnection() async throws -> String {
        guard let url = URL(string: normalizedBaseURL + "/models") else {
            throw RemoteClientError.invalidURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw RemoteClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw RemoteClientError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
        let models = (try? await fetchModels()) ?? []
        if models.isEmpty { return "连接成功，远程服务可访问，但未返回模型列表。" }
        return "连接成功，获取到 \(models.count) 个模型：\(models.prefix(8).joined(separator: "、"))"
    }

    func streamChat(
        messages: [RemoteChatMessage],
        temperature: Double,
        maxTokens: Int,
        onChunk: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        guard let url = URL(string: normalizedBaseURL + "/chat/completions") else {
            throw RemoteClientError.invalidURL
        }

        let encodedMessages: [[String: Any]] = messages.map { message in
            if let imageData = message.imageData {
                return [
                    "role": message.role,
                    "content": [
                        ["type": "text", "text": message.content],
                        [
                            "type": "image_url",
                            "image_url": ["url": "data:image/jpeg;base64,\(imageData.base64EncodedString())"]
                        ]
                    ]
                ]
            }
            return ["role": message.role, "content": message.content]
        }

        let body: [String: Any] = [
            "model": profile.model,
            "messages": encodedMessages,
            "temperature": temperature,
            "max_tokens": maxTokens,
            "stream": true
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        } catch let error as URLError where error.code == .cannotParseResponse {
            throw RemoteClientError.cannotParse(normalizedBaseURL)
        }
        guard let http = response as? HTTPURLResponse else { throw RemoteClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > 4096 { break }
            }
            throw RemoteClientError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }

        var fullText = ""
        var rawPreview = ""
        do {
            for try await line in bytes.lines {
                try Task.checkCancellation()
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { continue }
                if rawPreview.count < 500 { rawPreview += trimmed + "\n" }
                // 兼容 SSE(data:)、NDJSON(每行 JSON) 和普通 JSON 响应。
                let payload = trimmed.hasPrefix("data:")
                    ? String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                    : trimmed
                if payload == "[DONE]" { break }
                guard let data = payload.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if let error = json["error"] as? [String: Any], let message = error["message"] as? String {
                    throw RemoteClientError.serverMessage(message)
                }
                var content: String?
                if let choices = json["choices"] as? [[String: Any]], let first = choices.first {
                    let delta = (first["delta"] as? [String: Any]) ?? (first["message"] as? [String: Any]) ?? [:]
                    content = (delta["content"] as? String) ?? (first["text"] as? String)
                }
                if content == nil { content = (json["content"] as? String) ?? (json["response"] as? String) }
                if let content, !content.isEmpty {
                    fullText += content
                    onChunk(content)
                }
            }
        } catch let error as URLError where error.code == .cannotParseResponse {
            throw RemoteClientError.cannotParse(normalizedBaseURL)
        }
        if fullText.isEmpty {
            throw RemoteClientError.serverMessage("远程服务没有返回可识别的回复。原始响应预览：\(rawPreview.prefix(300))")
        }
        return fullText
    }
}
