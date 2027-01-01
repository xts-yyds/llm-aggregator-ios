import SwiftUI
import UIKit
import WebKit
import AVKit
import ImageIO

// MARK: - 原生界面规范（现代审美液态玻璃，真原生 SwiftUI，不套网页版）
// NavigationStack + 系统工具栏、List/Form、系统语义色（自动深/浅色）、
// Dynamic Type 字阶、SF Symbols、原生 Menu / swipeActions / contextMenu / searchable / sheet。
// 液态玻璃观感靠足够实的半透明底色 + 家族色渐变氛围 + 顶部镜面高光 +
// 渐变描边，不靠逐行逐卡的实时磨砂：regularMaterial 是逐面实时模糊，
// 每条气泡/每张卡/每行列表都压一层会在滚动和流式输出时明显掉帧，
// 所以玻璃面一律用实色层替代（底色本来就 >=0.86，磨砂几乎看不见、
// 纯烧 GPU）。只保留单条导航栏的系统磨砂（产物页标题栏等），一处一层。
// 文字看清是硬要求：玻璃面底色不透明度 >=0.82（气泡/卡片 >=0.90）。

extension Font {
    /// 班马楷体按系统字阶走 Dynamic Type，而不是写死 pt
    static func app(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        let size: CGFloat
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .headline, .body: size = 17
        case .callout: size = 16
        case .subheadline: size = 15
        case .footnote: size = 13
        case .caption, .caption2: size = 12
        @unknown default: size = 17
        }
        return .custom("ZHBanMaKaiTi-W5", size: size, relativeTo: style).weight(weight)
    }
}

/// 八家头像：本地素材，圆形裁切 + 系统底色（透明底立绘在深浅色下都成立）
struct FamilyAvatar: View {
    let family: AIFamily
    var size: CGFloat = 36
    var body: some View {
        Image(family.assetName)
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .background(family.tint.opacity(0.24))
            .clipShape(Circle())
            .overlay {
                Circle().strokeBorder(family.readableTint.opacity(0.45), lineWidth: 1.2)
            }
            .accessibilityHidden(true)
    }
}

/// 身份不明的旧回复头像：通用 AI 图标，绝不借当前选中 AI 的脸
struct UnknownFamilyAvatar: View {
    var size: CGFloat = 36
    var body: some View {
        Image(systemName: "sparkles")
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .background(Color(.secondarySystemBackground))
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

/// 按固定身份显示头像：有身份显示那家，身份不明显示通用图标
struct MessageFamilyAvatar: View {
    let family: AIFamily?
    var size: CGFloat = 36
    var body: some View {
        if let family {
            FamilyAvatar(family: family, size: size)
        } else {
            UnknownFamilyAvatar(size: size)
        }
    }
}

// MARK: - 液态玻璃弹窗（sheet 背景 + 自定义对话框，替代旧式系统弹窗）
// 只用静态材质 + 渐变高光，不加无限动画/大半径模糊，避免重蹈掉帧。

/// 液态玻璃实色层（深浅色自适应）：磨砂之上再压一层够实的底，
/// 保证玻璃面上的文字对比度——浅色近白、深色近黑灰，都不透字。
enum LiquidGlass {
    /// 承载文字的玻璃底（栏/弹窗/胶囊）：不透明度 0.86~0.90
    static let solid = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.10, green: 0.10, blue: 0.13, alpha: 0.90)
            : UIColor(white: 1, alpha: 0.86)
    })
    /// 气泡/列表卡片底：更实（0.94~0.96），正文长时间阅读不累
    static let solidStrong = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.13, green: 0.13, blue: 0.16, alpha: 0.96)
            : UIColor(white: 1, alpha: 0.94)
    })
    /// 次级实色（输入框内芯/未选中胶囊）
    static let solidMuted = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.10)
            : UIColor(white: 0, alpha: 0.05)
    })
    /// 玻璃描边基色：浅色用淡黑、深色用淡白（纯白描边在浅色下看不见）
    static let edge = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.22)
            : UIColor(white: 0, alpha: 0.10)
    })
}

/// 液态玻璃面：实色层 + 家族色氛围渐变 + 镜面高光（不用实时磨砂，
/// 见文件头掉帧说明）。family 为 nil 时是中性玻璃。只作背景层，
/// 文字永远压在实色层之上。
struct LiquidGlassSurface: View {
    var family: AIFamily? = nil
    var cornerRadius: CGFloat = 20
    var strong = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(strong ? LiquidGlass.solidStrong : LiquidGlass.solid)
            if let family {
                shape.fill(LinearGradient(
                    colors: [family.primary.opacity(0.14),
                             family.secondary.opacity(0.06),
                             Color.clear],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            shape.fill(LinearGradient(
                colors: [Color.white.opacity(0.22), Color.clear],
                startPoint: .top, endPoint: .center))
        }
    }
}

private struct LiquidGlassModifier: ViewModifier {
    var family: AIFamily? = nil
    var cornerRadius: CGFloat = 20
    var strong = false
    func body(content: Content) -> some View {
        content
            .background { LiquidGlassSurface(family: family,
                                             cornerRadius: cornerRadius,
                                             strong: strong) }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55),
                                     (family?.readableTint ?? LiquidGlass.edge).opacity(0.45),
                                     LiquidGlass.edge],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.9)
            }
            .shadow(color: .black.opacity(0.10), radius: 6, y: 3)
    }
}

extension View {
    /// 统一液态玻璃卡片/栏/胶囊（大圆角传 cornerRadius: 999 即胶囊）
    func liquidGlass(family: AIFamily? = nil, cornerRadius: CGFloat = 20,
                     strong: Bool = false) -> some View {
        modifier(LiquidGlassModifier(family: family,
                                     cornerRadius: cornerRadius, strong: strong))
    }
}

/// 主界面氛围底：系统底色 + 当前家族色低饱和渐变光晕（静态，不动画不掉帧）。
/// 只作背景氛围，气泡本身是实色，不影响文字可读性；切换 AI 氛围色随之变。
struct AmbientBackground: View {
    let family: AIFamily
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        // 只留一层全屏静态渐变：三层全屏渐变再带切换动画，每帧都要
        // 重绘整屏，是滚动掉帧的底盘。切换 AI 氛围色直接换、不动画。
        ZStack {
            Color(.systemBackground)
            LinearGradient(
                colors: [family.primary.opacity(colorScheme == .dark ? 0.20 : 0.12),
                         family.secondary.opacity(colorScheme == .dark ? 0.10 : 0.05),
                         Color.clear],
                startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .ignoresSafeArea()
    }
}

/// sheet 液态玻璃背景：实色层 + 家族色渐变 + 镜面高光（不用整屏实时
/// 磨砂，sheet 内列表滚动时整屏模糊是最贵的掉帧源之一）。
/// 实色层保证 sheet 内列表文字在任何下层内容上都看得清，不再是超薄透字。
struct LiquidGlassSheetBackground: View {
    let family: AIFamily
    var body: some View {
        ZStack {
            Rectangle().fill(LiquidGlass.solid)
            LinearGradient(
                colors: [family.primary.opacity(0.14),
                         family.secondary.opacity(0.06),
                         Color.clear],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(
                colors: [Color.white.opacity(0.20), Color.clear],
                startPoint: .top, endPoint: .center)
        }
        .ignoresSafeArea()
    }
}

private struct LiquidGlassSheetModifier: ViewModifier {
    let family: AIFamily
    func body(content: Content) -> some View {
        content
            .presentationCornerRadius(32)
            .presentationDragIndicator(.visible)
            .presentationBackground { LiquidGlassSheetBackground(family: family) }
    }
}

extension View {
    /// 所有弹窗 sheet 统一液态玻璃：大圆角 + 抓手 + 玻璃背景
    func liquidGlassSheet(family: AIFamily) -> some View {
        modifier(LiquidGlassSheetModifier(family: family))
    }
    /// sheet 内的 List/Form：隐藏系统底色，让玻璃背景透出来。
    /// 导航栏不许隐藏背景：下滑时标题栏要有磨砂遮罩底，文字才可读、
    /// 不与滚上来的内容重叠看不清（产物页曾因此整排透明）。
    func liquidGlassScroll() -> some View {
        self.scrollContentBackground(.hidden)
    }
    /// sheet 内列表行（Form/insetGrouped）：够实的玻璃行底，文字对比度优先，
    /// 顶部一道镜面高光区分于旧式整块系统色
    func liquidGlassRow() -> some View {
        listRowBackground(
            ZStack {
                LiquidGlass.solidStrong
                LinearGradient(colors: [Color.white.opacity(0.14), Color.clear],
                               startPoint: .top, endPoint: .center)
            })
    }
    /// plain 列表（历史/选模型）卡片行：实色玻璃卡 + 渐变描边 + 柔和投影，
    /// 行间露出 sheet 玻璃背景；隐藏系统分隔线，卡片本身就是分隔
    func liquidGlassCardRow(family: AIFamily? = nil) -> some View {
        self.listRowSeparator(.hidden)
            .listRowBackground(
                LiquidGlassSurface(family: family, cornerRadius: 18, strong: true)
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.50),
                                             (family?.readableTint ?? LiquidGlass.edge).opacity(0.40),
                                             LiquidGlass.edge],
                                    startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 0.9)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4))
    }
}

/// 液态玻璃对话框：替代旧式系统弹窗
struct LiquidGlassDialog<Content: View, Actions: View>: View {
    let family: AIFamily
    let title: String
    var message: String? = nil
    var systemImage: String? = nil
    var iconTint: Color? = nil
    var showsContent = true
    var verticalOffset: CGFloat = 0
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(iconTint ?? family.readableTint)
                            .frame(width: 52, height: 52)
                            .background { Circle().fill(LiquidGlass.solidStrong) }
                            .overlay {
                                Circle().strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
                            }
                    }
                    Text(title)
                        .font(.app(.title3, weight: .semibold))
                        .multilineTextAlignment(.center)
                    if let message {
                        Text(message)
                            .font(.app(.subheadline))
                            .foregroundStyle(.primary.opacity(0.82))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if showsContent { content() }
                actions()
            }
            .padding(22)
            .frame(maxWidth: 340)
            .background {
                ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LiquidGlass.solidStrong)
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(
                        colors: [family.primary.opacity(0.14),
                                 family.secondary.opacity(0.06),
                                 Color.clear],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color.white.opacity(0.22), Color.clear],
                        startPoint: .top, endPoint: .center))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.60),
                                                Color.white.opacity(0.12)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.16), radius: 12, y: 6)
            .padding(.horizontal, 24)
            .offset(y: verticalOffset)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.92)))
    }
}

struct LiquidGlassDialogButton: View {
    enum Kind { case cancel, primary, destructive }
    let title: String
    var kind: Kind = .cancel
    let family: AIFamily
    let action: () -> Void

    private var gradient: [Color] {
        switch kind {
        case .cancel: return [LiquidGlass.solidMuted, LiquidGlass.solidMuted]
        case .primary: return [family.primary, family.secondary]
        case .destructive: return [Color.red, Color.red.opacity(0.72)]
        }
    }
    private var textColor: Color {
        switch kind {
        case .cancel: return .primary
        case .primary: return family.onTint
        case .destructive: return .white
        }
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.app(.body, weight: .semibold))
                .foregroundStyle(textColor)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: gradient,
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.50),
                                                    LiquidGlass.edge],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 0.8)
                }
                .shadow(color: kind == .cancel ? .clear
                        : (kind == .primary ? family.primary.opacity(0.35)
                           : Color.red.opacity(0.30)),
                        radius: 5, y: 2)
        }
        .buttonStyle(.plain)
    }
}

