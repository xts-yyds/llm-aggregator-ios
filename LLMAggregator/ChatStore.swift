import Foundation
import SwiftUI

enum APIMode: String, Codable { case single, multi }

/// 悬浮提示事件：带 id，同一句话重复出现也能再次弹出（2 秒消失在界面层处理）
struct ToastEvent: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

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
    @Published var toastEvent: ToastEvent? = nil
    /// 最近一次检测模型失败原因（手动检测时界面自取显示；后台静默检测不弹提示）
    var lastDetectError = ""

    // 账号云同步（永久在线，只有手动退出才下线）
    @Published var username = ""
    @Published var syncStatus = ""
    @Published var isSyncing = false
    private var cloudToken = ""

    private let client = APIClient()
    private let cloud = CloudClient()
    private var sendTask: Task<Void, Never>?
    private var pushTask: Task<Void, Never>?
    private var syncRetryTask: Task<Void, Never>?
    private var syncRetryAttempt = 0
    private var cloudBusy = false          // 拉取/推送串行化，避免启动同步与推送并发打架
    private var pushPending = false
    private var lastSyncAttemptAt = Date.distantPast
    private var purged: [[String: Any]] = []

    func showToast(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        toastEvent = ToastEvent(text: value)
    }

    var isLoggedIn: Bool { !cloudToken.isEmpty }

    init() {
        for f in AIFamily.allCases { providers[f] = ProviderConfig() }
        loadLocal()
        cloudToken = KeychainStore.load(account: "cloud-token")
        username = UserDefaults.standard.string(forKey: "cloud-username") ?? ""
        if backfillMessageFamilies() { persistLocal() }
        // 切换 AI 不换对话：恢复上次那一段原样打开，哪怕当前选中的 AI
        // 和上一句不是同一家，也只在列表末尾提示下一句由谁接手。
        if conversations.first(where: { $0.id == selectedConversationID && !$0.isDeleted }) == nil {
            selectedConversationID = visibleConversations.first?.id ?? makeFreshConversation().id
        }
        if isLoggedIn {
            // 打开 App 自动同步：失败静默退避重试，不弹「同步失败」打扰主人
            Task { await syncNow(manual: false) }
        } else if !username.isEmpty {
            // 有账号名却读不到 token（重装/换签名丢了 Keychain）：明确提示重新登录
            syncStatus = "登录已失效，请重新登录"
        }
    }

    /// 旧消息身份修复（谁回复显示谁，数据要真实）：
    /// 1) 消息自己有 model：以 model 认定的那家为准，family 缺了就补、
    ///    family 与 model 冲突（旧版错冻的）就纠正过来；
    /// 2) 整段对话是旧数据（助手消息全都没有 model、且只出现过一家或
    ///    全都没身份），而对话存的 model 明确属于某一家（如鹈鹕那段
    ///    model=gpt-6.3-astra）：这段回复就是那家出的，把错冻成别家
    ///    （如大小姐）的头像/标注纠正回那家，并把 model 冻结进消息。
    ///    已经出现多家明确身份的对话（真切换接手过）绝不走这条，
    ///    免得把别家的旧回复改标；
    /// 3) 绝不按当前选中的 AI 猜。返回是否有改动。
    @discardableResult
    private func backfillMessageFamilies() -> Bool {
        var changed = false
        for i in conversations.indices {
            // 1) 按消息自己的 model 纠正/补齐
            for j in conversations[i].messages.indices
            where conversations[i].messages[j].role == .assistant {
                if let model = conversations[i].messages[j].model, !model.isEmpty,
                   let inferred = AIFamily.matching(modelID: model),
                   conversations[i].messages[j].family != inferred {
                    conversations[i].messages[j].family = inferred
                    changed = true
                }
            }
            // 2) 整段旧数据：以对话 model 认定的那家为准纠正错冻身份
            let assistants = conversations[i].messages.filter { $0.role == .assistant }
            guard !assistants.isEmpty,
                  assistants.allSatisfy({ ($0.model ?? "").isEmpty }),
                  let evidence = AIFamily.matching(modelID: conversations[i].model)
            else { continue }
            let knownFamilies = Set(assistants.compactMap { $0.family })
            guard knownFamilies.count <= 1 else { continue }   // 多家接手过，不动
            for j in conversations[i].messages.indices
            where conversations[i].messages[j].role == .assistant {
                if conversations[i].messages[j].family != evidence {
                    conversations[i].messages[j].family = evidence
                    changed = true
                }
                if (conversations[i].messages[j].model ?? "").isEmpty {
                    conversations[i].messages[j].model = conversations[i].model
                    changed = true
                }
            }
            if conversations[i].family != evidence {
                conversations[i].family = evidence
                changed = true
            }
            if let tf = conversations[i].titleFamily, tf != evidence {
                conversations[i].titleFamily = evidence
                changed = true
            }
        }
        return changed
    }

    /// 新建一段空对话（只在主人点新对话、或一段对话都没有时调用；
    /// 切换 AI 绝不走这里，不强行新建/跳转对话）
    @discardableResult
    private func makeFreshConversation() -> Conversation {
        let fresh = Conversation(model: currentModel, family: selectedFamily)
        conversations.insert(fresh, at: 0)
        return fresh
    }

    /// 当前对话里上一句助手回复是哪家说的（没有助手回复时为 nil）
    var lastAssistantFamily: AIFamily? {
        guard let conv = currentConversation,
              let last = conv.messages.last(where: { $0.role == .assistant }) else { return nil }
        // 只认这条消息自己的固定身份，不回退对话当前 family / 当前选中 AI
        return last.resolvedFamily
    }

    /// 下一句待接手提示：只有当前选中的 AI 与上一句助手不是同一家时才有值。
    /// 上下一致（没切换、或切回去）为 nil 不提示；空对话为 nil 不提示；
    /// 生成中为 nil（接手分隔已随新消息出现在列表里，不重复提示）。
    var pendingHandoverFamily: AIFamily? {
        guard !isSending, let last = lastAssistantFamily, last != selectedFamily else { return nil }
        return selectedFamily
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
    /// 历史列表只显示聊过的对话（空对话不刷屏），当前空对话除外
    var historyConversations: [Conversation] {
        visibleConversations.filter { !$0.messages.isEmpty || $0.id == selectedConversationID }
    }
    var currentConversation: Conversation? {
        conversations.first { $0.id == selectedConversationID && !$0.isDeleted }
            ?? visibleConversations.first
    }
    var artifactCount: Int {
        // 按分段解析数交付：裸 HTML、续写重启围栏、多份交付都算得准
        visibleConversations.reduce(0) { sum, c in
            sum + c.messages.reduce(0) { $0 + parseRichSegments($1.content).filter {
                if case .code = $0 { return true }; return false
            }.count }
        }
    }
    var messageCount: Int { visibleConversations.reduce(0) { $0 + $1.messages.count } }

    // MARK: - 对话管理（长按重命名/删除；删除进后台回收站，App 内不显示回收站）

    func newConversation() {
        // 已经在空对话里就不重复建，空对话归属跟当前选中的 AI 走
        if let current = currentConversation, current.messages.isEmpty {
            if let i = conversations.firstIndex(where: { $0.id == current.id }) {
                conversations[i].family = selectedFamily
                conversations[i].model = currentModel
            }
            selectedConversationID = current.id
            persistLocal()
            return
        }
        let conv = makeFreshConversation()
        selectedConversationID = conv.id
        persistAndPush()
    }

    func selectConversation(_ conv: Conversation) {
        selectedConversationID = conv.id
        // 打开一段对话，默认由上一句那家继续说，不冒接手提示；
        // 之后主人切换 AI 仍在同一段对话里接手，不跳走。
        // 上一句身份只认消息自己的 family/model；身份不明就不动当前选择，
        // 绝不拿对话当前 family 猜（猜错就会把旧回复/下一句标成别家）。
        // 还没人回复的空对话才用创建时那家。
        let lastAssistant = conv.messages.last(where: { $0.role == .assistant })
        let family = lastAssistant?.resolvedFamily
            ?? (conv.messages.isEmpty ? conv.family : nil)
        if let family { selectedFamily = family }
        // 模型名只跟上一句当时用的模型（不拿对话最新 model 串家），立即显示不用刷新；
        // 模型名明显属于别家时不写进这家的配置，避免配置串家。
        let model = lastAssistant?.model ?? (conv.messages.isEmpty ? conv.model : nil)
        if let model, !model.isEmpty {
            let modelFamily = AIFamily.matching(modelID: model)
            if mode == .multi, let family, var p = providers[family],
               modelFamily == nil || modelFamily == family {
                p.model = model; providers[family] = p
            } else if mode == .single {
                single.model = model
            }
        }
        persistLocal()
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
            // 落到最近的另一段对话（不分哪家），一段都没有才建空对话
            selectedConversationID = visibleConversations.first?.id ?? makeFreshConversation().id
        }
        persistAndPush()
    }

    // MARK: - 家族 / 模型切换

    /// 切换 AI 只换「下一句由谁说」，不换对话、不新建对话：
    /// 同一段对话继续聊，旧消息头像冻结不变。上下一致不提示；
    /// 与上一句不是同一家时，界面在列表末尾提示一次「下一句由谁接手」，
    /// 切回去提示自动消失。这里不弹悬浮气泡，避免每次切换都打扰。
    func selectFamily(_ family: AIFamily) {
        guard family != selectedFamily else { return }
        selectedFamily = family
        // 还没开口的空对话归属跟当前 AI 走，空状态/历史头像不串家
        if let current = currentConversation, current.messages.isEmpty,
           let i = conversations.firstIndex(where: { $0.id == current.id }) {
            conversations[i].family = family
            conversations[i].model = currentModel
        }
        persistLocal()
        ensureModelsLoaded(family: family)
    }

    func selectModel(_ model: String) {
        if mode == .single {
            single.model = model
            // 单 API 选了别家的模型：同样只换下一句的身份，同一段对话继续
            if let f = AIFamily.matching(modelID: model), f != selectedFamily {
                selectedFamily = f
                if let current = currentConversation, current.messages.isEmpty,
                   let i = conversations.firstIndex(where: { $0.id == current.id }) {
                    conversations[i].family = f
                }
            }
        } else {
            var p = providers[selectedFamily] ?? ProviderConfig()
            p.model = model
            providers[selectedFamily] = p
        }
        // 只更新当前空对话的模型记录；聊过的对话不改 family/模型归属
        if let id = currentConversation?.id,
           let i = conversations.firstIndex(where: { $0.id == id }),
           conversations[i].messages.isEmpty {
            conversations[i].model = model
        }
        // 模型名立即显示（工具栏读 currentModel），再给个悬浮确认
        showToast("模型：\(dispModel(model))")
        persistAndPush()
    }

    func setMode(_ newMode: APIMode) {
        mode = newMode
        persistAndPush()
    }

    /// 模型列表没读过（云端设置不存列表、刚同步回来）时后台静默读一次，
    /// 只补列表、绝不覆盖刚选好的模型；失败不弹提示。
    private var detectingKeys: Set<String> = []

    func ensureModelsLoaded(family: AIFamily?) {
        let config = family.map { providers[$0] ?? ProviderConfig() } ?? single
        let key = family?.rawValue ?? "single"
        guard config.isConfigured, config.models.isEmpty,
              !detectingKeys.contains(key) else { return }
        detectingKeys.insert(key)
        Task { [weak self] in
            guard let self else { return }
            defer { self.detectingKeys.remove(key) }
            guard let cfg = await self.detectModels(family: family, config: config, silent: true)
            else { return }
            self.applyDetectedModels(family: family, detected: cfg)
        }
    }

    /// 把异步读到的模型列表合并进当前配置：以「现在」的选择为准，
    /// 读取期间主人刚选的模型不被旧快照覆盖回去。
    func applyDetectedModels(family: AIFamily?, detected cfg: ProviderConfig) {
        if let family {
            var current = providers[family] ?? ProviderConfig()
            current.models = cfg.models
            if current.model.isEmpty { current.model = cfg.model }
            providers[family] = current
        } else {
            single.models = cfg.models
            if single.model.isEmpty { single.model = cfg.model }
        }
        persistLocal()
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

    /// 检测模型：只拉列表不耗额度；成功显示「对接成功 ✓ 读到N个模型」。
    /// 读取期间主人刚选的模型优先，异步结果不把选择覆盖回去；
    /// silent=true 是后台补列表，成功失败都不弹提示。
    func detectModels(family: AIFamily?, config: ProviderConfig, silent: Bool = false) async -> ProviderConfig? {
        loadingFamily = family
        defer { loadingFamily = nil }
        let modelAtStart = config.model
        do {
            let list = try await client.listModels(base: config.baseUrl, key: config.apiKey)
            var cfg = config
            cfg.models = list
            // 读取期间选择变了：以现在的为准（仅当读的是同一份已保存配置，
            // 编辑页未保存的草稿不套用已保存配置的选择）
            let live = family.map { providers[$0] ?? ProviderConfig() } ?? single
            let liveModel = (live.baseUrl == config.baseUrl && live.apiKey == config.apiKey)
                ? live.model : ""
            if !liveModel.isEmpty, liveModel != modelAtStart {
                cfg.model = liveModel
            } else if cfg.model.isEmpty {
                cfg.model = list.first ?? cfg.model
            }
            // 已选模型不在新列表里也保留显示，不擅自换成第一个
            let msg = "对接成功 ✓ 读到\(list.count)个模型"
            if let family { providerStatus[family] = msg } else { statusMessage = msg }
            errorMessage = ""
            lastDetectError = ""
            if !silent { showToast(msg) }
            return cfg
        } catch {
            if let family { providerStatus[family] = "" }
            lastDetectError = error.localizedDescription
            if !silent {
                errorMessage = error.localizedDescription
                showToast(error.localizedDescription)
            }
            return nil
        }
    }

    // MARK: - 发送（流式、自动续写、防重复扣费）

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }   // 并发重复调用不新发
        guard let convID = currentConversation?.id,
              let i = conversations.firstIndex(where: { $0.id == convID }) else { return }
        conversations[i].messages.append(ChatMessage(
            role: .user, content: trimmed, family: selectedFamily, model: currentModel))
        if !conversations[i].manualTitle,
           conversations[i].messages.filter({ $0.role == .user }).count == 1 {
            conversations[i].title = autoTitle(from: trimmed)
            // 命名标注固定为当时这家，之后切 AI/别家接手都不改标
            if conversations[i].titleFamily == nil {
                conversations[i].titleFamily = selectedFamily
            }
        }
        // 对话的起源模型只在第一句定死；之后别家接手不覆盖，
        // 历史列表标注不跟最新一家走（旧版每发一句覆盖是串标根源之一）
        if conversations[i].messages.count == 1 || conversations[i].model.isEmpty {
            conversations[i].model = currentModel
        }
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
        var cfg = currentConfig
        var model = currentModel
        // 新回复生成开始时定死身份，中途切 AI 也不改这条消息的头像/标注
        var family = selectedFamily
        var assistantID: String
        if let continuing {
            assistantID = continuing
            continueMessageID = nil
            // 续写的是旧回复：身份固定为原来那家，绝不因当前切了 AI 就改标。
            // 缺 family 时只按这条消息自己的 model 推断并冻结，不补当前这家，
            // 也不把当前模型写进旧消息。
            if let i = conversations.firstIndex(where: { $0.id == convID }),
               let j = conversations[i].messages.firstIndex(where: { $0.id == continuing }) {
                let original = conversations[i].messages[j]
                if original.family == nil, let inferred = original.resolvedFamily {
                    conversations[i].messages[j].family = inferred
                }
                if let originalFamily = original.resolvedFamily {
                    family = originalFamily
                    // 续写也用原来那家的接口/模型接着写，不让别家顶着旧头像说话
                    if mode == .multi {
                        guard let p = providers[originalFamily], p.isConfigured else {
                            continueMessageID = continuing
                            showToast("\(originalFamily.nickname)的 API 还没填好，续写不了哦")
                            return
                        }
                        cfg = p
                        model = (original.model?.isEmpty == false ? original.model! : p.model)
                    } else if let originalModel = original.model, !originalModel.isEmpty {
                        model = originalModel
                    }
                }
                // 身份不明（无 family、model 也推断不出）：保持不明、通用显示，
                // 不把当前这家的头像安到旧回复上
                if model.isEmpty {
                    continueMessageID = continuing
                    showToast("还没选模型，续写不了哦")
                    return
                }
            }
        } else {
            let msg = ChatMessage(role: .assistant, content: "", partial: true,
                                  family: family, model: model)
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
                let unclosed = hasUnclosedCodeFence(content)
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
            content: "你正在续写一段未写完的回复。从断点处直接继续，不要重复已写内容，不要解释，不要重新开头。若断点在代码块中间，直接续代码本身，不要重新输出 ``` 围栏开头，全部写完后再闭合围栏。")]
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
        // 这是 App 自己的提示、不是哪家 AI 的回复：不借当前 AI 的头像/名字
        conversations[i].messages.append(ChatMessage(
            role: .assistant, content: text, family: nil, model: nil))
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
            syncStatus = ""
            syncRetryAttempt = 0
            // 登录本身已成功；同步失败静默重试，不把登录判失败
            await syncNow(manual: false)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func logout() {
        // 只有主人手动退出才下线
        cloudToken = ""
        username = ""
        syncStatus = ""
        syncRetryTask?.cancel()
        pushTask?.cancel()
        syncRetryAttempt = 0
        KeychainStore.delete(account: "cloud-token")
        UserDefaults.standard.removeObject(forKey: "cloud-username")
    }

    /// 回到前台时静默补一次同步（距上次尝试超过 60 秒才跑，避免频繁打服务器）
    func syncOnForeground() {
        guard isLoggedIn, !isSyncing,
              Date().timeIntervalSince(lastSyncAttemptAt) > 60 else { return }
        Task { await syncNow(manual: false) }
    }

    /// 拉云端八家 API + 历史合并，再把合并结果推回去。
    /// 打开 App 的自动同步失败时静默退避重试，不显示「同步失败」；
    /// 只有主人手动点「立即同步」失败、或登录真的失效时才明确提示。
    /// 绝不清登录态（永久在线），绝不拿空/坏数据覆盖云端。
    func syncNow(manual: Bool = true) async {
        guard isLoggedIn else {
            if manual { syncStatus = "未登录，登录后自动同步" }
            return
        }
        guard !cloudBusy else { pushPending = true; return }
        cloudBusy = true
        isSyncing = true
        lastSyncAttemptAt = Date()
        // 记下同步开始时的选择：同步期间主人切了 AI/模型/对话，结果不许把选择拽回去
        let familyAtStart = selectedFamily
        let conversationAtStart = selectedConversationID
        let modeAtStart = mode
        var modelsAtStart: [AIFamily: String] = [:]
        for f in AIFamily.allCases { modelsAtStart[f] = providers[f]?.model ?? "" }
        let singleModelAtStart = single.model
        defer {
            cloudBusy = false
            isSyncing = false
            if pushPending {
                pushPending = false
                schedulePush()
            }
        }
        do {
            if let settings = try await cloud.getData(token: cloudToken, kind: "settings") {
                try validateCloudSettings(settings)
                applyCloudSettings(settings, modelsAtStart: modelsAtStart,
                                   singleModelAtStart: singleModelAtStart,
                                   modeChangedDuringSync: mode != modeAtStart)
            }
            if let history = try await cloud.getData(token: cloudToken, kind: "history") {
                try validateCloudHistory(history)
                mergeCloudHistory(history,
                                  keepSelection: selectedConversationID != conversationAtStart
                                      || selectedFamily != familyAtStart)
            }
            backfillMessageFamilies()
            try await pushAll()
            syncStatus = "已同步"
            syncRetryAttempt = 0
            syncRetryTask?.cancel()
        } catch {
            handleSyncFailure(error, manual: manual)
        }
        persistLocal()
    }

    /// 云端数据形状不对就中止整轮同步，绝不把本地数据推上去冲掉云端
    private func validateCloudSettings(_ raw: Any) throws {
        guard let dict = raw as? [String: Any] else {
            throw APIError.message("云端设置数据异常，已暂停同步")
        }
        if !dict.isEmpty, dict["providers"] == nil, dict["perAI"] == nil,
           dict["single"] == nil, dict["mode"] == nil {
            throw APIError.message("云端设置数据异常，已暂停同步")
        }
    }

    private func validateCloudHistory(_ raw: Any) throws {
        guard let dict = raw as? [String: Any] else {
            throw APIError.message("云端历史数据异常，已暂停同步")
        }
        if !dict.isEmpty, !(dict["convs"] is [[String: Any]]) {
            throw APIError.message("云端历史数据异常，已暂停同步")
        }
    }

    private func handleSyncFailure(_ error: Error, manual: Bool) {
        let status = (error as? APIError)?.statusCode
        if status == 401 || status == 403 {
            // 服务器明确说 token 不认：重试没用，明确提示重新登录（不清账号名）
            syncRetryTask?.cancel()
            syncStatus = "登录已失效，请重新登录"
            if manual { showToast("登录已失效，请重新登录") }
            return
        }
        if status == 413 {
            // 历史整包太大被服务器拒：同包重试没用，设置页说明，主界面不打扰
            syncRetryTask?.cancel()
            syncStatus = "历史数据较大，已暂停自动同步"
            if manual { showToast("历史数据较大，同步被服务器拒绝") }
            return
        }
        // 网络/超时/服务器临时错误：静默退避重试
        if manual {
            syncStatus = "同步失败，正在自动重试"
            showToast("同步失败，正在自动重试")
        } else if syncStatus != "已同步" {
            syncStatus = "等待网络，稍后自动同步"
        }
        scheduleSyncRetry()
    }

    private func scheduleSyncRetry() {
        guard isLoggedIn, syncRetryTask == nil else { return }
        let delays: [UInt64] = [3, 8, 20, 60, 180, 300]
        let delay = delays[min(syncRetryAttempt, delays.count - 1)]
        syncRetryAttempt += 1
        syncRetryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.syncRetryTask = nil
            await self.syncNow(manual: false)
        }
    }

    private func pushAll() async throws {
        try await cloud.putData(token: cloudToken, kind: "settings", data: settingsPayload())
        try await cloud.putData(token: cloudToken, kind: "history", data: historyPayload())
    }

    private func schedulePush() {
        guard isLoggedIn else { return }
        if cloudBusy { pushPending = true; return }
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self, self.isLoggedIn else { return }
            if self.cloudBusy { self.pushPending = true; return }
            self.cloudBusy = true
            do {
                try await self.pushAll()
                self.syncStatus = "已同步"
                self.syncRetryAttempt = 0
            } catch {
                // 推送失败走完整同步重试（先合并再推），不盲目重推
                self.cloudBusy = false
                self.handleSyncFailure(error, manual: false)
                return
            }
            self.cloudBusy = false
            if self.pushPending {
                self.pushPending = false
                self.schedulePush()
            }
        }
    }

    private func settingsPayload() -> [String: Any] {
        var provs: [String: Any] = [:]
        for f in AIFamily.allCases {
            let p = providers[f] ?? ProviderConfig()
            var d: [String: Any] = ["baseUrl": p.baseUrl, "apiKey": p.apiKey,
                                    "model": p.model, "defaultModel": p.model,
                                    "models": p.models]
            if let r = p.ratio { d["ratio"] = r; d["modelRatio"] = r }
            if !p.ratioGroup.isEmpty { d["ratioGroup"] = p.ratioGroup }
            provs[f.rawValue] = d
        }
        return ["version": 2, "mode": mode.rawValue, "providers": provs,
                "single": ["baseUrl": single.baseUrl, "apiKey": single.apiKey,
                           "model": single.model, "models": single.models]]
    }

    private func applyCloudSettings(_ raw: Any,
                                    modelsAtStart: [AIFamily: String] = [:],
                                    singleModelAtStart: String = "",
                                    modeChangedDuringSync: Bool = false) {
        guard let dict = raw as? [String: Any] else { return }
        let src = (dict["providers"] as? [String: Any]) ?? (dict["perAI"] as? [String: Any]) ?? [:]
        var anyConfigured = false
        for f in AIFamily.allCases {
            guard let v = src[f.rawValue] as? [String: Any] else { continue }
            var p = providers[f] ?? ProviderConfig()
            let base = (v["baseUrl"] as? String) ?? (v["base_url"] as? String) ?? (v["url"] as? String) ?? ""
            let key = (v["apiKey"] as? String) ?? ""
            let model = (v["defaultModel"] as? String) ?? (v["model"] as? String)
                ?? (v["selectedModel"] as? String) ?? (v["currentModel"] as? String) ?? ""
            if !base.isEmpty { p.baseUrl = base }
            if !key.isEmpty { p.apiKey = key; KeychainStore.save(key, account: "api-key-\(f.rawValue)") }
            // 同步期间主人刚选了这家的模型：云端旧默认不许覆盖刚选的
            let changedDuringSync = !modelsAtStart.isEmpty && p.model != (modelsAtStart[f] ?? "")
            if !model.isEmpty, !changedDuringSync { p.model = model }
            if let list = v["models"] as? [String], !list.isEmpty { p.models = list }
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
            if let m = s["model"] as? String, !m.isEmpty,
               single.model == singleModelAtStart {
                single.model = m
            }
            if let list = s["models"] as? [String], !list.isEmpty { single.models = list }
        }
        if !modeChangedDuringSync {
            if anyConfigured { mode = .multi }
            else if let m = dict["mode"] as? String, let parsed = APIMode(rawValue: m) { mode = parsed }
        }
        // 已配置但模型名/列表缺失的，后台静默补读（只补列表，不覆盖已选模型、不弹提示）
        for f in AIFamily.allCases {
            if let p = providers[f], p.isConfigured, p.model.isEmpty || p.models.isEmpty {
                ensureModelsLoaded(family: f)
            }
        }
        if single.isConfigured, single.model.isEmpty || single.models.isEmpty {
            ensureModelsLoaded(family: nil)
        }
    }

    private func historyPayload() -> [String: Any] {
        // 空对话不推云端，避免历史被空对话刷屏；删除墓碑照常推
        let convs: [[String: Any]] = conversations
            .filter { !$0.messages.isEmpty || $0.isDeleted }
            .map { c in
                var d: [String: Any] = [
                    "id": c.id, "title": c.title, "model": c.model, "family": c.family.rawValue,
                    "updatedAt": c.updatedAt, "manualTitle": c.manualTitle,
                    "messages": c.messages.map { m -> [String: Any] in
                        var md: [String: Any] = ["id": m.id, "role": m.role.rawValue,
                                                 "content": m.content, "createdAt": m.createdAt]
                        // 推云端也带固定身份：存的 family 优先，旧消息按自己 model 推断的也冻结带上
                        if let family = m.resolvedFamily { md["family"] = family.rawValue }
                        if let model = m.model { md["model"] = model }
                        return md
                    }
                ]
                if let titleFamily = c.titleFamily { d["titleFamily"] = titleFamily.rawValue }
                if let deleted = c.deletedAt { d["deletedAt"] = deleted }
                return d
            }
        return ["convs": convs, "activeId": selectedConversationID ?? "",
                "purged": purged, "updatedAt": nowMs()]
    }

    private func mergeCloudHistory(_ raw: Any, keepSelection: Bool = false) {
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
            let localIndex = conversations.firstIndex(where: { $0.id == id })
            let localConv = localIndex.map { conversations[$0] }
            let localMessages = localConv?.messages ?? []
            // 云端对话归属证据：云端存的 family 与 model 互相印证时
            // （如鹈鹕那段 family=gpt、model=gpt-6.3-astra），这就是
            // 这段旧回复真实的出处，网页端正是靠它显示龙娘。
            // 手机本地旧缓存错冻的大小姐不能压过这份证据。
            let cloudConvFamily = AIFamily.fromStored(item["family"] as? String)
            let cloudConvModel = (item["model"] as? String) ?? ""
            let cloudModelFamily = AIFamily.matching(modelID: cloudConvModel)
            let cloudEvidence: AIFamily? = {
                if let cloudConvFamily, let cloudModelFamily {
                    return cloudConvFamily == cloudModelFamily ? cloudConvFamily : nil
                }
                return cloudModelFamily ?? cloudConvFamily
            }()
            // 云端整段是旧数据（助手消息都没存 family/model）时，
            // 旧回复归属以云端对话证据为准；云端消息自带身份的
            // （真切换接手过）逐条认消息自己的，不走整段证据。
            let cloudRawMsgs = (item["messages"] as? [[String: Any]]) ?? []
            let cloudLegacy = cloudRawMsgs.contains {
                (($0["role"] as? String) ?? "assistant") == "assistant"
            } && cloudRawMsgs.allSatisfy { m in
                guard ((m["role"] as? String) ?? "assistant") == "assistant" else { return true }
                let hasFamily = AIFamily.fromStored(m["family"] as? String) != nil
                    || AIFamily.fromStored(m["ai"] as? String) != nil
                    || AIFamily.fromStored(m["provider"] as? String) != nil
                let hasModel = !((m["model"] as? String) ?? "").isEmpty
                return !hasFamily && !hasModel
            }
            let legacyEvidence = cloudLegacy ? cloudEvidence : nil
            let convFamily = legacyEvidence
                ?? localConv?.family
                ?? cloudConvFamily
                ?? cloudModelFamily
                ?? .claude
            let msgs: [ChatMessage] = ((item["messages"] as? [[String: Any]]) ?? []).map { m in
                let msgID = (m["id"] as? String) ?? UUID().uuidString
                var content = (m["content"] as? String) ?? ""
                // 云端若把代码交付存成占位/短文本、产物另存字段，本地完整代码不许被冲掉：
                // 同 id 消息以更长的那份为准；云端带 code/artifact 字段且正文里没有，就拼回围栏。
                if let local = localMessages.first(where: { $0.id == msgID }),
                   local.content.count > content.count {
                    content = local.content
                }
                for field in ["code", "artifact", "html"] {
                    if let extra = m[field] as? String, !extra.isEmpty,
                       !content.contains(extra) {
                        let lang = field == "html" ? "html" : ((m["lang"] as? String) ?? "")
                        content += "\n\n```\(lang)\n\(extra)\n```"
                    }
                }
                let role = ChatMessage.Role(rawValue: (m["role"] as? String) ?? "assistant") ?? .assistant
                let localMsg = localMessages.first(where: { $0.id == msgID })
                // 身份合并铁律：谁回复显示谁，固定不变，数据要真实。
                // 1) 消息自己的 model 能认定哪家，就以 model 为准
                //    （本地错冻的 family 与 model 冲突时纠正过来）；
                // 2) 云端整段旧数据（消息没存身份）而云端对话 family+model
                //    互相印证时，旧回复就是那家出的，本地错冻的别家
                //    头像必须纠正（如鹈鹕是龙娘出的，不是大小姐）；
                // 3) 云端消息自带明确 family/ai/provider，用云端的；
                // 4) 本地已冻结且无任何证据推翻的，保留本地；
                // 5) 还认定不了就 nil 通用显示，绝不按当前选中 AI 猜。
                let cloudFamily = AIFamily.fromStored(m["family"] as? String)
                    ?? AIFamily.fromStored(m["ai"] as? String)
                    ?? AIFamily.fromStored(m["provider"] as? String)
                let cloudMsgModel = (m["model"] as? String)
                let localModel = localMsg?.model
                // 本地 model 若与云端整段证据冲突且本地 family 也对不上
                // 本地 model，说明本地 model 也是旧版串写的，不采信
                let model: String? = {
                    // 云端旧消息没存身份、对话证据明确时，本地错冻的
                    // family/model 一并纠正回云端证据那家
                    if role == .assistant, legacyEvidence != nil,
                       cloudFamily == nil, (cloudMsgModel ?? "").isEmpty,
                       !cloudConvModel.isEmpty {
                        return cloudConvModel
                    }
                    if let localModel, !localModel.isEmpty { return localModel }
                    if let cloudMsgModel, !cloudMsgModel.isEmpty { return cloudMsgModel }
                    return nil
                }()
                let modelFamily = model.flatMap { AIFamily.matching(modelID: $0) }
                let family: AIFamily?
                if role == .assistant, let legacyEvidence,
                   cloudFamily == nil, (cloudMsgModel ?? "").isEmpty,
                   modelFamily == nil || modelFamily == legacyEvidence {
                    family = legacyEvidence
                } else if let modelFamily, role == .assistant {
                    family = modelFamily
                } else if let cloudFamily {
                    family = cloudFamily
                } else {
                    family = localMsg?.family
                }
                return ChatMessage(
                    id: msgID,
                    role: role,
                    content: content,
                    createdAt: (m["createdAt"] as? NSNumber)?.doubleValue ?? updated,
                    family: family,
                    model: model)
            }
            // 标题/命名标注固定：本地手动改过的标题不被云端冲掉，
            // 命名那家本地有就保留本地，没有才用云端的 titleFamily。
            let cloudManualTitle = (item["manualTitle"] as? Bool) ?? false
            let keepLocalTitle = localConv?.manualTitle == true && !cloudManualTitle
            var conv = Conversation(
                id: id,
                title: keepLocalTitle ? (localConv?.title ?? "新对话")
                    : ((item["title"] as? String) ?? localConv?.title ?? "新对话"),
                // 起源模型：整段旧数据以云端证据模型为准纠正本地错存的；
                // 否则本地已有的不被云端最新模型覆盖
                model: (legacyEvidence != nil && !cloudConvModel.isEmpty
                    ? cloudConvModel
                    : (localConv?.model.isEmpty == false ? localConv!.model
                        : cloudConvModel)),
                family: convFamily,
                messages: msgs,
                updatedAt: updated,
                deletedAt: (item["deletedAt"] as? NSNumber)?.doubleValue,
                manualTitle: cloudManualTitle || (localConv?.manualTitle ?? false),
                // 命名标注：整段旧数据认云端证据那家，本地错冻的别家纠正掉
                titleFamily: legacyEvidence
                    ?? localConv?.titleFamily
                    ?? AIFamily.fromStored(item["titleFamily"] as? String)
                    ?? AIFamily.fromStored(item["title_family"] as? String))
            if let i = localIndex {
                if conv.updatedAt > conversations[i].updatedAt {
                    // 云端这份若丢了本地已有的消息，补回来再替换，交付不消失
                    let cloudIDs = Set(conv.messages.map(\.id))
                    let missing = conversations[i].messages.filter { !cloudIDs.contains($0.id) }
                    if !missing.isEmpty {
                        conv.messages = (conv.messages + missing)
                            .sorted { $0.createdAt < $1.createdAt }
                    }
                    conversations[i] = conv
                } else if let legacyEvidence {
                    // 本地这份更新、不能整段被云端覆盖时，归属纠正也不能
                    // 被挡在门外：只把同 id 旧回复的头像/标注纠正回云端
                    // 证据那家，本地正文和新消息原样保留。
                    // （之前就是这里把纠正挡掉，手机上一直显示大小姐。）
                    let cloudIDs = Set(conv.messages.map(\.id))
                    for j in conversations[i].messages.indices
                    where conversations[i].messages[j].role == .assistant
                        && cloudIDs.contains(conversations[i].messages[j].id) {
                        conversations[i].messages[j].family = legacyEvidence
                        if !cloudConvModel.isEmpty {
                            conversations[i].messages[j].model = cloudConvModel
                        }
                    }
                    conversations[i].family = legacyEvidence
                    if !cloudConvModel.isEmpty {
                        conversations[i].model = cloudConvModel
                    }
                    conversations[i].titleFamily = legacyEvidence
                }
            } else {
                conversations.append(conv)
            }
        }
        conversations.removeAll { c in
            if let at = tomb[c.id], c.updatedAt <= at { return true }
            return false
        }
        // 正常对话和回收站各保留最近 50 条（空对话不占名额）
        let active = conversations.filter { !$0.isDeleted && !$0.messages.isEmpty }
            .sorted { $0.updatedAt > $1.updatedAt }.prefix(50)
        let empties = conversations.filter { !$0.isDeleted && $0.messages.isEmpty }
        let trash = conversations.filter { $0.isDeleted }.sorted { ($0.deletedAt ?? 0) > ($1.deletedAt ?? 0) }.prefix(50)
        conversations = Array(active) + empties + Array(trash)
        // 同步期间主人已经切了对话/AI：不把选择拽回云端的 activeId
        if !keepSelection,
           let activeId = dict["activeId"] as? String,
           let active = conversations.first(where: { $0.id == activeId && !$0.isDeleted }) {
            selectedConversationID = activeId
            // 由上一句那家继续，不因同步冒出接手提示；上一句身份只认消息自己，
            // 身份不明就不动当前选择（空对话才用创建时那家），不拿对话 family 猜
            if let lastFamily = active.lastAssistant?.resolvedFamily {
                selectedFamily = lastFamily
            } else if active.messages.isEmpty {
                selectedFamily = active.family
            }
        }
        // 当前对话若被合并删掉/截断，落到最近一段（不分哪家），没有才建空对话
        if conversations.first(where: { $0.id == selectedConversationID && !$0.isDeleted }) == nil {
            selectedConversationID = visibleConversations.first?.id ?? makeFreshConversation().id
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
        // 旧版状态文件里的 familyConversationID 字段解码时自动忽略，不再使用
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
