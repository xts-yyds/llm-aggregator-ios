import SwiftUI
import UIKit

// MARK: - 八家 AI（外号为定版称呼，顺序与网页手机版一致）

enum AIFamily: String, CaseIterable, Codable, Identifiable {
    case claude, deepseek, gpt, gemini, glm, grok, kimi, qwen

    var id: String { rawValue }
    /// 头像素材：大肥鱼用桌宠 CrossPet 专用大头趴姿头像（草图定版，
    /// 与其他七家一样大头完整显示）；其余七家用各自立绘裁大头
    var assetName: String { rawValue }
    /// 背景氛围立绘素材：保留全身，大肥鱼不用大头头像冒充全身
    var backgroundAssetName: String {
        self == .deepseek ? "deepseek_full" : rawValue
    }

    /// 外号（大字）
    var nickname: String {
        switch self {
        case .claude: return "大小姐"
        case .deepseek: return "大肥鱼"
        case .gpt: return "龙娘"
        case .gemini: return "哈基米"
        case .glm: return "嘎啦嘛"
        case .grok: return "小G"
        case .kimi: return "月之暗面"
        case .qwen: return "千问大小姐"
        }
    }

    /// 原名（小字）
    var originalName: String {
        switch self {
        case .claude: return "Claude"
        case .deepseek: return "DeepSeek"
        case .gpt: return "GPT"
        case .gemini: return "Gemini"
        case .glm: return "GLM"
        case .grok: return "Grok"
        case .kimi: return "Kimi"
        case .qwen: return "Qwen"
        }
    }

    var tagline: String {
        switch self {
        case .claude: return "今天想聊点什么呀？"
        case .deepseek: return "大肥鱼来陪主人啦～"
        case .gpt: return "随时待命！"
        case .gemini: return "灵感闪闪发光✨"
        case .glm: return "嘎啦嘛醒啦…"
        case .grok: return "来点不一样的？"
        case .kimi: return "长文交给我吧"
        case .qwen: return "千问在此，请讲～"
        }
    }

    // MARK: 强调色（tint）：从各自头像自动采取，嘎啦嘛固定黑色
    //
    // 来源：scripts/sample_avatar_tints.py 对本地头像素材
    // （Assets.xcassets/<family>.imageset/<family>.png）采样：
    // 只取不透明像素，排除低饱和（白发/白裙/灰阴影，S<0.25）与近黑描边
    // （V<0.15），RGB 4bit 分桶、权重 sum(S·V²)，胜出桶加权平均为原始色；
    // 再保留色相、把 S 夹到 [0.42, 0.85]、V 夹到 [0.52, 0.85] 归一化为
    // 强调色，避免淡色看不见、深色和黑底糊在一起。换头像后重跑脚本即可。
    //
    //   大小姐 Claude    原始 #E67B4C -> tint #D97447（橙发）
    //   大肥鱼 DeepSeek  原始 #596799 -> tint #596799（蓝发）
    //   龙娘 GPT         原始 #A39AD2 -> tint #877AD2（银白发带出的薰衣草紫）
    //   哈基米 Gemini    原始 #8483DC -> tint #7F7ED9（紫发）
    //   嘎啦嘛 GLM       原始 #3A4469 -> tint #111111（主人指定固定黑色，不用采样色）
    //   小G Grok         原始 #FDD7AA -> tint #D9AF7E（金发）
    //   月之暗面 Kimi  原始 #353579 -> tint #3A3A85（深蓝裙）
    //   千问大小姐 Qwen  原始 #9AA4E9 -> tint #7E89D9（蓝紫发）
    //
    // secondary 为同色相深一档（S+0.08、V×0.80，脚本同出），只作渐变；
    // 嘎啦嘛 secondary 为深灰 #3A3A3C（黑→深灰渐变，白字可读）。

    /// 强调色 RGB 分量（脚本采样写入，勿手改臆测；改色先重跑采样脚本）
    var tintRGB: (red: Double, green: Double, blue: Double) {
        switch self {
        case .claude: return (red: Double(0xD9) / 255, green: Double(0x74) / 255, blue: Double(0x47) / 255)  // 大小姐 Claude #D97447
        case .deepseek: return (red: Double(0x59) / 255, green: Double(0x67) / 255, blue: Double(0x99) / 255)  // 大肥鱼 DeepSeek #596799
        case .gpt: return (red: Double(0x87) / 255, green: Double(0x7A) / 255, blue: Double(0xD2) / 255)  // 龙娘 GPT #877AD2
        case .gemini: return (red: Double(0x7F) / 255, green: Double(0x7E) / 255, blue: Double(0xD9) / 255)  // 哈基米 Gemini #7F7ED9
        case .glm: return (red: Double(0x11) / 255, green: Double(0x11) / 255, blue: Double(0x11) / 255)  // 嘎啦嘛 GLM #111111 固定黑色
        case .grok: return (red: Double(0xD9) / 255, green: Double(0xAF) / 255, blue: Double(0x7E) / 255)  // 小G Grok #D9AF7E
        case .kimi: return (red: Double(0x3A) / 255, green: Double(0x3A) / 255, blue: Double(0x85) / 255)  // 月之暗面 Kimi #3A3A85
        case .qwen: return (red: Double(0x7E) / 255, green: Double(0x89) / 255, blue: Double(0xD9) / 255)  // 千问大小姐 Qwen #7E89D9
        }
    }

