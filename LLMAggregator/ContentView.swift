import SwiftUI
import WebKit
import AVKit
import UIKit

// MARK: - 设计系统：对齐网页手机版液态玻璃（不用系统 Form/List/NavigationBar 默认脸）

extension AIFamily {
    /// 深色锚点：让背景有网页版那种极光纵深，而不是一片浅色
    var deep: Color {
        switch self {
        case .claude: return Color(red: 0.36, green: 0.16, blue: 0.28)
        case .deepseek: return Color(red: 0.05, green: 0.18, blue: 0.38)
        case .gpt: return Color(red: 0.04, green: 0.28, blue: 0.24)
        case .gemini: return Color(red: 0.24, green: 0.12, blue: 0.42)
        case .glm: return Color(red: 0.08, green: 0.32, blue: 0.28)
        case .grok: return Color(red: 0.34, green: 0.20, blue: 0.08)
        case .kimi: return Color(red: 0.14, green: 0.16, blue: 0.44)
        case .qwen: return Color(red: 0.38, green: 0.14, blue: 0.20)
        }
    }
}

/// 真液态玻璃：超薄材质 + 家族色晕染 + 顶部高光 + 细亮边 + 柔投影
struct LiquidGlass: ViewModifier {
    var cornerRadius: CGFloat = 24
    var tint: Color? = nil
    var opacity: Double = 1

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(LinearGradient(
                            colors: [.white.opacity(0.38 * opacity),
                                     (tint ?? .white).opacity(0.22 * opacity),
                                     .white.opacity(0.06 * opacity)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    // 顶部镜面高光带
                    VStack {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(LinearGradient(colors: [.white.opacity(0.5 * opacity), .clear],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(height: 26)
                            .blur(radius: 6)
                        Spacer()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LinearGradient(
                        colors: [.white.opacity(0.85), .white.opacity(0.25), (tint ?? .white).opacity(0.45)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
            .shadow(color: (tint ?? .black).opacity(0.28), radius: 18, x: 0, y: 10)
            .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 2)
    }
}

extension View {
    func liquidGlass(cornerRadius: CGFloat = 24, tint: Color? = nil, opacity: Double = 1) -> some View {
        modifier(LiquidGlass(cornerRadius: cornerRadius, tint: tint, opacity: opacity))
    }
}

/// 按下缩放（网页版按钮手感）
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// 玻璃图标钮
struct GlassIconButton: View {
    let systemName: String
    var tint: Color = .white
    var filled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(filled ? tint : Color.primary.opacity(0.82))
                .frame(width: 42, height: 42)
                .background {
                    Circle().fill(.white.opacity(0.34))
                    Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.2)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.10), radius: 6, y: 3)
        }
        .buttonStyle(PressScale())
    }
}

/// 玻璃输入框（无橙框、无系统边框）
struct GlassField: View {
    let placeholder: String
    @Binding var text: String
    var secure: Bool = false
    var icon: String? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 9) {
            if let icon {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .font(.banma(16))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            if let trailing { trailing }
        }
        .padding(.horizontal, 15)
        .frame(minHeight: 52)
        .background {
            RoundedRectangle(cornerRadius: 17, style: .continuous).fill(.white.opacity(0.52))
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.25)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
    }
}

/// 渐变主按钮
struct GradientButton: View {
    let title: String
    var family: AIFamily
    var busy: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.banma(17, weight: .bold))
                if busy { ProgressView().tint(.white) }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background {
                Capsule().fill(LinearGradient(colors: [family.primary, family.secondary],
                                              startPoint: .leading, endPoint: .trailing))
                Capsule().strokeBorder(.white.opacity(0.65), lineWidth: 1)
            }
            .shadow(color: family.primary.opacity(0.45), radius: 14, y: 7)
            .opacity(disabled ? 0.45 : 1)
        }
        .buttonStyle(PressScale())
        .disabled(disabled || busy)
    }
}

/// 分段胶囊（替代系统 segmented）
struct GlassSegmented: View {
    let options: [String]
    @Binding var index: Int
    var family: AIFamily

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) { index = i }
                } label: {
                    Text(options[i]).font(.banma(15, weight: .bold))
                        .foregroundStyle(index == i ? .white : Color.primary.opacity(0.72))
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background {
                            if index == i {
                                Capsule().fill(LinearGradient(colors: [family.primary, family.secondary],
                                                              startPoint: .leading, endPoint: .trailing))
                                    .shadow(color: family.primary.opacity(0.4), radius: 8, y: 4)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background {
            Capsule().fill(.white.opacity(0.42))
            Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1)
        }
    }
}

// MARK: - 动态背景：极光 + 光晕 + 粒子 + Q 版形象呼吸浮动 + 台词气泡

struct AnimatedBackground: View {
    let family: AIFamily
    var showCharacter: Bool = true
    var characterHeight: CGFloat = 390
    @State private var floating = false
    @State private var twinkle = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [family.secondary, family.primary.opacity(0.88), family.deep.opacity(0.92)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            // 极光光带
            Ellipse().fill(family.secondary.opacity(0.75)).frame(width: 520, height: 240).blur(radius: 60)
                .rotationEffect(.degrees(-24))
                .offset(x: floating ? -70 : -120, y: floating ? -300 : -340)
            Ellipse().fill(.white.opacity(0.55)).frame(width: 420, height: 190).blur(radius: 55)
                .rotationEffect(.degrees(18))
                .offset(x: floating ? 150 : 110, y: floating ? -120 : -160)
            Circle().fill(family.primary.opacity(0.65)).frame(width: 340).blur(radius: 70)
                .offset(x: floating ? 150 : 115, y: floating ? 300 : 340)
            Circle().fill(.white.opacity(0.4)).frame(width: 220).blur(radius: 50)
                .offset(x: -150, y: 210)
            // 星星粒子
            ForEach(0..<26, id: \.self) { i in
                Circle().fill(.white.opacity(twinkle ? 0.9 : 0.3))
                    .frame(width: CGFloat(2 + (i % 3)))
                    .offset(x: CGFloat((i * 67) % 380 - 190),
                            y: CGFloat((i * 113) % 760 - 380))
                    .animation(.easeInOut(duration: Double(1.4 + Double(i % 5) * 0.35))
                        .repeatForever(autoreverses: true).delay(Double(i % 7) * 0.22), value: twinkle)
            }
            if showCharacter {
                Image(family.assetName)
                    .resizable().scaledToFit()
                    .frame(height: characterHeight)
                    .opacity(0.96)
                    .offset(x: 88, y: floating ? 150 : 166)
                    .scaleEffect(floating ? 1.025 : 0.99)
                    .shadow(color: family.deep.opacity(0.45), radius: 28, y: 18)
            }
            // 底部压暗，保证输入胶囊和气泡可读
            LinearGradient(colors: [.clear, family.deep.opacity(0.34)],
                           startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: family)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) { floating = true }
            twinkle = true
        }
    }
}

