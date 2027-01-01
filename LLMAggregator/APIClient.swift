import Foundation

enum APIError: LocalizedError {
    case invalidBaseURL
    case http(status: Int, body: String)
    case emptyReply
    case message(String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL: return "接口地址不正确"
        case .http(let status, let body): return "接口返回 \(status)：\(body)"
        case .emptyReply: return "接口没有返回内容"
        case .message(let text): return text
        }
    }
    var statusCode: Int? {
        if case .http(let s, _) = self { return s }
        return nil
    }
}

/// 中转站客户端：原生 URLSession 直连，流式 SSE 边生成边显示。
/// 防重复扣费：401/429/超时不重试；200 但没解析到文本不换格式重发；
/// 只有 400/404/405/422 等明确未生成的格式错误才换 Anthropic 格式。
struct APIClient {
    private var session: URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 180        // 连续 180 秒一个字都不出才断
        cfg.timeoutIntervalForResource = 7200      // 总时长接近不限制
        return URLSession(configuration: cfg)
    }

    static func cleanKey(_ raw: String) -> String {
        var key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        key = key.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if key.lowercased().hasPrefix("bearer ") {
            key = String(key.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        }
        return key.filter { !$0.isWhitespace }
    }

    static func normalizedBase(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        for suffix in ["/v1/chat/completions", "/v1/messages", "/v1/models", "/chat/completions", "/messages", "/models"] {
            if s.lowercased().hasSuffix(suffix) { s = String(s.dropLast(suffix.count)); break }
        }
        while s.hasSuffix("/") { s.removeLast() }
        if s.lowercased().hasSuffix("/v1") { s = String(s.dropLast(3)) }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), url.host != nil else { return nil }
        return s
    }

    private func endpoint(base: String, path: String) throws -> URL {
        guard let root = Self.normalizedBase(base), let url = URL(string: root + path) else {
            throw APIError.invalidBaseURL
        }
        return url
    }

    private func request(url: URL, key: String, method: String = "GET", body: Data? = nil, anthropic: Bool = false) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(Self.cleanKey(key))", forHTTPHeaderField: "Authorization")
        if anthropic {
            req.setValue(Self.cleanKey(key), forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
        if body != nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        return req
    }

    static func extractError(_ text: String) -> String {
        if let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
            if let msg = obj["message"] as? String { return msg }
        }
        return String(text.prefix(300))
    }

    // MARK: - 实时读取模型列表（只拉列表，不耗对话额度）

    func listModels(base: String, key: String) async throws -> [String] {
        let url = try endpoint(base: base, path: "/v1/models")
        let (data, response) = try await session.data(for: request(url: url, key: key))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw APIError.http(status: http.statusCode,
                                body: Self.extractError(String(data: data, encoding: .utf8) ?? ""))
        }
        struct ModelList: Decodable {
            struct Item: Decodable { let id: String }
            let data: [Item]
        }
        return try JSONDecoder().decode(ModelList.self, from: data).data.map(\.id)
    }

    // MARK: - 流式聊天，返回 finish_reason / stop_reason

    func streamChat(base: String, key: String, model: String, messages: [ChatMessage],
                    onDelta: @escaping (String) -> Void) async throws -> String {
        do {
            return try await streamOpenAI(base: base, key: key, model: model, messages: messages,
                                          maxTokens: 65536, onDelta: onDelta)
        } catch let error as APIError {
            // 输出上限被拒：降档到不设上限再发（明确未生成，不重复扣费）
            let desc = (error.errorDescription ?? "").lowercased()
            if error.statusCode == 400, desc.contains("max_tokens") || desc.contains("max tokens") {
                return try await streamOpenAI(base: base, key: key, model: model, messages: messages,
                                              maxTokens: nil, onDelta: onDelta)
            }
            // 只有明确未生成的格式错误才换 Anthropic；401/429/超时/空回复绝不重发
            if let s = error.statusCode, [400, 404, 405, 422].contains(s) {
                return try await streamAnthropic(base: base, key: key, model: model, messages: messages,
                                                 maxTokens: 65536, onDelta: onDelta)
            }
            throw error
        }
    }

    private func streamOpenAI(base: String, key: String, model: String, messages: [ChatMessage],
                              maxTokens: Int?, onDelta: @escaping (String) -> Void) async throws -> String {
        let url = try endpoint(base: base, path: "/v1/chat/completions")
        var payload: [String: Any] = [
            "model": model,
            "stream": true,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        if let maxTokens { payload["max_tokens"] = maxTokens }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (bytes, response) = try await session.bytes(for: request(url: url, key: key, method: "POST", body: body))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var text = ""
            for try await line in bytes.lines { text += line }
            throw APIError.http(status: http.statusCode, body: Self.extractError(text))
        }
        var got = false
        var finish = ""
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if json == "[DONE]" { break }
            guard let data = json.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let choice = choices.first else { continue }
            if let fr = choice["finish_reason"] as? String, !fr.isEmpty { finish = fr }
            let delta = (choice["delta"] as? [String: Any]) ?? (choice["message"] as? [String: Any]) ?? [:]
            if let content = delta["content"] as? String, !content.isEmpty {
                got = true; onDelta(content)
            } else if let parts = delta["content"] as? [[String: Any]] {
                let text = parts.compactMap { $0["text"] as? String }.joined()
                if !text.isEmpty { got = true; onDelta(text) }
            }
        }
        if !got { throw APIError.emptyReply }   // 200 空回复：不换格式重发，避免重复扣费
        return finish
    }

    private func streamAnthropic(base: String, key: String, model: String, messages: [ChatMessage],
                                 maxTokens: Int, onDelta: @escaping (String) -> Void) async throws -> String {
        let url = try endpoint(base: base, path: "/v1/messages")
        let system = messages.filter { $0.role == .system }.map(\.content).joined(separator: "\n")
        var payload: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "stream": true,
            "messages": messages.filter { $0.role != .system }
                .map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        if !system.isEmpty { payload["system"] = system }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (bytes, response) = try await session.bytes(for: request(url: url, key: key, method: "POST", body: body, anthropic: true))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var text = ""
            for try await line in bytes.lines { text += line }
            throw APIError.http(status: http.statusCode, body: Self.extractError(text))
        }
        var got = false
        var finish = ""
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            guard let data = json.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let delta = obj["delta"] as? [String: Any] {
                if let text = delta["text"] as? String, !text.isEmpty { got = true; onDelta(text) }
                if let sr = delta["stop_reason"] as? String, !sr.isEmpty { finish = sr }
            }
            if let block = obj["content_block"] as? [String: Any],
               let text = block["text"] as? String, !text.isEmpty {
                got = true; onDelta(text)
            }
        }
        if !got { throw APIError.emptyReply }
        return finish
    }
}