/// 液态玻璃主按钮（继续输出/去设置等）：家族色渐变 + 镜面高光 + 描边投影，
/// 文字色按 tint 亮度自动选黑/白（onTint），保证看得清
struct LiquidGlassPrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    let family: AIFamily
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.footnote.weight(.bold))
                }
                Text(title).font(.app(.subheadline, weight: .semibold))
            }
            .foregroundStyle(family.onTint)
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background {
                Capsule().fill(LinearGradient(
                    colors: [family.primary, family.secondary],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                Capsule().fill(LinearGradient(
                    colors: [Color.white.opacity(0.28), Color.clear],
                    startPoint: .top, endPoint: .center))
            }
            .overlay {
                Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
            }
            .shadow(color: family.primary.opacity(0.30), radius: 6, y: 3)
        }
        .buttonStyle(.plain)
    }
}

/// 液态玻璃悬浮提示胶囊：深色磨砂玻璃底 + 白字 + 家族色渐变描边，
/// 深浅色模式都高对比看得清（不用黄色文字/黄色弹窗）。
struct LiquidGlassToast: View {
    let text: String
    var family: AIFamily? = nil
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white.opacity(0.92))
            Text(text)
                .font(.app(.footnote, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .frame(maxWidth: 340)
        .background {
            let shape = RoundedRectangle(cornerRadius: 999, style: .continuous)
            shape.fill(Color.black.opacity(0.88))
            if let family {
                shape.fill(LinearGradient(
                    colors: [family.primary.opacity(0.38),
                             family.secondary.opacity(0.14),
                             Color.clear],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            shape.fill(LinearGradient(
                colors: [Color.white.opacity(0.22), Color.clear],
                startPoint: .top, endPoint: .center))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 999, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.65),
                                 (family?.readableTint ?? Color.white).opacity(0.85),
                                 Color.white.opacity(0.25)],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.24), radius: 8, y: 4)
        .accessibilityLabel(text)
    }
}

/// 顶栏圆形玻璃图标按钮（历史/新对话/设置）
struct LiquidGlassIconButton: View {
    let systemImage: String
    let family: AIFamily
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(family.readableTint)
                .frame(width: 38, height: 38)
                .background { Circle().fill(LiquidGlass.solid) }
                .overlay {
                    Circle().strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.55),
                                                LiquidGlass.edge],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.8)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - 主界面