/// 弹窗统一外壳：极光背景 + 抓手 + 玻璃标题胶囊，彻底去掉系统导航栏脸
struct GlassSheet<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    let family: AIFamily
    var characterHeight: CGFloat = 300
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            AnimatedBackground(family: family, characterHeight: characterHeight)
            VStack(spacing: 12) {
                Capsule().fill(.white.opacity(0.75)).frame(width: 44, height: 5)
                    .padding(.top, 8)
                HStack(spacing: 11) {
                    Image(family.assetName).resizable().scaledToFit().frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(.banma(21, weight: .bold)).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let subtitle {
                            Text(subtitle).font(.banma(13)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                    GlassIconButton(systemName: "xmark", tint: family.primary) { dismiss() }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .liquidGlass(cornerRadius: 26, tint: family.primary)

                ScrollView {
                    content()
                        .padding(.bottom, 26)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.horizontal, 14)
        }
        .presentationCornerRadius(34)
        .presentationDragIndicator(.hidden)
    }
}

/// 玻璃卡片容器
struct GlassCard<Content: View>: View {
    var family: AIFamily
    var cornerRadius: CGFloat = 24
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlass(cornerRadius: cornerRadius, tint: family.primary)
    }
}

// MARK: - 主界面（网页手机版：单胶囊顶栏 + AI娘可折叠 + 悬浮输入 + 2 秒悬浮气泡提示）

