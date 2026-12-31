import Foundation

enum APIError: LocalizedError {
    case invalidBaseURL
    case http(status: Int, body: String)
    case emptyReply
    case message(String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL: return "接口地址不正确，请填如 https://uuapi.io/v1 或只填域名"
        case .http(let status, let body): return "接口返回 \(status)：\(body)"
        case .emptyReply: return "接口没有返回内容"
        case .message(let text): return text
        }
    }
}

/// 中转站客户端：原生 URLSession 直连（无网页沙盒/CORS 限制）。
/// 支持 OpenAI 兼容格式与 Anthropic 原生格式，自动适配。
struct APIClient {
    var session: URLSession = .shared

    // MARK: - 地址 / 密钥整理

    static func cleanKey(_ raw: String) -> String {
        var key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        key = key.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if key.lowercased().hasPrefix("bearer ") {
            key = String(key.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        }
        return key.filter { !$0.isWhitespace }
    }

    /// 把用户填的地址整理成根地址：https://uuapi.io/v1、https://uuapi.io、
    /// https://uuapi.io/v1/models 都能识别。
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
        guard let root = Self.normalizedBase(base),
              let url = URL(string: root + path) else { throw APIError.invalidBaseURL }
        return url
    }

    private func request(url: URL, key: String, method: String = "GET", body: Data? = nil, anthropic: Bool = false) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 120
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

    private func perform(_ req: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw APIError.http(status: http.statusCode, body: Self.extractError(text))
        }
        return data
    }

    static func extractError(_ text: String) -> String {
        if let data = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
            if let msg = obj["message"] as? String { return msg }
        }
        return String(text.prefix(300))
    }

    // MARK: - 实时读取模型列表

    func listModels(base: String, key: String) async throws -> [String] {
        let url = try endpoint(base: base, path: "/v1/models")
        let data = try await perform(request(url: url, key: key))
        struct ModelList: Decodable {
            struct Item: Decodable { let id: String }
            let data: [Item]
        }
        let list = try JSONDecoder().decode(ModelList.self, from: data)
        return list.data.map(\.id)
    }

    // MARK: - 聊天（双格式自动适配）

    func chat(base: String, key: String, model: String, messages: [ChatMessage]) async throws -> String {
        do {
            return try await chatOpenAI(base: base, key: key, model: model, messages: messages)
        } catch {
            // OpenAI 格式失败时自动换 Anthropic 原生格式再试
            do {
                return try await chatAnthropic(base: base, key: key, model: model, messages: messages)
            } catch let anthropicError {
                // 两个都失败：把两个真实报错都告诉用户，方便定位
                throw APIError.message("OpenAI 格式：\(error.localizedDescription)\nAnthropic 格式：\(anthropicError.localizedDescription)")
            }
        }
    }

    private func chatOpenAI(base: String, key: String, model: String, messages: [ChatMessage]) async throws -> String {
        let url = try endpoint(base: base, path: "/v1/chat/completions")
        let payload: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await perform(request(url: url, key: key, method: "POST", body: body))
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            throw APIError.emptyReply
        }
        if let content = message["content"] as? String, !content.isEmpty { return content }
        if let parts = message["content"] as? [[String: Any]] {
            let text = parts.compactMap { $0["text"] as? String }.joined()
            if !text.isEmpty { return text }
        }
        throw APIError.emptyReply
    }

    private func chatAnthropic(base: String, key: String, model: String, messages: [ChatMessage]) async throws -> String {
        let url = try endpoint(base: base, path: "/v1/messages")
        let system = messages.filter { $0.role == .system }.map(\.content).joined(separator: "\n")
        var payload: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "messages": messages.filter { $0.role != .system }
                .map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        if !system.isEmpty { payload["system"] = system }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await perform(request(url: url, key: key, method: "POST", body: body, anthropic: true))
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let blocks = obj["content"] as? [[String: Any]] else {
            throw APIError.emptyReply
        }
        let text = blocks.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw APIError.emptyReply }
        return text
    }
}