/// 消息列表底部哨兵在滚动坐标系里的位置（判断主人是不是滑回了底部）
private struct BottomSentinelKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
/// 消息列表可视高度
private struct ScrollViewportKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct ContentView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var draft = ""
    @State private var showHistory = false
    @State private var showSettings = false
    /// 长按某家 AI 直接弹出的那家 API 设置 sheet（一步到位，不经设置页）
    @State private var providerEditFamily: AIFamily? = nil
    /// 长按刚触发时吞掉紧随其后的点按，避免长按完又切一次家
    @State private var suppressFamilyTapUntil = Date.distantPast
    @State private var showModels = false
    @State private var showArtifacts = false
    /// 顶栏产物按钮角标数（后台收集后更新，不在流式渲染里解析历史）
    @State private var artifactBadgeCount = 0
    @State private var toast = ""
    @State private var toastTask: Task<Void, Never>?
    @FocusState private var composerFocused: Bool
    @Environment(\.scenePhase) private var scenePhase
    /// 流式跟随开关：在底部/接近底部时自动跟随输出；
    /// 主人往上滑离开底部就关掉、自由查看，滑回底部再打开。
    /// 只由主人的手势和「滑回底部」改变，内容变长本身不许把它关掉。
    @State private var followBottom = true
    /// 底部哨兵当前是否在可视区附近（滑回底部的判据）
    @State private var bottomVisible = true
    @State private var scrollViewportHeight: CGFloat = 0

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground(family: store.selectedFamily)
                VStack(spacing: 0) {
                    if store.mode == .multi {
                        familyStrip
                    }
                    messageList
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .toolbarBackground(.regularMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .tint(store.selectedFamily.readableTint)
        }
        .sheet(isPresented: $showHistory) { HistoryView().liquidGlassSheet(family: store.selectedFamily) }
        .sheet(isPresented: $showSettings) { SettingsView().liquidGlassSheet(family: store.selectedFamily) }
        .sheet(isPresented: $showModels) { ModelPickerView().liquidGlassSheet(family: store.selectedFamily) }
        .sheet(isPresented: $showArtifacts) { ArtifactsView().liquidGlassSheet(family: store.selectedFamily) }
        // 长按某家 AI：直接弹那家的模型/API 填写 sheet（地址/密钥/模型/
        // 检测/思考强度/保存都在这一张里），不再先跳设置页再点一行
        .sheet(item: $providerEditFamily) { family in
            NavigationStack {
                ProviderEditView(family: family, isSheet: true)
            }
            .liquidGlassSheet(family: family)
            .tint(family.readableTint)
        }
        // 产物角标：对话指纹变化或生成结束时后台收集一次；
        // 流式生成中不收集（指纹中途不变），不拖滚动帧率
        .task(id: "\(store.artifactsFingerprint)-\(store.isSending)") {
            guard !store.isSending else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, !store.isSending else { return }
            artifactBadgeCount = await store.artifacts().count
        }
        .onChange(of: store.toastEvent) { _, event in
            if let event { showToast(event.text) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.syncOnForeground() }
        }
    }

    // MARK: 工具栏（系统导航栏，不自绘胶囊）

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            LiquidGlassIconButton(systemImage: "list.bullet",
                                  family: store.selectedFamily,
                                  label: "历史对话") { showHistory = true }
            // 一键查看所有产物：专属产物页（全部对话交付物汇总）
            ZStack(alignment: .topTrailing) {
                LiquidGlassIconButton(systemImage: "square.stack.3d.up",
                                      family: store.selectedFamily,
                                      label: "全部产物") { showArtifacts = true }
                if artifactBadgeCount > 0 {
                    Text(artifactBadgeCount > 99 ? "99+" : "\(artifactBadgeCount)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(store.selectedFamily.onTint)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background {
                            Capsule().fill(LinearGradient(
                                colors: [store.selectedFamily.primary,
                                         store.selectedFamily.secondary],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                        .overlay {
                            Capsule().strokeBorder(Color.white.opacity(0.65), lineWidth: 0.8)
                        }
                        .offset(x: 6, y: -5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        ToolbarItem(placement: .principal) {
            Button { showModels = true } label: {
                HStack(spacing: 8) {
                    FamilyAvatar(family: store.selectedFamily, size: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 3) {
                            Text(store.selectedFamily.nickname)
                                .font(.app(.headline, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(store.selectedFamily.readableTint)
                        }
                        Text(store.currentModel.isEmpty ? "未选模型" : dispModel(store.currentModel))
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 5)
                .padding(.trailing, 12)
                .padding(.vertical, 4)
                .liquidGlass(family: store.selectedFamily, cornerRadius: 999)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("选择模型")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            LiquidGlassIconButton(systemImage: "square.and.pencil",
                                  family: store.selectedFamily,
                                  label: "新对话") {
                store.newConversation()
                composerFocused = true
            }
            LiquidGlassIconButton(systemImage: "gearshape",
                                  family: store.selectedFamily,
                                  label: "设置") { showSettings = true }
        }
    }

    // MARK: 八家切换（原生横向滚动头像条，44pt 触控区）

    private var familyStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(AIFamily.allCases) { family in
                    familyChip(family)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background {
            Rectangle().fill(LiquidGlass.solid)
            LinearGradient(colors: [store.selectedFamily.primary.opacity(0.10),
                                    Color.clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(LiquidGlass.edge).frame(height: 0.5)
        }
    }

    private func familyChip(_ family: AIFamily) -> some View {
        let selected = family == store.selectedFamily
        let configured = store.providers[family]?.isConfigured == true
        return Button {
            // 长按刚打开设置 sheet 时，松手的那一下点按不许再切家
            guard Date() >= suppressFamilyTapUntil else { return }
            store.selectFamily(family)
        } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .bottomTrailing) {
                    FamilyAvatar(family: family, size: 40)
                        .overlay {
                            Circle().strokeBorder(
                                selected ? family.readableTint : Color.clear, lineWidth: 2)
                        }
                    if configured {
                        Circle().fill(.green)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(LiquidGlass.solidStrong, lineWidth: 2))
                    }
                }
                Text(family.nickname)
                    .font(.app(.caption, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? family.readableTint : .secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(minWidth: 60, minHeight: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(family.primary.opacity(0.16))
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color.white.opacity(0.24), Color.clear],
                            startPoint: .top, endPoint: .center))
                }
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(family.readableTint.opacity(0.55), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 长按直接弹这家的 API 设置 sheet，一步到位（不再弹菜单/设置页）
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                suppressFamilyTapUntil = Date().addingTimeInterval(0.8)
                store.selectFamily(family)
                providerEditFamily = family
            })
        .accessibilityLabel("\(family.nickname) \(family.originalName)")
        .accessibilityAction(named: "设置\(family.nickname)的 API") {
            store.selectFamily(family)
            providerEditFamily = family
        }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    // MARK: 消息列表

    private var messages: [ChatMessage] {
        store.currentConversation?.messages ?? []
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if messages.isEmpty {
                    emptyState
                } else {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(messages) { message in
                            // 接手分隔只在「上一句助手」与「这一句助手」不是同一家时
                            // 出现一次；上下一致不提示，同一家连说多句也不重复提示。
                            if let handover = handoverByMessageID[message.id] {
                                handoverDivider(handover, pending: false)
                            }
                            // 每条回复只认消息自己的固定身份，不传对话/当前选中兜底。
                            // 生成中的那条带开始时刻显示实时已用时，代码区跟随
                            // 与聊天列表共用同一个 followBottom 开关。
                            MessageRow(message: message,
                                       generationStartedAt: message.id == store.generatingID
                                           ? store.generationStartedAt : nil,
                                       codeAutoFollow: followBottom)
                                .equatable()
                                .id(message.id)
                        }
                        // 还没发下一句、但已切换到别家：末尾提示一次由谁接手；
                        // 切回上一句那家，提示自动消失。
                        if let pending = store.pendingHandoverFamily {
                            handoverDivider(pending, pending: true)
                                .id("handover-pending")
                        }
                        if store.isSending, messages.last?.content.isEmpty == true {
                            typingRow.id("typing")
                        }
                        if let continueID = store.continueMessageID, !store.isSending,
                           messages.contains(where: { $0.id == continueID }) {
                            LiquidGlassPrimaryButton(
                                title: "继续输出", systemImage: "play.fill",
                                family: messages.last?.resolvedFamily ?? store.selectedFamily) {
                                followBottom = true
                                store.continueOutput()
                            }
                            .padding(.leading, 44)
                        }
                        // 底部哨兵：自动跟随滚到它（真正的列表末尾），
                        // 它在滚动坐标系里的位置用来判断主人是否滑回了底部
                        Color.clear
                            .frame(height: 1)
                            .id("chat-bottom")
                            .background {
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: BottomSentinelKey.self,
                                        value: geo.frame(in: .named("chatScroll")).minY)
                                }
                            }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
            }
            .coordinateSpace(name: "chatScroll")
            .background {
                GeometryReader { geo in
                    Color.clear.preference(key: ScrollViewportKey.self,
                                           value: geo.size.height)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            // 主人往上滑（手指下拖看历史）立刻停掉自动跟随，自由查看；
            // 生成中再多新内容也不许把视图拽走。往下滑回底部由哨兵恢复跟随。
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        if value.translation.height > 6, followBottom {
                            followBottom = false
                        }
                    }
                    .onEnded { value in
                        // 只有往下滑回底部（手指上推）且已到底部附近才恢复；
                        // 往上 flick 看历史时哪怕哨兵还没离开可视区也不许恢复，
                        // 否则惯性滚动还没走远就被新内容拽回去
                        if value.translation.height < 0, bottomVisible {
                            followBottom = true
                        }
                    }
            )
            .onPreferenceChange(ScrollViewportKey.self) { height in
                if abs(height - scrollViewportHeight) > 1 {
                    scrollViewportHeight = height
                }
            }
            .onPreferenceChange(BottomSentinelKey.self) { minY in
                guard scrollViewportHeight > 0 else { return }
                // 哨兵进入可视区底部 120pt 内 = 已滑回底部附近，恢复跟随。
                // 注意这里只负责「打开」：内容变长把哨兵顶远不会关掉跟随，
                // 关掉只认主人上滑手势，避免流式增长误判成离开底部。
                let visible = minY <= scrollViewportHeight + 120
                // 只在「从看不见滑到看得见」这一刻恢复跟随；
                // 一直在底部附近时不反复打开，否则刚上滑一小段
                // 还没离开底部区就被误判成滑回底部
                if visible != bottomVisible {
                    bottomVisible = visible
                    if visible { followBottom = true }
                }
            }
            .onChange(of: messages.count) { _, _ in
                // 主人自己刚发的消息：回到跟随并滚到底；助手占位/新消息
                // 只在跟随开着时滚，主人上滑看历史时不打扰
                if messages.last?.role == .user { followBottom = true }
                if followBottom { scrollToBottom(proxy) }
            }
            .onChange(of: messages.last?.content.count ?? 0) { _, _ in
                if store.isSending, followBottom {
                    scrollToBottom(proxy, animated: false)
                }
            }
            .onChange(of: store.selectedConversationID) { _, _ in
                // 换一段对话从底部看起
                followBottom = true
                DispatchQueue.main.async { scrollToBottom(proxy, animated: false) }
            }
            .onChange(of: store.pendingHandoverFamily) { _, pending in
                if pending != nil, followBottom {
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("handover-pending", anchor: .bottom)
                        }
                    }
                }
            }
            .onAppear {
                followBottom = true
                scrollToBottom(proxy, animated: false)
            }
        }
    }

    /// 需要在前面提示一次接手的消息：上一句助手与这一句助手不是同一家时，
    /// 记下这一句的 AI。上下一致、同一家连说多句都不在表里，不提示。
    /// 每条消息的身份冻结在消息本身，不看当前选中的 AI。
    private var handoverByMessageID: [String: AIFamily] {
        var result: [String: AIFamily] = [:]
        var previousFamily: AIFamily? = nil
        for message in messages where message.role == .assistant {
            // 只认消息自己的固定身份（family 优先，缺了按自己 model 推断）；
            // 身份不明不参与接手判定，更不拿对话/当前选中 AI 猜
            guard let family = message.resolvedFamily else { continue }
            if let previousFamily, previousFamily != family {
                result[message.id] = family
            }
            previousFamily = family
        }
        return result
    }

    /// 接手提示：pending=true 是「下一句由谁接手回复」，false 是已接手的那一句。
    /// 胶囊必须完整显示全文（如「下一句由大小姐接手回复」），禁止省略号截断：
    /// 不设 lineLimit(1)，文字可换行，胶囊优先占宽、两侧横线先让位，
    /// 手机窄屏/大字体下胶囊变宽或换行也把全文显示完。
    private func handoverDivider(_ family: AIFamily, pending: Bool) -> some View {
        let text = pending
            ? "下一句由\(family.nickname)接手回复"
            : "\(family.nickname)接手回复"
        return HStack(spacing: 10) {
            Rectangle().fill(family.readableTint.opacity(0.35))
                .frame(minWidth: 8, maxWidth: .infinity)
                .frame(height: 0.5)
            HStack(spacing: 6) {
                FamilyAvatar(family: family, size: 20)
                Text(text)
                    .font(.app(.footnote, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .liquidGlass(family: family, cornerRadius: 999, strong: true)
            .layoutPriority(2)
            Rectangle().fill(family.readableTint.opacity(0.35))
                .frame(minWidth: 8, maxWidth: .infinity)
                .frame(height: 0.5)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(text)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        guard !messages.isEmpty else { return }
        // 滚到列表末尾哨兵，而不是最后一条消息的底边：
        // 长回复/代码卡比屏幕还高时，锚消息底边会跳到奇怪的位置
        if animated {
            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("chat-bottom", anchor: .bottom) }
        } else {
            proxy.scrollTo("chat-bottom", anchor: .bottom)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            FamilyAvatar(family: store.selectedFamily, size: 88)
            Text(store.selectedFamily.nickname)
                .font(.app(.title2, weight: .semibold))
                .foregroundStyle(.primary)
            Text(store.selectedFamily.tagline)
                .font(.app(.subheadline))
                .foregroundStyle(.secondary)
            if !store.isConfigured {
                LiquidGlassPrimaryButton(title: "去设置 API",
                                         family: store.selectedFamily) {
                    showSettings = true
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 28)
        .liquidGlass(family: store.selectedFamily, cornerRadius: 32, strong: true)
        .padding(.top, 56)
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity)
    }

    private var typingRow: some View {
        HStack(alignment: .top, spacing: 10) {
            // 生成中头像冻结为这条消息当时的 AI，中途切换不换脸
            MessageFamilyAvatar(family: messages.last?.resolvedFamily, size: 30)
            ProgressView()
                .controlSize(.small)
                .padding(.top, 6)
            Spacer()
        }
    }

    // MARK: 输入栏（系统材质底栏 + 圆角输入框）

    private var composer: some View {
        VStack(spacing: 8) {
            if !toast.isEmpty {
                LiquidGlassToast(text: toast, family: store.selectedFamily)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("发消息给\(store.selectedFamily.nickname)…", text: $draft, axis: .vertical)
                    .font(.app(.body))
                    .lineLimit(1...6)
                    .focused($composerFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(LiquidGlass.solidMuted,
                                in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(
                                composerFocused
                                    ? store.selectedFamily.readableTint.opacity(0.65)
                                    : LiquidGlass.edge,
                                lineWidth: composerFocused ? 1.2 : 0.7)
                    }
                    .submitLabel(.send)
                    .onSubmit(sendDraft)
                if store.isSending {
                    Button {
                        store.stopGenerating()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(store.selectedFamily.onTint)
                            .frame(width: 40, height: 40)
                            .background {
                                Circle().fill(LinearGradient(
                                    colors: [store.selectedFamily.primary,
                                             store.selectedFamily.secondary],
                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                                Circle().fill(LinearGradient(
                                    colors: [Color.white.opacity(0.28), Color.clear],
                                    startPoint: .top, endPoint: .center))
                            }
                            .overlay { Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8) }
                            .shadow(color: store.selectedFamily.primary.opacity(0.30),
                                    radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("停止生成")
                } else {
                    Button(action: sendDraft) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(canSend ? store.selectedFamily.onTint : Color.secondary)
                            .frame(width: 40, height: 40)
                            .background {
                                if canSend {
                                    Circle().fill(LinearGradient(
                                        colors: [store.selectedFamily.primary,
                                                 store.selectedFamily.secondary],
                                        startPoint: .topLeading, endPoint: .bottomTrailing))
                                    Circle().fill(LinearGradient(
                                        colors: [Color.white.opacity(0.28), Color.clear],
                                        startPoint: .top, endPoint: .center))
                                } else {
                                    Circle().fill(LiquidGlass.solidMuted)
                                }
                            }
                            .overlay { Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8) }
                            .shadow(color: canSend
                                    ? store.selectedFamily.primary.opacity(0.30) : .clear,
                                    radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel("发送")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .liquidGlass(family: store.selectedFamily, cornerRadius: 28)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
        .animation(.easeInOut(duration: 0.2), value: toast)
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendDraft() {
        guard canSend else { return }
        let text = draft
        draft = ""
        store.send(text)
    }

    /// 提示悬浮气泡，2 秒自动消失
    private func showToast(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        toast = value
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            toast = ""
        }
    }
}

// MARK: - 消息行（每条消息按它当时 AI 的身份显示；收发都有完整气泡边框）

struct MessageRow: View, Equatable {
    static func == (a: MessageRow, b: MessageRow) -> Bool {
        a.message == b.message
            && a.generationStartedAt == b.generationStartedAt
            && a.codeAutoFollow == b.codeAutoFollow
    }
    let message: ChatMessage
    /// 这条正在生成时的开始时刻（实时已用时）；非生成中为 nil
    var generationStartedAt: Date? = nil
    /// 聊天列表是否在跟随底部（代码区内部跟随与之同步）
    var codeAutoFollow: Bool = true

    /// 固定身份：只认这条消息自己的 family，缺了只按它自己的 model 推断；
    /// 都没有为 nil（通用 AI 显示）。切换当前 AI/模型、刷新、重开对话都不变。
    private var family: AIFamily? { message.resolvedFamily }
    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var readable: Color { family?.readableTint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }

    var body: some View {
        if message.role == .user {
            HStack(alignment: .bottom, spacing: 8) {
                Spacer(minLength: 48)
                Text(message.content)
                    .font(.app(.body))
                    .foregroundStyle(UserBubble.textColor)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(LinearGradient(
                                colors: UserBubble.rainbow,
                                startPoint: .leading, endPoint: .trailing))
                        // 顶部镜面高光 + 轻微提亮：彩虹仍完整，近黑文字对比更稳
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(LinearGradient(
                                colors: [Color.white.opacity(0.30),
                                         Color.white.opacity(0.06),
                                         Color.clear],
                                startPoint: .top, endPoint: .bottom))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [Color.white.opacity(0.65),
                                                        Color.white.opacity(0.25)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 0.9)
                    }
                    .shadow(color: Color.purple.opacity(0.22), radius: 5, y: 2)
            }
        } else {
            HStack(alignment: .top, spacing: 10) {
                MessageFamilyAvatar(family: family, size: 30)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(family?.nickname ?? "AI")
                            .font(.app(.footnote, weight: .semibold))
                            .foregroundStyle(readable)
                            .lineLimit(1)
                            .layoutPriority(1)
                        thinkingBadge
                        if let model = message.model, !model.isEmpty {
                            Text(dispModel(model))
                                .font(.app(.caption))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        durationLabel
                    }
                    Group {
                        if message.content.isEmpty {
                            ProgressView().controlSize(.small)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                        } else {
                            RichContentView(text: message.content, family: family,
                                            codeAutoFollow: generationStartedAt != nil && codeAutoFollow)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background { assistantBubble }
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(readable.opacity(0.35), lineWidth: 0.9)
                    }
                    .shadow(color: primary.opacity(0.12), radius: 5, y: 2)
                }
                Spacer(minLength: 0)
            }
            // 气泡内链接/代码图标跟随这条消息那家的强调色，不跟当前选中走
            .tint(readable)
        }
    }

    /// 思考强度徽章（气泡上方名字行、外号后醒目胶囊，不遮挡正文）：
    /// 每条 AI 回复都显示——实际用的强度「思考 · 高/中/低/默认」，
    /// 生成中和完成后都显示；旧历史没记录的标「思考 · 默认（未记录）」，
    /// 可见但不编造实际强度。App 自己的提示不是 AI 回复，不标。
    /// 家族色渐变底，文字按 tint 亮度自动选黑/白（嘎啦嘛黑底白字）。
    @ViewBuilder
    private var thinkingBadge: some View {
        if !message.isAppNotice, let label = message.thinkingEffortBubbleLabel {
            Text(label)
                .font(.app(.caption, weight: .bold))
                .foregroundStyle(family?.onTint ?? Color.white)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background {
                    Capsule().fill(LinearGradient(
                        colors: [primary, secondary],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    Capsule().fill(LinearGradient(
                        colors: [Color.white.opacity(0.28), Color.clear],
                        startPoint: .top, endPoint: .center))
                }
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.50), lineWidth: 0.8)
                }
                .layoutPriority(2)
                .accessibilityLabel(message.thinkingEffortRecorded == true
                                    ? "思考强度\(message.thinkingEffort?.label ?? "默认")"
                                    : "思考强度默认，未记录")
        }
    }

    /// 回复耗时（气泡上方名字行）：生成中实时走已用时，完成后固定总耗时；
    /// 旧历史没有耗时数据就不显示，绝不编造。续写时已用时在原耗时上累加。
    @ViewBuilder
    private var durationLabel: some View {
        if let startedAt = generationStartedAt {
            TimelineView(.periodic(from: startedAt, by: 0.1)) { context in
                let elapsed = (message.durationSeconds ?? 0)
                    + max(0, context.date.timeIntervalSince(startedAt))
                Label(dispDuration(elapsed), systemImage: "clock")
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        } else if let duration = message.durationSeconds, duration > 0 {
            Label(dispDuration(duration), systemImage: "clock")
                .font(.app(.caption))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    /// 助手气泡：液态玻璃实色底（0.94~0.96 不透明，正文对比度优先；
    /// 静态渐变不用大面积材质，流式滚动不掉帧），完整四角大圆角
    private var assistantBubble: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LiquidGlass.solidStrong)
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(
                    colors: [primary.opacity(0.13),
                             secondary.opacity(0.05),
                             Color.clear],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

// MARK: - 富内容：正文 / 代码块 / 媒体（分段解析在 Models.parseRichSegments，
// 未闭合围栏、续写重启围栏、裸 HTML 都修复成代码交付，旧历史也能看）

struct RichContentView: View {
    let text: String
    let family: AIFamily?
    /// 这条正在生成且聊天列表在跟随底部时，代码区内部也跟随输出
    var codeAutoFollow: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 用序号作 id：内容 hash 作 id 会在流式/合并时让代码卡反复重建甚至空白
            ForEach(Array(parseRichSegments(text).enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .text(let s): TextWithMedia(text: s)
                case .code(let lang, let code):
                    CodeBlockView(lang: lang, code: code, family: family,
                                  autoFollow: codeAutoFollow)
                }
            }
        }
    }
}

struct TextWithMedia: View {
    let text: String

    /// 正则只编译一次：流式每帧重编译正则扫全文是纯浪费
    private static let urlRegex = try? NSRegularExpression(
        pattern: "https?://[^\\s)\"'<>]+")

    var urls: [URL] {
        guard text.contains("http"), let regex = Self.urlRegex else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap {
            Range($0.range, in: text).flatMap { URL(string: String(text[$0])) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text)
                .font(.app(.body))
                .lineSpacing(2)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(urls, id: \.absoluteString) { url in MediaRow(url: url) }
        }
    }
}

/// 远程图片降采样缓存：气泡/产物卡只显示几百 pt，却把几千像素原图
/// 整张解码进内存是滚动掉帧和内存暴涨的来源。按显示尺寸用 ImageIO
/// 缩略图通道解码（不先解全图），结果进 NSCache，滑回来不重解。
final class RemoteImageCache: @unchecked Sendable {
    static let shared = RemoteImageCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(for url: URL, maxPixel: CGFloat) async -> UIImage? {
        let key = "\(url.absoluteString)|\(Int(maxPixel))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = Self.downsampled(data: data, maxPixel: maxPixel)
        else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    static func downsampled(data: Data, maxPixel: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(
                source, 0, options as CFDictionary)
        else { return UIImage(data: data) }
        return UIImage(cgImage: cg)
    }
}

struct DownsampledRemoteImage: View {
    let url: URL
    var maxPixel: CGFloat = 900
    var placeholderHeight: CGFloat = 140
    @State private var image: UIImage? = nil

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ProgressView().frame(maxWidth: .infinity)
                    .frame(height: placeholderHeight)
            }
        }
        .task(id: url) {
            image = await RemoteImageCache.shared.image(for: url, maxPixel: maxPixel)
        }
    }
}

struct MediaRow: View {
    let url: URL
    @State private var showFullImage = false
    @State private var showFullVideo = false
    /// 播放器只建一次：以前写在 body 里，每次重绘都新建 AVPlayer，
    /// 流式输出时气泡每帧重绘就每帧新建播放器，必掉帧
    @State private var player: AVPlayer? = nil
    private var ext: String { url.pathExtension.lowercased() }

    private func ensurePlayer() -> AVPlayer {
        if let player { return player }
        let created = AVPlayer(url: url)
        player = created
        return created
    }

    var body: some View {
        Group {
            if ["png", "jpg", "jpeg", "webp", "gif", "bmp"].contains(ext) {
                DownsampledRemoteImage(url: url, maxPixel: 780, placeholderHeight: 140)
                .frame(maxHeight: 260)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onTapGesture { showFullImage = true }
                .fullScreenCover(isPresented: $showFullImage) {
                    ZoomableImageView(url: url) { showFullImage = false }
                }
            } else if ["mp4", "mov", "m4v", "webm"].contains(ext) {
                Group {
                    if let player {
                        VideoPlayer(player: player)
                    } else {
                        ZStack {
                            Color.black.opacity(0.85)
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 48))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .onTapGesture { ensurePlayer().play() }
                        .accessibilityLabel("播放视频")
                    }
                }
                    .frame(height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        Button { showFullVideo = true } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background { Circle().fill(Color.black.opacity(0.45)) }
                        }
                        .padding(8)
                        .accessibilityLabel("全屏放大查看视频")
                    }
                .fullScreenCover(isPresented: $showFullVideo) {
                    ZoomableVideoView(url: url) { showFullVideo = false }
                }
                .onDisappear { player?.pause() }
            } else if ["mp3", "wav", "m4a", "aac", "ogg"].contains(ext) {
                Group {
                    if let player {
                        VideoPlayer(player: player)
                    } else {
                        Button { ensurePlayer().play() } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 30))
                                Text(url.lastPathComponent.isEmpty ? "播放音频" : url.lastPathComponent)
                                    .font(.app(.subheadline))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                    .frame(height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onDisappear { player?.pause() }
            } else {
                Link(destination: url) {
                    HStack(spacing: 10) {
                        Image(systemName: ["html", "htm"].contains(ext) ? "globe" : "doc")
                            .foregroundStyle(.tint)
                        Text(url.lastPathComponent.isEmpty ? "打开文件" : url.lastPathComponent)
                            .font(.app(.subheadline))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(LiquidGlass.solidMuted,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(LiquidGlass.edge, lineWidth: 0.7)
                    }
                }
            }
        }
    }
}

/// 图片全屏查看：双指捏合放大/缩小、放大后拖动、双击放大/还原，右上角关闭
struct ZoomableImageView: View {
    let url: URL
    let onClose: () -> Void
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            ZoomableRemoteImage(url: url)
                .ignoresSafeArea()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background { Circle().fill(Color.black.opacity(0.45)) }
            }
            .padding(.top, 12)
            .padding(.trailing, 16)
            .accessibilityLabel("关闭")
        }
    }
}

/// UIScrollView 原生缩放：捏合/拖动/双击都走系统手势，不自己算变换
struct ZoomableRemoteImage: UIViewRepresentable {
    let url: URL

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var imageView: UIImageView?
        var loadTask: URLSessionDataTask?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            center(scrollView)
        }

        func center(_ scrollView: UIScrollView) {
            guard let imageView else { return }
            let horizontal = max(0, (scrollView.bounds.width - imageView.frame.width) / 2)
            let vertical = max(0, (scrollView.bounds.height - imageView.frame.height) / 2)
            scrollView.contentInset = UIEdgeInsets(top: vertical, left: horizontal,
                                                   bottom: vertical, right: horizontal)
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView else { return }
            if scrollView.zoomScale > scrollView.minimumZoomScale + 0.01 {
                scrollView.setZoomScale(scrollView.minimumZoomScale, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let scale = min(2.5, scrollView.maximumZoomScale)
                let size = CGSize(width: scrollView.bounds.width / scale,
                                  height: scrollView.bounds.height / scale)
                let rect = CGRect(x: point.x - size.width / 2,
                                  y: point.y - size.height / 2,
                                  width: size.width, height: size.height)
                scrollView.zoom(to: rect, animated: true)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.backgroundColor = .black
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 5
        scrollView.bouncesZoom = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scrollView.addSubview(imageView)
        context.coordinator.imageView = imageView

        let spinner = UIActivityIndicatorView(style: .large)
        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerYAnchor)
        ])
        spinner.startAnimating()

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        context.coordinator.loadTask = URLSession.shared.dataTask(with: url) { data, _, _ in
            DispatchQueue.main.async {
                spinner.stopAnimating()
                spinner.removeFromSuperview()
                // 全屏捏合需要清晰，但几千万像素原图整张解码会卡；
                // 上限 4096px 足够放大看清，解码走缩略图通道
                if let data, let image = RemoteImageCache.downsampled(data: data, maxPixel: 4096) {
                    imageView.image = image
                    imageView.frame = scrollView.bounds
                    scrollView.contentSize = scrollView.bounds.size
                    context.coordinator.center(scrollView)
                }
            }
        }
        context.coordinator.loadTask?.resume()
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        // 未放大时图片铺满可视区（旋转/尺寸变化后重新适配）
        if scrollView.zoomScale <= scrollView.minimumZoomScale + 0.01,
           let imageView = context.coordinator.imageView,
           imageView.image != nil {
            imageView.frame = scrollView.bounds
            scrollView.contentSize = scrollView.bounds.size
            context.coordinator.center(scrollView)
        }
    }

    static func dismantleUIView(_ scrollView: UIScrollView, coordinator: Coordinator) {
        coordinator.loadTask?.cancel()
    }
}

/// 视频全屏查看：双指捏合放大/缩小、放大后拖动、双击放大/还原；
/// 播放控制仍用系统 VideoPlayer（进度/暂停都在），右上角关闭
struct ZoomableVideoView: View {
    let url: URL
    let onClose: () -> Void
    @State private var player: AVPlayer
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    init(url: URL, onClose: @escaping () -> Void) {
        self.url = url
        self.onClose = onClose
        _player = State(initialValue: AVPlayer(url: url))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            VideoPlayer(player: player)
                .scaleEffect(scale)
                .offset(offset)
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            scale = min(5, max(1, lastScale * value))
                        }
                        .onEnded { _ in
                            lastScale = scale
                            if scale <= 1.01 { resetZoom() }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            guard scale > 1.01 else { return }
                            offset = CGSize(
                                width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height)
                        }
                        .onEnded { _ in lastOffset = offset }
                )
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            if scale > 1.01 { resetZoom() }
                            else { scale = 2.5; lastScale = 2.5 }
                        }
                    }
                )
                .ignoresSafeArea()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background { Circle().fill(Color.black.opacity(0.45)) }
            }
            .padding(.top, 12)
            .padding(.trailing, 16)
            .accessibilityLabel("关闭")
        }
        .onAppear { player.play() }
        .onDisappear { player.pause() }
    }

    private func resetZoom() {
        scale = 1
        lastScale = 1
        offset = .zero
        lastOffset = .zero
    }
}

