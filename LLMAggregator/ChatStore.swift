import Foundation
import SwiftUI

enum APIMode: String, Codable { case single, multi }

@MainActor
final class ChatStore: ObservableObject {
    @Published var conversations: [Conversation] = []
    @Published var selectedConversationID: String?
    @Published var mode: APIMode = .multi
    @Published var selectedFamily: AIFamily = .claude
    @Published var providers: [AIFamily: ProviderConfig] = [:]
    @Published var single = ProviderConfig()
    @Published var isSending = false
    @Published var generatingID: String? = nil
    @Published var continueMessageID: String? = nil
    @Published var statusMessage = ""
    @Published var errorMessage = ""
    @Published var loadingFamily: AIFamily? = nil
    @Published var providerStatus: [AIFamily: String] = [:]

    // 账号云同步（永久在线，只有手动退出才下线）
    @Published var username = ""
    @Published var syncStatus = ""
    @Published var isSyncing = false
    private var cloudToken = ""

    private let client = APIClient()
    private let cloud = CloudClient()
    private var sendTask: Task<Void, Never>?
    private var pushTask: Task<Void, Never>?
    private var purged: [[String: Any]] = []

    var isLoggedIn: Bool { !cloudToken.isEmpty }

    init() {
        for f in AIFamily.allCases { providers[f] = ProviderConfig() }
        loadLocal()
        cloudToken = KeychainStore.load(account: "cloud-token")
        username = UserDefaults.standard.string(forKey: "cloud-username") ?? ""
        if conversations.filter({ !$0.isDeleted }).isEmpty {
            let first = Conversation(model: currentModel, family: selectedFamily)
            conversations.insert(first, at: 0)
            selectedConversationID = first.id
        } else if selectedConversationID == nil {
            selectedConversationID = conversations.first { !$0.isDeleted }?.id
        }
        if isLoggedIn {
            Task { await syncNow() }
        }
    }

    // MARK: - 当前配置

    var currentConfig: ProviderConfig {
        mode == .single ? single : (providers[selectedFamily] ?? ProviderConfig())
    }
    var currentModel: String { currentConfig.model }
    var currentModels: [String] { currentConfig.models }
    var isConfigured: Bool { currentConfig.isConfigured && !currentModel.isEmpty }

    var visibleConversations: [Conversation] {
        conversations.filter { !$0.isDeleted }.sorted { $0.updatedAt > $1.updatedAt }
    }
    var currentConversation: Conversation? {
        conversations.first { $0.id == selectedConversationID && !$0.isDeleted }
            ?? visibleConversations.first
    }
    var artifactCount: Int {
        visibleConversations.reduce(0) { sum, c in
            sum + c.messages.reduce(0) { $0 + $1.content.components(separatedBy: "```").count / 2 }
        }
    }
    var messageCount: Int { visibleConversations.reduce(0) { $0 + $1.messages.count } }

    // MARK: - 对话管理（长按重命名/删除；删除进后台回收站，App 内不显示回收站）

    func newConversation() {
        let conv = Conversation(model: currentModel, family: selectedFamily)
        conversations.insert(conv, at: 0)
        selectedConversationID = conv.id
        persistAndPush()
    }

    func selectConversation(_ conv: Conversation) {
        selectedConversationID = conv.id
        selectedFamily = conv.family
        if mode == .multi, var p = providers[conv.family], !conv.model.isEmpty {
            p.model = conv.model; providers[conv.family] = p
        } else if mode == .single, !conv.model.isEmpty {
            single.model = conv.model
        }
    }

    func renameConversation(_ conv: Conversation, title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let i = conversations.firstIndex(where: { $0.id == conv.id }) else { return }
        conversations[i].title = t
        conversations[i].manualTitle = true
        conversations[i].updatedAt = nowMs()
        persistAndPush()
    }

    func deleteConversation(_ conv: Conversation) {
        guard let i = conversations.firstIndex(where: { $0.id == conv.id }) else { return }
        conversations[i].deletedAt = nowMs()
        conversations[i].updatedAt = nowMs()
        if selectedConversationID == conv.id {
            selectedConversationID = visibleConversations.first?.id
        }
        if visibleConversations.isEmpty {
            let fresh = Conversation(model: currentModel, family: selectedFamily)
            conversations.insert(fresh, at: 0)
            selectedConversationID = fresh.id
        }
        persistAndPush()
    }

    // MARK: - 家族 / 模型切换

