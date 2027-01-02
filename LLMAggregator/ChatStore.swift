import Foundation
import SwiftUI

enum APIMode: String, Codable { case single, multi }

/// 本轮生成实际用的思考强度（引用盒）：参数被拒降级时回调同步改回
/// 默认，后续自动续写轮次不再重复带被拒的参数、不会反复报错提示。
private final class ThinkingEffortBox {
    var value: ThinkingEffort?
    init(_ value: ThinkingEffort?) { self.value = value }
}

/// 流式 delta 缓冲（线程安全）：接口每来一个 token 只往这里追加，
/// 不再逐 token 建一个 MainActor 任务往主线程塞——长输出时成千上万
/// 个小任务排队本身就拖帧。
/// 刷新与内容增量绑定、合并触发（2027-01-01 掉帧复查）：以前固定
/// 约 16ms 刷一次，等于每秒最多 62 次整页 body 重算 + 当前气泡
/// 全文重排版 + scrollTo 强制布局，内容越长每刷越贵、还和 120Hz
/// 滚动抢主线程——这是代码层面的掉帧主因之一，与磨砂渲染无关。
/// 现在攒够 1024 字节立即刷（大块输出不延迟），否则 80ms 合并刷
/// 一次（每秒最多约 12 次，草图不掉帧而原生卡的主因是每批
/// 整页 body + 当前气泡重排版，批频减半直接减半这份开销）；画质/玻璃/高刷锁都不动，文字上屏
/// 节奏仍连续，滚动帧率不再被刷新任务挤占。
private final class StreamDeltaBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    private var target: (convID: String, msgID: String)? = nil
    private var scheduled = false
    private var immediateScheduled = false

    /// 追加一段 delta；scheduleDelayMs 非 nil 表示调用方要安排一次
    /// 延迟刷新（同一批只安排一次，后续 token 只追加不建任务；
    /// 攒够 1024 字节时安排 0ms 立即刷，且只安排一次）。
    /// 目标消息变了先把旧批交出去，避免串到别的消息上。
    func append(_ delta: String, convID: String, msgID: String)
        -> (flushNow: (convID: String, msgID: String, text: String)?,
            scheduleDelayMs: Int?) {
        lock.lock()
        defer { lock.unlock() }
        var flushNow: (convID: String, msgID: String, text: String)? = nil
        if let t = target, t.convID != convID || t.msgID != msgID, !text.isEmpty {
            flushNow = (t.convID, t.msgID, text)
            text = ""
        }
        target = (convID, msgID)
        text += delta
        if text.utf8.count >= 1024 {
            if immediateScheduled { return (flushNow, nil) }
            immediateScheduled = true
            return (flushNow, 0)
        }
        if scheduled { return (flushNow, nil) }
        scheduled = true
        return (flushNow, 80)
    }

    /// 取走当前整批（界面刷新/生成收尾时调用）
    func drain() -> (convID: String, msgID: String, text: String)? {
        lock.lock()
        defer { lock.unlock() }
        scheduled = false
        immediateScheduled = false
        guard let t = target, !text.isEmpty else { text = ""; return nil }
        let batch = (t.convID, t.msgID, text)
        text = ""
        return batch
    }
}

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
    /// 本轮生成开始时刻（界面据此实时显示已用时；结束清掉，总耗时写进消息）
    @Published var generationStartedAt: Date? = nil
    @Published var continueMessageID: String? = nil
    @Published var statusMessage = ""
    @Published var errorMessage = ""
    @Published var loadingFamily: AIFamily? = nil
    @Published var providerStatus: [AIFamily: String] = [:]
    @Published var toastEvent: ToastEvent? = nil
    /// 选生图模型后预填输入框（如「画一张」），界面消费后清空
    @Published var composerPrefill = ""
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
    /// 当前这家（单 API 即中转站）的思考强度，nil = 默认不指定
    var currentThinkingEffort: ThinkingEffort? { currentConfig.thinkingEffort }

    /// 当前模型在这条接口上是否已实证不支持调整思考强度
    var currentThinkingUnsupported: Bool {
        currentConfig.isThinkingUnsupported(model: currentModel)
    }

    /// 改思考强度立即保存并同步（走现有设置同步机制，每家单独存）。
    /// 已实证不支持的模型再选低/中/高：直接拦截、不保存假生效，
    /// 返回 false 由界面弹液态玻璃提示「当前模型不支持调整思考强度」；
    /// 选回默认永远允许。
    @discardableResult
    func setThinkingEffort(_ effort: ThinkingEffort?) -> Bool {
        if effort != nil, currentThinkingUnsupported { return false }
        if mode == .single {
            single.thinkingEffort = effort
        } else {
            var p = providers[selectedFamily] ?? ProviderConfig()
            p.thinkingEffort = effort
            providers[selectedFamily] = p
        }
        persistAndPush()
        return true
    }

    /// 记下某家（单 API 传 nil）这个模型不支持调整思考强度：
    /// 标记落盘同步；若这家当前选的正是这个模型，强度一并切回默认，
    /// 之后切换会被拦截提示、发送也不再重复带被拒参数。
    /// 主人中途已切到别的模型时不碰他刚选的强度。
    private func markThinkingUnsupported(mode generationMode: APIMode,
                                         family: AIFamily?, baseUrl: String,
                                         model: String) {
        // 标记键按生成时那条接口记；配置后来改了地址也不串
        var marker = ProviderConfig()
        marker.baseUrl = baseUrl
        marker.markThinkingUnsupported(model: model)
        let key = marker.thinkingUnsupportedModels?.first
        func apply(to config: inout ProviderConfig) {
            if let key, !(config.thinkingUnsupportedModels ?? []).contains(key) {
                config.thinkingUnsupportedModels =
                    (config.thinkingUnsupportedModels ?? []) + [key]
            }
            if config.model.lowercased() == model.lowercased() {
                config.thinkingEffort = nil
            }
        }
        if generationMode == .single {
            apply(to: &single)
        } else if let family {
            var p = providers[family] ?? ProviderConfig()
            apply(to: &p)
            providers[family] = p
        }
        persistAndPush()
    }
    var isConfigured: Bool { currentConfig.isConfigured && !currentModel.isEmpty }

    // MARK: - 生图（其它模型 extra.image，与真实版同一口径）

    /// 当前生图配置：单 API 优先单 API 的，多 API 先当前这家，
    /// 没填再找任意一家填了的（主人填在龙娘名下切哪家都能画）
    var imageOwner: (owner: String, config: ExtraModelConfig)? {
        func pick(_ owner: String, _ cfg: ProviderConfig) -> (String, ExtraModelConfig)? {
            guard let x = cfg.extra?.image, x.isConfigured else { return nil }
            return (owner, x)
        }
        if mode == .single, let hit = pick("single", single) { return hit }
        if mode == .multi, let hit = pick(selectedFamily.rawValue,
                                          providers[selectedFamily] ?? ProviderConfig()) {
            return hit
        }
        if let hit = pick("single", single) { return hit }
        for f in AIFamily.allCases {
            if let hit = pick(f.rawValue, providers[f] ?? ProviderConfig()) { return hit }
        }
        return nil
    }

    /// 实时读这把生图 API 的全部模型（provider=<owner>:x:image），
    /// 列表落回云端设置，下次打开直接显示全部不再只剩选中那一个
    func fetchImageModels() async {
        guard isLoggedIn, let hit = imageOwner else { return }
        guard let got = try? await cloud.detectModels(
            token: cloudToken, provider: "\(hit.owner):x:image",
            baseUrl: hit.config.baseUrl, apiKey: hit.config.apiKey),
              !got.models.isEmpty else { return }
        func apply(to cfg: inout ProviderConfig) {
            guard var x = cfg.extra?.image else { return }
            x.models = got.models
            if !got.ratios.isEmpty { x.ratios = got.ratios }
            if let r = got.ratio, r > 0 { x.ratio = r }
            if !got.group.isEmpty { x.ratioGroup = got.group }
            if !got.groupDescription.isEmpty { x.ratioGroupDescription = got.groupDescription }
            if cfg.extra == nil { cfg.extra = ExtraConfigs() }
            cfg.extra?.image = x
        }
        if hit.owner == "single" {
            apply(to: &single)
        } else if let f = AIFamily(rawValue: hit.owner) {
            var p = providers[f] ?? ProviderConfig()
            apply(to: &p)
            providers[f] = p
        }
        persistAndPush()
    }

    /// 点选作图模型设为当前/默认并保存同步
    func setImageModel(_ model: String) {
        guard let hit = imageOwner else { return }
        func apply(to cfg: inout ProviderConfig) {
            guard var x = cfg.extra?.image else { return }
            x.model = model
            if let r = x.ratio(for: model) { x.ratio = r }
            cfg.extra?.image = x
        }
        if hit.owner == "single" {
            apply(to: &single)
        } else if let f = AIFamily(rawValue: hit.owner) {
            var p = providers[f] ?? ProviderConfig()
            apply(to: &p)
            providers[f] = p
        }
        persistAndPush()
        showToast("生图模型：\(prettyModelText(model))")
    }

    /// 打开设置/选模型/API 页前先拉一次云端设置，后台刚填的
    /// 配置不用整页刷新也能读到（真实版 refreshSettingsFromCloud）
    func refreshSettingsFromCloud() {
        guard isLoggedIn, !cloudBusy else { return }
        Task { await syncNow(manual: false) }
    }

    var visibleConversations: [Conversation] {
        conversations.filter { !$0.isDeleted }.sorted { $0.updatedAt > $1.updatedAt }
    }
    /// 历史列表只显示聊过的对话（空对话不刷屏），当前空对话除外
    var historyConversations: [Conversation] {
        visibleConversations.filter { !$0.messages.isEmpty || $0.id == selectedConversationID }
    }
    /// 当前对话下标缓存：界面每批流式刷新要取多次 messages，
    /// 旧版每次 first(where:) 全表扫对话（选中失效时还要把全部
    /// 对话 filter+sort 一遍），纯浪费。下标命中且 id 对得上直接用。
    private var currentConversationIndex: Int? = nil
    var currentConversation: Conversation? {
        if let i = currentConversationIndex, conversations.indices.contains(i),
           conversations[i].id == selectedConversationID,
           !conversations[i].isDeleted {
            return conversations[i]
        }
        if let i = conversations.firstIndex(
            where: { $0.id == selectedConversationID && !$0.isDeleted }) {
            currentConversationIndex = i
            return conversations[i]
        }
        currentConversationIndex = nil
        return visibleConversations.first
    }
    // MARK: - 全部产物（专属产物页 + 顶栏角标 + 设置页计数同一口径）
    //
    // 收集要解析全部历史，绝不能在流式渲染里反复跑：用对话指纹缓存，
    // 指纹只看对话 id/更新时间/消息条数（流式生成中这三样不变，内容
    // 变长不触发重收集，生成结束 updatedAt 变化才刷新一次）。
    // 真正收集放后台线程（collectArtifacts 是纯函数），界面不卡。

    private var artifactsCache: [Artifact] = []
    private var artifactsCacheFingerprint: Int? = nil

    /// 对话指纹：任一段对话新增/删除/改名/新消息/同步合并都会变；
    /// 流式输出中途不变（updatedAt 只在生成结束时写）。
    /// 指纹缓存：ContentView body 每批流式刷新都会读它两次
    /// （产物角标 task id + 接手表失效键），以前每次把全部对话
    /// 重新哈希一遍。结构变化（发送/删除/改名/同步合并/生成
    /// 收尾）都走 persistAndPush 或 syncNow，在那里失效即可；
    /// 流式追加正文不改指纹输入，缓存全程命中。
    private var artifactsFingerprintCache: Int? = nil

    var artifactsFingerprint: Int {
        if let artifactsFingerprintCache { return artifactsFingerprintCache }
        var hasher = Hasher()
        for conv in conversations where !conv.isDeleted {
            hasher.combine(conv.id)
            hasher.combine(conv.updatedAt)
            hasher.combine(conv.messages.count)
        }
        let value = hasher.finalize()
        artifactsFingerprintCache = value
        return value
    }

    /// 产物列表（缓存新鲜直接返回；过期在后台线程重新收集）。
    /// 收集期间数据又变了就不写缓存，下次调用按新指纹再收。
    func artifacts(force: Bool = false) async -> [Artifact] {
        let fingerprint = artifactsFingerprint
        if !force, artifactsCacheFingerprint == fingerprint {
            return artifactsCache
        }
        let snapshot = conversations
        let collected = await Task.detached(priority: .userInitiated) {
            collectArtifacts(from: snapshot)
        }.value
        if artifactsFingerprint == fingerprint {
            artifactsCache = collected
            artifactsCacheFingerprint = fingerprint
        }
        return collected
    }

    /// 设置页「我的数据」产物数：与产物页同口径（回收站不算、
    /// 完全相同代码去重、媒体/文件链接也算）。缓存新鲜用缓存，
    /// 过期同步收集一次（设置页打开时调用，不在流式渲染路径上）。
    private var artifactCountRefreshing = false

    var artifactCount: Int {
        // 设置页读这个数时绝不同步解析全部历史（打开设置就卡一下）：
        // 缓存过期先返回旧数、后台收集完再通知界面刷新
        if artifactsCacheFingerprint != artifactsFingerprint,
           !artifactCountRefreshing {
            artifactCountRefreshing = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = await self.artifacts()
                self.artifactCountRefreshing = false
                self.objectWillChange.send()
            }
        }
        return artifactsCache.count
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
            single.ratio = single.ratio(for: model)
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
            p.ratio = p.ratio(for: model)
            providers[selectedFamily] = p
        }
        // 只更新当前空对话的模型记录；聊过的对话不改 family/模型归属
        if let id = currentConversation?.id,
           let i = conversations.firstIndex(where: { $0.id == id }),
           conversations[i].messages.isEmpty {
            conversations[i].model = model
        }
        // 切到已实证不支持调强度的模型、而强度还停在低/中/高：
        // 立刻切回默认并明确提示，不等发送时才发现没生效
        if currentThinkingEffort != nil, currentThinkingUnsupported {
            if mode == .single {
                single.thinkingEffort = nil
            } else {
                var p = providers[selectedFamily] ?? ProviderConfig()
                p.thinkingEffort = nil
                providers[selectedFamily] = p
            }
            showToast("当前模型不支持调整思考强度")
        } else {
            // 模型名立即显示（工具栏读 currentModel），再给个悬浮确认；
            // 倍率已知就一并报，高倍率明确警告，避免额度翻倍不知情
            if let r = currentConfig.ratio(for: model) {
                showToast("模型：\(prettyModelText(model)) · 倍率 \(ProviderConfig.ratioText(r))"
                          + (r >= 2 ? " · 注意额度消耗翻倍" : ""))
            } else {
                showToast("模型：\(prettyModelText(model)) · 倍率 未知")
            }
        }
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
            if let ratios = cfg.ratios, !ratios.isEmpty { current.ratios = ratios }
            if !cfg.ratioGroup.isEmpty { current.ratioGroup = cfg.ratioGroup }
            if let desc = cfg.ratioGroupDescription, !desc.isEmpty {
                current.ratioGroupDescription = desc
            }
            current.ratio = current.ratio(for: current.model)
            providers[family] = current
        } else {
            single.models = cfg.models
            if single.model.isEmpty { single.model = cfg.model }
            if let ratios = cfg.ratios, !ratios.isEmpty { single.ratios = ratios }
            if !cfg.ratioGroup.isEmpty { single.ratioGroup = cfg.ratioGroup }
            if let desc = cfg.ratioGroupDescription, !desc.isEmpty {
                single.ratioGroupDescription = desc
            }
            single.ratio = single.ratio(for: single.model)
        }
        persistLocal()
    }

    // MARK: - 配置保存 / 检测模型

    func saveProvider(_ family: AIFamily, config: ProviderConfig) {
        var config = config
        // 编辑期间刚实证的不支持标记不能被旧草稿覆盖掉
        config.thinkingUnsupportedModels = Array(Set(
            (config.thinkingUnsupportedModels ?? [])
                + (providers[family]?.thinkingUnsupportedModels ?? [])))
        if config.extra == nil { config.extra = providers[family]?.extra }
        providers[family] = config
        KeychainStore.save(config.apiKey, account: "api-key-\(family.rawValue)")
        persistAndPush()
    }

    func saveSingle(_ config: ProviderConfig) {
        var config = config
        config.thinkingUnsupportedModels = Array(Set(
            (config.thinkingUnsupportedModels ?? [])
                + (single.thinkingUnsupportedModels ?? [])))
        if config.extra == nil { config.extra = single.extra }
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
            // 登录了就先走后台 api/me/models：一次拿到模型列表 +
            // 中转站实时倍率（不耗对话额度）；后台读不到再直连
            // 中转站拉列表兜底，此时倍率未知、如实显示不编造
            var list: [String] = []
            var ratios: [String: Double]? = nil
            var group = ""
            var groupDescription = ""
            if isLoggedIn {
                do {
                    let got = try await cloud.detectModels(
                        token: cloudToken,
                        provider: family?.rawValue ?? "single",
                        baseUrl: config.baseUrl, apiKey: config.apiKey)
                    if !got.models.isEmpty {
                        list = got.models
                        ratios = got.ratios.isEmpty ? nil : got.ratios
                        // 单值 ratio 兜底当前模型倍率，不丢弃
                        if let r = got.ratio, r > 0, !config.model.isEmpty {
                            var table = ratios ?? [:]
                            if table[config.model] == nil { table[config.model] = r }
                            ratios = table
                        }
                        group = got.group
                        groupDescription = got.groupDescription
                    }
                } catch {
                    list = []
                }
            }
            if list.isEmpty {
                list = try await client.listModels(base: config.baseUrl, key: config.apiKey)
                // 直连兜底读不到倍率：保留已读到的旧倍率/分组/描述，
                // 不清掉（真实版查询失败保留旧值只改状态文案）
                ratios = config.ratios
                group = config.ratioGroup
                groupDescription = config.ratioGroupDescription ?? ""
            }
            var cfg = config
            cfg.models = list
            cfg.ratios = ratios
            cfg.ratioGroup = group
            cfg.ratioGroupDescription = groupDescription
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
            cfg.ratio = cfg.ratio(for: cfg.model)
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

        // 生图意图：直接说画什么图就调用设为默认的生图模型；
        // 带网页/动画/代码的是做交付，不误走生图（与真实版同口径）
        let imgIntent = trimmed.range(
            of: "(画|生图|生成|做|来)[^，。]{0,8}(图|图片|图像|壁纸|海报|头像|插画)",
            options: .regularExpression) != nil
            && trimmed.range(of: "网页|动画|代码|html|svg|图表|流程图|思维导图",
                             options: [.regularExpression, .caseInsensitive]) == nil
        if imgIntent {
            guard let hit = imageOwner else {
                showToast("还没填生图模型，去网页后台对应 AI 的「其它模型 · 生图模型」填好再画")
                return
            }
            guard isLoggedIn else {
                showToast("生图要先登录云端账号哦")
                return
            }
            isSending = true
            sendTask = Task { await generateImage(convID: convID, prompt: trimmed, hit: hit) }
            return
        }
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
        // generatingID/generationStartedAt 留给 generate 收尾清：
        // 已用时先无缝变成这条回复的总耗时，不闪没
        persistAndPush()
    }

    private func generateImage(convID: String, prompt: String,
                               hit: (owner: String, config: ExtraModelConfig)) async {
        let family = selectedFamily
        let msg = ChatMessage(role: .assistant, content: "", partial: true,
                              family: family, model: hit.config.model,
                              thinkingEffort: nil, thinkingEffortRecorded: true)
        let assistantID = msg.id
        if let i = conversations.firstIndex(where: { $0.id == convID }) {
            conversations[i].messages.append(msg)
        }
        generatingID = assistantID
        let startedAt = Date()
        generationStartedAt = startedAt
        defer {
            isSending = false
            generatingID = nil
            generationStartedAt = nil
            persistAndPush()
        }
        do {
            let got = try await cloud.generateImage(
                token: cloudToken,
                provider: mode == .single ? "single" : family.rawValue,
                prompt: prompt)
            if let i = conversations.firstIndex(where: { $0.id == convID }),
               let j = conversations[i].messages.firstIndex(where: { $0.id == assistantID }) {
                conversations[i].messages[j].content =
                    "![\(String(prompt.prefix(60)))](\(got.url))"
                conversations[i].messages[j].partial = false
                if !got.model.isEmpty { conversations[i].messages[j].model = got.model }
                conversations[i].messages[j].durationSeconds =
                    (Date().timeIntervalSince(startedAt) * 10).rounded() / 10
                conversations[i].messages[j].actualCost = got.actualCost
                conversations[i].messages[j].balanceAfter = got.balanceAfter
                conversations[i].messages[j].costRecorded = true
                conversations[i].updatedAt = nowMs()
            }
        } catch {
            if let i = conversations.firstIndex(where: { $0.id == convID }),
               let j = conversations[i].messages.firstIndex(where: { $0.id == assistantID }) {
                conversations[i].messages[j].content = "生图失败：\(error.localizedDescription)"
                conversations[i].messages[j].partial = false
                conversations[i].messages[j].durationSeconds =
                    (Date().timeIntervalSince(startedAt) * 10).rounded() / 10
            }
        }
    }

    private func generate(convID: String, continuing: String?) async {
        defer {
            isSending = false
            generatingID = nil
            generationStartedAt = nil
            persistAndPush()
        }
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
            // 思考强度生成一开始就记进消息，气泡从第一帧就显示实际档位，
            // 不先闪一下「未记录」；不支持降级时后面会改记为默认
            let msg = ChatMessage(role: .assistant, content: "", partial: true,
                                  family: family, model: model,
                                  thinkingEffort: cfg.thinkingEffort,
                                  thinkingEffortRecorded: true)
            assistantID = msg.id
            if let i = conversations.firstIndex(where: { $0.id == convID }) {
                conversations[i].messages.append(msg)
            }
        }
        // 本轮实际思考强度：已实证不支持的模型不再带参数、直接按默认
        // 发送并明确提示（强度设置一并切回默认），不假装选的强度生效
        let generationMode = mode
        let effortBox = ThinkingEffortBox(cfg.thinkingEffort)
        if effortBox.value != nil, cfg.isThinkingUnsupported(model: model) {
            effortBox.value = nil
            markThinkingUnsupported(mode: generationMode, family: family,
                                    baseUrl: cfg.baseUrl, model: model)
            showToast("当前模型不支持调整思考强度，已按默认发送")
        }
        // 续写失败且一个字没新增时恢复原标注，不拿本轮尝试冒充已回复
        let priorMessage = conversations.first { $0.id == convID }?
            .messages.first { $0.id == assistantID }
        let priorContentCount = priorMessage?.content.count ?? 0
        // 实际强度定死写进这条消息随它保存同步，生成中气泡就明显显示；
        // 参数被拒降级时回调改记为默认，旧回复不被切换 AI/模型串改
        setMessageThinkingEffort(effortBox.value, convID: convID, msgID: assistantID)
        generatingID = assistantID
        // 计时从真正开始生成算（含自动续写各轮、思考等待），界面实时显示
        let startedAt = Date()
        generationStartedAt = startedAt

        // 回复前读中转站累计实扣/余额，结束后做差得本次真实扣费
        let usageBefore = await client.usageSnapshot(base: cfg.baseUrl, key: cfg.apiKey)
        var rounds = 0
        while rounds < 12 {
            rounds += 1
            let history = buildHistory(convID: convID, assistantID: assistantID, continuing: rounds > 1 || continuing != nil)
            do {
                let finish = try await client.streamChat(
                    base: cfg.baseUrl, key: cfg.apiKey, model: model, messages: history,
                    thinkingEffort: effortBox.value,
                    onThinkingUnsupported: { [weak self] in
                        // 接口明确拒绝思考参数：后续续写轮次也切回默认，
                        // 标记该模型不支持、气泡改记默认、明确提示主人
                        effortBox.value = nil
                        Task { @MainActor in
                            guard let self else { return }
                            self.setMessageThinkingEffort(nil, convID: convID, msgID: assistantID)
                            self.markThinkingUnsupported(mode: generationMode, family: family,
                                                         baseUrl: cfg.baseUrl, model: model)
                            self.showToast("当前模型不支持调整思考强度，已按默认继续")
                        }
                    }) { [weak self] delta in
                    // 只往线程安全缓冲里追加，不逐 token 建主线程任务
                    self?.appendDelta(delta, convID: convID, msgID: assistantID)
                }
                // delta 回调在 streamChat 返回前已同步全部送达，
                // 直接刷出缓冲即可（以前白等 120ms 才收尾）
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
                let content = messageContent(convID: convID, msgID: assistantID)
                if content.count == priorContentCount {
                    // 一个字都没新增（失败/停了）：恢复生成前的标注
                    setMessageThinkingEffort(priorMessage?.thinkingEffort,
                                             recorded: priorMessage?.thinkingEffortRecorded == true,
                                             convID: convID, msgID: assistantID)
                }
                if Task.isCancelled { break }
                if content.isEmpty {
                    setMessageContent("⚠️ \(error.localizedDescription)", convID: convID, msgID: assistantID)
                } else {
                    continueMessageID = assistantID    // 已生成一部分保留，可继续输出，不整段重跑
                }
                break
            }
        }
        // 总耗时固定写进这条消息（续写在原有耗时上累加；旧消息没有
        // 原耗时就只记本轮实测，不编造之前的）
        if let i = conversations.firstIndex(where: { $0.id == convID }),
           let j = conversations[i].messages.firstIndex(where: { $0.id == assistantID }) {
            let elapsed = Date().timeIntervalSince(startedAt)
            conversations[i].messages[j].durationSeconds =
                (conversations[i].messages[j].durationSeconds ?? 0) + elapsed
        }
        // 本次实扣：回复前后累计 actual_cost 做差（账单晚到短暂重试，
        // 等不到如实未知不报假 0）；续写在原扣费上累加
        var usageAfter: APIClient.UsageSnapshot? = nil
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 800_000_000) }
            usageAfter = await client.usageSnapshot(base: cfg.baseUrl, key: cfg.apiKey)
            if let b = usageBefore, let a = usageAfter,
               let ba = b.actual, let aa = a.actual,
               aa - ba > 1e-12 || (a.requests ?? 0) > (b.requests ?? 0) { break }
            if usageBefore == nil || usageAfter == nil { break }
        }
        if let i = conversations.firstIndex(where: { $0.id == convID }),
           let j = conversations[i].messages.firstIndex(where: { $0.id == assistantID }) {
            var roundCost: Double? = nil
            if let b = usageBefore, let a = usageAfter {
                if let ba = b.actual, let aa = a.actual,
                   aa - ba > 1e-12 || (a.requests ?? 0) > (b.requests ?? 0) {
                    roundCost = max(aa - ba, 0)
                } else if let bb = b.balance, let ab = a.balance, bb - ab > 1e-12 {
                    roundCost = bb - ab
                }
            }
            if let roundCost {
                conversations[i].messages[j].actualCost =
                    (conversations[i].messages[j].actualCost ?? 0) + roundCost
            } else if conversations[i].messages[j].actualCost == nil {
                conversations[i].messages[j].actualCost = nil
            }
            if let bal = usageAfter?.balance {
                conversations[i].messages[j].balanceAfter = bal
            }
            conversations[i].messages[j].costRecorded = true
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

    // 流式 delta 先进线程安全缓冲、与增量绑定合并刷界面：
    // 攒够 1024 字节立即刷，否则 80ms 合并一次。逐 token 不建
    // 主线程任务，刷新只动当前气泡（Equatable/增量缓存见
    // ContentView）。高刷锁 120Hz 不变——锁的是屏幕刷新率，
    // 不是要求文字每 16ms 强制整页重排一次。
    private nonisolated let deltaBuffer = StreamDeltaBuffer()

    private nonisolated func appendDelta(_ delta: String, convID: String, msgID: String) {
        // ChatStore 是 MainActor 类，但这个方法只碰线程安全缓冲，
        // 标 nonisolated 让接口回调线程直接追加、不排队等主线程。
        // 需要安排刷新/立即落批时才跳回主线程，且一批只跳一次。
        let result = deltaBuffer.append(delta, convID: convID, msgID: msgID)
        if let batch = result.flushNow {
            Task { @MainActor [weak self] in self?.applyDeltaBatch(batch) }
        }
        if let delayMs = result.scheduleDelayMs {
            Task { @MainActor [weak self] in
                if delayMs > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                }
                self?.flushPendingDelta()
            }
        }
    }

    /// 流式落批下标缓存：每批（最快 80ms）不再全表扫对话+消息找位置
    private var deltaIndexCache: (convID: String, msgID: String, i: Int, j: Int)? = nil
    private func applyDeltaBatch(_ batch: (convID: String, msgID: String, text: String)) {
        if let c = deltaIndexCache, c.convID == batch.convID, c.msgID == batch.msgID,
           conversations.indices.contains(c.i),
           conversations[c.i].id == batch.convID,
           conversations[c.i].messages.indices.contains(c.j),
           conversations[c.i].messages[c.j].id == batch.msgID {
            conversations[c.i].messages[c.j].content += batch.text
            return
        }
        guard let i = conversations.firstIndex(where: { $0.id == batch.convID }),
              let j = conversations[i].messages.firstIndex(where: { $0.id == batch.msgID })
        else { return }
        deltaIndexCache = (batch.convID, batch.msgID, i, j)
        conversations[i].messages[j].content += batch.text
    }

    private func flushPendingDelta() {
        guard let batch = deltaBuffer.drain() else { return }
        applyDeltaBatch(batch)
    }
    private func messageContent(convID: String, msgID: String) -> String {
        conversations.first { $0.id == convID }?.messages.first { $0.id == msgID }?.content ?? ""
    }
    private func setMessageContent(_ text: String, convID: String, msgID: String) {
        guard let i = conversations.firstIndex(where: { $0.id == convID }),
              let j = conversations[i].messages.firstIndex(where: { $0.id == msgID }) else { return }
        conversations[i].messages[j].content = text
    }
    /// 把实际思考强度写进这条消息（recorded=false 表示没生成、清掉标注）
    private func setMessageThinkingEffort(_ effort: ThinkingEffort?,
                                          recorded: Bool = true,
                                          convID: String, msgID: String) {
        guard let i = conversations.firstIndex(where: { $0.id == convID }),
              let j = conversations[i].messages.firstIndex(where: { $0.id == msgID }) else { return }
        conversations[i].messages[j].thinkingEffort = effort
        conversations[i].messages[j].thinkingEffortRecorded = recorded ? true : nil
    }
    private func setPartial(_ partial: Bool, convID: String, msgID: String) {
        guard let i = conversations.firstIndex(where: { $0.id == convID }),
              let j = conversations[i].messages.firstIndex(where: { $0.id == msgID }) else { return }
        conversations[i].messages[j].partial = partial
    }
    private func appendAssistant(_ text: String, to convID: String) {
        guard let i = conversations.firstIndex(where: { $0.id == convID }) else { return }
        // 这是 App 自己的提示、不是哪家 AI 的回复：不借当前 AI 的头像/名字，
        // 也不标思考强度
        conversations[i].messages.append(ChatMessage(
            role: .assistant, content: text, family: nil, model: nil,
            isSystemNotice: true))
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
        artifactsFingerprintCache = nil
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
        // 拼包（全部历史逐条建字典）+ JSON 序列化都不在主线程做：
        // 以前 historyPayload() 在主线程把全部对话/消息走一遍，
        // 历史越长发送/收尾那一下越卡。快照是值类型拷贝（COW，
        // 便宜），拼包与上传在后台任务里完成。
        let conversationsSnapshot = conversations
        let providersSnapshot = providers
        let singleSnapshot = single
        let modeSnapshot = mode
        let selectedSnapshot = selectedConversationID
        let purgedSnapshot = purged
        let token = cloudToken
        let cloudClient = cloud
        try await Task.detached(priority: .utility) {
            try await cloudClient.putData(
                token: token, kind: "settings",
                data: Self.settingsPayload(providers: providersSnapshot,
                                           single: singleSnapshot,
                                           mode: modeSnapshot))
            try await cloudClient.putData(
                token: token, kind: "history",
                data: Self.historyPayload(conversations: conversationsSnapshot,
                                          selectedConversationID: selectedSnapshot,
                                          purged: purgedSnapshot))
        }.value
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

    nonisolated private static func extraPayload(_ extra: ExtraConfigs?) -> [String: Any]? {
        guard let extra, !extra.isEmpty else { return nil }
        func one(_ x: ExtraModelConfig?) -> [String: Any]? {
            guard let x else { return nil }
            var d: [String: Any] = ["baseUrl": x.baseUrl, "apiKey": x.apiKey,
                                    "model": x.model, "models": x.models]
            if let r = x.ratio, r > 0 { d["ratio"] = r }
            if let ratios = x.ratios, !ratios.isEmpty { d["ratios"] = ratios }
            if !x.ratioGroup.isEmpty { d["ratioGroup"] = x.ratioGroup }
            if let desc = x.ratioGroupDescription, !desc.isEmpty {
                d["ratioGroupDescription"] = desc
            }
            return d
        }
        var out: [String: Any] = [:]
        if let d = one(extra.image) { out["image"] = d }
        if let d = one(extra.video) { out["video"] = d }
        if let d = one(extra.tts) { out["tts"] = d }
        if let d = one(extra.asr) { out["asr"] = d }
        return out.isEmpty ? nil : out
    }

    nonisolated private static func parseExtra(_ raw: Any?) -> ExtraConfigs? {
        guard let dict = raw as? [String: Any] else { return nil }
        func one(_ key: String) -> ExtraModelConfig? {
            guard let v = dict[key] as? [String: Any] else { return nil }
            var x = ExtraModelConfig()
            x.baseUrl = (v["baseUrl"] as? String) ?? ""
            x.apiKey = (v["apiKey"] as? String) ?? ""
            x.model = (v["model"] as? String) ?? (v["defaultModel"] as? String) ?? ""
            x.models = (v["models"] as? [String]) ?? []
            if let r = (v["ratio"] as? NSNumber)?.doubleValue, r > 0 { x.ratio = r }
            if let rawRatios = v["ratios"] as? [String: Any] {
                var ratios: [String: Double] = [:]
                for (k, val) in rawRatios {
                    if let d = (val as? NSNumber)?.doubleValue, d > 0 { ratios[k] = d }
                }
                if !ratios.isEmpty { x.ratios = ratios }
            }
            x.ratioGroup = (v["ratioGroup"] as? String) ?? ""
            x.ratioGroupDescription = v["ratioGroupDescription"] as? String
            return x
        }
        let extra = ExtraConfigs(image: one("image"), video: one("video"),
                                 tts: one("tts"), asr: one("asr"))
        return extra.isEmpty ? nil : extra
    }

    nonisolated private static func singlePayload(_ single: ProviderConfig) -> [String: Any] {
        var d: [String: Any] = ["baseUrl": single.baseUrl, "apiKey": single.apiKey,
                                "model": single.model, "models": single.models,
                                "thinkingEffort": single.thinkingEffort?.rawValue ?? "default",
                                "thinkingUnsupportedModels": single.thinkingUnsupportedModels ?? []]
        if let r = single.currentRatio { d["ratio"] = r; d["modelRatio"] = r }
        if let ratios = single.ratios, !ratios.isEmpty { d["ratios"] = ratios }
        if !single.ratioGroup.isEmpty { d["ratioGroup"] = single.ratioGroup }
        if let desc = single.ratioGroupDescription, !desc.isEmpty { d["ratioGroupDescription"] = desc }
        if let extra = extraPayload(single.extra) { d["extra"] = extra }
        return d
    }

    nonisolated private static func settingsPayload(
        providers: [AIFamily: ProviderConfig], single: ProviderConfig,
        mode: APIMode) -> [String: Any] {
        var provs: [String: Any] = [:]
        for f in AIFamily.allCases {
            let p = providers[f] ?? ProviderConfig()
            var d: [String: Any] = ["baseUrl": p.baseUrl, "apiKey": p.apiKey,
                                    "model": p.model, "defaultModel": p.model,
                                    "models": p.models,
                                    // 思考强度随设置同步；"default" 表示不指定，
                                    // 免得云端旧值在同步时把本地的「默认」顶回来
                                    "thinkingEffort": p.thinkingEffort?.rawValue ?? "default",
                                    // 不支持标记随设置同步，换设备也不用再试错一次
                                    "thinkingUnsupportedModels": p.thinkingUnsupportedModels ?? []]
            if let r = p.currentRatio { d["ratio"] = r; d["modelRatio"] = r }
            if let ratios = p.ratios, !ratios.isEmpty { d["ratios"] = ratios }
            if !p.ratioGroup.isEmpty { d["ratioGroup"] = p.ratioGroup }
            if let desc = p.ratioGroupDescription, !desc.isEmpty { d["ratioGroupDescription"] = desc }
            if let extra = extraPayload(p.extra) { d["extra"] = extra }
            provs[f.rawValue] = d
        }
        return ["version": 2, "mode": mode.rawValue, "providers": provs,
                "single": singlePayload(single)]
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
            // 云端有思考强度字段才覆盖（含 "default"=不指定）；
            // 旧云端数据没这个字段时保留本地选择，不清掉
            if v["thinkingEffort"] != nil {
                p.thinkingEffort = ThinkingEffort.fromStored(v["thinkingEffort"] as? String)
            }
            // 不支持标记本地与云端取并集，哪边实证过都不丢
            if let list = v["thinkingUnsupportedModels"] as? [String] {
                p.thinkingUnsupportedModels = Array(Set(
                    (p.thinkingUnsupportedModels ?? []) + list))
            }
            if let r = (v["ratio"] as? NSNumber)?.doubleValue { p.ratio = r }
            if let raw = v["ratios"] as? [String: Any] {
                var ratios: [String: Double] = [:]
                for (k, val) in raw {
                    if let d = (val as? NSNumber)?.doubleValue, d > 0 { ratios[k] = d }
                }
                if !ratios.isEmpty { p.ratios = ratios }
            }
            if let g = v["ratioGroup"] as? String { p.ratioGroup = g }
            if let desc = v["ratioGroupDescription"] as? String { p.ratioGroupDescription = desc }
            if let extra = Self.parseExtra(v["extra"]) { p.extra = extra }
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
            if s["thinkingEffort"] != nil {
                single.thinkingEffort = ThinkingEffort.fromStored(s["thinkingEffort"] as? String)
            }
            if let list = s["thinkingUnsupportedModels"] as? [String] {
                single.thinkingUnsupportedModels = Array(Set(
                    (single.thinkingUnsupportedModels ?? []) + list))
            }
            if let r = (s["ratio"] as? NSNumber)?.doubleValue { single.ratio = r }
            if let raw = s["ratios"] as? [String: Any] {
                var ratios: [String: Double] = [:]
                for (k, val) in raw {
                    if let d = (val as? NSNumber)?.doubleValue, d > 0 { ratios[k] = d }
                }
                if !ratios.isEmpty { single.ratios = ratios }
            }
            if let g = s["ratioGroup"] as? String { single.ratioGroup = g }
            if let desc = s["ratioGroupDescription"] as? String { single.ratioGroupDescription = desc }
            if let extra = Self.parseExtra(s["extra"]) { single.extra = extra }
        }
        if !modeChangedDuringSync {
            // 以云端 mode 为准：网页/后台切了单 API，iOS 同步不能翻回多 API
            if let m = dict["mode"] as? String, let parsed = APIMode(rawValue: m) {
                mode = parsed
            } else if anyConfigured {
                mode = .multi
            }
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

    nonisolated private static func historyPayload(
        conversations: [Conversation], selectedConversationID: String?,
        purged: [[String: Any]]) -> [String: Any] {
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
                        if let duration = m.durationSeconds { md["durationSeconds"] = duration }
                        if m.costRecorded == true {
                            md["costRecorded"] = true
                            if let c = m.actualCost { md["actualCost"] = c }
                            if let b = m.balanceAfter { md["balanceAfter"] = b }
                        }
                        // 实际思考强度随消息同步（"default"=默认）；
                        // 没记录过的旧消息不带字段，同步回来也不编造
                        if m.thinkingEffortRecorded == true {
                            md["thinkingEffort"] = m.thinkingEffort?.rawValue ?? "default"
                            md["thinkingEffortRecorded"] = true
                        }
                        if m.isSystemNotice == true { md["isSystemNotice"] = true }
                        return md
                    }
                ]
                if let titleFamily = c.titleFamily { d["titleFamily"] = titleFamily.rawValue }
                if let deleted = c.deletedAt { d["deletedAt"] = deleted }
                return d
            }
        return ["convs": convs, "activeId": selectedConversationID ?? "",
                "purged": purged,
                "updatedAt": Date().timeIntervalSince1970 * 1000]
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
                    model: model,
                    // 耗时云端有就用云端的，云端旧数据没有就保留本地实测的；
                    // 两边都没有就是 nil，界面不显示、不编造
                    durationSeconds: (m["durationSeconds"] as? NSNumber)?.doubleValue
                        ?? localMsg?.durationSeconds,
                    // 实际思考强度：云端有记录用云端的，云端旧数据没有
                    // 就保留本地记录；两边都没有就是没记录、不显示
                    thinkingEffort: (m["thinkingEffortRecorded"] as? Bool) == true
                        || m["thinkingEffort"] != nil
                        ? ThinkingEffort.fromStored(m["thinkingEffort"] as? String)
                        : localMsg?.thinkingEffort,
                    thinkingEffortRecorded: (m["thinkingEffortRecorded"] as? Bool) == true
                        || m["thinkingEffort"] != nil
                        ? true
                        : localMsg?.thinkingEffortRecorded,
                    actualCost: (m["actualCost"] as? NSNumber)?.doubleValue
                        ?? localMsg?.actualCost,
                    balanceAfter: (m["balanceAfter"] as? NSNumber)?.doubleValue
                        ?? localMsg?.balanceAfter,
                    costRecorded: (m["costRecorded"] as? Bool) == true
                        ? true : localMsg?.costRecorded,
                    isSystemNotice: (m["isSystemNotice"] as? Bool) == true
                        ? true : localMsg?.isSystemNotice)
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

    /// 落盘串行队列：全部历史 JSON 编码+写文件不在主线程做，
    /// 历史里有长代码时同步编码会让发送/切换那一下明显卡帧。
    /// 串行队列保证后写的覆盖先写的、顺序不乱。
    private let persistQueue = DispatchQueue(label: "llm-aggregator.persist",
                                             qos: .utility)

    private func persistLocal() {
        var provs: [String: ProviderConfig] = [:]
        for (f, p) in providers { var c = p; c.apiKey = ""; provs[f.rawValue] = c }
        var s = single; s.apiKey = ""
        let state = LocalState(conversations: conversations, selectedConversationID: selectedConversationID,
                               mode: mode, selectedFamily: selectedFamily, providers: provs, single: s)
        let url = storageURL
        persistQueue.async {
            if let data = try? JSONEncoder().encode(state) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private func persistAndPush() {
        artifactsFingerprintCache = nil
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