// MARK: - 云同步账号（ai.vivo50.vip，与网页后台同一账号；登录永久在线，只有手动退出才下线）

struct CloudClient {
    static let base = "https://ai.vivo50.vip"

    private func call(path: String, method: String, token: String = "", body: Any? = nil) async throws -> [String: Any] {
        guard let url = URL(string: Self.base + path) else { throw APIError.invalidBaseURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw APIError.http(status: http.statusCode,
                                body: (obj["error"] as? String) ?? Self.extract(data))
        }
        return obj
    }

    private static func extract(_ data: Data) -> String {
        APIClient.extractError(String(data: data, encoding: .utf8) ?? "")
    }

    func auth(register: Bool, username: String, password: String) async throws -> (token: String, username: String) {
        let obj = try await call(path: register ? "/api/auth/register" : "/api/auth/login",
                                 method: "POST", body: ["username": username, "password": password])
        guard let token = obj["token"] as? String, !token.isEmpty else { throw APIError.emptyReply }
        return (token, (obj["username"] as? String) ?? username)
    }

    func getData(token: String, kind: String) async throws -> Any? {
        let obj = try await call(path: "/api/me/\(kind)", method: "GET", token: token)
        // 云端还没存过数据时 data 是 null：当作「无数据」而不是一份坏数据
        guard let data = obj["data"], !(data is NSNull) else { return nil }
        return data
    }

    func putData(token: String, kind: String, data: Any) async throws {
        _ = try await call(path: "/api/me/\(kind)", method: "PUT", token: token, body: ["data": data])
    }
}