    func selectFamily(_ family: AIFamily) {
        selectedFamily = family
        updateCurrentMeta()
        persistLocal()
    }

    func selectModel(_ model: String) {
        if mode == .single {
            single.model = model
            if let f = AIFamily.matching(modelID: model) { selectedFamily = f }
        } else {
            var p = providers[selectedFamily] ?? ProviderConfig()
            p.model = model
            providers[selectedFamily] = p
        }
        updateCurrentMeta()
        persistAndPush()
    }

    func setMode(_ newMode: APIMode) {
        mode = newMode
        persistAndPush()
    }

    private func updateCurrentMeta() {
        guard let id = currentConversation?.id,
              let i = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[i].model = currentModel
        conversations[i].family = selectedFamily
    }

    // MARK: - 配置保存 / 检测模型

    func saveProvider(_ family: AIFamily, config: ProviderConfig) {
        providers[family] = config
        KeychainStore.save(config.apiKey, account: "api-key-\(family.rawValue)")
        persistAndPush()
    }

    func saveSingle(_ config: ProviderConfig) {
        single = config
        KeychainStore.save(config.apiKey, account: "api-key-single")
        persistAndPush()
    }

    /// 检测模型：只拉列表不耗额度；成功显示「对接成功 ✓ 读到N个模型」，默认模型不被第一个覆盖
    func detectModels(family: AIFamily?, config: ProviderConfig) async -> ProviderConfig? {
        loadingFamily = family
        defer { loadingFamily = nil }
        do {
            let list = try await client.listModels(base: config.baseUrl, key: config.apiKey)
            var cfg = config
            cfg.models = list
            if cfg.model.isEmpty || !list.contains(cfg.model) {
                cfg.model = list.first ?? cfg.model
            }
            let msg = "对接成功 ✓ 读到\(list.count)个模型"
            if let family { providerStatus[family] = msg } else { statusMessage = msg }
            errorMessage = ""
            return cfg
        } catch {
            if let family { providerStatus[family] = "" }
            errorMessage = error.localizedDescription
            return nil
        }
    }