// MARK: - 代码块（原生卡片：标题行 + 系统 Menu 操作 + 等宽滚动区）

struct CodeBlockView: View {
    let lang: String
    let code: String
    let family: AIFamily?
    /// 生成中且聊天列表在跟随底部时，代码区内部跟随输出
    var autoFollow: Bool = false
    private var primary: Color { family?.readableTint ?? Color(.systemGray) }
    @State private var showFullCode = false
    @State private var showPreview = false
    @State private var copied = false

    private var isHTML: Bool {
        // 只看语言和开头一小段：以前每次重绘把整份代码 lowercased 两遍
        // 再全文搜索，长 HTML 流式输出时每帧都烧一遍全文
        if ["html", "htm"].contains(lang.lowercased()) { return true }
        let head = code.prefix(1024).lowercased()
        return head.contains("<html") || head.contains("<!doctype html")
    }
    /// 行数按字节数换行，不切分出整份子串数组
    private var lineCount: Int {
        code.isEmpty ? 0 : code.utf8.lazy.filter { $0 == 10 }.count + 1
    }
    private var title: String { deliveryTitle(lang: lang, code: code) }

    private func headerButton(_ systemImage: String, label: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(primary)
                .frame(width: 34, height: 34)
                .background(LiquidGlass.solidMuted, in: Circle())
                .overlay { Circle().strokeBorder(LiquidGlass.edge, lineWidth: 0.7) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: isHTML ? "globe" : "chevron.left.forwardslash.chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(primary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.app(.footnote, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(lang.isEmpty ? "text" : lang) · \(lineCount) 行")
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                // 操作按钮常显在代码顶栏，不藏进菜单：代码区万一没渲染出来也能点开看
                if isHTML {
                    headerButton("play.fill", label: "全屏查看可视化界面") { showPreview = true }
                }
                headerButton("arrow.up.left.and.arrow.down.right", label: "全屏查看代码") {
                    showFullCode = true
                }
                headerButton(copied ? "checkmark" : "doc.on.doc",
                             label: copied ? "已复制" : "复制代码") {
                    UIPasteboard.general.string = code
                    copied = true
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.vertical, 8)

            Divider()

            if code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("代码还没生成完，点「继续输出」接着写")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // 用 UITextView 渲染代码：第一份 HTML 往往最长，
                // SwiftUI Text + fixedSize 遇到超长行/大段代码会整块空白
                // （只剩一个空对话框），UITextView 不会，第一份和第二份一样显示。
                // 跟随生成时上屏全文增量追加；不跟随的超长代码只上屏
                // 开头 16000 字预览，历史滚动不整份排版，复制/全屏仍是全文。
                CodeTextView(code: autoFollow || code.count <= 16000
                                 ? code : String(code.prefix(16000)),
                             autoFollow: autoFollow, initialFollow: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 240)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LiquidGlass.solidMuted)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(primary.opacity(0.35), lineWidth: 0.8)
        }
        .fullScreenCover(isPresented: $showFullCode) {
            FullCodeView(title: title, code: code)
        }
        .fullScreenCover(isPresented: $showPreview) {
            HTMLPreviewView(title: title, html: code)
        }
    }
}