    /// 次色 RGB 分量（同色相深一档，脚本同出）
    var secondaryRGB: (red: Double, green: Double, blue: Double) {
        switch self {
        case .claude: return (red: Double(0xAD) / 255, green: Double(0x53) / 255, blue: Double(0x2B) / 255)  // 大小姐 Claude #AD532B
        case .deepseek: return (red: Double(0x3D) / 255, green: Double(0x4B) / 255, blue: Double(0x7A) / 255)  // 大肥鱼 DeepSeek #3D4B7A
        case .gpt: return (red: Double(0x61) / 255, green: Double(0x54) / 255, blue: Double(0xA8) / 255)  // 龙娘 GPT #6154A8
        case .gemini: return (red: Double(0x58) / 255, green: Double(0x57) / 255, blue: Double(0xAD) / 255)  // 哈基米 Gemini #5857AD
        case .glm: return (red: Double(0x3A) / 255, green: Double(0x3A) / 255, blue: Double(0x3C) / 255)  // 嘎啦嘛 GLM #3A3A3C 深灰
        case .grok: return (red: Double(0xAD) / 255, green: Double(0x86) / 255, blue: Double(0x57) / 255)  // 小G Grok #AD8657
        case .kimi: return (red: Double(0x26) / 255, green: Double(0x26) / 255, blue: Double(0x6A) / 255)  // 月之暗面 Kimi #26266A
        case .qwen: return (red: Double(0x57) / 255, green: Double(0x62) / 255, blue: Double(0xAD) / 255)  // 千问大小姐 Qwen #5762AD
        }
    }

    /// 强调色本体：填充、渐变、头像底色用真色
    var tint: Color {
        Color(red: tintRGB.red, green: tintRGB.green, blue: tintRGB.blue)
    }

    /// 兼容旧调用名（填充/渐变处仍写 primary，值即强调色 tint）
    var primary: Color { tint }

    var secondary: Color {
        Color(red: secondaryRGB.red, green: secondaryRGB.green, blue: secondaryRGB.blue)
    }

    /// 前景可读版强调色：图标、文字、描边、系统 tint 用这个，保证深浅色都看得清。
    /// 浅色模式把过亮的 tint 压暗（相对亮度 ≤0.18，对白底对比度 ≥4.5）；
    /// 深色模式把过暗的 tint 提亮（亮度 ≥0.15）、过亮的压到 ≤0.30。
    /// 嘎啦嘛本体是黑色：浅色模式就是黑色，深色模式提亮为中性灰（仍是黑灰系），
    /// 不会出现黑底黑字/黑图标。色相不变，只调明暗。
    var readableTint: Color {
        let rgb = tintRGB
        return Color(UIColor { traits in
            var r = rgb.red, g = rgb.green, b = rgb.blue
            let dark = traits.userInterfaceStyle == .dark
            for _ in 0..<24 {
                let luminance = AIFamily.relativeLuminance(red: r, green: g, blue: b)
                if dark, luminance < 0.15 {
                    r += (1 - r) * 0.12; g += (1 - g) * 0.12; b += (1 - b) * 0.12
                } else if dark, luminance > 0.30 {
                    r *= 0.88; g *= 0.88; b *= 0.88
                } else if !dark, luminance > 0.18 {
                    r *= 0.88; g *= 0.88; b *= 0.88
                } else {
                    break
                }
            }
            return UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
        })
    }

    /// 压在 tint 填充上的文字色：亮 tint 用深字、暗 tint（含嘎啦嘛黑）用白字
    var onTint: Color {
        AIFamily.relativeLuminance(red: tintRGB.red, green: tintRGB.green, blue: tintRGB.blue) > 0.18
            ? Color.black.opacity(0.82)
            : Color.white
    }

    /// WCAG 相对亮度（sRGB 线性化）
    static func relativeLuminance(red: Double, green: Double, blue: Double) -> Double {
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// 只按模型名本身判断是哪一家（旧消息缺 family 时唯一的推断依据）。
    /// 绝不拿当前选中的 AI / 对话当前 family 来猜旧回复是谁说的。
    static func matching(modelID: String) -> AIFamily? {
        let m = modelID.lowercased()
        if m.contains("claude") || m.contains("anthropic") { return .claude }
        if m.contains("deepseek") { return .deepseek }
        if m.contains("gemini") { return .gemini }
        if m.contains("glm") || m.contains("zhipu") || m.contains("chatglm") { return .glm }
        if m.contains("grok") { return .grok }
        if m.contains("kimi") || m.contains("moonshot") { return .kimi }
        if m.contains("qwen") || m.contains("qwq") { return .qwen }
        if m.contains("gpt") || m.contains("chatgpt") || m.contains("openai")
            || m.hasPrefix("o1") || m.hasPrefix("o3") || m.hasPrefix("o4")
            || m.contains("/o1") || m.contains("/o3") || m.contains("/o4") { return .gpt }
        return nil
    }

    /// 解析云端/旧数据里存的身份字符串：rawValue、外号、原名、常见别名都认。
    /// 认不出来返回 nil（宁可显示通用 AI，也不猜成别家）。
    static func fromStored(_ raw: String?) -> AIFamily? {
        guard let raw else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if let f = AIFamily(rawValue: s.lowercased()) { return f }
        for f in AIFamily.allCases where s == f.nickname || s == f.originalName {
            return f
        }
        switch s.lowercased() {
        case "anthropic": return .claude
        case "openai", "chatgpt": return .gpt
        case "zhipu", "chatglm", "智谱": return .glm
        case "moonshot", "月之暗面": return .kimi
        case "qwen", "千问": return .qwen
        default: return nil
        }
    }
}

// MARK: - 主人（用户）气泡：固定彩虹色

/// 主人回复气泡固定彩虹渐变，不随当前 AI / 回复的 AI 变化。
/// 七色横向排满（红橙黄绿蓝靛紫），短气泡也能看到完整彩虹；
/// 色阶取中明度，配近黑文字在每一色上对比度都 ≥5.9，深浅色模式都可读。
enum UserBubble {
    /// 草图五色高饱和彩虹（#f43f5e→#f59e0b→#84cc16→#06b6d4→#8b5cf6），白字
    static let rainbow: [Color] = [
        Color(red: 244/255, green: 63/255, blue: 94/255),
        Color(red: 245/255, green: 158/255, blue: 11/255),
        Color(red: 132/255, green: 204/255, blue: 22/255),
        Color(red: 6/255, green: 182/255, blue: 212/255),
        Color(red: 139/255, green: 92/255, blue: 246/255),
    ]
    static let textColor = Color.white
}

// MARK: - 思考强度（每家单独保存；nil = 默认不指定，跟以前一样由模型自己定）
//
// 不是所有模型都能调：
//  - OpenAI 格式（/v1/chat/completions）：推理类模型认 reasoning_effort
//    （low/medium/high）；普通模型可能直接 400 拒绝这个参数。
//  - Anthropic 格式（/v1/messages）：支持 extended thinking 的模型认
//    thinking.budget_tokens；不支持的同样会 400。
// 接口没有能力查询、光看模型名也判断不准（中转站可能翻译/吞掉参数），
// 所以不支持只能靠实证：请求层只在「明确 400 参数错误且一个字都没生成」
// 时去掉该参数重发一次（见 APIClient.streamChat），绝不在已生成/超时/
// 限流时重发，不重复扣费；同时明确提示主人「当前模型不支持调整思考
// 强度」，并把这个接口+模型标记为不支持（随配置保存同步）。之后再
// 尝试切换强度直接提示并拦截，不静默不生效、不假装生效；这条回复的
// 气泡按实际用的强度标注（降级后是「思考 · 默认」）。

enum ThinkingEffort: String, CaseIterable, Codable, Identifiable {
    case low, medium, high

