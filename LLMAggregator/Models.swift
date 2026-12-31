import SwiftUI

enum AIFamily: String, CaseIterable, Codable, Identifiable {
    case claude, deepseek, gemini, glm, gpt, grok, kimi, qwen

    var id: String { rawValue }
    var assetName: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .deepseek: return "DeepSeek 大肥鱼"
        case .gemini: return "Gemini"
        case .glm: return "GLM 嘎啦嘛"
        case .gpt: return "GPT"
        case .grok: return "Grok"
        case .kimi: return "Kimi"
        case .qwen: return "千问"
        }
    }

    var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .deepseek: return "大肥鱼"
        case .gemini: return "Gemini"
        case .glm: return "嘎啦嘛"
        case .gpt: return "GPT"
        case .grok: return "Grok"
        case .kimi: return "Kimi"
        case .qwen: return "千问"
        }
    }

    var tagline: String {
        switch self {
        case .claude: return "今天想聊点什么呀？"
        case .deepseek: return "大肥鱼来陪主人啦～"
        case .gemini: return "灵感闪闪发光✨"
        case .glm: return "嘎啦嘛醒啦…"
        case .gpt: return "随时待命！"
        case .grok: return "来点不一样的？"
        case .kimi: return "长文交给我吧"
        case .qwen: return "千问在此，请讲～"
        }
    }

    var primary: Color {
        switch self {
        case .claude: return Color(red: 0.93, green: 0.52, blue: 0.32)
        case .deepseek: return Color(red: 0.25, green: 0.55, blue: 0.95)
        case .gemini: return Color(red: 0.45, green: 0.42, blue: 0.95)
        case .glm: return Color(red: 0.10, green: 0.72, blue: 0.62)
        case .gpt: return Color(red: 0.12, green: 0.72, blue: 0.55)
        case .grok: return Color(red: 0.35, green: 0.35, blue: 0.42)
        case .kimi: return Color(red: 0.55, green: 0.35, blue: 0.90)
        case .qwen: return Color(red: 0.62, green: 0.30, blue: 0.85)
        }
    }

    var secondary: Color {
        switch self {
        case .claude: return Color(red: 1.00, green: 0.78, blue: 0.58)
        case .deepseek: return Color(red: 0.55, green: 0.85, blue: 1.00)
        case .gemini: return Color(red: 0.95, green: 0.55, blue: 0.85)
        case .glm: return Color(red: 0.55, green: 0.95, blue: 0.80)
        case .gpt: return Color(red: 0.55, green: 0.95, blue: 0.75)
        case .grok: return Color(red: 0.75, green: 0.78, blue: 0.88)
        case .kimi: return Color(red: 0.95, green: 0.65, blue: 0.95)
        case .qwen: return Color(red: 0.95, green: 0.60, blue: 0.90)
        }
    }

    static func matching(modelID: String) -> AIFamily? {
        let m = modelID.lowercased()
        if m.contains("claude") || m.contains("anthropic") { return .claude }
        if m.contains("deepseek") { return .deepseek }
        if m.contains("gemini") { return .gemini }
        if m.contains("glm") || m.contains("zhipu") || m.contains("chatglm") { return .glm }
        if m.contains("grok") { return .grok }
        if m.contains("kimi") || m.contains("moonshot") { return .kimi }
        if m.contains("qwen") || m.contains("qwq") { return .qwen }
        if m.contains("gpt") || m.contains("openai") || m.hasPrefix("o1") || m.hasPrefix("o3") || m.hasPrefix("o4") { return .gpt }
        return nil
    }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant, system }
    var id: UUID = UUID()
    var role: Role
    var content: String
    var createdAt: Date = Date()
}

struct Conversation: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String = "新对话"
    var modelID: String = ""
    var family: AIFamily = .claude
    var messages: [ChatMessage] = []
    var updatedAt: Date = Date()
}

extension Font {
    /// 字魂班马楷体 W5（PostScript 名 ZHBanMaKaiTi-W5，已随包打包并在 Info.plist 注册）
    static func banma(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("ZHBanMaKaiTi-W5", size: size).weight(weight)
    }
}