/// 代码文本视图（UITextView）：超长行/大段 HTML 也完整渲染、可选中复制。
/// 内部滚动与聊天列表同一套规则：贴着底部就跟随代码输出往下滚；
/// 主人在代码区往上滑就停在原地自由看，新代码不拽走位置；
/// 滑回代码底部恢复跟随。autoFollow 是聊天列表那边的跟随开关
/// （主人上滑看历史时，正在生成的代码卡内部也不许自己跳）。
struct CodeTextView: UIViewRepresentable {
    let code: String
    var autoFollow: Bool = true
    /// 刚出现时是否默认跟随：聊天里的代码卡是，全屏查看不是（从头看起，
    /// 主人自己滑到代码底部后才开始跟随）
    var initialFollow: Bool = false

    final class Coordinator: NSObject, UITextViewDelegate {
        /// 是否贴着代码底部跟随（只由主人自己的滚动改变，
        /// 程序滚到底部不算主人表态）
        var followBottom: Bool
        /// 当前已上屏的代码：流式只往尾部追加新增的一截，
        /// 不整份重设 text、不整份重排版
        var currentCode = ""
        init(followBottom: Bool) { self.followBottom = followBottom }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            // 只认主人手势引起的滚动：上滑离开底部停跟随，滑回底部恢复
            guard scrollView.isTracking || scrollView.isDragging
                    || scrollView.isDecelerating else { return }
            let distanceToBottom = scrollView.contentSize.height
                - scrollView.bounds.height - scrollView.contentOffset.y
            followBottom = distanceToBottom <= 60
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(followBottom: initialFollow) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        view.textColor = .label
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        view.textContainer.lineFragmentPadding = 0
        view.alwaysBounceVertical = true
        view.showsVerticalScrollIndicator = true
        view.delegate = context.coordinator
        // 长代码懒排版：只排看得见的部分，不整份 ensureLayout
        view.layoutManager.allowsNonContiguousLayout = true
        view.text = code
        context.coordinator.currentCode = code
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let old = context.coordinator.currentCode
        guard old != code else { return }
        // 先记下更新前的状态：贴底跟随还是停在主人看的位置
        let shouldFollow = autoFollow && context.coordinator.followBottom
        let offset = view.contentOffset
        if !old.isEmpty, code.hasPrefix(old) {
            // 流式增量：只追加新到的一截。以前每 80ms 整份重设 text
            // 再 ensureLayout 全文，长代码越写越卡、帧率直接崩
            let suffix = String(code.dropFirst(old.count))
            view.textStorage.append(NSAttributedString(
                string: suffix,
                attributes: [.font: UIFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                             .foregroundColor: UIColor.label]))
        } else {
            view.text = code
            if !shouldFollow {
                // 自由查看：保留主人正在看的位置，内容变长不拽走
                view.contentOffset = offset
            }
        }
        context.coordinator.currentCode = code
        if shouldFollow {
            // 跟随输出：滚到代码最新一行（不靠 contentSize 全量排版）
            let length = (code as NSString).length
            if length > 0 {
                view.scrollRangeToVisible(NSRange(location: length - 1, length: 1))
            }
        }
    }
}

struct FullCodeView: View {
    let title: String
    let code: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            CodeTextView(code: code)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.regularMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(copied ? "已复制" : "全选复制") {
                        UIPasteboard.general.string = code
                        copied = true
                    }
                }
            }
        }
    }
}

struct HTMLPreviewView: View {
    let title: String
    var html: String = ""
    /// 网页链接产物全屏直接加载地址（与 html 二选一）
    var url: URL? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // 标题栏是独立一排、网页在它下面开始：以前网页铺到标题栏
        // 底下，交付网页顶部（尤其自带 fixed 顶栏的）被标题遮住。
        // 现在内容顶部留足空间，标题栏有实底磨砂、不与网页叠加。
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button("关闭") { dismiss() }
                    .font(.app(.body, weight: .semibold))
                Text(title)
                    .font(.app(.headline, weight: .semibold))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .center)
                // 右侧占位与「关闭」等宽，标题居中不偏
                Text("关闭")
                    .font(.app(.body, weight: .semibold))
                    .hidden()
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background {
                Rectangle().fill(.regularMaterial)
                Rectangle().fill(LiquidGlass.solid)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(LiquidGlass.edge).frame(height: 0.5)
            }
            WebView(html: html, url: url)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(.systemBackground))
        .ignoresSafeArea(edges: .bottom)
    }
}

struct WebView: UIViewRepresentable {
    var html: String = ""
    /// 网页链接产物直接加载这个地址（与 html 二选一，url 优先）
    var url: URL? = nil
    /// 产物页卡片内嵌预览关掉网页自身滚动，让产物列表能正常滑；
    /// 全屏打开时开启，捏合放大/页面滚动都恢复。动画和点击不受影响。
    var scrollEnabled: Bool = true

    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedHTML = ""
        var loadedURL: URL? = nil
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // 页面加载后 WKWebView 会按 viewport 重置缩放范围，再放开一次，
            // 保证双指捏合能放大/缩小（不影响页面动画和操作）
            WebView.applyZoomScales(webView)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    static func applyZoomScales(_ view: WKWebView) {
        view.scrollView.minimumZoomScale = 0.5
        view.scrollView.maximumZoomScale = 5
        view.scrollView.bouncesZoom = true
        view.scrollView.pinchGestureRecognizer?.isEnabled = true
    }