    var id: String { rawValue }
    var label: String {
        switch self {
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        }
    }
    /// Anthropic thinking budget（token 数，最低 1024；max_tokens 必须大于它）
    var anthropicBudgetTokens: Int {
        switch self {
        case .low: return 1024
        case .medium: return 4096
        case .high: return 16384
        }
    }
    /// 云端/旧数据里存的字符串解析：「default」/空/认不出来都当默认不指定
    static func fromStored(_ raw: String?) -> ThinkingEffort? {
        guard let raw else { return nil }
        return ThinkingEffort(rawValue: raw.trimmingCharacters(in: .whitespaces).lowercased())
    }
    /// 回复气泡上的强度标注文案（nil = 默认不指定）：「思考 · 高/中/低/默认」
    static func bubbleLabel(_ effort: ThinkingEffort?) -> String {
        "思考 · \(effort?.label ?? "默认")"
    }
}

// MARK: - 每家 API 配置

/// 其它模型（生图/视频/语音合成/语音识别，各自的 API，集合到每家 AI 名下；
/// 与网页后台 extra.{image,video,tts,asr} 同一份数据）
struct ExtraModelConfig: Codable, Equatable {
    var baseUrl: String = ""
    var apiKey: String = ""
    var model: String = ""
    var models: [String] = []
    var ratio: Double? = nil
    var ratios: [String: Double]? = nil
    var ratioGroup: String = ""
    var ratioGroupDescription: String? = nil
    var isConfigured: Bool {
        !baseUrl.trimmingCharacters(in: .whitespaces).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
            && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }
    func ratio(for model: String) -> Double? {
        if let r = ratios?[model], r > 0 { return r }
        if model == self.model, let r = ratio, r > 0 { return r }
        return nil
    }
}

struct ExtraConfigs: Codable, Equatable {
    var image: ExtraModelConfig? = nil
    var video: ExtraModelConfig? = nil
    var tts: ExtraModelConfig? = nil
    var asr: ExtraModelConfig? = nil
    var isEmpty: Bool { image == nil && video == nil && tts == nil && asr == nil }
}

struct ProviderConfig: Codable, Equatable {
    var baseUrl: String = ""
    var apiKey: String = ""
    var model: String = ""
    var ratio: Double? = nil
    var ratioGroup: String = ""
    /// 中转站分组填写的描述（group_description），直读倍率时一并读回；
    /// 可选字段，旧本地/云端数据没有就是空，界面不显示不编造
    var ratioGroupDescription: String? = nil
    /// 中转站实时查询到的每个模型倍率（模型原始 id -> 倍率）；
    /// 打开选模型/检测模型时经后台 api/me/models 实时读取，
    /// 查不到就是 nil/缺项，界面如实显示「倍率 未知」，不编造
    var ratios: [String: Double]? = nil
    var models: [String] = []
    /// 这家的思考强度（可选字段，旧本地/云端数据没有就是默认不指定）
    var thinkingEffort: ThinkingEffort? = nil
    /// 已实证不支持调整思考强度的「接口地址 + 模型」标记（接口明确
    /// 400 拒绝思考参数后记下；可选字段，旧数据没有就是还没标记过）。
    /// 按接口+模型记：同一模型换中转站可能又能调，不一棍子打死。
    var thinkingUnsupportedModels: [String]? = nil
    /// 其它模型（生图等各自 API）；可选字段，旧数据没有就是没填
    var extra: ExtraConfigs? = nil

    /// 不支持标记的键：接口地址归一化（去 /v1 等后缀、统一大小写）+ 模型名
    static func thinkingSupportKey(baseUrl: String, model: String) -> String {
        let base = (APIClient.normalizedBase(baseUrl)
            ?? baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)).lowercased()
        return base + "\n" + model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 这个模型在这条接口上是否已实证不支持调整思考强度
    func isThinkingUnsupported(model: String) -> Bool {
        guard !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let key = Self.thinkingSupportKey(baseUrl: baseUrl, model: model)
        return (thinkingUnsupportedModels ?? []).contains(key)
    }

    /// 记下这个模型在这条接口上不支持调整思考强度（重复记不重复加）
    mutating func markThinkingUnsupported(model: String) {
        guard !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let key = Self.thinkingSupportKey(baseUrl: baseUrl, model: model)
        var list = thinkingUnsupportedModels ?? []
        if !list.contains(key) { list.append(key) }
        thinkingUnsupportedModels = list
    }