struct ContentView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var draft = ""
    @State private var showHistory = false
    @State private var showModels = false
    @State private var showSettings = false
    @State private var showAccount = false
    @State private var familyExpanded = false
    @State private var editingFamily: AIFamily? = nil
    @State private var toast = ""
    @State private var toastTask: Task<Void, Never>? = nil
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            AnimatedBackground(family: store.selectedFamily)

            VStack(spacing: 10) {
                topCapsule
                if store.mode == .multi { familySwitch }
                messageList
                inputBar
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 8)

            // 悬浮气泡提示：2 秒消失，不占位置
            if !toast.isEmpty {
                VStack {
                    Spacer()
                    Text(toast).font(.banma(14, weight: .bold)).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18).padding(.vertical, 11)
                        .background {
                            Capsule().fill(Color.black.opacity(0.62))
                            Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.3), radius: 14, y: 7)
                        .padding(.horizontal, 30)
                        .padding(.bottom, 104)
                }
                .frame(maxWidth: .infinity)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(3)
                .allowsHitTesting(false)
            }

            if showHistory {
                Color.black.opacity(0.32).ignoresSafeArea()
                    .onTapGesture { withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { showHistory = false } }
                    .zIndex(4)
                HistoryDrawer { showHistory = false }
                    .transition(.move(edge: .leading))
                    .zIndex(5)
            }
        }
        .sheet(isPresented: $showModels) { ModelPickerSheet() }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
        .sheet(isPresented: $showAccount) { AccountSheet() }
        .sheet(item: $editingFamily) { family in ProviderEditSheet(family: family) }
        .onChange(of: store.statusMessage) { _, v in if !v.isEmpty { showToast(v) } }
        .onChange(of: store.errorMessage) { _, v in if !v.isEmpty { showToast(v) } }
        .onChange(of: store.syncStatus) { _, v in if !v.isEmpty { showToast(v) } }
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) { toast = text }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.35)) { toast = "" }
            }
        }
    }

    // 单个胶囊：历史 / 头像+外号+模型（点开选模型）/ 云同步 / 设置
    private var topCapsule: some View {
        HStack(spacing: 7) {
            GlassIconButton(systemName: "sidebar.left", tint: store.selectedFamily.primary) {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { showHistory = true }
            }
            Button { showModels = true } label: {
                HStack(spacing: 9) {
                    ZStack {
                        Circle().fill(LinearGradient(colors: [store.selectedFamily.secondary, store.selectedFamily.primary],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 46, height: 46)
                        Image(store.selectedFamily.assetName)
                            .resizable().scaledToFit().frame(width: 42, height: 42)
                            .clipShape(Circle())
                    }
                    .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.2))
                    .shadow(color: store.selectedFamily.primary.opacity(0.45), radius: 8, y: 4)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(store.selectedFamily.nickname)
                            .font(.banma(18, weight: .bold)).lineLimit(1)
                        Text(store.currentModel.isEmpty ? "未选模型" : dispModel(store.currentModel))
                            .font(.banma(12.5)).foregroundStyle(.secondary)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScale())

            GlassIconButton(systemName: store.isLoggedIn ? "icloud.fill" : "icloud",
                            tint: store.selectedFamily.primary, filled: store.isLoggedIn) {
                showAccount = true
            }
            GlassIconButton(systemName: "slider.horizontal.3", tint: store.selectedFamily.primary) {
                showSettings = true
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .liquidGlass(cornerRadius: 30, tint: store.selectedFamily.primary)
    }

    // AI娘切换可折叠默认收起；展开两行四列，外号大字原名小字，长按逐家设置
    private var familySwitch: some View {
        VStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) { familyExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(store.selectedFamily.assetName).resizable().scaledToFit().frame(width: 30, height: 30)
                    Text("AI娘").font(.banma(15, weight: .bold))
                    Text(store.selectedFamily.nickname).font(.banma(14))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: familyExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if familyExpanded {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(AIFamily.allCases) { family in familyCell(family) }
                }
                .padding(.horizontal, 10).padding(.bottom, 11)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .liquidGlass(cornerRadius: 25, tint: store.selectedFamily.primary)
    }

    private func familyCell(_ family: AIFamily) -> some View {
        let selected = store.selectedFamily == family
        let configured = store.providers[family]?.isConfigured ?? false
        return Button {
            store.selectFamily(family)
            withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) { familyExpanded = false }
        } label: {
            VStack(spacing: 1) {
                ZStack(alignment: .topTrailing) {
                    Image(family.assetName).resizable().scaledToFit().frame(height: 50)
                        .shadow(color: family.primary.opacity(0.35), radius: 6, y: 4)
                    if configured {
                        Circle().fill(Color.green).frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 1.6))
                            .shadow(color: .green.opacity(0.6), radius: 4)
                    }
                }
                Text(family.nickname).font(.banma(14.5, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.72)
                Text(family.originalName).font(.banma(10.5)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.68)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected
                          ? AnyShapeStyle(LinearGradient(colors: [family.secondary.opacity(0.75), family.primary.opacity(0.55)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(Color.white.opacity(0.30)))
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? .white.opacity(0.9) : .white.opacity(0.45),
                                  lineWidth: selected ? 1.4 : 1)
            }
            .shadow(color: selected ? family.primary.opacity(0.45) : .black.opacity(0.06),
                    radius: selected ? 10 : 4, y: 4)
        }
        .buttonStyle(PressScale())
        .contextMenu {
            Button { editingFamily = family } label: {
                Label("\(family.nickname) API 设置", systemImage: "gearshape")
            }
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 15) {
                    if let conv = store.currentConversation, !conv.messages.isEmpty {
                        ForEach(conv.messages) { message in
                            MessageBubble(message: message, family: conv.family)
                                .id(message.id)
                        }
                        if store.isSending {
                            HStack(spacing: 9) {
                                Image(store.selectedFamily.assetName)
                                    .resizable().scaledToFit().frame(width: 34, height: 34)
                                TypingDots(color: store.selectedFamily.primary)
                                Text("生成中…").font(.banma(14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                                Spacer()
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                        }
                        if store.continueMessageID != nil, !store.isSending {
                            Button { store.continueOutput() } label: {
                                Text("▶ 继续输出").font(.banma(15, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 20).padding(.vertical, 11)
                                    .background {
                                        Capsule().fill(LinearGradient(
                                            colors: [store.selectedFamily.primary, store.selectedFamily.secondary],
                                            startPoint: .leading, endPoint: .trailing))
                                        Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1)
                                    }
                                    .shadow(color: store.selectedFamily.primary.opacity(0.5), radius: 12, y: 6)
                            }
                            .buttonStyle(PressScale())
                        }
                    } else {
                        emptyState
                    }
                    Color.clear.frame(height: 4).id("bottom")
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.currentConversation?.messages.last?.content) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: store.selectedConversationID) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            // 台词气泡
            Text(store.selectedFamily.tagline)
                .font(.banma(19, weight: .bold))
                .padding(.horizontal, 20).padding(.vertical, 13)
                .liquidGlass(cornerRadius: 22, tint: store.selectedFamily.primary)
            Image(store.selectedFamily.assetName)
                .resizable().scaledToFit().frame(height: 215)
                .shadow(color: store.selectedFamily.deep.opacity(0.4), radius: 22, y: 14)
            Text(store.selectedFamily.nickname + " · " + store.selectedFamily.originalName)
                .font(.banma(15, weight: .bold)).foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 7)
                .background {
                    Capsule().fill(Color.black.opacity(0.30))
                    Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 1)
                }
        }
        .padding(.top, 46)
        .frame(maxWidth: .infinity)
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 9) {
            TextField("和\(store.selectedFamily.nickname)聊聊…", text: $draft, axis: .vertical)
                .font(.banma(16.5))
                .lineLimit(1...5)
                .focused($inputFocused)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background {
                    RoundedRectangle(cornerRadius: 23, style: .continuous).fill(.white.opacity(0.58))
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.3)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.07), radius: 8, y: 3)

            if store.isSending {
                Button { store.stopGenerating() } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background {
                            Circle().fill(LinearGradient(colors: [.red.opacity(0.9), .orange],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                            Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1)
                        }
                        .shadow(color: .red.opacity(0.45), radius: 12, y: 6)
                }
                .buttonStyle(PressScale())
            } else {
                Button {
                    let text = draft
                    draft = ""
                    store.send(text)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background {
                            Circle().fill(LinearGradient(
                                colors: [store.selectedFamily.primary, store.selectedFamily.secondary],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                            Circle().strokeBorder(.white.opacity(0.75), lineWidth: 1)
                        }
                        .shadow(color: store.selectedFamily.primary.opacity(0.55), radius: 13, y: 6)
                        .opacity(draft.trimmingCharacters(in: .whitespaces).isEmpty ? 0.45 : 1)
                }
                .buttonStyle(PressScale())
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(8)
        .liquidGlass(cornerRadius: 30, tint: store.selectedFamily.primary)
    }
}

/// 打字三点动画
struct TypingDots: View {
    let color: Color
    @State private var phase = false
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(.white).frame(width: 7, height: 7)
                    .offset(y: phase ? -4 : 2)
                    .animation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)
                        .delay(Double(i) * 0.15), value: phase)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background {
            Capsule().fill(color.opacity(0.75))
            Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 1)
        }
        .onAppear { phase = true }
    }
}

// MARK: - 消息气泡（iMessage 尾角 + 磨砂深色 AI 气泡 + 渐变主人气泡，文字完整）