    /// 交付 HTML 常带 maximum-scale=1 / user-scalable=no 锁缩放，
    /// 加载前把 viewport 改写成允许缩放；没有 viewport 就补一个。
    /// 只动 viewport 这一行，不碰页面其余内容/动画/脚本。
    static func zoomableHTML(_ html: String) -> String {
        let meta = "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1, maximum-scale=5, user-scalable=yes\">"
        let viewportPattern = "<meta[^>]*name\\s*=\\s*[\"']viewport[\"'][^>]*>"
        if let range = html.range(of: viewportPattern,
                                  options: [.regularExpression, .caseInsensitive]) {
            return html.replacingCharacters(in: range, with: meta)
        }
        if let head = html.range(of: "<head[^>]*>",
                                 options: [.regularExpression, .caseInsensitive]) {
            return html.replacingCharacters(in: head, with: String(html[head]) + meta)
        }
        return meta + html
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // 兜底：页面脚本动态改 viewport 锁缩放时，加载完再放开一次。
        // 只改 viewport 的 maximum-scale/user-scalable，不注入其他逻辑，
        // 不设消息通道，交付页与 App 仍隔离。
        let script = WKUserScript(source: """
            (function(){var m=document.querySelector('meta[name="viewport"]');            if(!m){m=document.createElement('meta');m.name='viewport';            document.head&&document.head.appendChild(m);}            var c=(m.getAttribute('content')||'width=device-width, initial-scale=1')            .split(',').map(function(s){return s.trim();})            .filter(function(s){return s&&!/^(maximum-scale|minimum-scale|user-scalable)/i.test(s);});            c.push('maximum-scale=5');c.push('user-scalable=yes');            m.setAttribute('content',c.join(', '));})();
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)
        let view = WKWebView(frame: .zero, configuration: config)
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = context.coordinator
        view.backgroundColor = .systemBackground
        view.isOpaque = true
        // 顶部空间由外层标题栏留足，网页内部不再叠加系统安全区内边距，
        // 免得交付页顶部被双重内边距/标题栏遮挡或顶出空白
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.isScrollEnabled = scrollEnabled
        // 卡片内嵌预览时网页不抢手势，产物列表在卡片上也能正常滑；
        // 全屏时滚动和捏合都恢复
        view.scrollView.panGestureRecognizer.isEnabled = scrollEnabled
        Self.applyZoomScales(view)
        view.scrollView.pinchGestureRecognizer?.isEnabled = scrollEnabled
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        view.scrollView.isScrollEnabled = scrollEnabled
        view.scrollView.panGestureRecognizer.isEnabled = scrollEnabled
        view.scrollView.pinchGestureRecognizer?.isEnabled = scrollEnabled
        if let url {
            // 同一个地址不重载，避免动画/操作被刷新打断
            if context.coordinator.loadedURL == url { return }
            context.coordinator.loadedURL = url
            view.load(URLRequest(url: url))
            return
        }
        // 内容没变不重载，避免动画/操作被刷新打断
        if context.coordinator.loadedHTML == html { return }
        context.coordinator.loadedHTML = html
        view.loadHTMLString(Self.zoomableHTML(html), baseURL: nil)
    }
}

// MARK: - 历史对话（原生 List：左滑删除、长按菜单、搜索）

struct HistoryView: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var renaming: Conversation?
    @State private var renameText = ""
    @State private var deleting: Conversation?
    @FocusState private var renameFocused: Bool

    private var filtered: [Conversation] {
        let all = store.historyConversations
        guard !search.isEmpty else { return all }
        return all.filter {
            $0.title.localizedCaseInsensitiveContains(search)
                || $0.lastPreview.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        ZStack {
        NavigationStack {
            Group {
                if filtered.isEmpty {
                    ContentUnavailableView(
                        search.isEmpty ? "暂无对话" : "没有找到对话",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text(search.isEmpty ? "点右上角开始一段新对话" : "换个关键词试试"))
                } else {
                    List {
                        ForEach(filtered) { conv in
                            row(conv)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .liquidGlassScroll()
            .navigationTitle("历史对话")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "搜索对话")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        store.newConversation()
                        dismiss()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("新对话")
                }
            }
        }
        if renaming != nil {
            LiquidGlassDialog(
                family: store.selectedFamily,
                title: "重命名对话",
                systemImage: "pencil",
                verticalOffset: -70,
                onDismiss: { renaming = nil },
                content: {
                    TextField("对话名称", text: $renameText)
                        .font(.app(.body))
                        .focused($renameFocused)
                        .submitLabel(.done)
                        .onSubmit { saveRename() }
                        .padding(.horizontal, 14)
                        .frame(height: 50)
                        .background(LiquidGlass.solidMuted,
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
                        }
                },
                actions: {
                    HStack(spacing: 12) {
                        LiquidGlassDialogButton(title: "取消", family: store.selectedFamily) {
                            renaming = nil
                        }
                        LiquidGlassDialogButton(title: "保存", kind: .primary,
                                                family: store.selectedFamily) {
                            saveRename()
                        }
                    }
                })
            .onAppear { renameFocused = true }
            .zIndex(1)
        }
        if deleting != nil {
            LiquidGlassDialog(
                family: store.selectedFamily,
                title: "删除这条对话？",
                message: "删除后会移到网页后台回收站，可在后台恢复。",
                systemImage: "trash",
                iconTint: .red,
                showsContent: false,
                onDismiss: { deleting = nil },
                content: { EmptyView() },
                actions: {
                    HStack(spacing: 12) {
                        LiquidGlassDialogButton(title: "取消", family: store.selectedFamily) {
                            deleting = nil
                        }
                        LiquidGlassDialogButton(title: "删除", kind: .destructive,
                                                family: store.selectedFamily) {
                            if let conv = deleting { store.deleteConversation(conv) }
                            deleting = nil
                        }
                    }
                })
            .zIndex(1)
        }
        }
        .tint(store.selectedFamily.readableTint)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: renaming?.id)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: deleting?.id)
    }

    private func saveRename() {
        if let conv = renaming { store.renameConversation(conv, title: renameText) }
        renaming = nil
    }

    private func row(_ conv: Conversation) -> some View {
        Button {
            store.selectConversation(conv)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                // 标题标注固定为命名/第一句回复那家，不跟最后一句或当前选中走
                MessageFamilyAvatar(family: conv.labelFamily, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(conv.title)
                        .font(.app(.body, weight: .medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !conv.lastPreview.isEmpty {
                        Text(conv.lastPreview)
                            .font(.app(.subheadline))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text(metaLine(conv))
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if conv.id == store.currentConversation?.id {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                deleting = conv
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                renameText = conv.title
                renaming = conv
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            .tint(.orange)
        }
        .contextMenu {
            Button {
                renameText = conv.title
                renaming = conv
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            Button(role: .destructive) {
                deleting = conv
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .liquidGlassCardRow(family: conv.labelFamily)
    }

    private static let metaFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private func metaLine(_ conv: Conversation) -> String {
        let date = Date(timeIntervalSince1970: conv.updatedAt / 1000)
        let formatter = Self.metaFormatter
        // 标注模型固定为第一句回复当时用的，不跟最新一家/当前选中走
        let model = conv.labelModel.map(dispModel) ?? conv.labelFamily?.nickname ?? "AI"
        return "\(model) · \(conv.messages.count) 条 · \(formatter.string(from: date))"
    }
}

// MARK: - 选模型（原生 List + 搜索 + 打钩）

struct ModelPickerView: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var detecting = false
    @State private var detectError = ""
    @State private var toast = ""
    @State private var toastTask: Task<Void, Never>?
    @State private var effortSelection: ThinkingEffort? = nil
    @State private var effortPickerID = UUID()

    private var models: [String] {
        var all = store.currentModels
        // 当前选中的模型哪怕不在已读列表里也立即显示，不用先刷新才看得到
        if !store.currentModel.isEmpty, !all.contains(store.currentModel) {
            all.insert(store.currentModel, at: 0)
        }
        guard !search.isEmpty else { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(search) }
    }

    /// 思考强度选择（当前这家单独保存同步；默认 = 不指定、模型自己定。
    /// 已实证不支持的模型选低/中/高直接拦截：分段弹回原档 + 页内
    /// 液态玻璃悬浮提示，不静默不生效、不假装生效）
    private var thinkingPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("思考强度")
                .font(.app(.subheadline, weight: .semibold))
            Picker("思考强度", selection: Binding(
                get: { effortSelection },
                set: { newValue in
                    if store.setThinkingEffort(newValue) {
                        effortSelection = newValue
                    } else {
                        effortSelection = store.currentThinkingEffort
                        effortPickerID = UUID()   // 强制分段控件弹回原档
                        showLocalToast("当前模型不支持调整思考强度")
                    }
                })) {
                Text("默认").tag(ThinkingEffort?.none)
                ForEach(ThinkingEffort.allCases) { effort in
                    Text(effort.label).tag(Optional(effort))
                }
            }
            .id(effortPickerID)
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .liquidGlass(family: store.selectedFamily, cornerRadius: 20, strong: true)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                thinkingPicker
                if !detectError.isEmpty, !models.isEmpty {
                    Text(detectError)
                        .font(.app(.footnote))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if models.isEmpty {
                    ContentUnavailableView {
                        Label("暂无模型", systemImage: "cpu")
                    } description: {
                        Text(store.currentConfig.isConfigured
                             ? (detecting ? "正在读取模型列表…" : "点右上角刷新，重新读取模型列表")
                             : "先在设置里填好接口地址和密钥")
                    } actions: {
                        if store.currentConfig.isConfigured, !detecting {
                            Button("读取模型") { detect() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    List(models, id: \.self) { model in
                        Button {
                            store.selectModel(model)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Text(dispModel(model))
                                    .font(.app(.body))
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                if model == store.currentModel {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.tint)
                                }
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .liquidGlassCardRow(family: store.selectedFamily)
                    }
                    .listStyle(.plain)
                }
            }
            .liquidGlassScroll()
            .navigationTitle("\(store.selectedFamily.nickname)的模型")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "搜索模型")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if detecting {
                        ProgressView()
                    } else {
                        Button { detect() } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(!store.currentConfig.isConfigured)
                        .accessibilityLabel("重新读取模型")
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if !toast.isEmpty {
                LiquidGlassToast(text: toast, family: store.selectedFamily)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toast)
        .tint(store.selectedFamily.readableTint)
        .presentationDetents([.medium, .large])
        .onAppear {
            effortSelection = store.currentThinkingEffort
            // 列表没读过就自动读一次，不用主人手动刷新；已选模型不被覆盖
            if store.currentConfig.isConfigured, store.currentModels.isEmpty {
                detect()
            }
        }
    }

    /// 页内液态玻璃悬浮提示，约 2 秒自动消失
    private func showLocalToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            toast = ""
        }
    }

    private func detect() {
        guard !detecting else { return }
        detecting = true
        detectError = ""
        Task { @MainActor in
            let family: AIFamily? = store.mode == .multi ? store.selectedFamily : nil
            if let cfg = await store.detectModels(family: family,
                                                  config: store.currentConfig, silent: true) {
                // 只合并列表，保留此刻的选择（读取期间刚选的模型不被旧快照覆盖）
                store.applyDetectedModels(family: family, detected: cfg)
            } else {
                detectError = store.lastDetectError.isEmpty
                    ? "读取失败，点右上角重试" : store.lastDetectError
            }
            detecting = false
        }
    }
}

// MARK: - 设置（原生 insetGrouped List）

struct SettingsView: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                accountSection
                modeSection
                if store.mode == .single {
                    Section("中转站") {
                        NavigationLink {
                            ProviderEditView(family: nil)
                        } label: {
                            providerRow(family: nil, config: store.single)
                        }
                        .liquidGlassRow()
                    }
                } else {
                    Section {
                        ForEach(AIFamily.allCases) { family in
                            NavigationLink {
                                ProviderEditView(family: family)
                            } label: {
                                providerRow(family: family,
                                            config: store.providers[family] ?? ProviderConfig())
                            }
                            .liquidGlassRow()
                        }
                    } header: {
                        Text("八家 AI")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .liquidGlassScroll()
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .tint(store.selectedFamily.readableTint)
    }

    @ViewBuilder
    private var accountSection: some View {
        Section("账号云同步") {
            if store.isLoggedIn {
                LabeledContent("账号", value: store.username)
                    .liquidGlassRow()
                if !store.syncStatus.isEmpty {
                    LabeledContent("同步", value: store.syncStatus)
                        .liquidGlassRow()
                }
                LabeledContent("我的数据",
                               value: "\(store.visibleConversations.count) 段对话 · \(store.messageCount) 条消息 · \(store.artifactCount) 个产物")
                    .liquidGlassRow()
                Button {
                    Task { await store.syncNow() }
                } label: {
                    if store.isSyncing {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("同步中…") }
                    } else {
                        Text("立即同步")
                    }
                }
                .disabled(store.isSyncing)
                .liquidGlassRow()
                Button("退出登录", role: .destructive) { store.logout() }
                    .liquidGlassRow()
            } else {
                if !store.syncStatus.isEmpty {
                    Label(store.syncStatus, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.app(.subheadline))
                        .liquidGlassRow()
                }
                NavigationLink {
                    AccountView()
                } label: {
                    Label("登录 / 注册", systemImage: "person.crop.circle")
                }
                .liquidGlassRow()
            }
        }
    }

    private var modeSection: some View {
        Section {
            Picker("API 模式", selection: modeBinding) {
                Text("单 API").tag(APIMode.single)
                Text("多 API").tag(APIMode.multi)
            }
            .pickerStyle(.segmented)
            .liquidGlassRow()
        } header: {
            Text("模式")
        } footer: {
            Text(store.mode == .single
                 ? "单 API：一个中转站，实时读取模型列表切换。"
                 : "多 API：八家各填各的，聊天页顶部切换。")
        }
    }

    private var modeBinding: Binding<APIMode> {
        Binding(get: { store.mode }, set: { store.setMode($0) })
    }

    private func providerRow(family: AIFamily?, config: ProviderConfig) -> some View {
        HStack(spacing: 12) {
            if let family {
                FamilyAvatar(family: family, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(family.nickname).font(.app(.body, weight: .medium))
                    Text(family.originalName)
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: "server.rack")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("中转站").font(.app(.body, weight: .medium))
                    Text(config.model.isEmpty ? "未选模型" : dispModel(config.model))
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if !config.ratioText.isEmpty {
                Text("倍率 \(config.ratioText)")
                    .font(.app(.caption, weight: .semibold))
                    .foregroundStyle(.orange)
            }
            if config.isConfigured {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("已配置")
            } else {
                Text("未配置")
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 每家 API 编辑（原生 Form；保存前校验，不对不保存）

struct ProviderEditView: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    let family: AIFamily?   // nil = 单 API 中转站
    /// 长按 AI 直接弹出的 sheet 形态：带「关闭」按钮；从设置页推入时为 false
    var isSheet = false

    @State private var baseUrl = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var thinkingEffort: ThinkingEffort? = nil
    @State private var models: [String] = []
    @State private var ratioText = ""
    @State private var status = ""
    @State private var busy = false
    @State private var saveError = ""
    @State private var loaded = false
    @State private var toast = ""
    @State private var toastTask: Task<Void, Never>?
    @State private var effortPickerID = UUID()

    /// 草稿里这个模型是否已实证不支持调整思考强度
    private var draftThinkingUnsupported: Bool {
        draftConfig().isThinkingUnsupported(model: model)
    }

    private var title: String { family.map { "\($0.nickname) API" } ?? "中转站" }
    private var savedConfig: ProviderConfig {
        family.map { store.providers[$0] ?? ProviderConfig() } ?? store.single
    }

    var body: some View {
        ZStack {
        Form {
            Section("接口") {
                TextField("接口地址，如 https://…/v1", text: $baseUrl)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .liquidGlassRow()
                SecureField(savedConfig.apiKey.isEmpty ? "API 密钥" : "已保存，留空不改", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .liquidGlassRow()
            }
            Section {
                Button {
                    detect()
                } label: {
                    if busy {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("校验中…") }
                    } else {
                        Label("检测模型", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
                .disabled(busy || baseUrl.isEmpty)
                .liquidGlassRow()
                if !status.isEmpty {
                    Label(status, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.app(.subheadline))
                        .liquidGlassRow()
                }
                if !models.isEmpty {
                    NavigationLink {
                        ModelChoiceList(models: models, selected: $model)
                    } label: {
                        LabeledContent("默认模型",
                                       value: model.isEmpty ? "未选" : dispModel(model))
                    }
                    .liquidGlassRow()
                } else if !model.isEmpty {
                    LabeledContent("默认模型", value: dispModel(model))
                        .liquidGlassRow()
                }
                if !ratioText.isEmpty {
                    LabeledContent("自动读取倍率", value: ratioText)
                        .liquidGlassRow()
                }
            } header: {
                Text("模型")
            } footer: {
                Text("检测只拉模型列表，不发对话、不耗额度。")
            }
            Section("思考强度") {
                Picker("思考强度", selection: Binding(
                    get: { thinkingEffort },
                    set: { newValue in
                        // 已实证不支持的模型选低/中/高直接拦截提示，
                        // 分段弹回原档，不保存假生效的强度
                        if newValue != nil, draftThinkingUnsupported {
                            effortPickerID = UUID()
                            showLocalToast("当前模型不支持调整思考强度")
                        } else {
                            thinkingEffort = newValue
                        }
                    })) {
                    Text("默认").tag(ThinkingEffort?.none)
                    ForEach(ThinkingEffort.allCases) { effort in
                        Text(effort.label).tag(Optional(effort))
                    }
                }
                .id(effortPickerID)
                .pickerStyle(.segmented)
                .labelsHidden()
                .liquidGlassRow()
            }
            Section {
                Button {
                    save()
                } label: {
                    if busy {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("校验中…") }
                    } else {
                        Text("保存").frame(maxWidth: .infinity)
                    }
                }
                .disabled(busy || baseUrl.isEmpty)
                .liquidGlassRow()
            }
        }
        .liquidGlassScroll()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.regularMaterial, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .onAppear(perform: loadOnce)
        if !saveError.isEmpty {
            LiquidGlassDialog(
                family: family ?? store.selectedFamily,
                title: "保存失败",
                message: saveError,
                systemImage: "exclamationmark.triangle.fill",
                iconTint: .red,
                showsContent: false,
                onDismiss: { saveError = "" },
                content: { EmptyView() },
                actions: {
                    LiquidGlassDialogButton(title: "好", kind: .primary,
                                            family: family ?? store.selectedFamily) {
                        saveError = ""
                    }
                })
            .zIndex(1)
        }
        if !toast.isEmpty {
            VStack {
                Spacer()
                LiquidGlassToast(text: toast, family: family ?? store.selectedFamily)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .allowsHitTesting(false)
            .zIndex(2)
        }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: saveError.isEmpty)
        .animation(.easeInOut(duration: 0.2), value: toast)
    }

    /// 页内液态玻璃悬浮提示，约 2 秒自动消失
    private func showLocalToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            toast = ""
        }
    }

    private func loadOnce() {
        guard !loaded else { return }
        loaded = true
        let cfg = savedConfig
        baseUrl = cfg.baseUrl
        model = cfg.model
        thinkingEffort = cfg.thinkingEffort
        // 存的强度对这个模型已实证不支持：切回默认并明确提示，不假装生效
        if thinkingEffort != nil, cfg.isThinkingUnsupported(model: model) {
            thinkingEffort = nil
            showLocalToast("当前模型不支持调整思考强度")
        }
        models = cfg.models
        ratioText = cfg.ratioText
        // 密钥不回填明文，留空表示不改
    }

    private func draftConfig() -> ProviderConfig {
        var cfg = savedConfig
        cfg.baseUrl = baseUrl.trimmingCharacters(in: .whitespaces)
        if !apiKey.isEmpty { cfg.apiKey = apiKey }
        cfg.model = model
        cfg.thinkingEffort = thinkingEffort
        cfg.models = models
        return cfg
    }

    private func detect() {
        busy = true
        status = ""
        let modelAtStart = model
        Task { @MainActor in
            if let cfg = await store.detectModels(family: family, config: draftConfig()) {
                models = cfg.models
                // 读取期间刚改的选择不被覆盖；没改过且当前选择不在列表里才用读到的默认
                if model == modelAtStart, model.isEmpty || !cfg.models.contains(model) {
                    model = cfg.model
                }
                status = "对接成功 ✓ 读到\(cfg.models.count)个模型"
            } else {
                saveError = store.errorMessage.isEmpty ? "接口校验不通过" : store.errorMessage
            }
            busy = false
        }
    }

    /// 保存前先校验：拉不到模型列表就不保存，不覆盖已保存的正确配置
    private func save() {
        // 选强度后又换了模型等情况：保存前再拦一次，切回默认并提示，
        // 主人确认后再点保存，不把假生效的强度存下去
        if thinkingEffort != nil, draftThinkingUnsupported {
            thinkingEffort = nil
            effortPickerID = UUID()
            showLocalToast("当前模型不支持调整思考强度")
            return
        }
        let cfg = draftConfig()
        guard cfg.isConfigured else {
            saveError = "接口地址和密钥都要填"
            return
        }
        busy = true
        Task { @MainActor in
            if let verified = await store.detectModels(family: family, config: cfg) {
                var final = verified
                if !model.isEmpty, verified.models.contains(model) { final.model = model }
                if let family { store.saveProvider(family, config: final) }
                else { store.saveSingle(final) }
                status = "已保存"
                busy = false
                dismiss()
            } else {
                saveError = store.errorMessage.isEmpty ? "接口校验不通过，未保存" : store.errorMessage
                busy = false
            }
        }
    }
}

struct ModelChoiceList: View {
    let models: [String]
    @Binding var selected: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var filtered: [String] {
        search.isEmpty ? models : models.filter { $0.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List(filtered, id: \.self) { model in
            Button {
                selected = model
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Text(dispModel(model))
                        .font(.app(.body))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if model == selected {
                        HStack(spacing: 4) {
                            Text("默认").font(.app(.caption, weight: .semibold))
                            Image(systemName: "checkmark")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(.tint)
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .liquidGlassCardRow()
        }
        .listStyle(.plain)
        .liquidGlassScroll()
        .navigationTitle("选择默认模型")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "搜索模型")
    }
}

// MARK: - 登录 / 注册（原生 Form，只提示最少几位 + ✓/✕）

struct AccountView: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var isRegister = false
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error = ""

    private var usernameOK: Bool { username.trimmingCharacters(in: .whitespaces).count >= 2 }
    private var passwordOK: Bool { password.count >= 6 }
    private var canSubmit: Bool { usernameOK && passwordOK && !busy }

    var body: some View {
        Form {
            Section {
                Picker("方式", selection: $isRegister) {
                    Text("登录").tag(false)
                    Text("注册").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .liquidGlassRow()
            }
            Section {
                fieldRow(ok: usernameOK) {
                    TextField("用户名（最少2位）", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                }
                .liquidGlassRow()
                fieldRow(ok: passwordOK) {
                    SecureField("密码（最少6位）", text: $password)
                        .textContentType(isRegister ? .newPassword : .password)
                }
                .liquidGlassRow()
            }
            if !error.isEmpty {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.app(.subheadline))
                        .liquidGlassRow()
                }
            }
            Section {
                Button {
                    submit()
                } label: {
                    if busy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(isRegister ? "注册中…" : "登录中…")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        Text(isRegister ? "注册" : "登录")
                            .frame(maxWidth: .infinity)
                    }
                }
                .disabled(!canSubmit)
                .liquidGlassRow()
            }
        }
        .liquidGlassScroll()
        .navigationTitle("账号云同步")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fieldRow<Content: View>(ok: Bool, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            content()
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? .green : .red)
                .accessibilityLabel(ok ? "符合要求" : "不符合要求")
        }
    }

    private func submit() {
        busy = true
        error = ""
        Task { @MainActor in
            let ok = await store.auth(register: isRegister,
                                      username: username.trimmingCharacters(in: .whitespaces),
                                      password: password)
            busy = false
            if ok { dismiss() }
            else { error = store.errorMessage.isEmpty ? "操作失败，请重试" : store.errorMessage }
        }
    }
}

// MARK: - 全部产物（专属产物页：对话界面顶栏一键直达）
//
// 与网页后台 ai.vivo50.vip 产物页同一套：类型导航可拖动筛选、
// HTML 用 WKWebView 直接运行、图片看大图、视频/音频直接播、
// 代码折叠展开、标题完整显示、每张卡标注交付者外号 + 模型、
// 完全相同代码去重（收集口径见 Models.collectArtifacts：
// 本地 + 云同步全部历史、回收站对话不算、只收 AI 交付）。

struct ArtifactsView: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    /// nil = 还在后台收集；收集完（含空）才显示列表/空状态
    @State private var items: [Artifact]? = nil
    /// 类型筛选：nil = 全部
    @State private var filter: ArtifactKind? = nil

    private var presentKinds: [ArtifactKind] {
        ArtifactKind.allCases.filter { kind in
            (items ?? []).contains { $0.kind == kind }
        }
    }
    private var shown: [Artifact] {
        guard let items else { return [] }
        guard let filter else { return items }
        return items.filter { $0.kind == filter }
    }
    private func count(of kind: ArtifactKind?) -> Int {
        guard let items else { return 0 }
        guard let kind else { return items.count }
        return items.filter { $0.kind == kind }.count
    }

    var body: some View {
        NavigationStack {
            Group {
                if items == nil {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在收集产物…")
                            .font(.app(.subheadline))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if items?.isEmpty == true {
                    ContentUnavailableView(
                        "还没有产物",
                        systemImage: "square.stack.3d.up",
                        description: Text("AI 交付的代码、网页、图片、视频、音频和文件会出现在这里"))
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            typeNav
                            if shown.isEmpty {
                                ContentUnavailableView(
                                    "该类型暂无产物",
                                    systemImage: filter?.systemImage ?? "square.stack.3d.up")
                                    .padding(.top, 40)
                            } else {
                                ForEach(shown) { artifact in
                                    ArtifactCard(artifact: artifact)
                                        .equatable()
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    }
                    .refreshable {
                        // 下拉先拉云端合并，再强制重新收集，看到的是最新全量
                        await store.syncNow(manual: false)
                        items = await store.artifacts(force: true)
                    }
                }
            }
            .liquidGlassScroll()
            .navigationTitle("全部产物")
            .navigationBarTitleDisplayMode(.inline)
            // 标题栏常显磨砂遮罩底：下滑时内容从栏下滚过被磨砂挡住，
            // 标题和关闭按钮可读、不与内容重叠看不清
            .toolbarBackground(.regularMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .tint(store.selectedFamily.readableTint)
        // 打开时收集一次；对话指纹变了（新交付/同步合并/删除）自动刷新，
        // 收集在后台线程，不卡打开动画和滚动
        .task(id: store.artifactsFingerprint) {
            items = await store.artifacts()
            if let filter, count(of: filter) == 0 { self.filter = nil }
        }
    }

    /// 类型导航条：横向可拖动，全部 + 有产物的类型，带数量
    private var typeNav: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                typeChip(kind: nil)
                ForEach(presentKinds) { kind in
                    typeChip(kind: kind)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }

    private func typeChip(kind: ArtifactKind?) -> some View {
        let selected = filter == kind
        let family = store.selectedFamily
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { filter = kind }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: kind?.systemImage ?? "sparkles")
                    .font(.footnote.weight(.semibold))
                Text(kind?.label ?? "全部")
                    .font(.app(.subheadline, weight: .semibold))
                Text("\(count(of: kind))")
                    .font(.app(.caption, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(
                        selected ? Color.white.opacity(0.28) : LiquidGlass.solidMuted,
                        in: Capsule())
            }
            .foregroundStyle(selected ? family.onTint : Color.primary)
            .padding(.horizontal, 15)
            .frame(height: 44)
            .background {
                if selected {
                    Capsule().fill(LinearGradient(
                        colors: [family.primary, family.secondary],
                        startPoint: .leading, endPoint: .trailing))
                    Capsule().fill(LinearGradient(
                        colors: [Color.white.opacity(0.28), Color.clear],
                        startPoint: .top, endPoint: .center))
                }
            }
            .overlay {
                Capsule().strokeBorder(
                    selected ? Color.white.opacity(0.45) : LiquidGlass.edge,
                    lineWidth: 0.8)
            }
            .shadow(color: selected ? family.primary.opacity(0.28) : .clear,
                    radius: 5, y: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(kind?.label ?? "全部")，\(count(of: kind)) 个")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// 产物卡：标题完整、交付者外号 + 模型、类型徽标、预览、操作
struct ArtifactCard: View, Equatable {
    /// 只比身份字段：产物没变就不重绘整卡（含内嵌网页/代码预览），
    /// 也不逐字比对整份代码字符串
    static func == (a: ArtifactCard, b: ArtifactCard) -> Bool {
        a.artifact.id == b.artifact.id
            && a.artifact.title == b.artifact.title
            && a.artifact.createdAt == b.artifact.createdAt
            && a.artifact.kind == b.artifact.kind
            && a.artifact.code?.count == b.artifact.code?.count
            && a.artifact.url == b.artifact.url
    }
    let artifact: Artifact
    @State private var expanded = false      // 代码折叠展开
    @State private var showSource = false    // HTML 预览/源码切换
    @State private var showFull = false      // 全屏（HTML/大图/视频/代码）
    @State private var copied = false
    @State private var player: AVPlayer? = nil
    @State private var playing = false

    private var family: AIFamily? { artifact.family }
    private var accent: Color { family?.readableTint ?? Color(.systemGray) }
    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private var dateText: String {
        guard artifact.createdAt > 0 else { return "" }
        return Self.dateFormatter.string(
            from: Date(timeIntervalSince1970: artifact.createdAt / 1000))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            preview
            actions
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlass(family: family, cornerRadius: 24, strong: true)
        .fullScreenCover(isPresented: $showFull) { fullscreen }
        .onDisappear {
            player?.pause()
            playing = false
        }
    }

    // MARK: 卡头（类型徽标 + 完整标题 + 交付者）

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: artifact.kind.systemImage)
                        .font(.caption.weight(.bold))
                    Text(badgeText)
                        .font(.app(.caption, weight: .bold))
                }
                .foregroundStyle(family?.onTint ?? Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background {
                    Capsule().fill(LinearGradient(
                        colors: [primary, secondary],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    Capsule().fill(LinearGradient(
                        colors: [Color.white.opacity(0.28), Color.clear],
                        startPoint: .top, endPoint: .center))
                }
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
                }
                if artifact.code != nil {
                    Text("\(artifact.lineCount) 行 · \(artifact.charCount) 字符")
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if !dateText.isEmpty {
                    Text(dateText)
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                }
            }
            // 标题完整换行显示，禁止省略号截断
            Text(artifact.title)
                .font(.app(.headline, weight: .semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .top, spacing: 8) {
                MessageFamilyAvatar(family: family, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    // 交付者外号 + 模型（固定身份，谁交付显示谁）
                    Text(artifact.delivererText)
                        .font(.app(.subheadline, weight: .semibold))
                        .foregroundStyle(accent)
                        .fixedSize(horizontal: false, vertical: true)
                    if !artifact.conversationTitle.isEmpty {
                        Text(artifact.conversationTitle)
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var badgeText: String {
        let lang = artifact.lang.trimmingCharacters(in: .whitespaces)
        if !lang.isEmpty, lang != artifact.kind.rawValue,
           artifact.kind == .code || artifact.kind == .html {
            return "\(artifact.kind.label) · \(lang)"
        }
        return artifact.kind.label
    }

    // MARK: 预览（HTML 直接运行 / 图片 / 视频 / 音频 / 代码折叠 / 文件）

    @ViewBuilder
    private var preview: some View {
        switch artifact.kind {
        case .html:
            if showSource, let code = artifact.code {
                foldedCode(code)
            } else {
                // 卡片内 WKWebView 直接运行动画/脚本；关网页自身滚动让
                // 产物列表能滑，全屏打开后滚动和捏合放大都恢复
                WebView(html: artifact.code ?? "", url: artifact.url,
                        scrollEnabled: false)
                    .frame(height: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
                    }
            }
        case .image:
            if let url = artifact.url {
                DownsampledRemoteImage(url: url, maxPixel: 1020, placeholderHeight: 200)
                .frame(maxWidth: .infinity, maxHeight: 340)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onTapGesture { showFull = true }
                .accessibilityLabel("图片，点开看大图")
            }
        case .video:
            if let url = artifact.url {
                Group {
                    if let player {
                        VideoPlayer(player: player)
                    } else {
                        ZStack {
                            Color.black.opacity(0.85)
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 52))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .onTapGesture { ensurePlayer(url: url)?.play(); playing = true }
                    }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        case .audio:
            if let url = artifact.url {
                HStack(spacing: 12) {
                    Button { toggleAudio(url: url) } label: {
                        Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(playing ? "暂停音频" : "播放音频")
                    Text(artifact.title)
                        .font(.app(.subheadline, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(LiquidGlass.solidMuted,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(LiquidGlass.edge, lineWidth: 0.7)
                }
            }
        case .code:
            if let code = artifact.code {
                foldedCode(code)
            }
        case .file:
            if let url = artifact.url {
                HStack(spacing: 12) {
                    Image(systemName: artifact.lang.lowercased() == "pdf"
                          ? "doc.richtext" : "shippingbox")
                        .font(.system(size: 30))
                        .foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(artifact.title)
                            .font(.app(.subheadline, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(url.absoluteString)
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(LiquidGlass.solidMuted,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(LiquidGlass.edge, lineWidth: 0.7)
                }
            }
        }
    }

    /// 代码折叠：默认收起只露一截，展开看更多，全屏看全部。
    /// 预览只上屏开头一段（收起 3000 字、展开 12000 字），长代码
    /// 不在列表滚动时整份排版；复制/分享/全屏用的仍是完整代码。
    private func foldedCode(_ code: String) -> some View {
        let preview = String(code.prefix(expanded ? 12000 : 3000))
        return VStack(spacing: 0) {
            CodeTextView(code: preview, autoFollow: false, initialFollow: false)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: expanded ? 360 : 132)
                .background(LiquidGlass.solidMuted)
                .overlay(alignment: .bottom) {
                    if !expanded {
                        LinearGradient(
                            colors: [Color.clear, LiquidGlass.solidStrong.opacity(0.85)],
                            startPoint: .top, endPoint: .bottom)
                            .frame(height: 40)
                            .allowsHitTesting(false)
                    }
                }
            Divider()
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { expanded.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Text(expanded ? "收起代码" : "展开代码（\(artifact.lineCount) 行）")
                        .font(.app(.footnote, weight: .semibold))
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(accent)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(accent.opacity(0.35), lineWidth: 0.8)
        }
    }

    // MARK: 操作

    private var actions: some View {
        HStack(spacing: 10) {
            primaryButton
            if artifact.kind == .html, artifact.code != nil {
                ghostButton(showSource ? "预览" : "源码",
                            systemImage: showSource ? "play.fill"
                                : "chevron.left.forwardslash.chevron.right") {
                    showSource.toggle()
                }
            }
            if let code = artifact.code {
                ghostButton(copied ? "已复制" : "复制",
                            systemImage: copied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = code
                    copied = true
                }
                ShareLink(item: code) { ghostLabel("分享", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.plain)
            } else if let url = artifact.url {
                ShareLink(item: url) { ghostLabel("分享", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch artifact.kind {
        case .html:
            gradientButton("全屏", systemImage: "arrow.up.left.and.arrow.down.right") {
                showFull = true
            }
        case .image:
            gradientButton("看大图", systemImage: "photo") { showFull = true }
        case .video:
            gradientButton("全屏播放", systemImage: "play.fill") { showFull = true }
        case .audio:
            if let url = artifact.url {
                gradientButton(playing ? "暂停" : "播放",
                               systemImage: playing ? "pause.fill" : "play.fill") {
                    toggleAudio(url: url)
                }
            }
        case .code:
            gradientButton("全屏查看代码",
                           systemImage: "arrow.up.left.and.arrow.down.right") {
                showFull = true
            }
        case .file:
            if let url = artifact.url {
                gradientButton("打开文件", systemImage: "arrow.up.right") {
                    UIApplication.shared.open(url)
                }
            }
        }
    }

    private func gradientButton(_ title: String, systemImage: String,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.footnote.weight(.bold))
                Text(title).font(.app(.subheadline, weight: .semibold))
            }
            .foregroundStyle(family?.onTint ?? Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [primary, secondary],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [Color.white.opacity(0.28), Color.clear],
                                         startPoint: .top, endPoint: .center))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
            }
            .shadow(color: primary.opacity(0.28), radius: 5, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func ghostLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
            Text(title).font(.app(.subheadline, weight: .semibold))
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .background(LiquidGlass.solidMuted,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(LiquidGlass.edge, lineWidth: 0.7)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func ghostButton(_ title: String, systemImage: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) { ghostLabel(title, systemImage: systemImage) }
            .buttonStyle(.plain)
    }

    // MARK: 全屏（复用气泡里同一套：HTML 运行可捏合、图片大图捏合、
    // 视频全屏捏合、代码全屏全选复制）

    @ViewBuilder
    private var fullscreen: some View {
        switch artifact.kind {
        case .html:
            HTMLPreviewView(title: artifact.title,
                            html: artifact.code ?? "", url: artifact.url)
        case .image:
            if let url = artifact.url {
                ZoomableImageView(url: url) { showFull = false }
            }
        case .video:
            if let url = artifact.url {
                ZoomableVideoView(url: url) { showFull = false }
            }
        case .code:
            FullCodeView(title: artifact.title, code: artifact.code ?? "")
        case .audio, .file:
            EmptyView()
        }
    }

    // MARK: 播放

    private func ensurePlayer(url: URL) -> AVPlayer? {
        if player == nil { player = AVPlayer(url: url) }
        return player
    }

    private func toggleAudio(url: URL) {
        guard let player = ensurePlayer(url: url) else { return }
        if playing {
            player.pause()
            playing = false
        } else {
            // 播完了再点从头播，不卡在结尾
            if let duration = player.currentItem?.duration,
               duration.isNumeric, duration.seconds > 0,
               player.currentTime().seconds >= duration.seconds - 0.3 {
                player.seek(to: .zero)
            }
            player.play()
            playing = true
        }
    }
}