    // MARK: - 发送（流式、自动续写、防重复扣费）

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }   // 并发重复调用不新发
        guard let convID = currentConversation?.id,
              let i = conversations.firstIndex(where: { $0.id == convID }) else { return }
        conversations[i].messages.append(ChatMessage(role: .user, content: trimmed))
        if !conversations[i].manualTitle,
           conversations[i].messages.filter({ $0.role == .user }).count == 1 {
            conversations[i].title = autoTitle(from: trimmed)
        }
        conversations[i].model = currentModel
        conversations[i].family = selectedFamily
        conversations[i].updatedAt = nowMs()
        continueMessageID = nil
        persistAndPush()

        guard isConfigured else {
            appendAssistant("还没填接口地址/密钥或没选模型哦，去设置里填好就能聊啦～", to: convID)
            return
        }
        isSending = true
        sendTask = Task { await generate(convID: convID, continuing: nil) }
    }

    func continueOutput() {
        guard !isSending, let convID = currentConversation?.id,
              let msgID = continueMessageID else { return }
        isSending = true
        sendTask = Task { await generate(convID: convID, continuing: msgID) }
    }

    func stopGenerating() {
        sendTask?.cancel()
        isSending = false
        generatingID = nil
        persistAndPush()
    }

    private func generate(convID: String, continuing: String?) async {
        defer { isSending = false; generatingID = nil; persistAndPush() }
        let cfg = currentConfig
        let model = currentModel
        var assistantID: String
        if let continuing {
            assistantID = continuing
            continueMessageID = nil
        } else {
            let msg = ChatMessage(role: .assistant, content: "", partial: true)
            assistantID = msg.id
            if let i = conversations.firstIndex(where: { $0.id == convID }) {
                conversations[i].messages.append(msg)
            }
        }
        generatingID = assistantID

        var rounds = 0
        while rounds < 12 {
            rounds += 1
            let history = buildHistory(convID: convID, assistantID: assistantID, continuing: rounds > 1 || continuing != nil)
            do {
                let finish = try await client.streamChat(base: cfg.baseUrl, key: cfg.apiKey, model: model, messages: history) { [weak self] delta in
                    Task { @MainActor in self?.appendDelta(delta, convID: convID, msgID: assistantID) }
                }
                // 等最后一批 delta 落地并刷出缓冲
                try? await Task.sleep(nanoseconds: 120_000_000)
                flushPendingDelta()
                let content = messageContent(convID: convID, msgID: assistantID)
                let hitLimit = ["length", "max_tokens", "max_output_tokens"].contains(finish)
                let unclosed = content.components(separatedBy: "```").count % 2 == 0 && content.contains("```")
                if hitLimit || unclosed {
                    if rounds < 12 { continue }        // 自动续写拼接
                    continueMessageID = assistantID    // 续不动给「继续输出」
                }
                break
            } catch {
                flushPendingDelta()
                if Task.isCancelled { break }
                let content = messageContent(convID: convID, msgID: assistantID)
                if content.isEmpty {
                    setMessageContent("⚠️ \(error.localizedDescription)", convID: convID, msgID: assistantID)
                } else {
                    continueMessageID = assistantID    // 已生成一部分保留，可继续输出，不整段重跑
                }
                break
            }
        }
        setPartial(false, convID: convID, msgID: assistantID)
        if let i = conversations.firstIndex(where: { $0.id == convID }) {
            conversations[i].updatedAt = nowMs()
        }
    }

    /// 续写只带系统提示 + 最近需求 + 已写尾巴 12000 字，不整段历史重发烧额度
    private func buildHistory(convID: String, assistantID: String, continuing: Bool) -> [ChatMessage] {
        guard let conv = conversations.first(where: { $0.id == convID }) else { return [] }
        let msgs = conv.messages.filter { $0.id != assistantID && !$0.content.isEmpty }
        if !continuing { return msgs }
        let lastUser = msgs.last { $0.role == .user }
        let tail = String(messageContent(convID: convID, msgID: assistantID).suffix(12000))
        var out: [ChatMessage] = [ChatMessage(role: .system,
            content: "你正在续写一段未写完的回复。从断点处直接继续，不要重复已写内容，不要解释，不要重新开头。")]
        if let lastUser { out.append(lastUser) }
        out.append(ChatMessage(role: .assistant, content: tail))
        out.append(ChatMessage(role: .user, content: "继续"))
        return out
    }

    // 流式 delta 先缓冲、每 80ms 合并刷一次界面，避免逐 token 全量重排掉帧
    private var pendingDelta = ""
    private var pendingTarget: (convID: String, msgID: String)? = nil
    private var flushTask: Task<Void, Never>? = nil

    private func appendDelta(_ delta: String, convID: String, msgID: String) {
        if let t = pendingTarget, t.convID != convID || t.msgID != msgID { flushPendingDelta() }
        pendingTarget = (convID, msgID)
        pendingDelta += delta
        guard flushTask == nil else { return }
        flushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            self?.flushTask = nil
            self?.flushPendingDelta()
        }
    }

    private func flushPendingDelta() {
        guard let t = pendingTarget, !pendingDelta.isEmpty else { pendingDelta = ""; return }
        let text = pendingDelta
        pendingDelta = ""
        guard let i = conversations.firstIndex(where: { $0.id == t.convID }),
              let j = conversations[i].messages.firstIndex(where: { $0.id == t.msgID }) else { return }
        conversations[i].messages[j].content += text
    }
    private func messageContent(convID: String, msgID: String) -> String {
        conversations.first { $0.id == convID }?.messages.first { $0.id == msgID }?.content ?? ""
    }
    private func setMessageContent(_ text: String, convID: String, msgID: String) {
        guard let i = conversations.firstIndex(where: { $0.id == convID }),
              let j = conversations[i].messages.firstIndex(where: { $0.id == msgID }) else { return }
        conversations[i].messages[j].content = text
    }
    private func setPartial(_ partial: Bool, convID: String, msgID: String) {
        guard let i = conversations.firstIndex(where: { $0.id == convID }),
              let j = conversations[i].messages.firstIndex(where: { $0.id == msgID }) else { return }
        conversations[i].messages[j].partial = partial
    }
    private func appendAssistant(_ text: String, to convID: String) {
        guard let i = conversations.firstIndex(where: { $0.id == convID }) else { return }
        conversations[i].messages.append(ChatMessage(role: .assistant, content: text))
        conversations[i].updatedAt = nowMs()
        persistAndPush()
    }

    // MARK: - 账号云同步

    func auth(register: Bool, username name: String, password: String) async -> Bool {
        do {
            let result = try await cloud.auth(register: register, username: name, password: password)
            cloudToken = result.token
            username = result.username
            KeychainStore.save(cloudToken, account: "cloud-token")
            UserDefaults.standard.set(username, forKey: "cloud-username")
            errorMessage = ""
            await syncNow()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func logout() {
        cloudToken = ""
        username = ""
        syncStatus = ""
        KeychainStore.delete(account: "cloud-token")
        UserDefaults.standard.removeObject(forKey: "cloud-username")
    }

    /// 拉云端八家 API + 历史合并，再把合并结果推回去；失败只提示重试，绝不清登录态
    func syncNow() async {
        guard isLoggedIn, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            if let settings = try await cloud.getData(token: cloudToken, kind: "settings") {
                applyCloudSettings(settings)
            }
            if let history = try await cloud.getData(token: cloudToken, kind: "history") {
                mergeCloudHistory(history)
            }
            try await pushAll()
            syncStatus = "已同步"
        } catch {
            syncStatus = "同步失败，稍后自动重试"
        }
        persistLocal()
    }

    private func pushAll() async throws {
        try await cloud.putData(token: cloudToken, kind: "settings", data: settingsPayload())
        try await cloud.putData(token: cloudToken, kind: "history", data: historyPayload())
    }

    private func schedulePush() {
        guard isLoggedIn else { return }
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            do { try await self.pushAll(); self.syncStatus = "已同步" }
            catch { self.syncStatus = "同步失败，稍后自动重试" }
        }
    }

    private func settingsPayload() -> [String: Any] {
        var provs: [String: Any] = [:]
        for f in AIFamily.allCases {
            let p = providers[f] ?? ProviderConfig()
            var d: [String: Any] = ["baseUrl": p.baseUrl, "apiKey": p.apiKey,
                                    "model": p.model, "defaultModel": p.model]
            if let r = p.ratio { d["ratio"] = r; d["modelRatio"] = r }
            if !p.ratioGroup.isEmpty { d["ratioGroup"] = p.ratioGroup }
            provs[f.rawValue] = d
        }
        return ["version": 2, "mode": mode.rawValue, "providers": provs,
                "single": ["baseUrl": single.baseUrl, "apiKey": single.apiKey, "model": single.model]]
    }

    private func applyCloudSettings(_ raw: Any) {
        guard let dict = raw as? [String: Any] else { return }
        let src = (dict["providers"] as? [String: Any]) ?? (dict["perAI"] as? [String: Any]) ?? [:]
        var anyConfigured = false
        for f in AIFamily.allCases {
            guard let v = src[f.rawValue] as? [String: Any] else { continue }
            var p = providers[f] ?? ProviderConfig()
            let base = (v["baseUrl"] as? String) ?? (v["base_url"] as? String) ?? (v["url"] as? String) ?? ""
            let key = (v["apiKey"] as? String) ?? ""
            let model = (v["defaultModel"] as? String) ?? (v["model"] as? String) ?? ""
            if !base.isEmpty { p.baseUrl = base }
            if !key.isEmpty { p.apiKey = key; KeychainStore.save(key, account: "api-key-\(f.rawValue)") }
            if !model.isEmpty { p.model = model }   // 后台默认模型优先，不被列表第一个覆盖
            if let r = (v["ratio"] as? NSNumber)?.doubleValue { p.ratio = r }
            if let g = v["ratioGroup"] as? String { p.ratioGroup = g }
            providers[f] = p
            if p.isConfigured { anyConfigured = true }
        }
        if let s = dict["single"] as? [String: Any] {
            if let b = s["baseUrl"] as? String, !b.isEmpty { single.baseUrl = b }
            if let k = s["apiKey"] as? String, !k.isEmpty {
                single.apiKey = k; KeychainStore.save(k, account: "api-key-single")
            }
            if let m = s["model"] as? String, !m.isEmpty { single.model = m }
        }
        if anyConfigured { mode = .multi }
        else if let m = dict["mode"] as? String, let parsed = APIMode(rawValue: m) { mode = parsed }
        // 已配置但还没模型名的，自动拉列表选第一个
        for f in AIFamily.allCases {
            if let p = providers[f], p.isConfigured, p.model.isEmpty {
                Task { [weak self] in
                    guard let self else { return }
                    if let cfg = await self.detectModels(family: f, config: p) {
                        self.providers[f] = cfg
                    }
                }
            }
        }
    }

    private func historyPayload() -> [String: Any] {
        let convs: [[String: Any]] = conversations.map { c in
            var d: [String: Any] = [
                "id": c.id, "title": c.title, "model": c.model, "family": c.family.rawValue,
                "updatedAt": c.updatedAt, "manualTitle": c.manualTitle,
                "messages": c.messages.map { m -> [String: Any] in
                    ["id": m.id, "role": m.role.rawValue, "content": m.content, "createdAt": m.createdAt]
                }
            ]
            if let deleted = c.deletedAt { d["deletedAt"] = deleted }
            return d
        }
        return ["convs": convs, "activeId": selectedConversationID ?? "",
                "purged": purged, "updatedAt": nowMs()]
    }

    private func mergeCloudHistory(_ raw: Any) {
        guard let dict = raw as? [String: Any],
              let list = dict["convs"] as? [[String: Any]] else { return }
        if let p = dict["purged"] as? [[String: Any]] { purged = p }
        var tomb: [String: Double] = [:]
        for x in purged {
            guard let id = x["id"] as? String else { continue }
            tomb[id] = max(tomb[id] ?? 0, (x["at"] as? NSNumber)?.doubleValue ?? 0)
        }
        for item in list {
            guard let id = item["id"] as? String else { continue }
            let updated = (item["updatedAt"] as? NSNumber)?.doubleValue ?? 0
            if let at = tomb[id], updated <= at { continue }
            let msgs: [ChatMessage] = ((item["messages"] as? [[String: Any]]) ?? []).map { m in
                ChatMessage(id: (m["id"] as? String) ?? UUID().uuidString,
                            role: ChatMessage.Role(rawValue: (m["role"] as? String) ?? "assistant") ?? .assistant,
                            content: (m["content"] as? String) ?? "",
                            createdAt: (m["createdAt"] as? NSNumber)?.doubleValue ?? updated)
            }
            let conv = Conversation(
                id: id,
                title: (item["title"] as? String) ?? "新对话",
                model: (item["model"] as? String) ?? "",
                family: AIFamily(rawValue: (item["family"] as? String) ?? "") ?? AIFamily.matching(modelID: (item["model"] as? String) ?? "") ?? .claude,
                messages: msgs,
                updatedAt: updated,
                deletedAt: (item["deletedAt"] as? NSNumber)?.doubleValue,
                manualTitle: (item["manualTitle"] as? Bool) ?? false)
            if let i = conversations.firstIndex(where: { $0.id == id }) {
                if conv.updatedAt > conversations[i].updatedAt { conversations[i] = conv }
            } else {
                conversations.append(conv)
            }
        }
        conversations.removeAll { c in
            if let at = tomb[c.id], c.updatedAt <= at { return true }
            return false
        }
        // 正常对话和回收站各保留最近 50 条
        let active = conversations.filter { !$0.isDeleted }.sorted { $0.updatedAt > $1.updatedAt }.prefix(50)
        let trash = conversations.filter { $0.isDeleted }.sorted { ($0.deletedAt ?? 0) > ($1.deletedAt ?? 0) }.prefix(50)
        conversations = Array(active + trash)
        if let activeId = dict["activeId"] as? String,
           conversations.contains(where: { $0.id == activeId && !$0.isDeleted }) {
            selectedConversationID = activeId
        }
    }

    // MARK: - 本地持久化（密钥不进文件，只进 Keychain）

    private struct LocalState: Codable {
        var conversations: [Conversation]
        var selectedConversationID: String?
        var mode: APIMode
        var selectedFamily: AIFamily
        var providers: [String: ProviderConfig]
        var single: ProviderConfig
    }

    private var storageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("state-v2.json")
    }

    private func persistLocal() {
        var provs: [String: ProviderConfig] = [:]
        for (f, p) in providers { var c = p; c.apiKey = ""; provs[f.rawValue] = c }
        var s = single; s.apiKey = ""
        let state = LocalState(conversations: conversations, selectedConversationID: selectedConversationID,
                               mode: mode, selectedFamily: selectedFamily, providers: provs, single: s)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    private func persistAndPush() {
        persistLocal()
        schedulePush()
    }

    private func loadLocal() {
        if let data = try? Data(contentsOf: storageURL),
           let state = try? JSONDecoder().decode(LocalState.self, from: data) {
            conversations = state.conversations
            selectedConversationID = state.selectedConversationID
            mode = state.mode
            selectedFamily = state.selectedFamily
            single = state.single
            for (k, v) in state.providers {
                if let f = AIFamily(rawValue: k) { providers[f] = v }
            }
        }
        for f in AIFamily.allCases {
            var p = providers[f] ?? ProviderConfig()
            p.apiKey = KeychainStore.load(account: "api-key-\(f.rawValue)")
            providers[f] = p
        }
        single.apiKey = KeychainStore.load(account: "api-key-single")
    }

    private func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }
}
