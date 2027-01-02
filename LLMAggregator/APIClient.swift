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

    /// 思考强度参数被拒的明确信号：400 且报错点名 reasoning_effort /
    /// thinking / budget，或明确说是参数不支持/不认识。只有这种
    /// 「明确 400 参数错误」才允许去掉思考参数重发；其余错误一律不重发。
    static func isThinkingParamError(_ error: APIError) -> Bool {
        guard error.statusCode == 400 else { return false }
        let desc = (error.errorDescription ?? "").lowercased()
        let named = ["reasoning_effort", "reasoning effort", "thinking",
                     "budget_tokens", "budget tokens"]
        if named.contains(where: { desc.contains($0) }) { return true }
        let generic = ["unsupported parameter", "unknown parameter",
                       "unrecognized parameter", "invalid parameter",
                       "unexpected parameter", "extra inputs are not permitted"]
        return generic.contains(where: { desc.contains($0) })
    }

    /// onThinkingUnsupported：思考参数被接口明确拒绝、即将去掉参数
    /// 降级重发时回调一次，界面据此明确提示并标记该模型不支持。
    func streamChat(base: String, key: String, model: String, messages: [ChatMessage],
                    thinkingEffort: ThinkingEffort? = nil,
                    onThinkingUnsupported: @escaping () -> Void = {},
                    onDelta: @escaping (String) -> Void) async throws -> String {
        // 是否已经收到过生成内容：收到过就绝不因任何错误重发，防重复扣费
        var receivedDelta = false
        let tracked: (String) -> Void = { delta in
            receivedDelta = true
            onDelta(delta)
        }
        do {
            return try await streamOpenAI(base: base, key: key, model: model, messages: messages,
                                          maxTokens: 65536, thinkingEffort: thinkingEffort,
                                          onDelta: tracked)
        } catch let error as APIError {
            // 思考强度不被这个模型/中转站认：明确 400 参数错误且未生成，
            // 去掉思考参数按原链路重发一次（降级后不再带参数，不会循环）
            if thinkingEffort != nil, !receivedDelta, Self.isThinkingParamError(error) {
                onThinkingUnsupported()
                return try await streamChat(base: base, key: key, model: model,
                                            messages: messages, thinkingEffort: nil,
                                            onThinkingUnsupported: onThinkingUnsupported,
                                            onDelta: onDelta)
            }
            // 输出上限被拒：降档到不设上限再发（明确未生成，不重复扣费）
            let desc = (error.errorDescription ?? "").lowercased()
            if error.statusCode == 400, !receivedDelta,
               desc.contains("max_tokens") || desc.contains("max tokens")
                || desc.contains("max_completion_tokens") {
                do {
                    return try await streamOpenAI(base: base, key: key, model: model,
                                                  messages: messages, maxTokens: nil,
                                                  thinkingEffort: thinkingEffort,
                                                  onDelta: tracked)
                } catch let retryError as APIError
                    where thinkingEffort != nil && !receivedDelta
                        && Self.isThinkingParamError(retryError) {
                    onThinkingUnsupported()
                    return try await streamOpenAI(base: base, key: key, model: model,
                                                  messages: messages, maxTokens: nil,
                                                  thinkingEffort: nil, onDelta: onDelta)
                }
            }
            // 只有明确未生成的格式错误才换 Anthropic；401/429/超时/空回复绝不重发
            if let s = error.statusCode, [400, 404, 405, 422].contains(s), !receivedDelta {
                do {
                    return try await streamAnthropic(base: base, key: key, model: model,
                                                     messages: messages, maxTokens: 65536,
                                                     thinkingEffort: thinkingEffort,
                                                     onDelta: tracked)
                } catch let anthropicError as APIError
                    where thinkingEffort != nil && !receivedDelta
                        && Self.isThinkingParamError(anthropicError) {
                    // Anthropic 格式也不认思考参数：去掉再发一次
                    onThinkingUnsupported()
                    return try await streamAnthropic(base: base, key: key, model: model,
                                                     messages: messages, maxTokens: 65536,
                                                     thinkingEffort: nil, onDelta: onDelta)
                }
            }
            throw error
        }
    }

    private func streamOpenAI(base: String, key: String, model: String, messages: [ChatMessage],
                              maxTokens: Int?, thinkingEffort: ThinkingEffort?,
                              onDelta: @escaping (String) -> Void) async throws -> String {
        let url = try endpoint(base: base, path: "/v1/chat/completions")
        var payload: [String: Any] = [
            "model": model,
            "stream": true,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        if let maxTokens { payload["max_tokens"] = maxTokens }
        // OpenAI 格式思考强度：推理类模型认 reasoning_effort，普通模型
        // 可能 400 拒绝，由 streamChat 的降级逻辑去掉重发
        if let thinkingEffort { payload["reasoning_effort"] = thinkingEffort.rawValue }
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
                                 maxTokens: Int, thinkingEffort: ThinkingEffort?,
                                 onDelta: @escaping (String) -> Void) async throws -> String {
        let url = try endpoint(base: base, path: "/v1/messages")
        let system = messages.filter { $0.role == .system }.map(\.content).joined(separator: "\n")
        var payload: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "stream": true,
            "messages": messages.filter { $0.role != .system }
                .map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        // Anthropic 格式思考强度：thinking.budget_tokens，且 max_tokens 必须
        // 大于 budget（这里 maxTokens 固定 65536，高档 16384 也够）。
        // 思考过程本身（thinking_delta）不进正文，下面解析只取 text。
        if let thinkingEffort {
            payload["thinking"] = ["type": "enabled",
                                   "budget_tokens": thinkingEffort.anthropicBudgetTokens]
        }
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

    /// 服务端计费聊天的一轮 SSE 结果。
    /// costEvents 为 0 表示这轮没有收到计费事件；任一轮缺少真实金额时，
    /// 整条消息按网页语义显示「扣费未知」，不用本地倍率估算冒充。
    struct ChatStreamResult {
        var finish: String
        var costEvents: Int
        var costUnknown: Bool
        var actualCost: Double
        var balanceAfter: Double?
    }

    /// 与网页 `POST /api/me/chat` 对齐：服务端转发并按中转站余额计费，
    /// 逐行解析 `data: {delta,cost,finish,error}`。
    func streamChat(token: String, provider: String, model: String,
                    strength: String, messages: [ChatMessage],
                    onDelta: @escaping (String) -> Void) async throws -> ChatStreamResult {
        guard let url = URL(string: Self.base + "/api/me/chat") else {
            throw APIError.invalidBaseURL
        }
        let payload: [String: Any] = [
            "provider": provider,
            "model": model,
            "strength": strength,
            // 网页只发 user/assistant；续写用的 system 指令也归并成 user，
            // 避免服务端/中转站对 system 角色处理不一致。
            "messages": messages.map { msg -> [String: String] in
                let role = msg.role == .assistant ? "assistant" : "user"
                return ["role": role, "content": msg.content]
            }
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Accept", forHTTPHeaderField: "text/event-stream")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body

        let session = URLSession(configuration: .default)
        let (bytes, response) = try await session.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var text = ""
            for try await line in bytes.lines { text += line }
            throw APIError.http(status: http.statusCode, body: APIClient.extractError(text))
        }

        var finish = ""
        var costEvents = 0
        var costUnknown = false
        var actualCost = 0.0
        var balanceAfter: Double?

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = String(line.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            if json == "[DONE]" { break }
            guard let data = json.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }

            if let delta = obj["delta"] as? String, !delta.isEmpty {
                onDelta(delta)
            }
            if let cost = obj["cost"] as? [String: Any] {
                costEvents += 1
                if let value = cost["actualCost"] as? NSNumber {
                    actualCost += value.doubleValue
                } else {
                    costUnknown = true
                }
                if let balance = cost["balanceAfter"] as? NSNumber {
                    balanceAfter = balance.doubleValue
                }
            }
            if let value = obj["finish"] as? String, !value.isEmpty {
                finish = value
            }
            if let error = obj["error"] as? String, !error.isEmpty {
                throw APIError.message(error)
            }
        }
        return ChatStreamResult(finish: finish,
                                costEvents: costEvents,
                                costUnknown: costUnknown,
                                actualCost: actualCost,
                                balanceAfter: balanceAfter)
    }

    /// 检测模型 + 实时读倍率（与网页后台/后台 APP 同一接口
    /// POST api/me/models）：服务端用地址/密钥拉模型列表并读
    /// 中转站倍率，只拉列表不耗对话额度。返回每模型倍率表；
    /// 中转站没给倍率时 ratios 为空，界面显示「倍率 未知」不编造。
    func detectModels(token: String, provider: String, baseUrl: String,
                      apiKey: String) async throws
        -> (models: [String], ratios: [String: Double], ratio: Double?, group: String) {
        let obj = try await call(
            path: "/api/me/models", method: "POST", token: token,
            body: ["provider": provider, "baseUrl": baseUrl, "apiKey": apiKey])
        let models = (obj["models"] as? [String]) ?? []
        var ratios: [String: Double] = [:]
        if let raw = obj["ratios"] as? [String: Any] {
            for (k, v) in raw {
                if let d = (v as? NSNumber)?.doubleValue, d > 0 { ratios[k] = d }
            }
        }
        let ratio = (obj["ratio"] as? NSNumber)?.doubleValue
        let group = (obj["group"] as? String) ?? ""
        return (models, ratios, ratio, group)
    }
}