struct MessageBubble: View {
    let message: ChatMessage
    let family: AIFamily

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.role == .assistant {
                avatar
                bubble
                Spacer(minLength: 26)
            } else {
                Spacer(minLength: 26)
                bubble
                ZStack {
                    Circle().fill(LinearGradient(colors: [family.primary, family.secondary],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 40, height: 40)
                    Text("主人").font(.banma(12, weight: .bold)).foregroundStyle(.white)
                }
                .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.2))
                .shadow(color: family.primary.opacity(0.45), radius: 8, y: 4)
            }
        }
    }

    private var avatar: some View {
        Image(family.assetName).resizable().scaledToFit().frame(width: 42, height: 42)
            .shadow(color: family.deep.opacity(0.35), radius: 7, y: 4)
    }

    private var bubbleShape: UnevenRoundedRectangle {
        if message.role == .user {
            return UnevenRoundedRectangle(topLeadingRadius: 21, bottomLeadingRadius: 21,
                                          bottomTrailingRadius: 6, topTrailingRadius: 21, style: .continuous)
        }
        return UnevenRoundedRectangle(topLeadingRadius: 21, bottomLeadingRadius: 6,
                                      bottomTrailingRadius: 21, topTrailingRadius: 21, style: .continuous)
    }

    private var bubble: some View {
        RichContentView(text: message.content.isEmpty ? "…" : message.content, family: family)
            .padding(.horizontal, 15).padding(.vertical, 12)
            .background {
                ZStack {
                    bubbleShape.fill(.ultraThinMaterial)
                    if message.role == .user {
                        bubbleShape.fill(LinearGradient(colors: [family.primary.opacity(0.94), family.secondary.opacity(0.88)],
                                                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    } else {
                        bubbleShape.fill(Color.black.opacity(0.60))
                        bubbleShape.fill(LinearGradient(colors: [.white.opacity(0.16), .clear],
                                                        startPoint: .top, endPoint: .center))
                    }
                }
            }
            .overlay { bubbleShape.strokeBorder(.white.opacity(0.38), lineWidth: 1) }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.22), radius: 13, x: 0, y: 7)
    }
}

// MARK: - 富内容：文字 / 代码块（代码顶栏包住气泡）/ 媒体

struct RichContentView: View {
    let text: String
    let family: AIFamily

    enum Segment: Identifiable {
        case text(String)
        case code(lang: String, code: String)
        var id: String {
            switch self {
            case .text(let s): return "t" + String(s.hashValue)
            case .code(let l, let c): return "c" + l + String(c.hashValue)
            }
        }
    }

    var segments: [Segment] {
        var out: [Segment] = []
        let parts = text.components(separatedBy: "```")
        for (i, part) in parts.enumerated() {
            if i % 2 == 1 {
                var lines = part.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
                var lang = ""
                if let first = lines.first, !first.contains(" "), first.count < 24 {
                    lang = String(first).trimmingCharacters(in: .whitespaces)
                    lines = Array(lines.dropFirst())
                }
                out.append(.code(lang: lang, code: lines.joined(separator: "\n")))
            } else if !part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                out.append(.text(part.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
        }
        return out.isEmpty ? [.text(text)] : out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(segments) { segment in
                switch segment {
                case .text(let s): TextWithMedia(text: s)
                case .code(let lang, let code): CodeBlockView(lang: lang, code: code, family: family)
                }
            }
        }
    }
}

struct TextWithMedia: View {
    let text: String

    var urls: [URL] {
        let pattern = "https?://[^\\s)\"'<>]+"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap {
            Range($0.range, in: text).flatMap { URL(string: String(text[$0])) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text).font(.banma(16.5)).lineSpacing(4).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(urls, id: \.absoluteString) { url in MediaCard(url: url) }
        }
    }
}

struct MediaCard: View {
    let url: URL
    @State private var showFullImage = false
    private var ext: String { url.pathExtension.lowercased() }

    var body: some View {
        Group {
            if ["png", "jpg", "jpeg", "webp", "gif", "bmp"].contains(ext) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    ProgressView().tint(.white).frame(height: 150)
                }
                .frame(maxHeight: 330)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.4), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                .onTapGesture { showFullImage = true }
                .fullScreenCover(isPresented: $showFullImage) {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                    }
                    .onTapGesture { showFullImage = false }
                }
            } else if ["mp4", "mov", "m4v", "webm"].contains(ext) {
                VideoPlayer(player: AVPlayer(url: url))
                    .frame(height: 225)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if ["mp3", "wav", "m4a", "aac", "ogg"].contains(ext) {
                VideoPlayer(player: AVPlayer(url: url)).frame(height: 66)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                Link(destination: url) {
                    HStack(spacing: 10) {
                        Image(systemName: ["html", "htm"].contains(ext) ? "globe" : "doc.fill")
                            .font(.system(size: 19, weight: .semibold))
                        Text(url.lastPathComponent.isEmpty ? "打开文件" : url.lastPathComponent)
                            .font(.banma(15, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15).padding(.vertical, 12)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.22))
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(.white.opacity(0.45), lineWidth: 1)
                    }
                }
            }
        }
    }
}

// MARK: - 代码块：交付顶栏 + 固定胶囊 + 内部滚动 + 全屏

struct CodeBlockView: View {
    let lang: String
    let code: String
    let family: AIFamily
    @State private var showFullCode = false
    @State private var showPreview = false
    @State private var copied = false