    var isConfigured: Bool {
        !baseUrl.trimmingCharacters(in: .whitespaces).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
    }
    /// 某个模型的倍率：优先实时查询表，其次当前模型存量倍率
    func ratio(for model: String) -> Double? {
        if let r = ratios?[model], r > 0 { return r }
        if model == self.model, let r = ratio, r > 0 { return r }
        return nil
    }
    var currentRatio: Double? { ratio(for: model) }
    var ratioText: String { Self.ratioText(currentRatio) }
    static func ratioText(_ r: Double?) -> String {
        guard let r, r > 0 else { return "" }
        let s = String(format: "%.2f", r)
            .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\.$", with: "", options: .regularExpression)
        return s + "×"
    }
}

// MARK: - 对话 / 消息（字段与网页端云同步一致：id 字符串、毫秒时间戳、deletedAt 进后台回收站）

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant, system }
    var id: String = UUID().uuidString
    var role: Role
    var content: String
    var createdAt: Double = Date().timeIntervalSince1970 * 1000
    var partial: Bool = false
    /// 这条消息当时是哪家 AI 说的（身份随消息走、固定不变：谁回复显示谁的头像，
    /// 切换当前 AI/模型、同步合并、刷新、重开对话都不许把旧回复改标成别家）。
    /// 已有明确 family 时永远以它为准，不被当前选中 family / 对话 family 覆盖。
    var family: AIFamily? = nil
    /// 这条消息当时用的模型名（固定随消息走，旧数据为 nil）
    var model: String? = nil
    /// 这条回复实际生成耗时（秒，含自动续写各轮；续写时累加）。
    /// 旧历史没有这个数据就是 nil，界面不显示、绝不编造。
    var durationSeconds: Double? = nil
    /// 这条回复实际使用的思考强度（生成开始定死、随消息保存同步，
    /// 切换 AI/模型不串改旧回复；参数被拒降级后改记为 nil=默认）。
    /// nil 本身分不清「默认」和「旧历史没数据」，靠下面 recorded 区分。
    var thinkingEffort: ThinkingEffort? = nil
    /// 强度是否已记录：true 显示实际强度「思考 · 高/中/低/默认」；
    /// 旧历史为 nil 表示没记录，气泡标「思考 · 默认（未记录）」——
    /// 可见标注、但不编造实际强度冒充记录。
    var thinkingEffortRecorded: Bool? = nil
    /// 本次回复中转站真实扣费（美元）：回复前后 /v1/usage 累计
    /// actual_cost 做差，不是 token 估算。旧历史 nil 不显示；
    /// costRecorded=true 但 actualCost=nil 表示查过但中转站没给，如实未知。
    var actualCost: Double? = nil
    /// 回复后中转站余额（美元），读不到为 nil
    var balanceAfter: Double? = nil
    var costRecorded: Bool? = nil
    /// App 自己的提示（如未配置提醒），不是哪家 AI 的回复：
    /// 不借头像、也不标思考强度（可选字段，旧数据为 nil）
    var isSystemNotice: Bool? = nil

    /// 是不是 App 自己的提示：新数据认标记，旧数据认固定文案开头
    var isAppNotice: Bool {
        isSystemNotice == true
            || (family == nil && model == nil
                && content.hasPrefix("还没填接口地址"))
    }

    /// 气泡强度标注文案：每条 AI 回复都可见。已记录显示实际强度，
    /// 没记录过的旧回复显示「思考 · 默认（未记录）」，不编造。
    var thinkingEffortBubbleLabel: String? {
        thinkingEffortRecorded == true
            ? ThinkingEffort.bubbleLabel(thinkingEffort)
            : "思考 · 默认（未记录）"
    }

    /// 渲染/标注用的固定身份（谁回复显示谁，数据要真实）：
    /// 消息自己的 model 能认定哪家就以 model 为准——旧版错冻的
    /// family（如把龙娘的回复冻成大小姐）不能压过 model 证据；
    /// model 认定不了才看存的 family；两样都没有就为 nil
    /// （通用 AI 显示），绝不按当前选中 AI 猜。
    var resolvedFamily: AIFamily? {
        if let model, !model.isEmpty, let byModel = AIFamily.matching(modelID: model) {
            return byModel
        }
        return family
    }
}

struct Conversation: Identifiable, Codable, Equatable {
    var id: String = UUID().uuidString
    var title: String = "新对话"
    var model: String = ""
    var family: AIFamily = .claude
    var messages: [ChatMessage] = []
    var updatedAt: Double = Date().timeIntervalSince1970 * 1000
    var deletedAt: Double? = nil
    var manualTitle: Bool = false
    /// 标题/命名当时是哪家出的（固定不变；旧数据为 nil 时按第一句助手回复认定）。
    /// 之后切 AI、别家接手回复、同步合并都不许把标题标注改成别家。
    var titleFamily: AIFamily? = nil

    var isDeleted: Bool { (deletedAt ?? 0) > 0 }

    /// 第一条助手回复（对话的起源标注以它为准，不跟最后一句/当前选中走）
    var firstAssistant: ChatMessage? { messages.first { $0.role == .assistant } }
    var lastAssistant: ChatMessage? { messages.last { $0.role == .assistant } }

    /// 历史列表/标题旁的固定标注头像：命名那家 → 第一句回复那家；
    /// 还没人回复的空对话才用创建时那家；已回复但身份不明时为 nil（通用显示，不猜）。
    var labelFamily: AIFamily? {
        // 与真实版一致：认最后回复的那家，与点开后切换到的 AI 一致
        if let lastAssistant { return lastAssistant.resolvedFamily }
        if let titleFamily { return titleFamily }
        return messages.isEmpty ? family : nil
    }