    private var isHTML: Bool {
        ["html", "htm"].contains(lang.lowercased())
            || code.lowercased().contains("<html") || code.lowercased().contains("<!doctype html")
    }
    private var lineCount: Int { code.split(separator: "\n", omittingEmptySubsequences: false).count }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: isHTML ? "globe" : "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(family.secondary)
                        .padding(.top, 2)
                    Text(deliveryTitle(lang: lang, code: code))
                        .font(.banma(15.5, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 2)
                    Text("\(lang.isEmpty ? "text" : lang) · \(lineCount) 行")
                        .font(.banma(12)).opacity(0.78).lineLimit(1)
                }
                HStack(spacing: 7) {
                    capsule("全屏查看代码", icon: "arrow.up.left.and.arrow.down.right") { showFullCode = true }
                    if isHTML {
                        capsule("全屏查看可视化界面", icon: "play.fill") { showPreview = true }
                    }
                    capsule(copied ? "已复制" : "复制", icon: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = code
                        copied = true
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 13).padding(.vertical, 11)
            .background(LinearGradient(colors: [family.primary.opacity(0.42), .white.opacity(0.10)],
                                       startPoint: .leading, endPoint: .trailing))

            ScrollView([.vertical, .horizontal]) {
                Text(code)
                    .font(.system(size: 13, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.visible)
            .frame(height: 340)
        }
        .background(Color.black.opacity(0.52))
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous)
            .strokeBorder(.white.opacity(0.30), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 14, y: 8)
        .fullScreenCover(isPresented: $showFullCode) {
            FullCodeView(title: deliveryTitle(lang: lang, code: code), code: code, family: family)
        }
        .fullScreenCover(isPresented: $showPreview) {
            HTMLPreviewView(title: deliveryTitle(lang: lang, code: code), html: code, family: family)
        }
    }

    private func capsule(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold))
                Text(title).font(.banma(13, weight: .bold)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background {
                Capsule().fill(LinearGradient(colors: [family.primary, family.secondary],
                                              startPoint: .leading, endPoint: .trailing))
                Capsule().strokeBorder(.white.opacity(0.65), lineWidth: 1)
            }
            .shadow(color: family.primary.opacity(0.45), radius: 8, y: 4)
        }
        .buttonStyle(PressScale())
    }
}

struct FullCodeView: View {
    let title: String
    let code: String
    let family: AIFamily
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        ZStack {
            AnimatedBackground(family: family, showCharacter: false)
            VStack(spacing: 12) {
                header
                ScrollView([.vertical, .horizontal]) {
                    Text(code)
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Color.black.opacity(0.58))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.32), lineWidth: 1))
                .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
            }
            .padding(14)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            GlassIconButton(systemName: "xmark", tint: family.primary) { dismiss() }
            Text(title).font(.banma(17, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            Button {
                UIPasteboard.general.string = code
                copied = true
            } label: {
                Text(copied ? "已复制" : "全选")
                    .font(.banma(14.5, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background {
                        Capsule().fill(LinearGradient(colors: [family.primary, family.secondary],
                                                      startPoint: .leading, endPoint: .trailing))
                        Capsule().strokeBorder(.white.opacity(0.65), lineWidth: 1)
                    }
            }
            .buttonStyle(PressScale())
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .liquidGlass(cornerRadius: 26, tint: family.primary)
    }
}

struct HTMLPreviewView: View {
    let title: String
    let html: String
    let family: AIFamily
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AnimatedBackground(family: family, showCharacter: false)
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    GlassIconButton(systemName: "xmark", tint: family.primary) { dismiss() }
                    Text(title).font(.banma(17, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 2)
                    Image(systemName: "play.fill").foregroundStyle(family.primary)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .liquidGlass(cornerRadius: 26, tint: family.primary)

                WebView(html: html)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(.white.opacity(0.5), lineWidth: 1))
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 9)
            }
            .padding(14)
        }
    }
}

struct WebView: UIViewRepresentable {
    let html: String
    final class Coordinator { var loadedHTML = "" }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        // 内容没变不重载，避免动画/操作被刷新打断
        if context.coordinator.loadedHTML == html { return }
        context.coordinator.loadedHTML = html
        var page = html
        if !page.lowercased().contains("viewport") {
            page = "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" + page
        }
        view.loadHTMLString(page, baseURL: nil)
    }
}

// MARK: - 历史抽屉（液态玻璃抽屉、长按重命名/删除、标题完整、无回收站、无底部小字）

struct HistoryDrawer: View {
    @EnvironmentObject private var store: ChatStore
    let close: () -> Void
    @State private var renaming: Conversation? = nil
    @State private var renameText = ""
    @State private var deleting: Conversation? = nil

    var body: some View {
        ZStack {
            AnimatedBackground(family: store.selectedFamily, characterHeight: 280)
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    Image(store.selectedFamily.assetName).resizable().scaledToFit().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("历史对话").font(.banma(21, weight: .bold))
                        Text("\(store.visibleConversations.count) 段对话")
                            .font(.banma(12.5)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    GlassIconButton(systemName: "square.and.pencil", tint: store.selectedFamily.primary) {
                        store.newConversation(); close()
                    }
                }
                .padding(.horizontal, 13).padding(.vertical, 10)
                .liquidGlass(cornerRadius: 25, tint: store.selectedFamily.primary)

                ScrollView {
                    LazyVStack(spacing: 10) {
                        if store.visibleConversations.isEmpty {
                            VStack(spacing: 10) {
                                Image(store.selectedFamily.assetName)
                                    .resizable().scaledToFit().frame(height: 130)
                                Text("还没有对话").font(.banma(16, weight: .bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 26)
                            .liquidGlass(cornerRadius: 24, tint: store.selectedFamily.primary)
                        }
                        ForEach(store.visibleConversations) { conv in historyCell(conv) }
                    }
                    .padding(.bottom, 22)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
        }
        .frame(width: 318)
        .frame(maxHeight: .infinity)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                          bottomTrailingRadius: 34, topTrailingRadius: 34, style: .continuous))
        .overlay(alignment: .trailing) {
            Rectangle().fill(.white.opacity(0.55)).frame(width: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 26, x: 10, y: 0)
        .ignoresSafeArea(edges: .vertical)
        .alert("重命名", isPresented: Binding(get: { renaming != nil },
                                            set: { if !$0 { renaming = nil } })) {
            TextField("对话名", text: $renameText)
            Button("取消", role: .cancel) { renaming = nil }
            Button("保存") {
                if let conv = renaming { store.renameConversation(conv, title: renameText) }
                renaming = nil
            }
        }
        .confirmationDialog("删除这条对话？", isPresented: Binding(get: { deleting != nil },
                                                                 set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let conv = deleting { store.deleteConversation(conv) }
                deleting = nil
            }
            Button("取消", role: .cancel) { deleting = nil }
        }
    }

    private func historyCell(_ conv: Conversation) -> some View {
        let selected = store.currentConversation?.id == conv.id
        return Button {
            store.selectConversation(conv); close()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Image(conv.family.assetName).resizable().scaledToFit().frame(width: 32, height: 32)
                    Text(conv.family.nickname).font(.banma(14, weight: .bold))
                    if !conv.model.isEmpty {
                        Text(dispModel(conv.model)).font(.banma(11.5)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(conv.family.primary)
                    }
                }
                Text(conv.title)
                    .font(.banma(16.5, weight: .bold))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !conv.lastPreview.isEmpty {
                    Text(conv.lastPreview).font(.banma(13)).foregroundStyle(.secondary)
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(Date(timeIntervalSince1970: conv.updatedAt / 1000)
                    .formatted(date: .abbreviated, time: .shortened) + " · \(conv.messages.count) 条")
                    .font(.banma(11.5)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(selected
                          ? AnyShapeStyle(LinearGradient(colors: [conv.family.secondary.opacity(0.72),
                                                                  conv.family.primary.opacity(0.48)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(Color.white.opacity(0.40)))
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.white.opacity(selected ? 0.9 : 0.55), lineWidth: selected ? 1.3 : 1)
            }
            .shadow(color: selected ? conv.family.primary.opacity(0.42) : .black.opacity(0.08),
                    radius: selected ? 12 : 6, y: 5)
        }
        .buttonStyle(PressScale())
        .contextMenu {
            Button {
                renameText = conv.title; renaming = conv
            } label: { Label("重命名", systemImage: "pencil") }
            Button(role: .destructive) { deleting = conv } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }
}

// MARK: - 模型选择（玻璃弹窗、搜索胶囊、打钩默认、模型名点写法）

struct ModelPickerSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        GlassSheet(title: "\(store.selectedFamily.nickname) · 选模型",
                   subtitle: store.currentModels.isEmpty ? nil : "共 \(store.currentModels.count) 个模型",
                   family: store.selectedFamily) {
            VStack(spacing: 12) {
                GlassField(placeholder: "搜索模型", text: $search, icon: "magnifyingglass")
                if store.currentModels.isEmpty {
                    GlassCard(family: store.selectedFamily) {
                        VStack(spacing: 10) {
                            Image(store.selectedFamily.assetName)
                                .resizable().scaledToFit().frame(height: 120)
                            Text("还没读到模型，去设置里填好地址和密钥")
                                .font(.banma(15.5, weight: .bold))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                ForEach(store.currentModels.filter {
                    search.isEmpty || $0.lowercased().contains(search.lowercased())
                }, id: \.self) { model in
                    modelRow(model)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func modelRow(_ model: String) -> some View {
        let selected = model == store.currentModel
        return Button {
            store.selectModel(model); dismiss()
        } label: {
            HStack(spacing: 11) {
                Image(store.selectedFamily.assetName).resizable().scaledToFit().frame(width: 38, height: 38)
                Text(dispModel(model)).font(.banma(16, weight: selected ? .bold : .regular))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                if selected {
                    Text("默认").font(.banma(12.5, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(store.selectedFamily.primary))
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22)).foregroundStyle(store.selectedFamily.primary)
                } else {
                    Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1.6).frame(width: 22, height: 22)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(selected
                          ? AnyShapeStyle(LinearGradient(colors: [store.selectedFamily.secondary.opacity(0.72),
                                                                  store.selectedFamily.primary.opacity(0.46)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(Color.white.opacity(0.40)))
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.white.opacity(selected ? 0.92 : 0.55), lineWidth: selected ? 1.3 : 1)
            }
            .shadow(color: selected ? store.selectedFamily.primary.opacity(0.4) : .black.opacity(0.07),
                    radius: selected ? 11 : 5, y: 4)
        }
        .buttonStyle(PressScale())
    }
}

// MARK: - 设置（玻璃卡片、单/多 API、无小字说明）

struct SettingsSheet: View {
    @EnvironmentObject private var store: ChatStore
    @State private var editing: AIFamily? = nil
    @State private var modeIndex: Int = 1

    var body: some View {
        GlassSheet(title: "设置", subtitle: "中转站设置", family: store.selectedFamily) {
            VStack(spacing: 14) {
                GlassCard(family: store.selectedFamily) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("模式").font(.banma(16, weight: .bold))
                        GlassSegmented(options: ["单 API", "多 API"], index: $modeIndex,
                                       family: store.selectedFamily)
                            .onChange(of: modeIndex) { _, v in
                                store.setMode(v == 0 ? .single : .multi)
                            }
                    }
                }

                if store.mode == .single {
                    GlassCard(family: store.selectedFamily) {
                        SingleEditView()
                    }
                } else {
                    VStack(spacing: 10) {
                        ForEach(AIFamily.allCases) { family in
                            providerRow(family)
                        }
                    }
                }

                if !store.errorMessage.isEmpty {
                    GlassCard(family: store.selectedFamily) {
                        HStack(spacing: 9) {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                            Text(store.errorMessage).font(.banma(14.5))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .onAppear { modeIndex = store.mode == .single ? 0 : 1 }
        .sheet(item: $editing) { family in ProviderEditSheet(family: family) }
    }

    private func providerRow(_ family: AIFamily) -> some View {
        let config = store.providers[family]
        let configured = config?.isConfigured ?? false
        return Button { editing = family } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [family.secondary, family.primary],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 56, height: 56)
                    Image(family.assetName).resizable().scaledToFit().frame(width: 50, height: 50)
                        .clipShape(Circle())
                }
                .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.2))
                .shadow(color: family.primary.opacity(0.4), radius: 9, y: 5)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 7) {
                        Text(family.nickname).font(.banma(17.5, weight: .bold))
                        if configured {
                            Circle().fill(Color.green).frame(width: 9, height: 9)
                                .overlay(Circle().strokeBorder(.white, lineWidth: 1.4))
                        }
                    }
                    Text(family.originalName).font(.banma(12.5)).foregroundStyle(.secondary)
                    if configured, let model = config?.model, !model.isEmpty {
                        Text(dispModel(model)).font(.banma(12.5)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 2)
                VStack(alignment: .trailing, spacing: 4) {
                    if configured, let ratio = config?.ratioText, !ratio.isEmpty {
                        Text("倍率 \(ratio)").font(.banma(13, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(family.primary))
                            .shadow(color: family.primary.opacity(0.4), radius: 7, y: 3)
                    }
                    Text(configured ? "已配置" : "未配置")
                        .font(.banma(13, weight: .bold))
                        .foregroundStyle(configured ? Color.green : Color.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background {
                RoundedRectangle(cornerRadius: 23, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.46), family.secondary.opacity(0.30)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .strokeBorder(.white.opacity(0.72), lineWidth: 1)
            }
            .shadow(color: family.primary.opacity(0.22), radius: 12, y: 6)
        }
        .buttonStyle(PressScale())
    }
}

struct SingleEditView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var config = ProviderConfig()
    @State private var loaded = false
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(store.selectedFamily.assetName).resizable().scaledToFit().frame(width: 44, height: 44)
                Text("单 API").font(.banma(18, weight: .bold))
                Spacer()
                if !store.statusMessage.isEmpty {
                    Text(store.statusMessage).font(.banma(13, weight: .bold)).foregroundStyle(.green)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            GlassField(placeholder: "接口地址", text: $config.baseUrl, icon: "link")
            GlassField(placeholder: config.apiKey.isEmpty ? "API 密钥" : "已保存",
                       text: $config.apiKey, secure: true, icon: "key.fill")
            GradientButton(title: "检测模型", family: store.selectedFamily) {
                Task {
                    if let cfg = await store.detectModels(family: nil, config: config) {
                        config = cfg; store.saveSingle(cfg)
                    }
                }
            }
            if !config.models.isEmpty {
                GlassField(placeholder: "搜索模型", text: $search, icon: "magnifyingglass")
                ForEach(config.models.filter {
                    search.isEmpty || $0.lowercased().contains(search.lowercased())
                }, id: \.self) { model in
                    modelChoice(model, selected: model == config.model, family: store.selectedFamily) {
                        config.model = model; store.saveSingle(config)
                    }
                }
            }
            GradientButton(title: "保存", family: store.selectedFamily) {
                store.saveSingle(config)
            }
        }
        .onAppear {
            if !loaded { config = store.single; loaded = true }
        }
    }
}

/// 模型打钩行（设置/逐家共用）
func modelChoice(_ model: String, selected: Bool, family: AIFamily,
                 action: @escaping () -> Void) -> some View {
    Button(action: action) {
        HStack(spacing: 10) {
            Text(dispModel(model)).font(.banma(15.5, weight: selected ? .bold : .regular))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            if selected {
                Text("默认").font(.banma(12, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Capsule().fill(Color.green))
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 21)).foregroundStyle(.green)
            } else {
                Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.6).frame(width: 21, height: 21)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .background {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(selected ? family.primary.opacity(0.30) : Color.white.opacity(0.42))
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(.white.opacity(selected ? 0.9 : 0.55), lineWidth: selected ? 1.3 : 1)
        }
        .shadow(color: selected ? family.primary.opacity(0.35) : .black.opacity(0.05),
                radius: selected ? 9 : 4, y: 4)
    }
    .buttonStyle(PressScale())
}

struct ProviderEditSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    let family: AIFamily
    @State private var config = ProviderConfig()
    @State private var loaded = false
    @State private var search = ""

    var body: some View {
        GlassSheet(title: "\(family.nickname) API", subtitle: family.originalName,
                   family: family, characterHeight: 340) {
            VStack(spacing: 14) {
                GlassCard(family: family) {
                    HStack(spacing: 13) {
                        Image(family.assetName).resizable().scaledToFit().frame(width: 76, height: 76)
                            .shadow(color: family.primary.opacity(0.4), radius: 10, y: 6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(family.nickname).font(.banma(23, weight: .bold))
                            Text(family.originalName).font(.banma(13.5)).foregroundStyle(.secondary)
                            Text(family.tagline).font(.banma(13)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 2)
                        if !config.ratioText.isEmpty {
                            VStack(alignment: .trailing, spacing: 3) {
                                Text("倍率 \(config.ratioText)")
                                    .font(.banma(15, weight: .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 11).padding(.vertical, 6)
                                    .background(Capsule().fill(LinearGradient(
                                        colors: [family.primary, family.secondary],
                                        startPoint: .leading, endPoint: .trailing)))
                                    .shadow(color: family.primary.opacity(0.45), radius: 9, y: 4)
                                Text("自动读取倍率").font(.banma(11.5)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                GlassCard(family: family) {
                    VStack(spacing: 12) {
                        GlassField(placeholder: "接口地址", text: $config.baseUrl, icon: "link")
                        GlassField(placeholder: config.apiKey.isEmpty ? "API 密钥" : "已保存",
                                   text: $config.apiKey, secure: true, icon: "key.fill")
                        GradientButton(title: "检测模型", family: family,
                                       busy: store.loadingFamily == family) {
                            Task {
                                if let cfg = await store.detectModels(family: family, config: config) {
                                    config = cfg
                                }
                            }
                        }
                        if let status = store.providerStatus[family], !status.isEmpty {
                            HStack(spacing: 7) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                Text(status).font(.banma(14, weight: .bold)).foregroundStyle(.green)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }

                if !config.models.isEmpty {
                    GlassCard(family: family) {
                        VStack(alignment: .leading, spacing: 11) {
                            Text("默认模型").font(.banma(17, weight: .bold))
                            GlassField(placeholder: "搜索模型", text: $search, icon: "magnifyingglass")
                            ForEach(config.models.filter {
                                search.isEmpty || $0.lowercased().contains(search.lowercased())
                            }, id: \.self) { model in
                                modelChoice(model, selected: model == config.model, family: family) {
                                    config.model = model
                                }
                            }
                        }
                    }
                }

                if !store.errorMessage.isEmpty {
                    GlassCard(family: family) {
                        HStack(spacing: 9) {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                            Text(store.errorMessage).font(.banma(14.5))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                GradientButton(title: "保存 \(family.nickname)", family: family) {
                    store.saveProvider(family, config: config)
                    dismiss()
                }
            }
        }
        .onAppear {
            if !loaded { config = store.providers[family] ?? ProviderConfig(); loaded = true }
        }
    }
}

// MARK: - 账号云同步（玻璃卡、只提示最少几位 + ✓/✕、永久在线、我的数据美化）

struct AccountSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var tabIndex = 0
    @State private var name = ""
    @State private var password = ""
    @State private var busy = false

    private var isRegister: Bool { tabIndex == 1 }
    private var nameValid: Bool { name.trimmingCharacters(in: .whitespaces).count >= 2 }
    private var passwordValid: Bool { password.count >= 6 }

    var body: some View {
        GlassSheet(title: "账号云同步", family: store.selectedFamily, characterHeight: 330) {
            VStack(spacing: 14) {
                if store.isLoggedIn {
                    loggedIn
                } else {
                    loginForm
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var loggedIn: some View {
        VStack(spacing: 14) {
            GlassCard(family: store.selectedFamily) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(LinearGradient(
                            colors: [store.selectedFamily.primary, store.selectedFamily.secondary],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 64, height: 64)
                        Image(store.selectedFamily.assetName)
                            .resizable().scaledToFit().frame(width: 56, height: 56)
                            .clipShape(Circle())
                    }
                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.4))
                    .shadow(color: store.selectedFamily.primary.opacity(0.5), radius: 12, y: 6)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.username).font(.banma(21, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Circle().fill(Color.green).frame(width: 9, height: 9)
                                .shadow(color: .green.opacity(0.7), radius: 4)
                            Text("永久在线").font(.banma(13.5, weight: .bold)).foregroundStyle(.green)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }

            GlassCard(family: store.selectedFamily) {
                VStack(alignment: .leading, spacing: 13) {
                    Text("我的数据").font(.banma(17.5, weight: .bold))
                    HStack(spacing: 10) {
                        dataCell(icon: "bubble.left.and.bubble.right.fill", title: "对话",
                                 value: "\(store.visibleConversations.count)")
                        dataCell(icon: "text.bubble.fill", title: "消息",
                                 value: "\(store.messageCount)")
                        dataCell(icon: "sparkles", title: "产物",
                                 value: "\(store.artifactCount)")
                    }
                    if !store.syncStatus.isEmpty {
                        HStack(spacing: 7) {
                            Image(systemName: "icloud.fill").foregroundStyle(store.selectedFamily.primary)
                            Text(store.syncStatus).font(.banma(14)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    GradientButton(title: "立即同步", family: store.selectedFamily,
                                   busy: store.isSyncing) {
                        Task { await store.syncNow() }
                    }
                }
            }

            Button(role: .destructive) { store.logout() } label: {
                Text("退出登录").font(.banma(16.5, weight: .bold)).foregroundStyle(.red)
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .background {
                        Capsule().fill(.white.opacity(0.48))
                        Capsule().strokeBorder(.red.opacity(0.45), lineWidth: 1)
                    }
                    .shadow(color: .red.opacity(0.18), radius: 10, y: 5)
            }
            .buttonStyle(PressScale())
        }
    }

    private var loginForm: some View {
        VStack(spacing: 14) {
            GlassCard(family: store.selectedFamily) {
                VStack(spacing: 14) {
                    Image(store.selectedFamily.assetName)
                        .resizable().scaledToFit().frame(height: 128)
                        .shadow(color: store.selectedFamily.primary.opacity(0.4), radius: 14, y: 8)
                    GlassSegmented(options: ["登录", "注册"], index: $tabIndex,
                                   family: store.selectedFamily)
                    GlassField(placeholder: "用户名", text: $name, icon: "person.fill",
                               trailing: AnyView(validBadge(hint: "最少2位", valid: nameValid)))
                    GlassField(placeholder: "密码", text: $password, secure: true, icon: "lock.fill",
                               trailing: AnyView(validBadge(hint: "最少6位", valid: passwordValid)))
                    if !store.errorMessage.isEmpty {
                        HStack(spacing: 7) {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                            Text(store.errorMessage).font(.banma(14)).foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                    GradientButton(title: isRegister ? "注册" : "登录",
                                   family: store.selectedFamily, busy: busy,
                                   disabled: !nameValid || !passwordValid) {
                        busy = true
                        Task {
                            let ok = await store.auth(register: isRegister,
                                                      username: name.trimmingCharacters(in: .whitespaces),
                                                      password: password)
                            busy = false
                            if ok { dismiss() }
                        }
                    }
                }
            }
        }
    }

    private func validBadge(hint: String, valid: Bool) -> some View {
        HStack(spacing: 6) {
            Text(hint).font(.banma(12)).foregroundStyle(.secondary).lineLimit(1)
            Image(systemName: valid ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 19))
                .foregroundStyle(valid ? Color.green : Color.red)
                .shadow(color: (valid ? Color.green : Color.red).opacity(0.45), radius: 5, y: 2)
        }
    }

    private func dataCell(icon: String, title: String, value: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(store.selectedFamily.primary)
            Text(value).font(.banma(22, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.banma(12.5)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
        .background {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.52), store.selectedFamily.secondary.opacity(0.34)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(.white.opacity(0.75), lineWidth: 1)
        }
        .shadow(color: store.selectedFamily.primary.opacity(0.22), radius: 9, y: 5)
    }
}