    /// 历史列表固定标注的模型名：第一句回复当时用的模型，不跟最新模型/当前选中走。
    var labelModel: String? {
        if let lastAssistant {
            guard let m = lastAssistant.model, !m.isEmpty else { return nil }
            return m
        }
        return model.isEmpty ? nil : model
    }
    var lastPreview: String {
        // 只取开头一小段做预览：最后一句是长代码时，整份跑正则
        // 压空白会在历史列表滚动时反复烧全文，预览一行也用不上
        let t = String((messages.last?.content ?? "").prefix(240))
        return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - 显示小工具

// MARK: - 模型名美化排版（草图定版，只改显示层，保存/调用仍用原始 id）
// gemini-3-pro -> Gemini · 3 PRO；claude-opus-4.5 -> Claude · Opus 4.5；
// deepseek-v3.2 -> DeepSeek · V3.2；gpt-5.2-codex -> GPT · 5.2 Codex。
// 品牌渐变加粗 + 小圆点分隔 + 版本号加粗 + Pro/Flash 等档位氛围色小胶囊
// （渲染在 ContentView.ModelNameView）；纯文本版 prettyModelText 供
// 提示/历史/产物标注用。搜索仍按原始 id 匹配（并兼容美化名），不丢信息。

enum ModelNamePartKind { case brand, family, version, tag }
struct ModelNamePart: Equatable {
    let text: String
    let kind: ModelNamePartKind
}

func modelNameParts(_ model: String) -> [ModelNamePart] {
    let raw = model.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.isEmpty else { return [] }
    // 带厂商前缀的 id（如 anthropic/claude-opus-4.5）：显示取最后一段，
    // 原始 id 仍完整保留在保存/调用/搜索里
    let core = raw.split(separator: "/").last.map(String.init) ?? raw
    let brands = ["gemini": "Gemini", "claude": "Claude", "deepseek": "DeepSeek",
                  "gpt": "GPT", "glm": "GLM", "grok": "Grok", "kimi": "Kimi",
                  "qwen3": "Qwen3", "qwen": "Qwen", "moonshot": "Moonshot",
                  "chatgpt": "ChatGPT", "openai": "OpenAI", "anthropic": "Claude"]
    let tags: Set<String> = ["pro", "flash", "mini", "codex", "air", "thinking",
                             "max", "plus", "fast", "chat", "turbo", "lite",
                             "nano", "ultra", "preview", "latest"]
    func title(_ t: String) -> String {
        guard let first = t.first else { return t }
        return String(first).uppercased() + t.dropFirst()
    }
    // 连续纯数字段合并成点分版本（claude-opus-5-5 显示 Opus 5.5，
    // 不是截图里的 Opus 5 5）；原始 id 不变
    var tokens: [String] = []
    for rawToken in core.split(separator: "-").map(String.init) {
        if let last = tokens.last,
           last.allSatisfy({ $0.isNumber || $0 == "." }),
           rawToken.allSatisfy({ $0.isNumber }) {
            tokens[tokens.count - 1] = last + "." + rawToken
        } else {
            tokens.append(rawToken)
        }
    }
    return tokens.enumerated().map { index, token in
        let tok = String(token)
        let lower = tok.lowercased()
        if index == 0 {
            return ModelNamePart(text: brands[lower] ?? title(tok), kind: .brand)
        }
        if tags.contains(lower) {
            return ModelNamePart(text: title(lower), kind: .tag)
        }
        if lower == "vl" {
            return ModelNamePart(text: "VL", kind: .family)
        }
        let first = lower.first
        if first?.isNumber == true
            || ((first == "v" || first == "k" || first == "r" || first == "o")
                && lower.dropFirst().first?.isNumber == true) {
            var t = tok
            if let f = t.first, f.isLetter {
                t = String(f).uppercased() + t.dropFirst()
            }
            if t.hasSuffix("k") { t = String(t.dropLast()) + "K" }
            return ModelNamePart(text: t, kind: .version)
        }
        return ModelNamePart(text: title(tok), kind: .family)
    }
}

/// 美化纯文本：品牌 · 其余（档位首字母大写，如 Gemini · 3 Pro）
func prettyModelText(_ model: String) -> String {
    let parts = modelNameParts(model)
    guard let first = parts.first else { return model }
    guard parts.count > 1 else { return first.text }
    return first.text + " · " + parts.dropFirst().map(\.text).joined(separator: " ")
}

/// 模型名显示（美化排版纯文本版；旧的「- 换 .」写法已被草图定版取代）
func dispModel(_ model: String) -> String { prettyModelText(model) }

/// 适合做什么：按模型名特征标注，最多 3 个短标签，只写大方向不编参数
func modelUseTags(_ model: String) -> [String] {
    let s = model.lowercased()
    var t: [String] = []
    func add(_ xs: String...) {
        for x in xs where !t.contains(x) && t.count < 3 { t.append(x) }
    }
    func has(_ xs: String...) -> Bool { xs.contains { s.contains($0) } }
    if has("image", "imagen", "dall", "flux", "banana", "midjourney") {
        add("生图改图", "插画海报")
        if has("2.6", "3.0", "-3-") { add("新版作图") }
        else if has("2.5") { add("均衡作图") } else { add("经典作图") }
        return t
    }
    if has("codex", "coder", "-code", "code-") { add("编程主力", "工程任务") }
    if has("thinking", "reason", "deepseek-r", "-r1") { add("深度推理", "复杂问题") }
    if has("-vl", "vision", "omni") { add("看图识图", "多模态") }
    if has("flash", "-mini-", "-air", "fast", "lite", "haiku", "nano") || s.hasSuffix("-mini") { add("快速响应", "日常问答") }
    if has("sonnet") { add("均衡全能", "编程写作") }
    if has("opus", "fable", "-max", "ultra") { add("旗舰性能", "复杂创作") }
    if has("128k", "256k", "long", "kimi", "moonshot") { add("长文阅读", "长上下文") }
    if has("claude") { add("编程写作", "长文处理") }
    else if has("gpt", "codex") { add("综合推理", "编程") }
    else if has("gemini") { add("多模态", "长上下文") }
    else if has("deepseek") { add("编程", "推理") }
    else if has("glm") { add("中文理解", "编程") }
    else if has("grok") { add("快速问答", "创意写作") }
    else if has("qwen") { add("中文写作", "综合问答") }
    if t.isEmpty { add("综合问答", "日常使用") }
    return t
}

/// 搜索匹配：原始 id、美化名与适合标签都认
func modelMatchesSearch(_ model: String, query: String) -> Bool {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if q.isEmpty { return true }
    return model.localizedCaseInsensitiveContains(q)
        || prettyModelText(model).localizedCaseInsensitiveContains(q)
        || modelUseTags(model).joined(separator: " ").contains(q)
}

/// 文件大小显示（草图同口径）：B / KB / MB / GB
func fmtFileSize(_ bytes: Int) -> String {
    guard bytes > 0 else { return "" }
    if bytes < 1024 { return "\(bytes) B" }
    if bytes < 1024 * 1024 {
        let kb = Double(bytes) / 1024
        return (kb >= 100 ? String(format: "%.0f", kb)
                : String(format: "%.1f", kb).replacingOccurrences(of: ".0", with: "")) + " KB"
    }
    if bytes < 1024 * 1024 * 1024 {
        return String(format: "%.1f", Double(bytes) / 1024 / 1024)
            .replacingOccurrences(of: ".0", with: "") + " MB"
    }
    return String(format: "%.2f", Double(bytes) / 1024 / 1024 / 1024) + " GB"
}

/// 回复耗时显示（草图芯片口径）：一位小数 + s（如 3.2s），
/// 超过一分钟显示分秒（如 1分23秒）不丢信息
func dispDuration(_ seconds: Double) -> String {
    let s = max(0, seconds)
    if s < 60 { return String(format: "%.1fs", s) }
    let total = Int(s.rounded())
    return "\(total / 60)分\(total % 60)秒"
}

/// 对话名按第一句话自动精简：去掉寒暄/客套前缀、链接、代码块，整句完整作标题不截断
func autoTitle(from text: String) -> String {
    var s = text
    s = s.replacingOccurrences(of: "```[\\s\\S]*?```", with: " ", options: .regularExpression)
    s = s.replacingOccurrences(of: "https?://\\S+", with: " ", options: .regularExpression)
    s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let prefixes = ["请帮我", "帮我", "麻烦你", "麻烦", "请你", "请", "能不能", "可以帮我", "你好", "您好", "hi", "hello"]
    var changed = true
    while changed {
        changed = false
        for p in prefixes where s.lowercased().hasPrefix(p) {
            s = String(s.dropFirst(p.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ，,。:：、"))
            changed = true
        }
    }
    return s.isEmpty ? "新对话" : s
}

/// 代码顶栏交付命名：优先取代码里的 <title> / 一级标题，否则语言交付。
/// 只扫开头一段：标题都在文件头，流式每帧全文正则扫长代码纯烧帧率。
func deliveryTitle(lang: String, code: String) -> String {
    let head = String(code.prefix(6000))
    if let r = head.range(of: "<title>([^<]+)</title>", options: [.regularExpression, .caseInsensitive]) {
        let t = String(head[r]).replacingOccurrences(of: "</?title>", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        if !t.isEmpty { return t + " · 网页交付" }
    }
    for line in head.split(separator: "\n").prefix(30) {
        let l = line.trimmingCharacters(in: .whitespaces)
        if l.hasPrefix("# ") { return String(l.dropFirst(2)) + " · 交付" }
    }
    let name = lang.isEmpty ? "代码" : lang
    return name + " · 交付"
}


// MARK: - 富内容分段解析（正文 / 代码交付）
// 旧版简单按 "```" 切分，遇到这些真实情况第一份交付就会看不到或变成裸文字：
//  - 续写拼接时模型重启一遍 ```html 围栏，拼接后后半段被切成正文段；
//  - 第一份 HTML 已写完（</html>）却没闭合围栏，紧接着第二份 ```html，
//    旧逻辑把第二份吞进第一份，第一份整卡不显示、只剩一个空对话框；
//  - 围栏未闭合（撞上限/断线）、四反引号围栏、``` html 带空格、~~~ 围栏、
//    CRLF 行尾、引用式 > ```html；
//  - 模型直接交付裸 HTML 文档、根本没写围栏。
// 这里按行走状态机统一修复，旧历史消息重新渲染时也能看到代码，
// 多份交付逐份出卡，第一份和第二份一样显示。

enum RichSegment: Equatable {
    case text(String)
    case code(lang: String, code: String)
}

/// 识别一行是不是围栏：返回 (围栏字符, 个数, 后面的信息串)；不是围栏返回 nil。
/// 允许最多 3 个前导空格和引用前缀 "> "；信息串里不能再含围栏字符本身
/// （行内代码不是围栏）。
private func fenceInfo(_ line: String) -> (marker: Character, count: Int, info: String)? {
    var s = Substring(line)
    if s.hasPrefix(">") {
        s = s.dropFirst()
        if s.first == " " { s = s.dropFirst() }
    }
    var spaces = 0
    while s.first == " ", spaces < 4 { s = s.dropFirst(); spaces += 1 }
    guard spaces <= 3, let marker = s.first, marker == "`" || marker == "~" else { return nil }
    var count = 0
    while s.first == marker { s = s.dropFirst(); count += 1 }
    guard count >= 3 else { return nil }
    let info = String(s).trimmingCharacters(in: .whitespacesAndNewlines)
    if info.contains(marker) { return nil }
    return (marker, count, info)
}

/// 从围栏信息串里取语言名：```html / ``` html / ```HTML title=x 都取 html
private func fenceLang(_ info: String) -> String {
    let first = info.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
    return first.trimmingCharacters(in: CharacterSet(charactersIn: "{}.,")).lowercased()
}

func parseRichSegments(_ text: String) -> [RichSegment] {
    let lines = text.components(separatedBy: "\n")
    var segments: [RichSegment] = []
    var textLines: [String] = []
    var codeLines: [String]? = nil
    var codeLang = ""
    var codeMarker: Character = "`"
    var codeFenceCount = 3
    var implicitHTML = false

    func flushText() {
        let joined = textLines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !joined.isEmpty { segments.append(.text(joined)) }
        textLines = []
    }
    func flushCode() {
        guard let lines = codeLines else { return }
        // 去掉首尾空行，但代码本体哪怕只有一行也保留；全空也保留成代码段，
        // 界面会显示占位而不是整段消失。
        var body = lines
        while body.first?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true { body.removeFirst() }
        while body.last?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true { body.removeLast() }
        segments.append(.code(lang: codeLang, code: body.joined(separator: "\n")))
        codeLines = nil
        codeLang = ""
        implicitHTML = false
    }
    func startCode(marker: Character, count: Int, lang: String) {
        codeLines = []
        codeMarker = marker
        codeFenceCount = count
        codeLang = lang
        implicitHTML = false
    }

    for line in lines {
        if codeLines != nil {
            if let fence = fenceInfo(line), fence.marker == codeMarker {
                if implicitHTML {
                    // 裸 HTML 里的围栏行是代码内容本身，保留不丢
                    codeLines?.append(line)
                    continue
                }
                if fence.info.isEmpty {
                    // 闭合围栏个数要 >= 开头：````html 里出现的 ``` 是内容不是闭合
                    if fence.count >= codeFenceCount {
                        flushCode()
                    } else {
                        codeLines?.append(line)
                    }
                    continue
                }
                if fence.count < codeFenceCount {
                    codeLines?.append(line)   // 内嵌的短围栏示例，保留
                    continue
                }
                // 代码段里又出现带语言的围栏，两种情况：
                // 1) 本份 HTML 已经写完（有 </html>）→ 这是下一份交付的开头，
                //    先把第一份出卡，再开第二份，两份都显示；
                // 2) 还没写完 → 续写拼接时模型重启了围栏，丢掉这行、
                //    继续当同一份代码，别把后半段切成正文。
                let finishedHTML = (codeLines ?? []).contains {
                    $0.range(of: "</html>", options: .caseInsensitive) != nil
                }
                if finishedHTML {
                    flushCode()
                    startCode(marker: fence.marker, count: fence.count,
                              lang: fenceLang(fence.info))
                } else if codeLang.isEmpty {
                    codeLang = fenceLang(fence.info)
                }
                continue
            }
            codeLines?.append(line)
            if implicitHTML,
               line.range(of: "</html>", options: .caseInsensitive) != nil {
                flushCode()
            }
            continue
        }
        // 不在代码段里
        if let fence = fenceInfo(line) {
            flushText()
            startCode(marker: fence.marker, count: fence.count, lang: fenceLang(fence.info))
            continue
        }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("<!doctype html") || trimmed.hasPrefix("<html") {
            // 裸 HTML 文档交付（没写围栏）也当代码交付卡显示
            flushText()
            codeLines = [line]
            codeLang = "html"
            codeMarker = "`"
            codeFenceCount = 3
            implicitHTML = true
            if trimmed.contains("</html>") { flushCode() }
            continue
        }
        textLines.append(line)
    }
    flushCode()   // 未闭合围栏：剩下的也照样是代码段，不消失
    flushText()
    return segments.isEmpty ? [.text(text)] : segments
}

/// 回复结尾是不是还卡在未闭合的代码围栏里（决定要不要自动续写）。
/// 按分段解析同一套状态机判定，不再数 "```" 个数奇偶——
/// 四反引号、~~~、续写重启围栏、正文里的行内 ``` 都不会误判，
/// 第一份交付完整、第二份未闭合时也能正确续写第二份。
func hasUnclosedCodeFence(_ text: String) -> Bool {
    var inCode = false
    var marker: Character = "`"
    var fenceCount = 3
    var implicitHTML = false
    var sawHTMLClose = false
    for line in text.components(separatedBy: "\n") {
        if inCode {
            if implicitHTML {
                if line.range(of: "</html>", options: .caseInsensitive) != nil {
                    inCode = false
                    implicitHTML = false
                }
                continue
            }
            if line.range(of: "</html>", options: .caseInsensitive) != nil {
                sawHTMLClose = true
            }
            if let fence = fenceInfo(line), fence.marker == marker, fence.count >= fenceCount {
                if fence.info.isEmpty {
                    inCode = false
                    sawHTMLClose = false
                } else if sawHTMLClose {
                    // 第一份已写完、第二份刚开头：仍在代码段里，
                    // 以第二份的围栏为准继续判定
                    marker = fence.marker
                    fenceCount = fence.count
                    sawHTMLClose = false
                }
                // 否则是续写重启围栏：仍是同一份未闭合代码
            }
            continue
        }
        if let fence = fenceInfo(line) {
            inCode = true
            marker = fence.marker
            fenceCount = fence.count
            implicitHTML = false
            sawHTMLClose = false
            continue
        }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("<!doctype html") || trimmed.hasPrefix("<html") {
            if !trimmed.contains("</html>") {
                inCode = true
                implicitHTML = true
            }
        }
    }
    return inCode
}

// MARK: - 全部产物（专属产物页数据，与网页后台 ai.vivo50.vip 产物页同一口径）
//
// 来源：本地 + 云同步合并后的全部历史对话（store.conversations 本就是
// 两边合并的结果），只收 AI 回复里的交付物——代码/HTML 代码块、图片、
// 视频、音频、文件链接；主人自己发的消息不算交付。回收站对话
// （deletedAt 已标记）整段不算，和后台产物页一致。
// 完全相同的代码只留一份（代码字符串逐字相同才去重，差一个字都算
// 两份），同一个媒体/文件链接也只留一份；保留最新那次交付的卡，
// 交付者外号 + 模型按那条消息自己的固定身份标注（resolvedFamily /
// model），切换当前 AI、同步合并都不改标，身份不明显示通用 AI 不猜。

enum ArtifactKind: String, CaseIterable, Identifiable {
    case html, image, video, audio, code, file

    var id: String { rawValue }
    var label: String {
        switch self {
        case .html: return "HTML 网页"
        case .image: return "图片"
        case .video: return "视频"
        case .audio: return "音频"
        case .code: return "代码"
        case .file: return "文件"
        }
    }
    var systemImage: String {
        switch self {
        case .html: return "globe"
        case .image: return "photo"
        case .video: return "film"
        case .audio: return "music.note"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .file: return "shippingbox"
        }
    }
}

struct Artifact: Identifiable, Equatable {
    var id: String
    var kind: ArtifactKind
    /// 标题完整显示不截断：代码/HTML 用交付命名（<title>/一级标题），
    /// 媒体/文件用文件名
    var title: String
    /// 代码语言（媒体/文件为扩展名，可能为空）
    var lang: String = ""
    /// 代码/HTML 本体（链接类产物为 nil）
    var code: String? = nil
    /// 图片/视频/音频/文件/网页链接（代码块产物为 nil）
    var url: URL? = nil
    /// 交付者固定身份（谁交付显示谁；身份不明为 nil 显示通用 AI）
    var family: AIFamily? = nil
    /// 交付当时用的模型名（旧数据为 nil 就不显示，不编造）
    var model: String? = nil
    /// 出自哪段对话（卡上标明，方便找回上下文）
    var conversationTitle: String = ""
    /// 交付时间（毫秒时间戳，与消息 createdAt 一致）
    var createdAt: Double = 0

    /// 行数/字符数：收集时在后台算一次存这里，卡片构造直接读，
    /// 不在列表重绘时反复扫整份代码（charCount 逐字计数最贵）
    var cachedLineCount: Int = 0
    var cachedCharCount: Int = 0
    /// 代码/HTML 本体字节数（收集时算好）；链接类为 0，
    /// 界面用 HEAD 实时查 Content-Length，查不到不显示、不编造
    var byteCount: Int = 0
    /// 交付者标注：外号 + 模型（模型显示时 - 换 .，与气泡一致）
    var delivererText: String {
        let name = family?.nickname ?? "AI"
        if let model, !model.isEmpty { return "\(name) · \(dispModel(model))" }
        return name
    }
}

/// 正文里的链接提取（与气泡内 MediaRow 同一口径，再去掉句尾标点；
/// 中文标点不进链接——「…/a.mp3，文件」里的逗号后文字不能被吞成 URL）
private let artifactURLRegex = try? NSRegularExpression(
    pattern: "https?://[^\\s)\"'<>，。；：、！？）】》」』…]+")

private func artifactURLs(in text: String) -> [URL] {
    guard text.contains("http"), let regex = artifactURLRegex else { return [] }
    let range = NSRange(text.startIndex..., in: text)
    let trailing = CharacterSet(charactersIn: "，。；：、,.!?;:）】》」』…")
    return regex.matches(in: text, range: range).compactMap { match in
        guard let r = Range(match.range, in: text) else { return nil }
        var s = String(text[r])
        while let last = s.unicodeScalars.last, trailing.contains(last) {
            s.removeLast()
        }
        return URL(string: s)
    }
}

/// 按扩展名给链接产物分类（与气泡内媒体分类一致，另补 heic/flac）
private func artifactKind(for url: URL) -> ArtifactKind {
    switch url.pathExtension.lowercased() {
    case "png", "jpg", "jpeg", "webp", "gif", "bmp", "heic", "avif": return .image
    case "mp4", "mov", "m4v", "webm": return .video
    case "mp3", "wav", "m4a", "aac", "ogg", "flac": return .audio
    case "html", "htm": return .html
    default: return .file
    }
}

private func artifactFileTitle(for url: URL, kind: ArtifactKind) -> String {
    let name = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
    if !name.isEmpty, name != "/" { return name }
    switch kind {
    case .image: return "图片"
    case .video: return "视频"
    case .audio: return "音频"
    case .html: return "网页"
    default: return "文件"
    }
}

/// 从全部对话收集产物：回收站不算、只收 AI 交付、最新在前、
/// 完全相同代码/同一链接去重（保留最新那次交付的卡）。
/// 纯函数不碰界面状态，调用方放后台线程跑，不卡流式滚动。
func collectArtifacts(from conversations: [Conversation]) -> [Artifact] {
    var collected: [Artifact] = []
    let visible = conversations
        .filter { !$0.isDeleted }
        .sorted { $0.updatedAt > $1.updatedAt }
    for conv in visible {
        for message in conv.messages.reversed() where message.role == .assistant {
            let segments = parseRichSegments(message.content)
            for (index, segment) in segments.enumerated() {
                switch segment {
                case .code(let lang, let code):
                    // 空代码块是还没生成完的占位，不是交付，不进产物页
                    guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    else { continue }
                    let head = code.prefix(2048).lowercased()
                    let isHTML = ["html", "htm"].contains(lang.lowercased())
                        || head.contains("<html")
                        || head.contains("<!doctype html")
                    collected.append(Artifact(
                        id: "\(conv.id)|\(message.id)|\(index)",
                        kind: isHTML ? .html : .code,
                        title: deliveryTitle(lang: lang, code: code),
                        lang: lang,
                        code: code,
                        family: message.resolvedFamily,
                        model: message.model,
                        conversationTitle: conv.title,
                        createdAt: message.createdAt,
                        cachedLineCount: code.isEmpty ? 0
                            : code.utf8.lazy.filter { $0 == 10 }.count + 1,
                        cachedCharCount: code.count,
                        byteCount: code.utf8.count))
                case .text(let text):
                    for (urlIndex, url) in artifactURLs(in: text).enumerated() {
                        let kind = artifactKind(for: url)
                        collected.append(Artifact(
                            id: "\(conv.id)|\(message.id)|\(index)-\(urlIndex)",
                            kind: kind,
                            title: artifactFileTitle(for: url, kind: kind),
                            lang: url.pathExtension.lowercased(),
                            url: url,
                            family: message.resolvedFamily,
                            model: message.model,
                            conversationTitle: conv.title,
                            createdAt: message.createdAt))
                    }
                }
            }
        }
    }
    // 最新交付在前；同一条消息里的多份交付保持原顺序（第一份在前）。
    // Swift sorted 是稳定排序，createdAt 相同不打乱收集顺序。
    let newestFirst = collected.sorted { $0.createdAt > $1.createdAt }
    var seen = Set<String>()
    var result: [Artifact] = []
    for artifact in newestFirst {
        let key: String
        if let code = artifact.code {
            key = "code\n" + code
        } else if let url = artifact.url {
            key = "url\n" + url.absoluteString
        } else {
            key = artifact.id
        }
        if seen.insert(key).inserted {
            result.append(artifact)
        }
    }
    return result
}
