import SwiftUI
import UIKit
import WebKit
import AVKit
import ImageIO

// MARK: - 原生界面规范（华丽液态玻璃，真原生 SwiftUI，不套网页版）
// 主人定版：不许靠降级渲染换帧率——material 磨砂、镜面高光、柔和阴影、
// 家族色氛围渐变都保留，玻璃面不透明度足够、文字高对比，不透明过头。
// 掉帧只从代码层治：视图拆分 + Equatable 稳定 identity、流式只刷新当前
// 气泡、解析/行数/标题增量缓存、WKWebView 延迟创建 + 复用池 + 离屏释放、
// 图片降采样缓存、计时器只刷耗时标签、落盘后台队列（见各处注释）。

/// 全局统一版式刻度（2027-01-01 布局重设计）：首页气泡、全部产物、
/// 各弹窗共用同一套边距/圆角/内衬，卡片宽度一律撑满可用宽并居中，
/// 不再各处写死不同的 padding 导致左右不对齐、看着别扭。
enum AppLayout {
    static let pageMargin: CGFloat = 14        // 聊天左右边距（网页 .chat padding:16px 14px）
    static let bubblePaddingH: CGFloat = 15    // 气泡左右内衬（草图 .bubble padding 12px 15px）
    static let bubblePaddingV: CGFloat = 12
    static let cardPadding: CGFloat = 16       // 产物卡内衬
    static let bubbleRadius: CGFloat = 20    // 草图 .bubble border-radius 20px
    static let cardRadius: CGFloat = 24
    static let innerRadius: CGFloat = 18       // 气泡内代码卡
    static let previewRadius: CGFloat = 16     // 预览框
    static let avatarSize: CGFloat = 36       // 网页 .msg 头像 s36；36+gap8=44 也是 .col 预留宽度
    static let avatarGap: CGFloat = 8       // 草图 .msg gap 8px
    /// 产物页内容最大宽：手机上撑满边距内宽度，大屏居中不拉散
    static let contentMaxWidth: CGFloat = 560
}

/// 流式换行布局：胶囊/按钮一排排不下就整颗换到下一排，绝不挤压、
/// 截断或溢出气泡（旧版固定宽胶囊+按钮硬塞一排，430pt 手机上
/// 代码标题栏需要约 482pt、实际只有约 308pt，整排歪出气泡）。
/// 只做一遍测量+摆放，不用 GeometryReader 逐帧布局。
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                widest = max(widest, x - spacing)
                x = 0; y += lineHeight + lineSpacing; lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        widest = max(widest, x > 0 ? x - spacing : 0)
        return CGSize(width: min(widest, maxWidth),
                      height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX; y += lineHeight + lineSpacing; lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y),
                          proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

extension Font {
    /// 系统字体、字号钉死为草图 px 值（主人 2027-01-02 去掉全局
    /// 自定义字体；截图对比发现手机大字体 Dynamic Type 把正文/
    /// 设置行放大到撑爆固定布局：顶栏与头像条溢出屏幕、八家
    /// 名字竖排、气泡贴边。草图是固定字号设计，这里按字阶映射
    /// 固定 pt，不再随系统大字体缩放，布局与草图一比一。）
    static func app(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        let size: CGFloat
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .headline: size = 17
        case .body: size = 16
        case .callout: size = 16
        case .subheadline: size = 15
        case .footnote: size = 13
        case .caption: size = 12
        case .caption2: size = 11
        @unknown default: size = 16
        }
        return Font.system(size: size, weight: weight)
    }
}

/// 八家头像：本地素材，圆形裁切 + 系统底色（透明底立绘在深浅色下都成立）
struct FamilyAvatar: View {
    let family: AIFamily
    var size: CGFloat = 36
    var body: some View {
        // 大肥鱼专用大头趴姿头像整张完整显示（contain，不裁切，
        // 略放大让脸居中，与其他七家大头一样大）；其余七家立绘
        // 填充裁大头。顶栏胶囊/头像条/气泡/历史/产物/选模型/
        // API 设置/设置列表统一走这里，处处一致
        Group {
            if family == .deepseek {
                Image(family.assetName)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(1.05)
                    .offset(x: size * 0.02, y: size * 0.01)
            } else {
                // 草图头像 img scale(1.55) 裁大头：全身立绘直接
                // fill 进圆圈会变成小全身，和草图差距最明显
                Image(family.assetName)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(1.55)
                    .offset(y: size * 0.20)
            }
        }
            .frame(width: size, height: size)
            .background(
                LinearGradient(
                    colors: [Color.white.opacity(0.28), Color.white.opacity(0.05)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .clipShape(Circle())
            .overlay {
                Circle().strokeBorder(LiquidGlass.edge, lineWidth: 1)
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

/// 模型名美化排版（草图定版）：品牌渐变加粗 + 小圆点分隔 +
/// 版本号加粗 + Pro/Flash 等档位氛围色小胶囊（flat 时档位只用
/// 氛围色加粗、不套胶囊，用于气泡/设置等小尺寸处）。
/// 显示层美化不改保存/调用，原始 id 仍在无障碍标签与搜索里。
struct ModelNameView: View {
    let model: String
    var family: AIFamily? = nil
    var fontSize: CGFloat = 15
    var flat = false
    /// 单行紧凑（顶栏胶囊）：长名字缩小字号完整显示不截断；
    /// 非紧凑时流式换行完整显示
    var compact = false

    private var resolvedFamily: AIFamily? {
        family ?? AIFamily.matching(modelID: model)
    }
    private var primary: Color { resolvedFamily?.tint ?? Color(.systemGray) }
    private var secondary: Color { resolvedFamily?.secondary ?? Color(.systemGray4) }
    private var readable: Color { resolvedFamily?.readableTint ?? Color(.systemGray) }

    var body: some View {
        Group {
            if compact {
                HStack(spacing: 4) { parts }
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
            } else {
                FlowLayout(spacing: 4, lineSpacing: 3) { parts }
            }
        }
        .accessibilityLabel(prettyModelText(model))
    }

    @ViewBuilder
    private var parts: some View {
        ForEach(Array(modelNameParts(model).enumerated()), id: \.offset) { index, part in
            if index == 1 {
                Circle()
                    .fill(readable.opacity(0.55))
                    .frame(width: 3.5, height: 3.5)
            }
            partView(part)
        }
    }

    @ViewBuilder
    private func partView(_ part: ModelNamePart) -> some View {
        switch part.kind {
        case .brand:
            Text(part.text)
                .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                .foregroundStyle(LinearGradient(
                    colors: [readable, secondary],
                    startPoint: .leading, endPoint: .trailing))
                .fixedSize(horizontal: !compact, vertical: false)
        case .family:
            Text(part.text)
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary.opacity(0.88))
                .fixedSize(horizontal: !compact, vertical: false)
        case .version:
            Text(part.text)
                .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .fixedSize(horizontal: !compact, vertical: false)
        case .tag:
            if flat {
                Text(part.text)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .foregroundStyle(readable)
                    .fixedSize(horizontal: !compact, vertical: false)
            } else {
                Text(part.text.uppercased())
                    .font(.system(size: fontSize * 0.66, weight: .heavy, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(.white)
                    .padding(.horizontal, fontSize * 0.45)
                    .padding(.vertical, fontSize * 0.16)
                    .background {
                        Capsule().fill(LinearGradient(
                            colors: [primary, secondary],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                        Capsule().fill(LinearGradient(
                            colors: [Color.white.opacity(0.35), Color.clear],
                            startPoint: .top, endPoint: .center))
                    }
                    .shadow(color: primary.opacity(0.35), radius: 3, y: 1)
                    .fixedSize(horizontal: !compact, vertical: false)
            }
        }
    }
}

// MARK: - 液态玻璃弹窗（sheet 背景 + 自定义对话框，替代旧式系统弹窗）
// 只用静态材质 + 渐变高光，不加无限动画/大半径模糊，避免重蹈掉帧。

/// 液态玻璃底色（深浅色自适应）：regularMaterial 磨砂打底，之上压一层
/// 够实的底色——磨砂质感看得见，文字对比度也稳，浅色近白、深色近黑灰。
enum LiquidGlass {
    /// 承载文字的玻璃底（栏/弹窗/胶囊）：压在磨砂上 0.62~0.66，透出氛围色（草图材质对比：旧版太实、像纯白卡）
    static let solid = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.10, green: 0.10, blue: 0.13, alpha: 0.66)
            : UIColor(white: 1, alpha: 0.62)
    })
    /// 气泡/列表卡片底：更实（0.72~0.76），正文看得清又透玻璃感
    static let solidStrong = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.13, green: 0.13, blue: 0.16, alpha: 0.76)
            : UIColor(white: 1, alpha: 0.72)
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

/// 液态玻璃面：regularMaterial 磨砂 + 够实的底色 + 家族色氛围渐变 +
/// 顶部镜面高光。family 为 nil 时是中性玻璃。只作背景层，
/// 文字永远压在够实的底色之上，高对比看得清。
struct LiquidGlassSurface: View {
    var family: AIFamily? = nil
    var cornerRadius: CGFloat = 20
    var strong = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(.regularMaterial)
            shape.fill(strong ? LiquidGlass.solidStrong : LiquidGlass.solid)
            // 家族色氛围 + 镜面高光合并成一层渐变填充（旧版两层
            // 全幅渐变叠加，每张卡滚动时多合成一遍；视觉不变）
            shape.fill(LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.42), location: 0),
                    .init(color: (family?.primary ?? Color.clear).opacity(0.22),
                          location: 0.35),
                    .init(color: (family?.secondary ?? Color.clear).opacity(0.08),
                          location: 0.7),
                    .init(color: Color.clear, location: 1),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing))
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
                            colors: [Color.white.opacity(0.70),
                                     (family?.readableTint ?? LiquidGlass.edge).opacity(0.50),
                                     LiquidGlass.edge],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.9)
            }
            .shadow(color: (family?.primary ?? Color.black).opacity(0.16),
                    radius: 10, y: 4)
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

/// 主界面氛围底：系统底色 + 家族色极光渐变 + 两团静态光晕（径向渐变，
/// 无无限动画、无大半径 blur 滤镜；图层静态合成，滚动时不逐帧重绘）。
/// 只作背景氛围，气泡本身够实，不影响文字可读性；切换 AI 氛围色随之变。
struct AmbientBackground: View, Equatable {
    static func == (a: AmbientBackground, b: AmbientBackground) -> Bool {
        a.family == b.family
    }
    let family: AIFamily
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        ZStack {
            Color(.systemBackground)
            LinearGradient(
                colors: [family.primary.opacity(colorScheme == .dark ? 0.30 : 0.18),
                         family.secondary.opacity(colorScheme == .dark ? 0.14 : 0.08),
                         Color.clear],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [family.primary.opacity(colorScheme == .dark ? 0.34 : 0.22),
                         Color.clear],
                center: .topLeading, startRadius: 0, endRadius: 420)
            RadialGradient(
                colors: [family.secondary.opacity(colorScheme == .dark ? 0.26 : 0.16),
                         Color.clear],
                center: .bottomTrailing, startRadius: 0, endRadius: 460)
            // 网页 .bg-char：宽 230、right:-38、bottom:118、透明度 0.16。
            // 只保留这一层全身立绘；外层不要再叠加第二张。
            Image(family.backgroundAssetName)
                .resizable()
                .scaledToFit()
                .frame(width: 230)
                .opacity(0.16)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .bottomTrailing)
                .offset(x: 38, y: -118)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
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
                        .font(.system(size: 19, weight: .bold))
                        .multilineTextAlignment(.center)
                    if let message {
                        Text(message)
                            .font(.system(size: 14.5))
                            .foregroundStyle(.primary.opacity(0.82))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if showsContent { content() }
                actions()
            }
            .padding(.top, 24)
            .padding(.horizontal, 22)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity)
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
            .shadow(color: .black.opacity(0.30), radius: 24, y: 12)
            .padding(.horizontal, 22)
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
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(textColor)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient(colors: gradient,
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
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
        // 草图 .toast：居中玻璃面板 padding 12/20 radius20 font14.5
        Text(text)
            .font(.system(size: 14.5, weight: .semibold))
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 340)
            .background {
                let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                shape.fill(.regularMaterial)
                shape.fill(LiquidGlass.solidStrong)
                if let family {
                    shape.fill(LinearGradient(
                        colors: [family.primary.opacity(0.20),
                                 family.secondary.opacity(0.08),
                                 Color.clear],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(LiquidGlass.edge, lineWidth: 0.9)
            }
            .shadow(color: .black.opacity(0.32), radius: 22, y: 10)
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
                .font(.system(size: 18, weight: .semibold))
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

/// 右上角设置图标：渐变齿轮，颜色跟随当前 AI 氛围色，按下转一下
struct GradientGearButton: View {
    let family: AIFamily
    let action: () -> Void
    @State private var rotation: Double = 0
    var body: some View {
        Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) {
                rotation += 50
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { action() }
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(LinearGradient(
                    colors: [family.primary, family.secondary],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                .rotationEffect(.degrees(rotation))
                .shadow(color: family.primary.opacity(0.45), radius: 4, y: 2)
                .frame(width: 38, height: 38)
                .background {
                    Circle().fill(LiquidGlass.solid)
                    Circle().fill(LinearGradient(
                        colors: [family.primary.opacity(0.26), Color.clear],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .overlay {
                    Circle().strokeBorder(family.readableTint.opacity(0.45),
                                          lineWidth: 0.8)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("设置")
    }
}

// MARK: - 草图控件形态（与 HTML 草图逐屏对齐，不用系统 sheet/Menu/Form 观感）
// 草图规格：历史=.drawer 左侧抽屉 min(330px,86%) 全高 + scrim；
// 设置/全部产物=.page 右侧滑入全屏页 + page-head 返回钮居中标题；
// 选模型/API填写/对话操作=.sheet 底部玻璃窗 max-height 88%、
// 顶部 30 圆角、渐变抓手、家族色 glow、scrim 点按关闭；
// 删除确认=.confirm 居中玻璃卡（left/right 22、圆角 28）叠在抽屉上；
// 分段选择=.seg 玻璃槽 + 渐变选中块。系统 .sheet 半全屏形态全部去掉。

/// 草图 scrim：rgba(4,5,14,.5)，点按关闭最上层
struct SketchScrim: View {
    let onTap: () -> Void
    var body: some View {
        Color(red: 4/255, green: 5/255, blue: 14/255).opacity(0.5)
            .ignoresSafeArea(.container)
            .onTapGesture { onTap() }
            .transition(.opacity)
            .accessibilityHidden(true)
    }
}

/// 草图 .page-head：左返回圆钮 + 居中标题 + 右侧等宽占位，玻璃底
struct SketchPageHeader: View {
    let title: String
    var subtitle: String? = nil
    let family: AIFamily
    /// 草图 page-head padding-top 52（含状态栏）；底部窗内推入时传小值
    var topPadding: CGFloat = 52
    let onBack: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            LiquidGlassIconButton(systemImage: "chevron.left", family: family,
                                  label: "返回") { onBack() }
            VStack(spacing: 1) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            Color.clear.frame(width: 42, height: 40)
        }
        .padding(.horizontal, 14)
        .padding(.top, topPadding)
        .padding(.bottom, 12)
        .background {
            Rectangle().fill(.regularMaterial)
            Rectangle().fill(LiquidGlass.solid.opacity(0.72))
            LinearGradient(colors: [family.primary.opacity(0.16), Color.clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(LiquidGlass.edge).frame(height: 0.7)
        }
        .shadow(color: Color.black.opacity(0.16), radius: 14, y: 6)
    }
}

/// 草图 .page：右侧滑入全屏页（设置/全部产物），不是半全屏 sheet
struct SketchPage<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.container)
            .shadow(color: Color.black.opacity(0.35), radius: 28, x: -10)
            .transition(.move(edge: .trailing))
    }
}

/// 草图 .sheet：底部玻璃窗（选模型/API填写），max-height 88%、
/// 顶部 30 圆角、渐变抓手可下拉关闭、家族色 glow、scrim 关闭
struct SketchBottomSheet<Content: View>: View {
    let family: AIFamily
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var dragOffset: CGFloat = 0
    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                // sheet-handle：58x6 渐变抓手（自适应家族色，中间为两色自然混合，
                // 不再插入白色，避免中间发白发灰）
                Capsule()
                    .fill(LinearGradient(
                        stops: [
                            .init(color: family.primary.opacity(0.72), location: 0),
                            .init(color: family.primary, location: 0.34),
                            .init(color: family.secondary, location: 0.66),
                            .init(color: family.secondary.opacity(0.72), location: 1),
                        ],
                        startPoint: .leading, endPoint: .trailing))
                    .overlay {
                        Capsule().fill(LinearGradient(
                            colors: [Color.white.opacity(0.38), Color.clear],
                            startPoint: .top, endPoint: .bottom))
                    }
                    .frame(width: 58, height: 6)
                    .shadow(color: family.primary.opacity(0.55), radius: 7, y: 2)
                    .padding(.top, 13)
                    .padding(.bottom, 5)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { dragOffset = max(0, $0.translation.height) }
                            .onEnded { value in
                                if value.translation.height > 90 {
                                    onClose()
                                }
                                withAnimation(.spring(response: 0.32,
                                                      dampingFraction: 0.86)) {
                                    dragOffset = 0
                                }
                            })
                    .accessibilityLabel("下拉关闭")
                content()
            }
            .frame(width: geo.size.width,
                   height: geo.size.height * 0.88)
            .background {
                let shape = UnevenRoundedRectangle(
                    topLeadingRadius: 30, bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0, topTrailingRadius: 30,
                    style: .continuous)
                shape.fill(.regularMaterial)
                shape.fill(LiquidGlass.solid)
                // sheet-glow：顶部家族色径向光晕
                shape.fill(RadialGradient(
                    colors: [family.primary.opacity(0.38), Color.clear],
                    center: .top, startRadius: 0, endRadius: 340))
                shape.fill(LinearGradient(
                    colors: [family.secondary.opacity(0.10), Color.clear],
                    startPoint: .topTrailing, endPoint: .bottomLeading))
            }
            .overlay {
                UnevenRoundedRectangle(
                    topLeadingRadius: 30, bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0, topTrailingRadius: 30,
                    style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.65),
                                     family.readableTint.opacity(0.40),
                                     LiquidGlass.edge],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.9)
            }
            .clipShape(UnevenRoundedRectangle(
                topLeadingRadius: 30, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: 30,
                style: .continuous))
            .shadow(color: Color.black.opacity(0.42), radius: 34, y: -14)
            .offset(y: dragOffset)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .bottom)
        }
        .ignoresSafeArea(.container, edges: [.bottom])
        .transition(.move(edge: .bottom))
    }
}

/// 草图 .seg：玻璃槽 + 渐变选中块（替代系统 segmented Picker）
struct SketchSeg: View {
    let options: [String]
    let selectedIndex: Int
    let family: AIFamily
    let onSelect: (Int) -> Void
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, title in
                let selected = index == selectedIndex
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { onSelect(index) }
                } label: {
                    Text(title)
                        .font(.app(.subheadline, weight: .semibold))
                        .foregroundStyle(selected ? family.onTint : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [family.primary, family.secondary],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing))
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [Color.white.opacity(0.28), Color.clear],
                                        startPoint: .top, endPoint: .center))
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 12,
                                                       style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.regularMaterial)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LiquidGlass.solidMuted)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
        }
    }
}

/// 草图空状态玻璃卡（替代系统 ContentUnavailableView）
struct SketchEmptyState: View {
    let title: String
    let systemImage: String
    var message: String? = nil
    let family: AIFamily
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(family.readableTint)
            Text(title)
                .font(.app(.headline, weight: .bold))
                .foregroundStyle(.primary)
            if let message {
                Text(message)
                    .font(.app(.subheadline))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 26)
        .frame(maxWidth: 340)
        .liquidGlass(family: family, cornerRadius: 26, strong: true)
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
    @State private var showHistory = false
    @State private var showSettings = false
    /// 长按某家 AI 直接弹出的那家 API 设置 sheet（一步到位，不经设置页）
    @State private var providerEditFamily: AIFamily? = nil
    @State private var showModels = false
    @State private var showArtifacts = false
    /// 顶栏产物按钮角标数（后台收集后更新，不在流式渲染里解析历史）
    @State private var artifactBadgeCount = 0
    @State private var toast = ""
    @State private var toastTask: Task<Void, Never>?
    @FocusState private var composerFocused: Bool
    /// 深浅色：system 跟随系统 / light 浅色 / dark 深色（设置页切换）
    @AppStorage("appearanceMode") private var appearanceMode = "system"
    @Environment(\.scenePhase) private var scenePhase
    /// 流式跟随开关：在底部/接近底部时自动跟随输出；
    /// 主人往上滑离开底部就关掉、自由查看，滑回底部再打开。
    /// 只由主人的手势和「滑回底部」改变，内容变长本身不许把它关掉。
    @State private var followBottom = true
    /// 底部哨兵当前是否在可视区附近（滑回底部的判据）
    @State private var bottomVisible = true
    @State private var scrollViewportHeight: CGFloat = 0
    /// 接手分隔表缓存：只在消息条数/对话变化时重算，流式每批刷新
    /// 不再把整段对话的身份判定跑一遍
    @State private var handoverCache: [String: AIFamily] = [:]
    /// 流式跟随纠偏节流（见 onChange content）：上次纠偏时的
    /// 末条消息字节数与时刻
    @State private var lastFollowScrollCount = 0
    @State private var lastFollowScrollAt = Date.distantPast

    var body: some View {
        ZStack {
        NavigationStack {
            ZStack {
                AmbientBackground(family: store.selectedFamily).equatable()
                VStack(spacing: 0) {
                    // 草图定版悬浮顶栏：不用系统导航栏材质条，
                    // 历史 | 模型胶囊 | 全部产物角标 + 渐变齿轮
                    // 直接悬浮在氛围背景上，和网页草图一致。
                    topBar
                    if store.mode == .multi {
                        FamilyStripView(
                            selectedFamily: store.selectedFamily,
                            configuredFamilies: Set(AIFamily.allCases.filter {
                                store.providers[$0]?.isConfigured == true
                            }),
                            onSelect: { store.selectFamily($0) },
                            // 长按只弹那家的 API 填写页，绝不切换当前 AI：
                            // 以前这里先 selectFamily 再弹 sheet，长按哪家
                            // 就被切到哪家（主人 2027-01-01 反馈），已去掉。
                            onLongPress: { family in
                                providerEditFamily = family
                            })
                        .equatable()
                    }
                    messageList
                    // 网页是 chat 独立滚动 + composer 正常占位的 flex 列，
                    // 不是悬浮在滚动内容上的 inset；否则消息会从输入栏外沿
                    // 和底部安全区缝隙里透出来（主人真机截图反馈的层叠问题）。
                    ComposerView(family: store.selectedFamily,
                                 isSending: store.isSending,
                                 toast: toast,
                                 focus: $composerFocused,
                                 onSend: { store.send($0) },
                                 onStop: { store.stopGenerating() },
                                 onAttach: { showToast("附件面板将在下一步对齐") })
                        .equatable()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .tint(store.selectedFamily.readableTint)
        }
        // 草图控件形态（主人 2027-01-02 反馈：功能一样但界面与草图
        // 完全不一样、历史不该是半全屏）：系统 .sheet 全部去掉，
        // 历史=左侧抽屉小窗、设置/全部产物=右侧滑入全屏页、
        // 选模型/API填写=底部玻璃窗，逐屏对齐 HTML 草图。
        if !toast.isEmpty {
            // 草图 .toast top 158 居中（安全区内约 111）
            LiquidGlassToast(text: toast, family: store.selectedFamily)
                .padding(.horizontal, 24)
                .padding(.top, 111)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .top)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .allowsHitTesting(false)
                .zIndex(80)
        }
        if showArtifacts {
            SketchPage {
                ArtifactsView { showArtifacts = false }
            }
            .zIndex(30)
        }
        if showSettings {
            SketchPage {
                SettingsView { showSettings = false }
            }
            .zIndex(30)
        }
        if showHistory {
            HistoryView { showHistory = false }
                .zIndex(40)
        }
        if showModels {
            SketchScrim { showModels = false }
                .zIndex(50)
            SketchBottomSheet(family: store.selectedFamily,
                              onClose: { showModels = false }) {
                ModelPickerView { showModels = false }
            }
            .zIndex(51)
        }
        // 长按某家 AI：底部玻璃窗直接填那家的 API（地址/密钥/模型/
        // 检测/思考强度/保存都在这一张里），不切换当前 AI
        if let family = providerEditFamily {
            SketchScrim { providerEditFamily = nil }
                .zIndex(50)
            SketchBottomSheet(family: family,
                              onClose: { providerEditFamily = nil }) {
                NavigationStack {
                    ProviderEditView(family: family, isSheet: true,
                                     onClose: { providerEditFamily = nil })
                }
                .tint(family.readableTint)
            }
            .zIndex(51)
        }
        }
        .animation(.easeInOut(duration: 0.25), value: toast)
        .animation(.spring(response: 0.38, dampingFraction: 0.88),
                   value: showHistory)
        .animation(.spring(response: 0.40, dampingFraction: 0.90),
                   value: showSettings)
        .animation(.spring(response: 0.40, dampingFraction: 0.90),
                   value: showArtifacts)
        .animation(.spring(response: 0.42, dampingFraction: 0.88),
                   value: showModels)
        .animation(.spring(response: 0.42, dampingFraction: 0.88),
                   value: providerEditFamily)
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
        .preferredColorScheme(appearanceMode == "dark" ? .dark
                              : appearanceMode == "light" ? .light : nil)
    }

    // MARK: 悬浮顶栏（草图定版：历史 | 模型胶囊 | 全部产物角标 + 渐变齿轮）
    // 不用系统导航栏：草图里顶栏是悬浮液态玻璃，系统材质条会把
    // 整个界面拉回老旧原生观感（主人反馈源码与草图差距大）。

    private var topBar: some View {
        HStack(spacing: 6) {
            LiquidGlassIconButton(systemImage: "line.3.horizontal",
                                  family: store.selectedFamily,
                                  label: "历史对话") { showHistory = true }
        Button { showModels = true } label: {
            HStack(spacing: 6) {
                FamilyAvatar(family: store.selectedFamily, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(store.selectedFamily.nickname)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(store.selectedFamily.originalName)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    if store.currentModel.isEmpty {
                        Text("未选模型")
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        ModelNameView(model: store.currentModel,
                                      family: store.selectedFamily,
                                      fontSize: 12.5, compact: true)
                    }
                }
                VStack(alignment: .center, spacing: 3) {
                    RatioBadge(ratio: store.currentConfig.currentRatio,
                               compact: true)
                    HStack(spacing: 2) {
                        Text("思考")
                            .foregroundStyle(.primary.opacity(0.82))
                        Text(store.currentThinkingEffort?.label ?? "默认")
                            .fontWeight(.heavy)
                            .foregroundStyle(store.selectedFamily.readableTint)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background {
                        Capsule().fill(Color(UIColor { traits in
                            traits.userInterfaceStyle == .dark
                                ? UIColor.white.withAlphaComponent(0.16)
                                : UIColor(white: 0, alpha: 0.09)
                        }))
                    }
                }
                .layoutPriority(1)
            }
            .padding(.leading, 5)
            .padding(.trailing, 8)
            .padding(.vertical, 5)
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: 52)
            .background {
                let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)
                shape.fill(.regularMaterial)
                shape.fill(LinearGradient(
                    colors: [store.selectedFamily.primary.opacity(0.30),
                             LiquidGlass.solid.opacity(0.55),
                             store.selectedFamily.secondary.opacity(0.16)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .shadow(color: Color.black.opacity(0.26), radius: 22, y: 10)
            .shadow(color: store.selectedFamily.primary.opacity(0.22),
                    radius: 7, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("选择模型，\(store.currentModel.isEmpty ? "未选模型" : prettyModelText(store.currentModel))")
        // 全部产物带数量角标；新对话在历史抽屉右上角
        ZStack(alignment: .topTrailing) {
            LiquidGlassIconButton(systemImage: "square.grid.2x2",
                                  family: store.selectedFamily,
                                  label: "全部产物") { showArtifacts = true }
            if artifactBadgeCount > 0 {
                Text(artifactBadgeCount > 99 ? "99+" : "\(artifactBadgeCount)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(store.selectedFamily.onTint)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 19, minHeight: 19)
                    .background {
                        Capsule().fill(LinearGradient(
                            colors: [store.selectedFamily.primary,
                                     store.selectedFamily.secondary],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.65), lineWidth: 0.8)
                    }
                    .offset(x: 5, y: -4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        GradientGearButton(family: store.selectedFamily) { showSettings = true }
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 6)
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
                    LazyVStack(alignment: .center, spacing: 16) {
                        ForEach(messages) { message in
                            // 接手分隔只在「上一句助手」与「这一句助手」不是同一家时
                            // 出现一次；上下一致不提示，同一家连说多句也不重复提示。
                            if let handover = handoverCache[message.id] {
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
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, AppLayout.avatarSize + AppLayout.avatarGap)
                        }
                        // 底部哨兵：自动跟随滚到它（真正的列表末尾），
                        // 它在滚动坐标系里的位置用来判断主人是否滑回了底部
                        Color.clear
                            .frame(height: 1)
                            .id("chat-bottom")
                            .background {
                                // 只在需要判定「滑回底部」时才挂哨兵
                                // PreferenceKey：生成中、或主人已上滑
                                // 停跟随时。平时挂着会在滚动每一帧
                                // 往上冒泡几何变化、触发偏好传播，
                                // 是闲时滚动掉帧的代码项之一。
                                if store.isSending || !followBottom {
                                    GeometryReader { geo in
                                        Color.clear.preference(
                                            key: BottomSentinelKey.self,
                                            value: geo.frame(in: .named("chatScroll")).minY)
                                    }
                                }
                            }
                    }
                    .padding(.horizontal, AppLayout.pageMargin)
                    .padding(.top, 16)
                    .padding(.bottom, 18)
                    .frame(maxWidth: AppLayout.contentMaxWidth)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .coordinateSpace(name: "chatScroll")
            // 内容变高时系统自动保持底部锚定（主人上滑离开底部后
            // 不再钉住、滑回底部恢复），流式跟随不靠每帧 scrollTo
            .defaultScrollAnchor(.bottom)
            .background {
                // 视口高度只在判定滑回底部时需要；平时挂 GeometryReader
                // + PreferenceKey 会在滚动帧里反复传播几何，闲时也掉帧
                if store.isSending || !followBottom {
                    GeometryReader { geo in
                        Color.clear.preference(key: ScrollViewportKey.self,
                                               value: geo.size.height)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            // 回最新（草图 .to-latest：玻璃面板 h38 padding0/16
            // radius20 font13.5，右20、悬在输入栏上方）
            .overlay(alignment: .bottomTrailing) {
                if !followBottom, !messages.isEmpty {
                    Button {
                        followBottom = true
                        scrollToBottom(proxy)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 13, weight: .bold))
                            Text("回最新")
                                .font(.system(size: 13.5, weight: .bold))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 16)
                        .frame(height: 38)
                        .background {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(.regularMaterial)
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(LiquidGlass.solidStrong)
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(LinearGradient(
                                    colors: [store.selectedFamily.primary.opacity(0.18),
                                             Color.clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(LiquidGlass.edge, lineWidth: 0.9)
                        }
                        .shadow(color: Color.black.opacity(0.30), radius: 15, y: 6)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 20)
                    .padding(.bottom, 14)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .accessibilityLabel("回最新")
                }
            }
            .animation(.easeInOut(duration: 0.2), value: followBottom)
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
                // 哨兵未挂载时偏好值回落默认 0，不许误判成「已滑回
                // 底部」把跟随打开（生成结束时主人正上滑看历史）
                guard store.isSending || !followBottom,
                      scrollViewportHeight > 0 else { return }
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
            .onChange(of: messages.last?.content.utf8.count ?? 0) { _, newCount in
                // 跟随底部主要靠 defaultScrollAnchor(.bottom) 由系统
                // 在布局时钉住（见下方），不再每批刷新都 scrollTo
                // 强制整表布局；这里只做低频纠偏：内容涨了 600 字节
                // 或距上次纠偏超过 150ms 才补滚一次。
                guard store.isSending, followBottom else { return }
                let now = Date()
                if newCount - lastFollowScrollCount >= 600
                    || now.timeIntervalSince(lastFollowScrollAt) > 0.15 {
                    lastFollowScrollCount = newCount
                    lastFollowScrollAt = now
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
                handoverCache = computeHandoverByMessageID()
                scrollToBottom(proxy, animated: false)
            }
            .onChange(of: handoverIdentityKey) { _, _ in
                handoverCache = computeHandoverByMessageID()
            }
        }
    }

    /// 接手表失效键：换对话/消息增减/同步合并（指纹变）才重算
    private var handoverIdentityKey: String {
        "\(store.selectedConversationID ?? "")|\(messages.count)|\(messages.last?.id ?? "")|\(store.artifactsFingerprint)"
    }

    /// 需要在前面提示一次接手的消息：上一句助手与这一句助手不是同一家时，
    /// 记下这一句的 AI。上下一致、同一家连说多句都不在表里，不提示。
    /// 每条消息的身份冻结在消息本身，不看当前选中的 AI。
    private func computeHandoverByMessageID() -> [String: AIFamily] {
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
            if !store.canChat {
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
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var typingRow: some View {
        HStack(alignment: .top, spacing: 10) {
            // 生成中头像冻结为这条消息当时的 AI，中途切换不换脸
            MessageFamilyAvatar(family: messages.last?.resolvedFamily, size: AppLayout.avatarSize)
            ProgressView()
                .controlSize(.small)
                .padding(.top, 6)
            Spacer()
        }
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

/// 八家切换头像条（独立 Equatable 子视图，不观察整个 ChatStore）：
/// 流式刷新时选中家/已配置集合没变就整条跳过重绘，不拖当前气泡帧率。
struct FamilyStripView: View, Equatable {
    static func == (a: FamilyStripView, b: FamilyStripView) -> Bool {
        a.selectedFamily == b.selectedFamily
            && a.configuredFamilies == b.configuredFamilies
    }
    let selectedFamily: AIFamily
    let configuredFamilies: Set<AIFamily>
    let onSelect: (AIFamily) -> Void
    let onLongPress: (AIFamily) -> Void

    var body: some View {
        // 草图 .ai-strip：8 等分网格 gap2 padding 6/8/8，无整条容器底。
        // 必须用网格强制等分：HStack 按内容最小宽排布，八家名字
        // 总宽超过屏宽时整条溢出、首尾被裁（主人截图）。
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2),
                                 count: 8), spacing: 0) {
            ForEach(AIFamily.allCases) { family in
                familyChip(family)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private func familyChip(_ family: AIFamily) -> some View {
        let selected = family == selectedFamily
        // 短按切换 / 长按只弹填写页：两个手势互斥（exclusively），
        // 长按一旦成立点按就被取消，松手不会补触发切换；以前是
        // Button + simultaneousGesture 长按并行触发，靠时间戳吞点按，
        // 时序一变就漏。拖动超过 12pt 长按与点按都取消（横滑头像条
        // 不误触）。不用 Button 是因为 Button 的点按无法与长按互斥。
        return VStack(spacing: 2) {
            FamilyAvatar(family: family, size: 42)
                .scaleEffect(selected ? 1.1 : 1)
            HStack(spacing: 3) {
                Text(family.nickname)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                // 网页最新样式：已配置家族在昵称后显示 6pt 绿点，
                // 不是头像角标（.ai-cell.configured .nick::after）。
                if configuredFamilies.contains(family) {
                    Circle()
                        .fill(Color(red: 0x34 / 255, green: 0xD3 / 255, blue: 0x99 / 255))
                        .frame(width: 6, height: 6)
                        .offset(y: 1)
                }
            }
            Text(family.originalName)
                .font(.system(size: 8.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
            .padding(.top, 6)
            .padding(.bottom, 5)
            .frame(maxWidth: .infinity)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(
                            colors: [family.primary.opacity(0.38),
                                     family.secondary.opacity(0.12)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color.white.opacity(0.24), Color.clear],
                            startPoint: .top, endPoint: .center))
                }
            }
        .contentShape(Rectangle())
        .gesture(
            LongPressGesture(minimumDuration: 0.45, maximumDistance: 12)
                .onEnded { _ in onLongPress(family) }
                .exclusively(before: TapGesture().onEnded { onSelect(family) }))
        .accessibilityLabel("\(family.nickname) \(family.originalName)")
        .accessibilityAction(named: "设置\(family.nickname)的 API") {
            onLongPress(family)
        }
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
    }
}

/// 输入栏（独立 Equatable 子视图，不观察整个 ChatStore）：
/// 草稿/焦点状态收在自己身上，流式刷新时家族/生成状态/提示没变
/// 就整栏跳过重绘。液态玻璃胶囊 + 家族色渐变发送钮。
struct ComposerView: View, Equatable {
    static func == (a: ComposerView, b: ComposerView) -> Bool {
        a.family == b.family && a.isSending == b.isSending && a.toast == b.toast
    }
    let family: AIFamily
    let isSending: Bool
    let toast: String
    var focus: FocusState<Bool>.Binding
    let onSend: (String) -> Void
    let onStop: () -> Void
    let onAttach: () -> Void
    @State private var draft = ""

    var body: some View {
        // 草图 composer-wrap padding 6/12/10；toast 在顶部居中（见 ContentView）
        HStack(alignment: .bottom, spacing: 8) {
                Button(action: onAttach) {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.78))
                        .frame(width: 42, height: 42)
                        .background {
                            Circle().fill(Color(UIColor { traits in
                                traits.userInterfaceStyle == .dark
                                    ? UIColor.white.withAlphaComponent(0.07)
                                    : UIColor(white: 0, alpha: 0.05)
                            }))
                        }
                        .overlay { Circle().strokeBorder(LiquidGlass.edge, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("添加附件")
                TextField("给\(family.nickname)发消息…", text: $draft, axis: .vertical)
                    .font(.system(size: 16.5))
                    .lineLimit(1...6)
                    .focused(focus)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 9)
                    .submitLabel(.send)
                    .onSubmit(sendDraft)
                if isSending {
                    Button {
                        onStop()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(family.onTint)
                            .frame(width: 46, height: 46)
                            .background {
                                Circle().fill(LinearGradient(
                                    colors: [family.primary,
                                             family.secondary],
                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                                Circle().fill(LinearGradient(
                                    colors: [Color.white.opacity(0.28), Color.clear],
                                    startPoint: .top, endPoint: .center))
                            }
                            .overlay { Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8) }
                            .shadow(color: family.primary.opacity(0.30),
                                    radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("停止生成")
                } else {
                    Button(action: sendDraft) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(canSend ? family.onTint : Color.secondary)
                            .frame(width: 46, height: 46)
                            .background {
                                if canSend {
                                    Circle().fill(LinearGradient(
                                        colors: [family.primary,
                                                 family.secondary],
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
                                    ? family.primary.opacity(0.30) : .clear,
                                    radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel("发送")
                }
            }
            .padding(7)
            .liquidGlass(family: nil, cornerRadius: 28)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendDraft() {
        guard canSend else { return }
        let text = draft
        draft = ""
        onSend(text)
    }
}

// MARK: - 消息行（每条消息按它当时 AI 的身份显示；收发都有完整气泡边框）

struct MessageRow: View, Equatable {
    /// 只比身份与变化信号，不逐字比对整份正文：以前 synthesized ==
    /// 每批流式刷新都把每条历史消息的长代码全文比一遍，历史越长越卡。
    /// 正文变化必伴随长度变化（流式追加/续写/错误替换），其余字段逐个比。
    static func == (a: MessageRow, b: MessageRow) -> Bool {
        // utf8.count 是 O(1)（存储的字节数）；content.count 要逐字
        // 走一遍字素簇分割，长代码每批刷新都全文扫一遍，是代码层
        // 掉帧项。字节数变化与正文变化一一对应（追加/替换都变）。
        a.message.id == b.message.id
            && a.message.content.utf8.count == b.message.content.utf8.count
            && a.message.isSystemNotice == b.message.isSystemNotice
            && a.message.role == b.message.role
            && a.message.family == b.message.family
            && a.message.model == b.message.model
            && a.message.partial == b.message.partial
            && a.message.durationSeconds == b.message.durationSeconds
            && a.message.thinkingEffort == b.message.thinkingEffort
            && a.message.thinkingEffortRecorded == b.message.thinkingEffortRecorded
            && a.message.actualCost == b.message.actualCost
            && a.message.balanceAfter == b.message.balanceAfter
            && a.message.costRecorded == b.message.costRecorded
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
                Spacer(minLength: 44)
                VStack(alignment: .trailing, spacing: 8) {
                    // 主人气泡上方写名字，与 AI 气泡上方外号行对齐
                    // （主人 2027-01-02 反馈：我的气泡上面没写名字）
                    Text("主人")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .padding(.trailing, 2)
                    Text(message.content)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(UserBubble.textColor)
                    .lineSpacing(7)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background {
                        // 草图 user bubble：radius20、右上 7、无描边
                        let shape = UnevenRoundedRectangle(
                            topLeadingRadius: 20, bottomLeadingRadius: 20,
                            bottomTrailingRadius: 20, topTrailingRadius: 7,
                            style: .continuous)
                        shape.fill(UserBubble.gradient)
                        // 对应网页 inset 顶部高光；只压很薄一层，不把彩虹洗白。
                        shape.fill(LinearGradient(
                            colors: [Color.white.opacity(0.18), Color.clear],
                            startPoint: .top, endPoint: .center))
                    }
                    .shadow(color: Color(red: 0x8B / 255, green: 0x5C / 255, blue: 0xF6 / 255).opacity(0.35),
                            radius: 14, y: 6)
                }
            }
        } else {
            HStack(alignment: .top, spacing: AppLayout.avatarGap) {
                MessageFamilyAvatar(family: family, size: AppLayout.avatarSize)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 8) {
                    // 网页 .msg-head：外号 + 原名 + 模型 chip + 思考渐变 chip + 耗时 chip，
                    // 放不下时整颗换行，不压缩模型名。
                    FlowLayout(spacing: 7, lineSpacing: 5) {
                        Text(family?.nickname ?? "AI")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let originalName = family?.originalName, !originalName.isEmpty {
                            Text(originalName)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let model = message.model, !model.isEmpty {
                            ModelNameView(model: model, family: family,
                                          fontSize: 10.5, flat: true, compact: true)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(metaChipFill)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        thinkingBadge
                        durationLabel
                        costLabel
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    AssistantMessageBody(
                        message: message,
                        family: family,
                        codeAutoFollow: generationStartedAt != nil && codeAutoFollow
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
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
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(family?.onTint ?? Color.white)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(
                            colors: [primary, secondary],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .layoutPriority(2)
                .accessibilityLabel(message.thinkingEffortRecorded == true
                                    ? "思考强度\(message.thinkingEffort?.label ?? "默认")"
                                    : "思考强度默认，未记录")
        }
    }

    /// 回复耗时（气泡上方名字行）：对齐网页 `.meta-chip.secs`，
    /// 生成中实时走已用时，完成后固定总耗时；旧历史没有耗时数据就不显示。
    @ViewBuilder
    private var durationLabel: some View {
        if let startedAt = generationStartedAt {
            TimelineView(.periodic(from: startedAt, by: 0.1)) { context in
                let elapsed = (message.durationSeconds ?? 0)
                    + max(0, context.date.timeIntervalSince(startedAt))
                durationChipText(String(format: "%.1fs", elapsed))
            }
        } else if let duration = message.durationSeconds, duration > 0 {
            durationChipText(String(format: "%.1fs", duration))
        }
    }

    /// 服务端真实扣费胶囊：对齐网页 `.meta-chip.cost`。
    /// 只有 `/api/me/chat` 明确回传 cost 后才显示；直连模式不估算、不编造。
    @ViewBuilder
    private var costLabel: some View {
        if message.costRecorded == true {
            Text(costText)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(costTextColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(costFill)
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(costStroke, lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }

    private var costText: String {
        guard let actualCost = message.actualCost else { return "扣费未知" }
        var text = "扣 \(webMoney(actualCost))"
        if let balanceAfter = message.balanceAfter {
            text += " · 余 \(webMoney(balanceAfter, digits: 4))"
        }
        return text
    }

    private var costTextColor: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0x6E / 255, green: 0xE7 / 255, blue: 0xB7 / 255, alpha: 1)
                : UIColor(red: 0x0A / 255, green: 0x7D / 255, blue: 0x4F / 255, alpha: 1)
        })
    }

    private var costFill: Color {
        Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255, opacity: 0.16)
    }

    private var costStroke: Color {
        Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255, opacity: 0.45)
    }

    /// 助手气泡：严格对齐网页 `.bubble`——深色白 8%、浅色白 72%，
    /// 1px 自适应玻璃描边；不再额外叠家族色渐变，避免和网页相比发彩、发脏。
    private var assistantBubble: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 7, bottomLeadingRadius: 20,
            bottomTrailingRadius: 20, topTrailingRadius: 20,
            style: .continuous)
        return shape.fill(Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1, alpha: 0.08)
                : UIColor(white: 1, alpha: 0.72)
        }))
        .overlay {
            shape.strokeBorder(Color(UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor.white.withAlphaComponent(0.16)
                    : UIColor(red: 30 / 255, green: 32 / 255, blue: 70 / 255, alpha: 0.12)
            }), lineWidth: 1)
        }
    }

    /// 网页 `.meta-chip` 的中性胶囊底：深色 panel2 = 白 7%，浅色为深蓝黑 5%。
    private var metaChipFill: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.07)
                : UIColor(red: 20 / 255, green: 22 / 255, blue: 50 / 255, alpha: 0.05)
        })
    }

    private func durationChipText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(metaChipFill)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// AI 消息正文：网页不是把所有内容塞进同一个大气泡，而是每段文字一个
/// `.bubble.md`，代码/HTML 文件是与气泡并列的 `.deliver` 卡片。
struct AssistantMessageBody: View {
    let message: ChatMessage
    let family: AIFamily?
    let codeAutoFollow: Bool

    var body: some View {
        if message.content.isEmpty {
            ProgressView().controlSize(.small)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .webAssistantBubble()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    switch segment {
                    case .text(let text):
                        TextWithMedia(text: text, family: family)
                            .webAssistantBubble()
                    case .code(let lang, let code):
                        if Self.isHTML(lang: lang, code: code) {
                            WebHTMLDeliveryCard(
                                code: code,
                                family: family,
                                autoFollow: codeAutoFollow
                            )
                        } else {
                            WebCodeDeliveryCard(
                                lang: lang,
                                code: code,
                                family: family,
                                autoFollow: codeAutoFollow
                            )
                        }
                    }
                }
            }
        }
    }

    private var segments: [RichSegment] {
        RichSegmentCache.shared.segments(messageID: message.id, text: message.content)
    }

    private static func isHTML(lang: String, code: String) -> Bool {
        let normalized = lang.lowercased()
        if ["html", "htm"].contains(normalized) { return true }
        let head = String(code.prefix(1024)).lowercased()
        return head.contains("<html") || head.contains("<!doctype html")
    }
}

private struct WebAssistantBubbleModifier: ViewModifier {
    func body(content: Content) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 7, bottomLeadingRadius: 20,
            bottomTrailingRadius: 20, topTrailingRadius: 20,
            style: .continuous)
        content
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(shape.fill(Color(UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(white: 1, alpha: 0.08)
                    : UIColor(white: 1, alpha: 0.72)
            })))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.white.opacity(0.28))
                    .frame(height: 1)
            }
            .overlay {
                shape.strokeBorder(Color(UIColor { traits in
                    traits.userInterfaceStyle == .dark
                        ? UIColor.white.withAlphaComponent(0.16)
                        : UIColor(red: 30 / 255, green: 32 / 255, blue: 70 / 255, alpha: 0.12)
                }), lineWidth: 1)
            }
            .clipShape(shape)
            .shadow(color: Color.black.opacity(0.16), radius: 16, y: 8)
    }
}

extension View {
    func webAssistantBubble() -> some View {
        modifier(WebAssistantBubbleModifier())
    }
}

/// 网页版非 HTML 代码交付卡：标题取首个有效代码行；第二排只有语言和
/// 字节数；代码深色盒固定最大高度；操作按钮在卡片底部，而不是标题右侧。
struct WebCodeDeliveryCard: View {
    let lang: String
    let code: String
    let family: AIFamily?
    var autoFollow: Bool = false

    @State private var showFullCode = false

    private var accent: Color { family?.primary ?? Color(red: 0.435, green: 0.365, blue: 0.941) }
    private var accent2: Color { family?.secondary ?? Color(red: 0.557, green: 0.439, blue: 0.988) }

    private var label: String {
        let value = lang.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "代码" : value.uppercased()
    }

    private var title: String {
        let firstLine = code
            .split(separator: "\n")
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?
            .trimmingCharacters(in: .whitespaces)
        guard let firstLine, !firstLine.isEmpty else { return "代码交付" }
        return String(firstLine.prefix(60))
    }

    private var panelColor: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 24 / 255, green: 26 / 255, blue: 44 / 255, alpha: 0.72)
                : UIColor(white: 1, alpha: 0.78)
        })
    }

    private var borderColor: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.16)
                : UIColor(red: 30 / 255, green: 32 / 255, blue: 70 / 255, alpha: 0.12)
        })
    }

    private var mutedFill: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.07)
                : UIColor(red: 20 / 255, green: 22 / 255, blue: 50 / 255, alpha: 0.05)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    Text(label)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(
                            LinearGradient(colors: [accent, accent2],
                                           startPoint: .topLeading,
                                           endPoint: .bottomTrailing)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    Text(fmtFileSize(code.utf8.count))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(mutedFill)
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(borderColor, lineWidth: 1)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
            .padding(.horizontal, 13)
            .padding(.top, 11)
            .padding(.bottom, 9)

            CodeTextView(
                code: code,
                autoFollow: autoFollow,
                initialFollow: true,
                fontSize: 12.5,
                textColor: UIColor(red: 0xC9 / 255, green: 0xE7 / 255, blue: 0xFF / 255, alpha: 1),
                textInsets: UIEdgeInsets(top: 13, left: 15, bottom: 13, right: 15),
                lineHeightMultiple: 1.65,
                showsScrollIndicator: false
            )
            .frame(maxWidth: .infinity)
            .frame(height: 230)
            .background(Color(UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 8 / 255, green: 10 / 255, blue: 22 / 255, alpha: 0.82)
                    : UIColor(red: 0x14 / 255, green: 0x17 / 255, blue: 0x2E / 255, alpha: 1)
            }))

            HStack(spacing: 7) {
                Button {
                    showFullCode = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 15, weight: .bold))
                        Text("全屏")
                    }
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minWidth: 104, minHeight: 40)
                    .background(
                        LinearGradient(colors: [accent, accent2],
                                       startPoint: .topLeading,
                                       endPoint: .bottomTrailing)
                    )
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Color.white.opacity(0.45))
                            .frame(height: 1)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: Color.black.opacity(0.25), radius: 10, y: 4)
                }
                .buttonStyle(WebDeliverButtonStyle())
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(panelColor))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.30))
                .frame(height: 1)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.22), radius: 17, y: 7)
        .fullScreenCover(isPresented: $showFullCode) {
            FullCodeView(title: title, code: code, family: family, typeText: label)
        }
    }
}

struct WebHTMLDeliveryCard: View {
    let code: String
    let family: AIFamily?
    var autoFollow: Bool = false

    private enum HTMLMode {
        case code
        case preview
    }

    @State private var mode: HTMLMode = .code
    @State private var previewLoaded = false
    @State private var showFullCode = false
    @State private var showPreview = false

    private var accent: Color { family?.primary ?? Color(red: 0.435, green: 0.365, blue: 0.941) }
    private var accent2: Color { family?.secondary ?? Color(red: 0.557, green: 0.439, blue: 0.988) }

    private var title: String {
        let head = String(code.prefix(6000))
        guard let range = head.range(
            of: "<title[^>]*>([^<]+)</title>",
            options: [.regularExpression, .caseInsensitive]) else {
            return "网页交付"
        }
        let raw = String(head[range])
        let value = raw
            .replacingOccurrences(of: "</?title[^>]*>", with: "",
                                  options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "网页交付" }
        return String(value.prefix(80)) + " · 网页交付"
    }

    private var stageHeight: CGFloat {
        min(560, UIScreen.main.bounds.height * 0.62)
    }

    private var panelColor: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 24 / 255, green: 26 / 255, blue: 44 / 255, alpha: 0.72)
                : UIColor(white: 1, alpha: 0.78)
        })
    }

    private var borderColor: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.16)
                : UIColor(red: 30 / 255, green: 32 / 255, blue: 70 / 255, alpha: 0.12)
        })
    }

    private var mutedFill: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.07)
                : UIColor(red: 20 / 255, green: 22 / 255, blue: 50 / 255, alpha: 0.05)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            htmlHeader
                .padding(EdgeInsets(top: 2, leading: 3, bottom: 10, trailing: 3))

            segmentedTabs
                .padding(.bottom, 10)

            switch mode {
            case .code:
                codePane
            case .preview:
                previewPane
            }

            Button {
                if mode == .code {
                    showFullCode = true
                } else {
                    showPreview = true
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 15, weight: .bold))
                    Text("全屏")
                }
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(
                    LinearGradient(colors: [accent, accent2],
                                   startPoint: .topLeading,
                                   endPoint: .bottomTrailing)
                )
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color.white.opacity(0.45))
                        .frame(height: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .shadow(color: Color.black.opacity(0.25), radius: 10, y: 4)
            }
            .buttonStyle(WebDeliverButtonStyle())
            .padding(.top, 10)
        }
        .padding(10)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(panelColor)
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: accent.opacity(0.20), location: 0),
                                .init(color: .clear, location: 0.46)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.42))
                .frame(height: 1)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(accent.opacity(0.34), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: Color.black.opacity(0.24), radius: 21, y: 9)
        .fullScreenCover(isPresented: $showPreview) {
            HTMLPreviewView(title: title, html: code, family: family)
        }
        .fullScreenCover(isPresented: $showFullCode) {
            FullCodeView(title: title, code: code, family: family, typeText: "HTML")
        }
    }

    private var htmlHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(LinearGradient(colors: [accent, accent2],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                    .frame(width: 38, height: 38)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Color.white.opacity(0.55))
                            .frame(height: 1)
                            .padding(.horizontal, 5)
                    }
                    .shadow(color: Color.black.opacity(0.25), radius: 9, y: 4)
                Image(systemName: "globe")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 15.5, weight: .bold))
                    .lineSpacing(0.46)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 5) {
                    Text("HTML")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            LinearGradient(colors: [accent, accent2],
                                           startPoint: .topLeading,
                                           endPoint: .bottomTrailing)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    HStack(spacing: 4) {
                        ZStack {
                            Circle()
                                .fill(Color(red: 0.204, green: 0.827, blue: 0.600).opacity(0.18))
                                .frame(width: 12, height: 12)
                            Circle()
                                .fill(Color(red: 0.204, green: 0.827, blue: 0.600))
                                .frame(width: 6, height: 6)
                        }
                        Text("可运行")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(liveTextColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color(red: 0.204, green: 0.827, blue: 0.600).opacity(0.16))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color(red: 0.204, green: 0.827, blue: 0.600).opacity(0.42),
                                          lineWidth: 1)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Text(fmtFileSize(code.utf8.count))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(mutedFill)
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(borderColor, lineWidth: 1)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var segmentedTabs: some View {
        HStack(spacing: 4) {
            tabButton(.code, label: "代码")
            tabButton(.preview, label: "预览")
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(mutedFill))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 13, y: 5)
    }

    private func tabButton(_ target: HTMLMode, label: String) -> some View {
        let selected = mode == target
        return Button {
            withAnimation(.easeOut(duration: 0.15)) {
                mode = target
                if target == .preview { previewLoaded = true }
            }
        } label: {
            Text(label)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LinearGradient(colors: [accent, accent2],
                                                 startPoint: .topLeading,
                                                 endPoint: .bottomTrailing))
                            .overlay(alignment: .top) {
                                Rectangle()
                                    .fill(Color.white.opacity(0.50))
                                    .frame(height: 1)
                                    .padding(.horizontal, 5)
                            }
                            .shadow(color: Color.black.opacity(0.25), radius: 10, y: 4)
                    }
                }
        }
        .buttonStyle(WebDeliverButtonStyle())
    }

    private var codePane: some View {
        CodeTextView(
            code: code,
            autoFollow: autoFollow,
            initialFollow: true,
            fontSize: 12.5,
            textColor: UIColor(red: 0xC9 / 255, green: 0xE7 / 255, blue: 0xFF / 255, alpha: 1),
            textInsets: UIEdgeInsets(top: 13, left: 15, bottom: 13, right: 15),
            lineHeightMultiple: 1.65,
            showsScrollIndicator: true
        )
        .frame(maxWidth: .infinity)
        .frame(height: stageHeight)
        .background(codeBackgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
    }

    private var previewPane: some View {
        VStack(spacing: 0) {
            browserChrome
            if previewLoaded {
                DeferredWebPreview(html: code, family: family,
                                   height: stageHeight, cardChrome: false)
            } else {
                Rectangle()
                    .fill(Color.white)
                    .frame(height: stageHeight)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(browserBorderColor, lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 13, y: 5)
    }

    private var browserChrome: some View {
        HStack(spacing: 9) {
            HStack(spacing: 5) {
                Circle().fill(Color(red: 0.988, green: 0.443, blue: 0.522)).frame(width: 8, height: 8)
                Circle().fill(Color(red: 0.984, green: 0.749, blue: 0.141)).frame(width: 8, height: 8)
                Circle().fill(Color(red: 0.204, green: 0.827, blue: 0.600)).frame(width: 8, height: 8)
            }

            Text("网页预览")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(browserTextColor)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .padding(.horizontal, 10)
                .background(addressFill)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            Text("↻")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(browserTextColor)
                .frame(width: 12, height: 16)
        }
        .padding(.horizontal, 11)
        .frame(height: 34)
        .background(chromeBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(chromeDivider)
                .frame(height: 1)
        }
    }

    private var liveTextColor: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.431, green: 0.906, blue: 0.718, alpha: 1)
                : UIColor(red: 0.039, green: 0.490, blue: 0.310, alpha: 1)
        })
    }

    private var codeBackgroundColor: Color {
        Color(UIColor(red: 20 / 255, green: 23 / 255, blue: 46 / 255, alpha: 1))
    }

    private var browserBorderColor: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.20)
                : UIColor(red: 20 / 255, green: 22 / 255, blue: 48 / 255, alpha: 0.14)
        })
    }

    private var browserTextColor: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.784, green: 0.796, blue: 0.894, alpha: 1)
                : UIColor(red: 0.337, green: 0.357, blue: 0.471, alpha: 1)
        })
    }

    private var addressFill: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.10)
                : UIColor(red: 20 / 255, green: 22 / 255, blue: 48 / 255, alpha: 0.07)
        })
    }

    private var chromeDivider: Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.10)
                : UIColor(red: 20 / 255, green: 22 / 255, blue: 48 / 255, alpha: 0.09)
        })
    }

    private var chromeBackground: Color {
        Color(UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 34 / 255, green: 36 / 255, blue: 62 / 255, alpha: 0.96)
            }
            return UIColor(red: 238 / 255, green: 240 / 255, blue: 250 / 255, alpha: 0.92)
        })
    }
}

private struct WebDeliverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - 富内容：正文 / 代码块 / 媒体（分段解析在 Models.parseRichSegments，
// 未闭合围栏、续写重启围栏、裸 HTML 都修复成代码交付，旧历史也能看）

/// 富内容分段增量缓存（按消息 id）：流式追加时若新增尾巴不含围栏/
/// HTML 结束标记，直接把尾巴接到最后一段，不整份重解析、不整份
/// 拼接字符串；含标记才走完整状态机。历史消息滑回来也直接命中。
final class RichSegmentCache {
    static let shared = RichSegmentCache()
    private let lock = NSLock()
    private var entries: [String: (text: String, segments: [RichSegment])] = [:]

    func segments(messageID: String, text: String) -> [RichSegment] {
        lock.lock()
        defer { lock.unlock() }
        if let entry = entries[messageID] {
            // 先比字节数（O(1)）再比全文：旧版每批刷新先全文 == 
            // 再 hasPrefix，同一份长文扫两遍
            if entry.text.utf8.count == text.utf8.count, entry.text == text {
                return entry.segments
            }
            if text.utf8.count > entry.text.utf8.count,
               text.hasPrefix(entry.text), !entry.segments.isEmpty {
                // 按字节切尾巴：dropFirst(entry.text.count) 要先逐字
                // 数完整份正文再逐字跳过，长交付每批刷新扫两遍全文
                let delta = String(decoding: text.utf8.dropFirst(entry.text.utf8.count),
                                   as: UTF8.self)
                let needsReparse = delta.contains("```") || delta.contains("~~~")
                    || delta.range(of: "</html>", options: .caseInsensitive) != nil
                    || delta.range(of: "<html", options: .caseInsensitive) != nil
                    || delta.range(of: "<!doctype", options: .caseInsensitive) != nil
                if !needsReparse {
                    var segments = entry.segments
                    switch segments[segments.count - 1] {
                    case .text(let value):
                        segments[segments.count - 1] = .text(value + delta)
                    case .code(let lang, let code):
                        segments[segments.count - 1] = .code(lang: lang, code: code + delta)
                    }
                    entries[messageID] = (text, segments)
                    return segments
                }
            }
        }
        let parsed = parseRichSegments(text)
        if entries.count > 80 { entries.removeAll(keepingCapacity: true) }
        entries[messageID] = (text, parsed)
        return parsed
    }
}

struct RichContentView: View {
    let text: String
    let family: AIFamily?
    var messageID: String = ""
    /// 这条正在生成且聊天列表在跟随底部时，代码区内部也跟随输出
    var codeAutoFollow: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 用序号作 id：内容 hash 作 id 会在流式/合并时让代码卡反复重建甚至空白
            ForEach(Array(RichSegmentCache.shared
                .segments(messageID: messageID, text: text).enumerated()),
                    id: \.offset) { _, segment in
                switch segment {
                case .text(let s): TextWithMedia(text: s, family: family)
                case .code(let lang, let code):
                    CodeBlockView(lang: lang, code: code, family: family,
                                  autoFollow: codeAutoFollow)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 正文段落（Equatable）：流式追加时只有最后一段在变，前面已定稿
/// 的段落整段跳过重排版。旧版整份正文是一个 Text，每批刷新
/// （最快 40ms 一次）把几千上万字全文重新断行排版，是长回复
/// 流式掉帧的主因之一。
/// 内联 Markdown 缓存：段落定稿后不重复解析，流式只解析变化段
final class InlineMarkdownCache {
    static let shared = InlineMarkdownCache()
    private let lock = NSLock()
    private var entries: [String: AttributedString] = [:]
    func attributed(_ text: String) -> AttributedString {
        lock.lock()
        defer { lock.unlock() }
        if let hit = entries[text] { return hit }
        var lines: [String] = []
        for raw in text.components(separatedBy: "\n") {
            var line = raw
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                let title = trimmed.drop(while: { $0 == "#" || $0 == " " })
                line = "**\(title)**"
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                line = "• " + String(trimmed.dropFirst(2))
            }
            lines.append(line)
        }
        let joined = lines.joined(separator: "\n")
        let parsed = (try? AttributedString(
            markdown: joined,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(joined)
        if entries.count > 300 { entries.removeAll(keepingCapacity: true) }
        entries[text] = parsed
        return parsed
    }
}

struct ParagraphView: View, Equatable {
    static func == (a: ParagraphView, b: ParagraphView) -> Bool {
        a.fingerprint == b.fingerprint
    }
    let text: String
    /// 段落指纹（字节数+头尾）在切分时算一次，比较不扫全文
    let fingerprint: String
    var body: some View {
        // 草图正文渲染 Markdown（加粗/斜体/行内代码）；旧版纯
        // Text 把 ** 原样显示在气泡里（主人截图），改内联解析，
        // 标题/列表行先转成加粗/圆点再解析，结果按指纹缓存。
        Text(InlineMarkdownCache.shared.attributed(text))
            .font(.app(.body))
            .lineSpacing(5)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 段落增量切分盒：追加时只重切最后一段之后的尾巴，
/// 已定稿段落（含指纹）原样复用。
final class ParagraphBox {
    private var cachedText = ""
    private var cached: [ParagraphView] = []

    func paragraphs(in text: String) -> [ParagraphView] {
        if text.utf8.count == cachedText.utf8.count, text == cachedText {
            return cached
        }
        var base: [ParagraphView] = []
        var tail = text
        if !cachedText.isEmpty, text.utf8.count > cachedText.utf8.count,
           text.hasPrefix(cachedText), cached.count > 1 {
            // 除最后一段外都已定稿；尾巴从最后一段起点重切
            base = Array(cached.dropLast())
            let lastCount = cached[cached.count - 1].text.utf8.count
            tail = String(decoding: text.utf8.dropFirst(
                cachedText.utf8.count - lastCount), as: UTF8.self)
        }
        let parts = tail.components(separatedBy: "\n\n")
        var result = base
        for (index, part) in parts.enumerated() {
            if part.isEmpty, index < parts.count - 1 { continue }
            result.append(ParagraphView(
                text: part,
                fingerprint: "\(base.count + index)|\(part.utf8.count)|\(part.prefix(48))|\(part.suffix(48))"))
        }
        if result.isEmpty {
            result = [ParagraphView(text: text, fingerprint: "0|\(text.utf8.count)")]
        }
        cachedText = text
        cached = result
        return result
    }
}

struct TextWithMedia: View {
    let text: String
    var family: AIFamily? = nil
    /// URL 增量提取盒：流式追加只扫新增尾巴（带 256 字重叠防链接
    /// 被切在边界上），不每帧正则扫全文
    @State private var urlBox = URLIncrementalBox()
    @State private var paragraphBox = ParagraphBox()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(paragraphBox.paragraphs(in: text).enumerated()),
                    id: \.offset) { _, paragraph in
                paragraph.equatable()
            }
            ForEach(urlBox.urls(in: text), id: \.absoluteString) { url in
                MediaRow(url: url, family: family)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

final class URLIncrementalBox {
    /// 正则只编译一次
    private static let urlRegex = try? NSRegularExpression(
        pattern: "https?://[^\\s)\"'<>]+")
    private var cachedText = ""
    private var cachedURLs: [URL] = []

    func urls(in text: String) -> [URL] {
        if text.utf8.count == cachedText.utf8.count, text == cachedText {
            return cachedURLs
        }
        guard text.contains("http"), let regex = Self.urlRegex else {
            cachedText = text
            cachedURLs = []
            return []
        }
        func scan(_ value: String) -> [URL] {
            let range = NSRange(value.startIndex..., in: value)
            return regex.matches(in: value, range: range).compactMap {
                Range($0.range, in: value).flatMap { URL(string: String(value[$0])) }
            }
        }
        if !cachedText.isEmpty, text.utf8.count > cachedText.utf8.count,
           text.hasPrefix(cachedText) {
            let overlap = String(cachedText.suffix(256))
            let delta = String(decoding: text.utf8.dropFirst(cachedText.utf8.count),
                               as: UTF8.self)
            var merged = cachedURLs
            for url in scan(overlap + delta)
            where !merged.contains(where: { $0.absoluteString == url.absoluteString }) {
                merged.append(url)
            }
            cachedURLs = merged
        } else {
            cachedURLs = scan(text)
        }
        cachedText = text
        return cachedURLs
    }
}

/// 远程图片降采样缓存：气泡/产物卡只显示几百 pt，却把几千像素原图
/// 整张解码进内存是滚动掉帧和内存暴涨的来源。按显示尺寸用 ImageIO
/// 缩略图通道解码（不先解全图），结果进 NSCache，滑回来不重解。
final class RemoteImageCache: @unchecked Sendable {
    static let shared = RemoteImageCache()
    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 80
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()

    /// 同步查缓存：滑回来命中直接上图，不闪占位、不跳版式
    func cachedImage(for url: URL, maxPixel: CGFloat) -> UIImage? {
        cache.object(forKey: "\(url.absoluteString)|\(Int(maxPixel))" as NSString)
    }

    func image(for url: URL, maxPixel: CGFloat) async -> UIImage? {
        let key = "\(url.absoluteString)|\(Int(maxPixel))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = Self.downsampled(data: data, maxPixel: maxPixel)
        else { return nil }
        let cost = Int(image.size.width * image.size.height * 4)
        cache.setObject(image, forKey: key, cost: cost)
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


// MARK: - 文件大小 / 保存下载（草图定版）

/// 远程文件大小缓存：HEAD 查 Content-Length，查不到不显示不编造
final class FileSizeCache: @unchecked Sendable {
    static let shared = FileSizeCache()
    private let lock = NSLock()
    private var cache: [String: Int] = [:]
    func cached(_ url: URL) -> Int? {
        lock.lock(); defer { lock.unlock() }
        return cache[url.absoluteString]
    }
    func size(for url: URL) async -> Int? {
        if let hit = cached(url) { return hit > 0 ? hit : nil }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 15
        var bytes = 0
        if let (_, response) = try? await URLSession.shared.data(for: req),
           response.expectedContentLength > 0 {
            bytes = Int(response.expectedContentLength)
        }
        lock.lock(); cache[url.absoluteString] = bytes; lock.unlock()
        return bytes > 0 ? bytes : nil
    }
}

/// 文件大小胶囊：已知字节数直接显示；远程链接 HEAD 查到才显示
struct FileSizeChip: View {
    var bytes: Int = 0
    var url: URL? = nil
    var family: AIFamily? = nil
    @State private var remoteBytes = 0
    private var shown: Int { bytes > 0 ? bytes : remoteBytes }
    var body: some View {
        Group {
            if shown > 0 {
                DeliveryCapsule(text: fmtFileSize(shown), systemImage: "doc",
                                family: family, filled: false)
            }
        }
        .task(id: url?.absoluteString ?? "") {
            guard bytes <= 0, let url else { return }
            if let hit = FileSizeCache.shared.cached(url) {
                remoteBytes = hit
            } else if let got = await FileSizeCache.shared.size(for: url) {
                remoteBytes = got
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// 保存/下载合并为一个按钮（保存图片/视频与下载功能相同，只保留一个）：
/// 下载到临时文件后弹系统分享面板，可存相册/文件/转发
struct SaveDownloadButton: View {
    var url: URL? = nil
    var code: String? = nil
    var filename: String = "交付文件"
    var family: AIFamily? = nil
    var prominent = false
    @State private var busy = false
    @State private var failed = false
    @State private var shareFile: ShareFile? = nil

    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }

    var body: some View {
        Button { save() } label: {
            HStack(spacing: 5) {
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: failed ? "exclamationmark.triangle"
                                      : "arrow.down.circle")
                        .font(.footnote.weight(.semibold))
                }
                Text(busy ? "下载中…" : failed ? "失败，点重试" : "保存/下载")
                    .font(.app(.subheadline, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(prominent ? (family?.onTint ?? Color.white) : Color.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background {
                if prominent {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [primary, secondary],
                                             startPoint: .topLeading,
                                             endPoint: .bottomTrailing))
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LiquidGlass.solidMuted)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(prominent ? Color.white.opacity(0.45)
                                            : LiquidGlass.edge, lineWidth: 0.7)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .sheet(item: $shareFile) { file in
            ShareSheet(items: [file.url])
        }
        .accessibilityLabel("保存或下载")
    }

    private func safeFilename() -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        var name = filename.components(separatedBy: bad).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = "交付文件" }
        if (name as NSString).pathExtension.isEmpty {
            if let ext = url?.pathExtension, !ext.isEmpty {
                name += "." + ext
            } else if code != nil {
                name += ".html"
            }
        }
        return String(name.prefix(80))
    }

    private func save() {
        guard !busy else { return }
        busy = true
        failed = false
        let name = safeFilename()
        Task { @MainActor in
            do {
                let data: Data
                if let code {
                    data = Data(code.utf8)
                } else if let url {
                    let (got, response) = try await URLSession.shared.data(from: url)
                    if let http = response as? HTTPURLResponse,
                       !(200..<300).contains(http.statusCode) {
                        throw APIError.http(status: http.statusCode, body: "")
                    }
                    data = got
                } else {
                    throw APIError.emptyReply
                }
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent(name)
                try data.write(to: dest, options: .atomic)
                shareFile = ShareFile(url: dest)
            } catch {
                failed = true
            }
            busy = false
        }
    }
}

struct ShareFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

// MARK: - 自制液态玻璃视频播放器（草图定版）
// 上方无任何控制，只留底部一条控制条（播放/暂停、可拖进度、
// 时间、静音）；播放中控制条自动收起，点画面暂停/播放，
// 播完底部按钮变重播。对话卡、全部产物卡、全屏同一套。

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        view.backgroundColor = .black
        return view
    }
    func updateUIView(_ view: PlayerUIView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }
    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

struct LiquidGlassVideoPlayer: View {
    let url: URL
    var family: AIFamily? = nil
    var autoPlay = false
    var cornerRadius: CGFloat = AppLayout.previewRadius

    @State private var player: AVPlayer
    @State private var playing = false
    @State private var muted = false
    @State private var current: Double = 0
    @State private var duration: Double = 0
    @State private var ended = false
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>? = nil
    @State private var timeObserver: Any? = nil
    @State private var scrubbing = false

    init(url: URL, family: AIFamily? = nil, autoPlay: Bool = false,
         cornerRadius: CGFloat = AppLayout.previewRadius) {
        self.url = url
        self.family = family
        self.autoPlay = autoPlay
        self.cornerRadius = cornerRadius
        _player = State(initialValue: AVPlayer(url: url))
    }

    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }

    private func fmtTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
            PlayerLayerView(player: player)
                .contentShape(Rectangle())
                .onTapGesture { togglePlay() }
            if showControls || !playing {
                controlBar
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.easeInOut(duration: 0.25), value: showControls)
        .onAppear(perform: start)
        .onDisappear(perform: stop)
    }

    private var controlBar: some View {
        HStack(spacing: 10) {
            Button { togglePlay() } label: {
                Image(systemName: ended ? "arrow.counterclockwise"
                                  : playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(family?.onTint ?? Color.white)
                    .frame(width: 38, height: 38)
                    .background {
                        Circle().fill(LinearGradient(
                            colors: [primary, secondary],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                        Circle().fill(LinearGradient(
                            colors: [Color.white.opacity(0.32), Color.clear],
                            startPoint: .top, endPoint: .center))
                    }
                    .overlay {
                        Circle().strokeBorder(Color.white.opacity(0.50), lineWidth: 0.8)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ended ? "重播" : playing ? "暂停" : "播放")

            Slider(value: Binding(
                get: { min(current, max(duration, 0)) },
                set: { newValue in
                    current = newValue
                    player.seek(to: CMTime(seconds: newValue, preferredTimescale: 600),
                                toleranceBefore: .zero, toleranceAfter: .zero)
                    if ended, newValue < duration - 0.3 { ended = false }
                }), in: 0...max(duration, 0.1)) { editing in
                scrubbing = editing
                if editing { showControls = true; hideTask?.cancel() }
                else { scheduleHide() }
            }
            .tint(family?.readableTint ?? Color.white)
            .accessibilityLabel("播放进度")

            Text("\(fmtTime(current)) / \(fmtTime(duration))")
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Button {
                muted.toggle()
                player.isMuted = muted
                scheduleHide()
            } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.14)))
                    .overlay {
                        Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(muted ? "取消静音" : "静音")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background {
            let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
            shape.fill(.ultraThinMaterial)
            shape.fill(Color.black.opacity(0.42))
            shape.fill(LinearGradient(
                colors: [Color.white.opacity(0.20), Color.clear],
                startPoint: .top, endPoint: .center))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
        }
        .shadow(color: .black.opacity(0.35), radius: 12, y: 5)
    }

    private func start() {
        if timeObserver == nil {
            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                queue: .main) { time in
                if !scrubbing { current = time.seconds }
                if let d = player.currentItem?.duration, d.isNumeric, d.seconds > 0 {
                    duration = d.seconds
                    if time.seconds >= d.seconds - 0.25, player.rate == 0, playing {
                        playing = false
                        ended = true
                        showControls = true
                        hideTask?.cancel()
                    }
                }
            }
        }
        if autoPlay { play() }
    }

    private func stop() {
        player.pause()
        playing = false
        hideTask?.cancel()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
    }

    private func play() {
        if ended {
            player.seek(to: .zero)
            current = 0
            ended = false
        }
        player.play()
        playing = true
        scheduleHide()
    }

    private func togglePlay() {
        if playing {
            player.pause()
            playing = false
            showControls = true
            hideTask?.cancel()
        } else {
            play()
        }
    }

    /// 播放中控制条自动收起（约 2.5 秒无操作）
    private func scheduleHide() {
        hideTask?.cancel()
        guard playing else { showControls = true; return }
        showControls = true
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled, playing, !scrubbing else { return }
            showControls = false
        }
    }
}

// MARK: - 语音波形播放器（点播放波形与剩余时间同步）

struct AudioWaveformPlayer: View {
    let url: URL
    var title: String = ""
    var family: AIFamily? = nil

    @State private var player: AVPlayer
    @State private var playing = false
    @State private var current: Double = 0
    @State private var duration: Double = 0
    @State private var timeObserver: Any? = nil

    init(url: URL, title: String = "", family: AIFamily? = nil) {
        self.url = url
        self.title = title
        self.family = family
        _player = State(initialValue: AVPlayer(url: url))
    }

    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }
    private var readable: Color { family?.readableTint ?? Color(.systemGray) }
    private var progress: Double {
        duration > 0 ? min(1, max(0, current / duration)) : 0
    }
    private var remainingText: String {
        let remain = max(0, duration - current)
        let total = Int(remain.rounded())
        return "-\(total / 60):\(String(format: "%02d", total % 60))"
    }

    var body: some View {
        HStack(spacing: 12) {
            Button { toggle() } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(family?.onTint ?? Color.white)
                    .frame(width: 46, height: 46)
                    .background {
                        Circle().fill(LinearGradient(
                            colors: [primary, secondary],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                        Circle().fill(LinearGradient(
                            colors: [Color.white.opacity(0.32), Color.clear],
                            startPoint: .top, endPoint: .center))
                    }
                    .overlay {
                        Circle().strokeBorder(Color.white.opacity(0.50), lineWidth: 0.8)
                    }
                    .shadow(color: primary.opacity(0.35), radius: 7, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "暂停语音" : "播放语音")

            VStack(alignment: .leading, spacing: 4) {
                if !title.isEmpty {
                    Text(title)
                        .font(.app(.subheadline, weight: .semibold))
                        .lineLimit(1)
                }
                waveform
            }
            Text(duration > 0 ? remainingText : "--:--")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LiquidGlass.solidMuted,
                    in: RoundedRectangle(cornerRadius: AppLayout.previewRadius,
                                         style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous)
                .strokeBorder(LiquidGlass.edge, lineWidth: 0.7)
        }
        .onAppear(perform: start)
        .onDisappear(perform: stop)
    }

    private var waveform: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 2.5) {
                ForEach(0..<32, id: \.self) { i in
                    let fraction = Double(i) / 32
                    Capsule()
                        .fill(fraction <= progress ? readable
                              : Color.secondary.opacity(0.35))
                        .frame(width: max(2, (geo.size.width - 31 * 2.5) / 32),
                               height: 6 + 22 * abs(sin(Double(i) * 1.7 + 0.6)))
                }
            }
            .frame(height: 34, alignment: .center)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                guard duration > 0, geo.size.width > 0 else { return }
                let fraction = min(1, max(0, value.location.x / geo.size.width))
                let target = fraction * duration
                current = target
                player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                            toleranceBefore: .zero, toleranceAfter: .zero)
            })
        }
        .frame(height: 34)
        .accessibilityLabel("语音进度")
    }

    private func start() {
        guard timeObserver == nil else { return }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main) { time in
            current = time.seconds
            if let d = player.currentItem?.duration, d.isNumeric, d.seconds > 0 {
                duration = d.seconds
                if time.seconds >= d.seconds - 0.15, player.rate == 0, playing {
                    playing = false
                }
            }
        }
    }

    private func stop() {
        player.pause()
        playing = false
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
    }

    private func toggle() {
        if playing {
            player.pause()
            playing = false
        } else {
            if duration > 0, current >= duration - 0.2 {
                player.seek(to: .zero)
                current = 0
            }
            player.play()
            playing = true
        }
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
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .frame(height: placeholderHeight)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .task(id: "\(url.absoluteString)|\(Int(maxPixel))") {
            if let hit = RemoteImageCache.shared.cachedImage(for: url, maxPixel: maxPixel) {
                image = hit
                return
            }
            image = await RemoteImageCache.shared.image(for: url, maxPixel: maxPixel)
        }
    }
}

struct MediaRow: View {
    let url: URL
    var family: AIFamily? = nil
    @State private var showFullImage = false
    @State private var showFullVideo = false
    private var ext: String { url.pathExtension.lowercased() }

    var body: some View {
        Group {
            if ["png", "jpg", "jpeg", "webp", "gif", "bmp", "heic", "avif"].contains(ext) {
                DownsampledRemoteImage(url: url, maxPixel: 780, placeholderHeight: 140)
                .frame(maxWidth: .infinity, maxHeight: 300, alignment: .center)
                .background(LiquidGlass.solidMuted)
                .clipShape(RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    FileSizeChip(url: url, family: family).padding(8)
                }
                .onTapGesture { showFullImage = true }
                .fullScreenCover(isPresented: $showFullImage) {
                    ZoomableImageView(url: url, family: family) { showFullImage = false }
                }
            } else if ["mp4", "mov", "m4v", "webm"].contains(ext) {
                // 自制液态玻璃播放器：上方无控制，只留底部一条控制条；
                // 右下角全屏钮在控制条上方不遮挡（点画面暂停/播放）
                ZStack(alignment: .bottomTrailing) {
                    LiquidGlassVideoPlayer(url: url, family: family)
                        .frame(maxWidth: .infinity)
                        .frame(height: 240)
                    Button { showFullVideo = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background { Circle().fill(Color.black.opacity(0.45)) }
                            .overlay {
                                Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
                            }
                    }
                    .padding(.trailing, 10)
                    .padding(.bottom, 64)
                    .accessibilityLabel("全屏放大查看视频")
                }
                .overlay(alignment: .topLeading) {
                    FileSizeChip(url: url, family: family).padding(8)
                }
                .fullScreenCover(isPresented: $showFullVideo) {
                    ZoomableVideoView(url: url, family: family) { showFullVideo = false }
                }
            } else if ["mp3", "wav", "m4a", "aac", "ogg", "flac"].contains(ext) {
                VStack(alignment: .leading, spacing: 6) {
                    AudioWaveformPlayer(
                        url: url,
                        title: url.lastPathComponent.isEmpty ? "语音" : url.lastPathComponent,
                        family: family)
                    FileSizeChip(url: url, family: family)
                }
            } else {
                Link(destination: url) {
                    HStack(spacing: 10) {
                        Image(systemName: ["html", "htm"].contains(ext) ? "globe" : "doc")
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(url.lastPathComponent.isEmpty ? "打开文件" : url.lastPathComponent)
                                .font(.app(.subheadline))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            FileSizeChip(url: url, family: family)
                        }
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
    var family: AIFamily? = nil
    var byteCount: Int = 0
    let onClose: () -> Void
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            ZoomableRemoteImage(url: url)
                .ignoresSafeArea()
            VStack {
                Spacer()
                HStack {
                    FileSizeChip(bytes: byteCount, url: url, family: family)
                    Spacer()
                }
                .padding(.leading, 16)
                .padding(.bottom, 20)
            }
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

/// 视频全屏查看：与对话卡同一套自制液态玻璃播放器（上方无控制、
/// 只留底部一条控制条、播放中自动收起、点画面暂停、播完重播），
/// 双指捏合放大/缩小、放大后拖动、双击放大/还原，右上角关闭，
/// 左下角直接显示文件大小
struct ZoomableVideoView: View {
    let url: URL
    var family: AIFamily? = nil
    var byteCount: Int = 0
    let onClose: () -> Void
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            LiquidGlassVideoPlayer(url: url, family: family,
                                   autoPlay: true, cornerRadius: 0)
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
                .ignoresSafeArea()
            VStack {
                Spacer()
                HStack {
                    FileSizeChip(bytes: byteCount, url: url, family: family)
                    Spacer()
                }
                .padding(.leading, 16)
                .padding(.bottom, 76)
            }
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

    private func resetZoom() {
        scale = 1
        lastScale = 1
        offset = .zero
        lastOffset = .zero
    }
}


// MARK: - 交付标题栏（气泡交付 / 全部产物 / 全屏三处统一）
// 交付名 + 交付类型一排显示得开就一排；显示不开自动两排——
// 第一排交付名完整换行不截断，第二排类型/状态/操作胶囊美观排布。
// 用 ViewThatFits 按实际可用宽度测量，不用 GeometryReader 逐帧布局。

/// 交付类型/状态胶囊（家族色渐变 + 镜面高光 + 描边，白/黑字按亮度选）
struct DeliveryCapsule: View {
    let text: String
    var systemImage: String? = nil
    var family: AIFamily? = nil
    var filled = true
    var fixed = true
    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }
    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage).font(.caption.weight(.bold))
            }
            Text(text)
                .font(.system(size: 11, weight: .bold))
                .lineLimit(fixed ? 1 : nil)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(filled ? (family?.onTint ?? Color.white) : Color.secondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background {
            if filled {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(
                        colors: [primary, secondary],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LiquidGlass.solidStrong)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(filled ? Color.clear : LiquidGlass.edge,
                              lineWidth: 0.8)
        }
        .fixedSize(horizontal: fixed, vertical: false)
    }
}

/// 交付标题栏：宽时一排（图标 + 名字 + 类型胶囊 + 操作），
/// 窄时两排（第一排名字完整，第二排类型/状态胶囊 + 操作靠右）。
struct DeliveryHeader<Actions: View>: View {
    let title: String
    let typeText: String
    var typeIcon: String = "globe"
    var metaText: String? = nil
    var family: AIFamily? = nil
    var titleFont: Font = .system(size: 16.5, weight: .bold)
    /// 气泡/产物卡内固定两排（标题一排完整、胶囊+操作流式换行一排）：
    /// 手机宽度下一排从来排不下，ViewThatFits 每批流式刷新还要把
    /// 两种排法各测量一遍。全屏宽幅才用自适应一排/两排。
    var stacked = false
    @ViewBuilder let actions: () -> Actions

    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }
    private var readable: Color { family?.readableTint ?? Color(.systemGray) }

    private var iconBadge: some View {
        Image(systemName: typeIcon)
            .font(.footnote.weight(.bold))
            .foregroundStyle(family?.onTint ?? Color.white)
            .frame(width: 30, height: 30)
            .background {
                Circle().fill(LinearGradient(
                    colors: [primary, secondary],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().fill(LinearGradient(
                    colors: [Color.white.opacity(0.32), Color.clear],
                    startPoint: .top, endPoint: .center))
            }
            .overlay { Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 0.8) }
    }

    private var titleText: some View {
        Text(title)
            .font(titleFont)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
    }

    private var capsules: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            DeliveryCapsule(text: typeText, systemImage: typeIcon, family: family)
            if let metaText, !metaText.isEmpty {
                DeliveryCapsule(text: metaText, family: family, filled: false)
            }
        }
    }

    @ViewBuilder
    var body: some View {
        if stacked {
            stackedBody
        } else {
            adaptiveBody
        }
    }

    private var stackedBody: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 8) {
                iconBadge
                titleText.frame(maxWidth: .infinity, alignment: .leading)
            }
            // 胶囊与操作各占一排、排内流式换行：375pt 窄屏上
            // 四个操作按钮一排也排不下，必须能整颗换到下一排，
            // 永不溢出气泡/截断（嵌套 Flow 会按理想宽定版不换行，
            // 所以两排拆开、操作排内部自己流式排）
            FlowLayout(spacing: 6, lineSpacing: 6) { capsules }
                .frame(maxWidth: .infinity, alignment: .leading)
            actions()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var adaptiveBody: some View {
        ViewThatFits(in: .horizontal) {
            // 一排：名字完整 + 类型胶囊 + 操作，全部放得下才用这排
            HStack(spacing: 8) {
                iconBadge
                titleText.layoutPriority(1)
                capsules
                actions()
            }
            // 两排：第一排名字完整不截断，第二排胶囊 + 操作
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    iconBadge
                    titleText.frame(maxWidth: .infinity, alignment: .leading)
                }
                FlowLayout(spacing: 6, lineSpacing: 6) { capsules }
                    .frame(maxWidth: .infinity, alignment: .leading)
                actions()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// 交付操作胶囊按钮（全屏 / 源码 / 预览 / 复制 / 关闭等，三处统一）
struct DeliveryActionButton: View {
    let title: String
    var systemImage: String? = nil
    var family: AIFamily? = nil
    var prominent = false
    let action: () -> Void
    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }
    private var readable: Color { family?.readableTint ?? Color(.systemGray) }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage).font(.caption.weight(.bold))
                }
                Text(title).font(.app(.caption, weight: .bold)).lineLimit(1)
            }
            .foregroundStyle(prominent ? (family?.onTint ?? Color.white) : readable)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background {
                if prominent {
                    Capsule().fill(LinearGradient(
                        colors: [primary, secondary],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    Capsule().fill(LinearGradient(
                        colors: [Color.white.opacity(0.30), Color.clear],
                        startPoint: .top, endPoint: .center))
                } else {
                    Capsule().fill(.regularMaterial)
                    Capsule().fill(LiquidGlass.solid)
                }
            }
            .overlay {
                Capsule().strokeBorder(
                    prominent ? Color.white.opacity(0.55) : readable.opacity(0.40),
                    lineWidth: 0.8)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - 代码块（原生卡片：交付标题栏 + HTML 内嵌预览/源码 + 等宽滚动区）

struct CodeBlockView: View {
    let lang: String
    let code: String
    let family: AIFamily?
    /// 生成中且聊天列表在跟随底部时，代码区内部跟随输出
    var autoFollow: Bool = false
    private var primary: Color { family?.readableTint ?? Color(.systemGray) }
    @State private var showFullCode = false
    @State private var showPreview = false
    @State private var showSource = false
    @State private var copied = false
    /// 标题/行数/HTML 判断增量缓存：流式每帧只算新增的一截，
    /// 不再每帧扫全文数行、扫头部正则（长交付越写越卡的来源之一）
    @State private var metrics = CodeMetricsCache()

    private var isHTML: Bool { metrics.isHTML(lang: lang, code: code) }
    /// HTML 已写完（有 </html>）才内嵌运行预览；生成中先看代码，
    /// 避免未写完的页面被反复重载闪烁、也避免烧帧率
    private var isCompleteHTML: Bool { isHTML && metrics.isCompleteHTML(code: code) }
    private var lineCount: Int { metrics.lineCount(code: code) }
    private var title: String { metrics.title(lang: lang, code: code) }

    var body: some View {
        VStack(spacing: 0) {
            DeliveryHeader(
                title: title,
                typeText: isHTML ? "HTML 网页" : "代码",
                typeIcon: isHTML ? "globe" : "chevron.left.forwardslash.chevron.right",
                metaText: "\(lang.isEmpty ? "text" : lang) · \(lineCount) 行 · \(fmtFileSize(code.utf8.count))",
                family: family, stacked: true) {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    if isCompleteHTML {
                        DeliveryActionButton(
                            title: showSource ? "预览" : "源码",
                            systemImage: showSource ? "play.fill"
                                : "chevron.left.forwardslash.chevron.right",
                            family: family) { showSource.toggle() }
                        DeliveryActionButton(
                            title: "全屏",
                            systemImage: "arrow.up.left.and.arrow.down.right",
                            family: family, prominent: true) { showPreview = true }
                            .accessibilityLabel("全屏查看可视化界面")
                    } else if isHTML {
                        DeliveryActionButton(
                            title: "全屏",
                            systemImage: "arrow.up.left.and.arrow.down.right",
                            family: family, prominent: true) { showPreview = true }
                            .accessibilityLabel("全屏查看可视化界面")
                    }
                    DeliveryActionButton(
                        title: "代码",
                        systemImage: "chevron.left.forwardslash.chevron.right",
                        family: family) { showFullCode = true }
                        .accessibilityLabel("全屏查看代码")
                    DeliveryActionButton(
                        title: copied ? "已复制" : "复制",
                        systemImage: copied ? "checkmark" : "doc.on.doc",
                        family: family) {
                        UIPasteboard.general.string = code
                        copied = true
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            // 只查有没有非空白字符：trimmingCharacters 每批刷新都
            // 把整份代码复制一遍再判空，长交付纯浪费
            if code.first(where: { !$0.isWhitespace }) == nil {
                Text("代码还没生成完，点「继续输出」接着写")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if isCompleteHTML, !showSource {
                // 气泡内 HTML 直接运行预览（延迟创建 + 复用池，见
                // DeferredWebPreview）：宿主标题栏在预览上方独立一排，
                // 预览区内部不叠加任何宿主元素，交付页顶部完整露出。
                DeferredWebPreview(html: code, family: family, height: 380)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(10)
            } else {
                // 用 UITextView 渲染代码：第一份 HTML 往往最长，
                // SwiftUI Text + fixedSize 遇到超长行/大段代码会整块空白
                // （只剩一个空对话框），UITextView 不会，第一份和第二份一样显示。
                // 跟随生成时上屏全文增量追加；不跟随的超长代码只上屏
                // 开头 16000 字预览，历史滚动不整份排版，复制/全屏仍是全文。
                CodeTextView(code: autoFollow || code.utf8.count <= 16000
                                 ? code : String(code.prefix(16000)),
                             autoFollow: autoFollow, initialFollow: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 240)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // 代码卡嵌在够实的气泡底之上，再叠一层磨砂只是把气泡
            // 渐变模糊一遍、每帧离屏重算——改实色玻璃+高光，
            // 观感一致，文字对比更高。阴影同理去掉（气泡已有投影，
            // 卡内再投一层只多一遍离屏渲染）。
            RoundedRectangle(cornerRadius: AppLayout.innerRadius, style: .continuous)
                .fill(LiquidGlass.solidStrong)
            RoundedRectangle(cornerRadius: AppLayout.innerRadius, style: .continuous)
                .fill(LinearGradient(
                    colors: [primary.opacity(0.10), Color.white.opacity(0.20),
                             Color.clear],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .clipShape(RoundedRectangle(cornerRadius: AppLayout.innerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppLayout.innerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.50),
                                            primary.opacity(0.38)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 0.9)
        }
        .fullScreenCover(isPresented: $showFullCode) {
            FullCodeView(title: title, code: code, family: family,
                         typeText: isHTML ? "HTML 网页源码" : "代码")
        }
        .fullScreenCover(isPresented: $showPreview) {
            HTMLPreviewView(title: title, html: code, family: family)
        }
    }
}

/// 代码卡指标增量缓存（引用盒，随卡片 identity 存活）：
/// 行数只数新增尾巴的换行；标题/HTML 判断只在头部变化时重算。
final class CodeMetricsCache {
    private var countedText = ""
    private var lines = 0
    private var cachedTitle: String? = nil
    private var titleHeadCount = -1
    private var cachedIsHTML: Bool? = nil
    private var cachedHTMLHead = ""
    private var completeCheckedCount = -1
    private var cachedComplete = false

    func lineCount(code: String) -> Int {
        if code.utf8.count == countedText.utf8.count {
            if code == countedText { return lines }
        }
        if !countedText.isEmpty, code.utf8.count > countedText.utf8.count,
           code.hasPrefix(countedText) {
            // 按字节取新增尾巴数换行，不逐字 count/dropFirst 全文
            lines += code.utf8.dropFirst(countedText.utf8.count)
                .lazy.filter { $0 == 10 }.count
        } else {
            lines = code.isEmpty ? 0
                : code.utf8.lazy.filter { $0 == 10 }.count + 1
        }
        countedText = code
        return lines
    }

    func title(lang: String, code: String) -> String {
        // 标题只看头部 6000 字：头部够长后标题定死，不再每帧正则
        if let cachedTitle, code.utf8.count >= 6000, titleHeadCount >= 6000 {
            return cachedTitle
        }
        if let cachedTitle, titleHeadCount == code.utf8.count { return cachedTitle }
        let value = deliveryTitle(lang: lang, code: code)
        cachedTitle = value
        titleHeadCount = code.utf8.count
        return value
    }

    func isHTML(lang: String, code: String) -> Bool {
        if let cachedIsHTML, cachedIsHTML { return true }
        if ["html", "htm"].contains(lang.lowercased()) {
            cachedIsHTML = true
            return true
        }
        // 非 HTML 以前每批刷新都把头部 1024 字 lowercased 重扫；
        // 头部没变就用缓存（流式追加只长尾巴，头部定死）
        let head = String(code.prefix(1024))
        if cachedIsHTML != nil, head == cachedHTMLHead {
            return cachedIsHTML ?? false
        }
        let lowered = head.lowercased()
        let value = lowered.contains("<html") || lowered.contains("<!doctype html")
        cachedIsHTML = value
        cachedHTMLHead = head
        return value
    }

    func isCompleteHTML(code: String) -> Bool {
        if cachedComplete { return true }
        if completeCheckedCount == code.utf8.count { return cachedComplete }
        completeCheckedCount = code.utf8.count
        // </html> 在尾部：只扫最后一段，不全文搜索
        cachedComplete = code.suffix(4096)
            .range(of: "</html>", options: .caseInsensitive) != nil
        return cachedComplete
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
    var fontSize: CGFloat = 13
    var textColor: UIColor = .label
    var textInsets: UIEdgeInsets = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
    var lineHeightMultiple: CGFloat = 1
    var showsScrollIndicator: Bool = true

    private var textAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = lineHeightMultiple
        return [
            .font: UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: textColor,
            .paragraphStyle: paragraph
        ]
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        /// 是否贴着代码底部跟随（只由主人自己的滚动改变，
        /// 程序滚到底部不算主人表态）
        var followBottom: Bool
        /// 当前已上屏的代码：流式只往尾部追加新增的一截，
        /// 不整份重设 text、不整份重排版
        var currentCode = ""
        var lastFollowScrollAt = Date.distantPast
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
        view.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        view.textColor = textColor
        view.backgroundColor = .clear
        view.textContainerInset = textInsets
        view.textContainer.lineFragmentPadding = 0
        view.alwaysBounceVertical = true
        view.showsVerticalScrollIndicator = showsScrollIndicator
        view.delegate = context.coordinator
        // 长代码懒排版：只排看得见的部分，不整份 ensureLayout
        view.layoutManager.allowsNonContiguousLayout = true
        view.attributedText = NSAttributedString(string: code, attributes: textAttributes)
        context.coordinator.currentCode = code
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let old = context.coordinator.currentCode
        // 先比字节数：旧版 old != code 每批全文比较再 hasPrefix 扫一遍
        guard old.utf8.count != code.utf8.count || old != code else { return }
        // 先记下更新前的状态：贴底跟随还是停在主人看的位置
        let shouldFollow = autoFollow && context.coordinator.followBottom
        let offset = view.contentOffset
        if !old.isEmpty, code.utf8.count > old.utf8.count, code.hasPrefix(old) {
            // 流式增量：只追加新到的一截。以前每 80ms 整份重设 text
            // 再 ensureLayout 全文，长代码越写越卡、帧率直接崩。
            // 尾巴按字节切，不逐字 count/dropFirst 全文。
            let suffix = String(decoding: code.utf8.dropFirst(old.utf8.count),
                                as: UTF8.self)
            view.textStorage.append(NSAttributedString(
                string: suffix,
                attributes: textAttributes))
        } else {
            view.attributedText = NSAttributedString(string: code, attributes: textAttributes)
            if !shouldFollow {
                // 自由查看：保留主人正在看的位置，内容变长不拽走
                view.contentOffset = offset
            }
        }
        context.coordinator.currentCode = code
        if shouldFollow {
            // 跟随输出滚到最新一行，但节流到 90ms 一次：
            // scrollRangeToVisible 会强制排版尾部，每批（40ms）
            // 都滚是长代码流式掉帧项；下一批自然补滚到最新
            let now = Date()
            if now.timeIntervalSince(context.coordinator.lastFollowScrollAt) > 0.09 {
                context.coordinator.lastFollowScrollAt = now
                let length = (code as NSString).length
                if length > 0 {
                    view.scrollRangeToVisible(NSRange(location: length - 1, length: 1))
                }
            }
        }
    }
}

struct FullCodeView: View {
    let title: String
    let code: String
    var family: AIFamily? = nil
    var typeText: String = "代码"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            DeliveryHeader(
                title: title, typeText: typeText,
                typeIcon: "chevron.left.forwardslash.chevron.right",
                metaText: fmtFileSize(code.utf8.count),
                family: family,
                titleFont: .system(size: 16.5, weight: .bold)) {
                DeliveryActionButton(title: "关闭", systemImage: "xmark",
                                     family: family) { dismiss() }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background { DeliveryTitleBarBackground(family: family) }
            .overlay(alignment: .bottom) {
                Rectangle().fill(LiquidGlass.edge).frame(height: 0.5)
            }
            CodeTextView(code: code)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(.systemBackground))
    }
}

/// 交付标题栏下滑遮罩底：regularMaterial 磨砂 + 够实底色 + 家族色氛围
/// + 镜面高光 + 柔和投影。内容从栏下滚过被挡住，标题字高对比可读，
/// 不透明到看不清字、也不透到与内容重叠。
struct DeliveryTitleBarBackground: View {
    var family: AIFamily? = nil
    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            Rectangle().fill(LiquidGlass.solid)
            if let family {
                LinearGradient(
                    colors: [family.primary.opacity(0.18),
                             family.secondary.opacity(0.07),
                             Color.clear],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            LinearGradient(
                colors: [Color.white.opacity(0.28), Color.clear],
                startPoint: .top, endPoint: .center)
        }
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }
}

struct HTMLPreviewView: View {
    let title: String
    var html: String = ""
    /// 网页链接产物全屏直接加载地址（与 html 二选一）
    var url: URL? = nil
    var family: AIFamily? = nil
    var typeText: String = "HTML 网页"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // 标题栏独立一排（窄时自动两排）、网页在标题栏下面开始：
        // 宿主标题栏/导航栏绝不叠加覆盖 WKWebView，交付页自带
        // fixed 顶栏/HUD 完整露出。网页区只忽略底部安全区（贴底），
        // 顶部不忽略——标题栏占的高度就是网页的起点。
        VStack(spacing: 0) {
            DeliveryHeader(
                title: title, typeText: typeText, typeIcon: "globe",
                metaText: html.isEmpty ? nil : fmtFileSize(html.utf8.count),
                family: family,
                titleFont: .system(size: 16.5, weight: .bold)) {
                DeliveryActionButton(title: "关闭", systemImage: "xmark",
                                     family: family, prominent: true) { dismiss() }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background { DeliveryTitleBarBackground(family: family) }
            .overlay(alignment: .bottom) {
                Rectangle().fill(LiquidGlass.edge).frame(height: 0.5)
            }
            ZStack(alignment: .bottomLeading) {
                WebView(html: html, url: url)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if html.isEmpty, let url {
                    FileSizeChip(url: url, family: family)
                        .padding(12)
                }
            }
        }
        // 不忽略底部安全区：网页区止于 Home 指示条上方，交付页
        // fixed 底栏/100vh 画布底部完整露出、不被指示条压住；
        // 安全区由系统底色填充。以前 ignoresSafeArea(.bottom)
        // 让网页伸到物理底边，底部内容被指示条遮挡看着像截断。
        .background(Color(.systemBackground))
    }
}

/// 卡片/气泡内嵌网页预览：延迟创建 + 离屏释放。
/// 快速滑动时卡片一闪而过不创建 WKWebView（创建网页进程是最贵的
/// 掉帧源之一）；停稳约 220ms 才创建，滑出屏幕立即释放回池子。
/// 占位与预览同高，创建前后不跳版式。
/// 内嵌预览可滚动、可捏合放大、可操作（2027-01-01 主人反馈
/// 「HTML 显示直接不完整」）：以前关了网页自身滚动，长页面/
/// 100vh 画布在 340pt 预览框里底部被截死、看不到也滑不动。
/// 现在预览框就是网页视口：fixed 顶栏贴框顶完整露出，长内容
/// 在框内滚动到底，捏合可放大。代价是手指落在预览上时先滚
/// 网页而不是外层列表——从标题栏/卡片边缘仍可滑列表，全屏
/// 打开则是完整视口。
/// 内嵌网页预览并发预算：列表里同时活着的 WKWebView 最多 3 个。
/// 旧版每张停稳的卡都建一个网页进程，产物页滑过几张 HTML 卡
/// 就有四五个网页同时合成/跑动画，滚动必掉帧。超额的先显示
/// 占位（点一下强制打开并顶掉最旧的一个），滑走立即释放名额。
final class WebPreviewBudget: @unchecked Sendable {
    static let shared = WebPreviewBudget()
    private let lock = NSLock()
    private var holders: [UUID] = []
    private let limit = 3
    func acquire(_ id: UUID, force: Bool = false) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if holders.contains(id) { return true }
        if holders.count >= limit {
            guard force else { return false }
            holders.removeFirst()
        }
        holders.append(id)
        return true
    }
    func release(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        holders.removeAll { $0 == id }
    }
}

struct DeferredWebPreview: View {
    var html: String = ""
    var url: URL? = nil
    var family: AIFamily? = nil
    var height: CGFloat = 340
    /// 聊天网页交付卡按线上 `.deliver-frame` 贴边：白底、16pt 圆角、
    /// 不额外描边；产物页旧样式仍使用磨砂卡片底和玻璃边。
    var cardChrome: Bool = true
    @State private var active = false
    @State private var budgetID = UUID()
    @State private var waitingBudget = false

    var body: some View {
        // 占位与网页同框居中：旧版 ZStack 左上对齐，占位图标贴在
        // 左上角、框宽靠内容撑，看着就是没居中/歪的
        ZStack(alignment: .center) {
            if cardChrome {
                RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous)
                    .fill(LiquidGlass.solidStrong)
                RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous)
                    .fill(LinearGradient(
                        colors: [(family?.primary ?? Color.clear).opacity(0.18),
                                 (family?.secondary ?? Color.clear).opacity(0.07),
                                 Color.clear],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous)
                    .fill(Color.white)
            }
            if active {
                WebView(html: html, url: url, scrollEnabled: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "globe")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(family?.readableTint ?? Color.secondary)
                    if waitingBudget {
                        Text("点开预览")
                            .font(.app(.footnote, weight: .semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .onTapGesture {
                    if WebPreviewBudget.shared.acquire(budgetID, force: true) {
                        waitingBudget = false
                        withAnimation(.easeOut(duration: 0.25)) { active = true }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous))
        .overlay {
            if cardChrome {
                RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous)
                    .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
            }
        }
        .task {
            // 停稳才创建：滑动中任务被取消，网页进程不白建；
            // 且要拿到并发名额（最多 3 个活网页），超额等点开
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            if WebPreviewBudget.shared.acquire(budgetID) {
                withAnimation(.easeOut(duration: 0.25)) { active = true }
            } else {
                waitingBudget = true
            }
        }
        .onDisappear {
            active = false
            waitingBudget = false
            WebPreviewBudget.shared.release(budgetID)
        }
    }
}

/// WKWebView 复用池：网页进程创建昂贵，卡片/气泡预览反复建/毁是
/// 滚动掉帧大头。释放回池（停加载、清内容、藏起来防旧页闪现），
/// 下次预览直接复用；池子最多留 3 个，超了真释放。
enum WebViewPool {
    private static var idle: [WKWebView] = []

    static func acquire() -> WKWebView {
        if let view = idle.popLast() {
            view.alpha = 0   // 新页加载完再淡入，不闪上一份交付
            return view
        }
        return WebView.makeConfiguredWebView()
    }

    static func release(_ view: WKWebView) {
        view.stopLoading()
        view.navigationDelegate = nil
        view.removeFromSuperview()
        view.alpha = 0
        view.loadHTMLString(
            "<html><head><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"></head><body></body></html>",
            baseURL: nil)
        if idle.count < 3 {
            idle.append(view)
        }
    }
}

struct WebView: UIViewRepresentable {
    var html: String = ""
    /// 网页链接产物直接加载这个地址（与 html 二选一，url 优先）
    var url: URL? = nil
    /// 网页自身滚动+捏合：气泡/产物卡内嵌与全屏都开启，保证三处
    /// HTML 完整可达（长页面框内滚到底、fixed 栏不截断）。
    var scrollEnabled: Bool = true

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        var scrollEnabled = true
        private var pendingHTML: String? = nil
        private var pendingURL: URL? = nil
        private var pendingKey = ""
        private var loadedKey: String? = nil
        private var boundsSize: CGSize = .zero
        private var loadedSize: CGSize = .zero
        private var lastResizeSize: CGSize = .zero
        private var loadWorkItem: DispatchWorkItem? = nil

        /// 内容指纹：字节数 + 头尾各 64 字。判重不逐字比整份 HTML
        /// （updateUIView 每批刷新都调用，全文比较是代码层浪费）。
        private static func contentKey(html: String, url: URL?) -> String {
            if let url { return "url:\(url.absoluteString)" }
            return "html:\(html.utf8.count)|\(html.prefix(64))|\(html.suffix(64))"
        }

        /// 记录待加载内容。尺寸稳定才加载（2027-01-01 修复
        /// 「HTML 显示不完整」）：以前 bounds 一超过 40pt 就加载，
        /// 全屏转场/列表进场动画中途的中间尺寸（比如高度还在
        /// 长）就把页面定版了，交付页按当时 innerWidth/innerHeight
        /// 一次性定画布/棋盘，之后只补发 resize、不听 resize 的
        /// 页面就一直裁着。现在等 bounds 停稳 120ms 才真正加载，
        /// 页面第一次排版就是最终视口尺寸。
        func requestLoad(html: String, url: URL?) {
            let key = Self.contentKey(html: html, url: url)
            if key == pendingKey || key == loadedKey {
                // 内容没变：不重载、不重置稳定计时，动画/操作不打断。
                // 但若还没加载且计时被尺寸变化取消过，补安排一次。
                if loadedKey == nil, loadWorkItem == nil { scheduleLoad() }
                return
            }
            pendingHTML = html
            pendingURL = url
            pendingKey = key
            scheduleLoad()
        }

        func boundsChanged(_ size: CGSize) {
            let changed = abs(size.width - boundsSize.width) > 0.5
                || abs(size.height - boundsSize.height) > 0.5
            boundsSize = size
            guard changed else { return }
            if loadedKey == nil {
                // 还没加载：尺寸还在变就推迟，停稳了才加载
                scheduleLoad()
                return
            }
            // 已加载后尺寸大变：先通知页面 resize 重新适配
            if abs(size.width - lastResizeSize.width) > 24
                || abs(size.height - lastResizeSize.height) > 24 {
                lastResizeSize = size
                dispatchResize()
            }
            // 停稳后若视口与加载时差了四成以上（旋转/展开），
            // 只靠 resize 救不回按窗口一次性定版的画布，按新
            // 尺寸重载一次；小变化不重载，不丢页面状态。
            scheduleSettledReloadCheck()
        }

        private func scheduleLoad() {
            loadWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.loadWorkItem = nil
                self?.tryLoad()
            }
            loadWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: item)
        }

        private func scheduleSettledReloadCheck() {
            loadWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.loadWorkItem = nil
                guard self.loadedSize.width > 40, self.loadedSize.height > 40,
                      self.boundsSize.width > 40, self.boundsSize.height > 40
                else { return }
                let widthRatio = self.boundsSize.width / self.loadedSize.width
                let heightRatio = self.boundsSize.height / self.loadedSize.height
                if widthRatio < 0.6 || widthRatio > 1.4
                    || heightRatio < 0.6 || heightRatio > 1.4 {
                    self.loadedKey = nil
                    self.tryLoad()
                } else {
                    self.dispatchResize()
                }
            }
            loadWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
        }

        private func tryLoad() {
            guard let webView,
                  boundsSize.width > 40, boundsSize.height > 40 else { return }
            if let pendingURL {
                if loadedKey == pendingKey { return }
                loadedKey = pendingKey
                loadedSize = boundsSize
                lastResizeSize = boundsSize
                webView.load(URLRequest(url: pendingURL))
                return
            }
            guard let pendingHTML, loadedKey != pendingKey else { return }
            loadedKey = pendingKey
            loadedSize = boundsSize
            lastResizeSize = boundsSize
            webView.loadHTMLString(WebView.zoomableHTML(pendingHTML), baseURL: nil)
        }

        func cancelPendingLoad() {
            loadWorkItem?.cancel()
            loadWorkItem = nil
        }

        func dispatchResize() {
            webView?.evaluateJavaScript(
                "window.dispatchEvent(new Event('resize'));",
                completionHandler: nil)
        }

        private func reveal(_ webView: WKWebView) {
            WebView.applyZoomScales(webView, scrollEnabled: scrollEnabled)
            WebView.zeroInsets(webView)
            if webView.alpha < 1 {
                UIView.animate(withDuration: 0.25) { webView.alpha = 1 }
            }
        }

        /// 首帧已提交就露出：以前等 didFinish 才淡入，重页面/长
        /// 页面加载没完之前整块空白，看着像显示不完整。
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            reveal(webView)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // 页面加载后 WKWebView 会按 viewport 重置缩放范围，再放开一次，
            // 保证双指捏合能放大/缩小（不影响页面动画和操作）
            reveal(webView)
            dispatchResize()
        }

        /// 加载失败也必须露出（错误页/已渲染部分），绝不因为
        /// 复用池的 alpha=0 一直空白。
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!,
                     withError error: Error) {
            reveal(webView)
        }

        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            reveal(webView)
        }
    }

    /// 容器视图：WKWebView 铺满容器，容器真实尺寸变化时回调协调器。
    /// 宿主标题栏在容器之外（VStack 独立一排），容器内部没有任何
    /// 宿主元素叠加，网页顶部不会被宿主遮挡。
    final class ContainerView: UIView {
        var onLayout: ((CGSize) -> Void)?
        weak var webView: WKWebView?
        override func layoutSubviews() {
            super.layoutSubviews()
            webView?.frame = bounds
            onLayout?(bounds.size)
        }
        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            if let webView { WebView.zeroInsets(webView) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// 容器没有固有尺寸：明确按 SwiftUI 给的提案尺寸填满。
    /// 以前靠默认行为，ZStack/VStack 里提案不明确时容器可能
    /// 拿到偏小尺寸，网页视口跟着变小、内容被裁。
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ContainerView,
                      context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 320,
               height: proposal.height ?? 340)
    }

    static func applyZoomScales(_ view: WKWebView, scrollEnabled: Bool) {
        view.scrollView.minimumZoomScale = 0.5
        view.scrollView.maximumZoomScale = 5
        view.scrollView.bouncesZoom = true
        view.scrollView.pinchGestureRecognizer?.isEnabled = scrollEnabled
    }

    /// 网页内部零内边距：顶部空间由外层标题栏留足，系统安全区不再
    /// 叠加进网页（contentInsetAdjustmentBehavior=.never + inset 清零），
    /// 交付页 fixed 顶栏贴着预览区顶部完整露出，不被双重内边距顶掉。
    static func zeroInsets(_ view: WKWebView) {
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.contentInset = .zero
        view.scrollView.scrollIndicatorInsets = .zero
        view.scrollView.automaticallyAdjustsScrollIndicatorInsets = false
    }

    /// 交付 HTML 常带 maximum-scale=1 / user-scalable=no 锁缩放，
    /// 加载前把 viewport 改写成允许缩放并带 viewport-fit=cover
    /// （页面用 env(safe-area-inset-*) 时拿到真实值，fixed 底栏
    /// 不被 Home 指示条挡）；没有 viewport 就补一个。
    /// 只动 viewport 这一行，不碰页面其余内容/动画/脚本。
    static func zoomableHTML(_ html: String) -> String {
        // 保留页面自己声明的 width/initial-scale（固定 375 宽的
        // 交付页靠它整体缩放适配，强改 device-width 会让它按
        // 更宽的视口排版、右侧溢出被裁——「显示不完整」来源
        // 之一）；只去掉锁缩放项，补 viewport-fit=cover 与
        // 放开捏合。与注入脚本同一口径。
        let pattern = "<meta[^>]*name\\s*=\\s*[\'\"]viewport[\'\"][^>]*>"
        if let range = html.range(of: pattern,
                                  options: [.regularExpression, .caseInsensitive]) {
            let tag = String(html[range])
            var parts: [String] = []
            if let contentRange = tag.range(
                of: "content\\s*=\\s*[\'\"]([^\'\"]*)[\'\"]",
                options: [.regularExpression, .caseInsensitive]) {
                let content = String(tag[contentRange])
                if let firstQuote = content.firstIndex(where: { $0 == "\"" || $0 == "'" }),
                   let lastQuote = content.lastIndex(where: { $0 == "\"" || $0 == "'" }),
                   firstQuote < lastQuote {
                    let value = content[content.index(after: firstQuote)..<lastQuote]
                    parts = value.split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { part in
                            !part.isEmpty
                                && !part.lowercased().hasPrefix("maximum-scale")
                                && !part.lowercased().hasPrefix("minimum-scale")
                                && !part.lowercased().hasPrefix("user-scalable")
                                && !part.lowercased().hasPrefix("viewport-fit")
                        }
                }
            }
            if parts.isEmpty { parts = ["width=device-width", "initial-scale=1"] }
            parts.append("viewport-fit=cover")
            parts.append("maximum-scale=5")
            parts.append("user-scalable=yes")
            let meta = "<meta name=\"viewport\" content=\"\(parts.joined(separator: ", "))\">"
            return html.replacingCharacters(in: range, with: meta)
        }
        let meta = "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1, viewport-fit=cover, maximum-scale=5, user-scalable=yes\">"
        if let head = html.range(of: "<head[^>]*>",
                                 options: [.regularExpression, .caseInsensitive]) {
            return html.replacingCharacters(in: head, with: String(html[head]) + meta)
        }
        return meta + html
    }

    static func makeConfiguredWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        // 文档一开始就兜底 viewport（脚本动态改 viewport 锁缩放、
        // 或没写 viewport 时）：放开捏合 + viewport-fit=cover，
        // 并在 load 后补发一次 resize，让按窗口尺寸初始化的
        // 画布/HUD 以真实尺寸排版。只动 viewport 与 resize 事件，
        // 不注入其他逻辑，不设消息通道，交付页与 App 仍隔离。
        let script = WKUserScript(source: """
            (function(){function fix(){var m=document.querySelector('meta[name="viewport"]');if(!m){m=document.createElement('meta');m.name='viewport';(document.head||document.documentElement).appendChild(m);}var c=(m.getAttribute('content')||'width=device-width, initial-scale=1').split(',').map(function(s){return s.trim();}).filter(function(s){return s&&!/^(maximum-scale|minimum-scale|user-scalable|viewport-fit)/i.test(s);});c.push('viewport-fit=cover');c.push('maximum-scale=5');c.push('user-scalable=yes');m.setAttribute('content',c.join(', '));}fix();document.addEventListener('DOMContentLoaded',fix);window.addEventListener('load',function(){fix();requestAnimationFrame(function(){window.dispatchEvent(new Event('resize'));});});})();
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.allowsBackForwardNavigationGestures = true
        view.backgroundColor = .systemBackground
        view.isOpaque = true
        zeroInsets(view)
        return view
    }

    func makeUIView(context: Context) -> ContainerView {
        let container = ContainerView()
        container.backgroundColor = .systemBackground
        let view = WebViewPool.acquire()
        container.webView = view
        container.addSubview(view)
        view.frame = container.bounds
        view.navigationDelegate = context.coordinator
        context.coordinator.webView = view
        context.coordinator.scrollEnabled = scrollEnabled
        container.onLayout = { [weak coordinator = context.coordinator] size in
            coordinator?.boundsChanged(size)
        }
        applyScrollState(view)
        context.coordinator.requestLoad(html: html, url: url)
        return container
    }

    func updateUIView(_ container: ContainerView, context: Context) {
        guard let view = container.webView else { return }
        context.coordinator.scrollEnabled = scrollEnabled
        applyScrollState(view)
        // 内容没变不重载（协调器内判重），动画/操作不被刷新打断
        context.coordinator.requestLoad(html: html, url: url)
    }

    static func dismantleUIView(_ container: ContainerView, coordinator: Coordinator) {
        coordinator.cancelPendingLoad()
        container.onLayout = nil
        if let view = container.webView {
            WebViewPool.release(view)
        }
        container.webView = nil
        coordinator.webView = nil
    }

    private func applyScrollState(_ view: WKWebView) {
        view.scrollView.isScrollEnabled = scrollEnabled
        view.scrollView.panGestureRecognizer.isEnabled = scrollEnabled
        Self.applyZoomScales(view, scrollEnabled: scrollEnabled)
        Self.zeroInsets(view)
    }
}

// MARK: - 历史对话（原生 List：左滑删除、长按菜单、搜索）

struct HistoryView: View {
    @EnvironmentObject private var store: ChatStore
    /// 关闭抽屉（草图 .drawer，不再是系统半全屏 sheet）
    let onClose: () -> Void
    @State private var search = ""
    /// 草图 convSheet：长按/三点先弹底部操作窗，叠在抽屉上
    @State private var actionConv: Conversation?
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
        GeometryReader { geo in
            ZStack {
                // scrim 点按关抽屉；操作窗/确认框打开时先关最上层
                SketchScrim {
                    if actionConv != nil || renaming != nil {
                        actionConv = nil
                        renaming = nil
                    } else if deleting != nil {
                        deleting = nil
                    } else {
                        onClose()
                    }
                }
                // 草图 .drawer：左侧全高小窗，宽 min(330, 86%)，
                // 右侧玻璃描边 + 投影，从左边滑入（不是半全屏）
                drawerPanel
                    .frame(width: min(330, geo.size.width * 0.86))
                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                           alignment: .leading)
                    .transition(.move(edge: .leading))
                // 草图 convSheet：全宽底部操作窗叠在抽屉上，
                // 重命名在同一张底窗里切换表单，抽屉不收起
                if let conv = actionConv {
                    convActionSheet(conv)
                        .zIndex(2)
                }
                // 草图 .confirm：居中玻璃卡叠在抽屉上确认删除，
                // 取消/删除后回到历史列表，抽屉不收起
                if deleting != nil {
                    LiquidGlassDialog(
                        family: store.selectedFamily,
                        title: "删除对话",
                        message: "「\(deleting?.title ?? "")」删掉后会进回收站，可以在后台恢复。",
                        showsContent: false,
                        onDismiss: { deleting = nil },
                        content: { EmptyView() },
                        actions: {
                            HStack(spacing: 11) {
                                LiquidGlassDialogButton(
                                    title: "取消",
                                    family: store.selectedFamily) {
                                    deleting = nil
                                }
                                LiquidGlassDialogButton(
                                    title: "删除", kind: .destructive,
                                    family: store.selectedFamily) {
                                    if let conv = deleting {
                                        store.deleteConversation(conv)
                                    }
                                    deleting = nil
                                }
                            }
                        })
                    .zIndex(3)
                }
            }
        }
        .ignoresSafeArea(.container)
        .tint(store.selectedFamily.readableTint)
        .animation(.spring(response: 0.38, dampingFraction: 0.88),
                   value: actionConv?.id)
        .animation(.spring(response: 0.35, dampingFraction: 0.85),
                   value: renaming?.id)
        .animation(.spring(response: 0.35, dampingFraction: 0.85),
                   value: deleting?.id)
    }

    private var drawerPanel: some View {
        VStack(spacing: 0) {
            // drawer-head：标题 + 渐变「＋ 新对话」胶囊
            HStack(spacing: 10) {
                Text("历史对话")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Button {
                    store.newConversation()
                    onClose()
                } label: {
                    Text("＋ 新对话")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(store.selectedFamily.onTint)
                        .padding(.horizontal, 16)
                        .frame(height: 40)
                        .background {
                            Capsule().fill(LinearGradient(
                                colors: [store.selectedFamily.primary,
                                         store.selectedFamily.secondary],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing))
                            Capsule().fill(LinearGradient(
                                colors: [Color.white.opacity(0.30), Color.clear],
                                startPoint: .top, endPoint: .center))
                        }
                        .overlay {
                            Capsule().strokeBorder(Color.white.opacity(0.45),
                                                   lineWidth: 0.8)
                        }
                        .shadow(color: store.selectedFamily.primary.opacity(0.35),
                                radius: 8, y: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("新对话")
            }
            .padding(.horizontal, 16)
            .padding(.top, 56)
            .padding(.bottom, 12)
            ModelSearchField(text: $search, family: store.selectedFamily,
                             prompt: "搜索对话")
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            if filtered.isEmpty {
                SketchEmptyState(
                    title: search.isEmpty ? "暂无对话" : "没有找到对话",
                    systemImage: "bubble.left.and.bubble.right",
                    message: search.isEmpty ? "点右上角开始一段新对话" : "换个关键词试试",
                    family: store.selectedFamily)
                    .padding(.horizontal, 16)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filtered) { conv in
                            row(conv)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .frame(maxHeight: .infinity)
        .background {
            Rectangle().fill(.regularMaterial)
            Rectangle().fill(LiquidGlass.solid)
            LinearGradient(
                colors: [store.selectedFamily.primary.opacity(0.20),
                         store.selectedFamily.secondary.opacity(0.08),
                         Color.clear],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [store.selectedFamily.primary.opacity(0.18), Color.clear],
                center: .topLeading, startRadius: 0, endRadius: 340)
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(LiquidGlass.edge).frame(width: 0.8)
        }
        .shadow(color: Color.black.opacity(0.38), radius: 30, x: 12)
    }

    /// 草图 convSheet 底部操作窗：标题 + 重命名/删除两行玻璃钮；
    /// 点重命名在同一张底窗里换成输入框 + 保存（草图同款）
    private func convActionSheet(_ conv: Conversation) -> some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(LinearGradient(
                    stops: [
                        .init(color: store.selectedFamily.primary.opacity(0.72), location: 0),
                        .init(color: store.selectedFamily.primary, location: 0.34),
                        .init(color: store.selectedFamily.secondary, location: 0.66),
                        .init(color: store.selectedFamily.secondary.opacity(0.72), location: 1),
                    ],
                    startPoint: .leading, endPoint: .trailing))
                .overlay {
                    Capsule().fill(LinearGradient(
                        colors: [Color.white.opacity(0.38), Color.clear],
                        startPoint: .top, endPoint: .bottom))
                }
                .frame(width: 58, height: 6)
                .padding(.top, 13)
                .padding(.bottom, 8)
            VStack(alignment: .leading, spacing: 10) {
                if renaming?.id == conv.id {
                    Text("重命名对话")
                        .font(.app(.headline, weight: .bold))
                        .foregroundStyle(.primary)
                        .padding(.top, 6)
                    TextField("对话名称", text: $renameText)
                        .font(.app(.body))
                        .focused($renameFocused)
                        .submitLabel(.done)
                        .onSubmit { saveRename() }
                        .padding(.horizontal, 14)
                        .frame(height: 50)
                        .background(LiquidGlass.solidMuted,
                                    in: RoundedRectangle(cornerRadius: 15,
                                                         style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
                        }
                    Button { saveRename() } label: {
                        Text("保存")
                            .font(.app(.body, weight: .bold))
                            .foregroundStyle(store.selectedFamily.onTint)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [store.selectedFamily.primary,
                                                 store.selectedFamily.secondary],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing))
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [Color.white.opacity(0.30), Color.clear],
                                        startPoint: .top, endPoint: .center))
                            }
                    }
                    .buttonStyle(.plain)
                    .onAppear { renameFocused = true }
                } else {
                    Text(conv.title)
                        .font(.app(.headline, weight: .bold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                        .padding(.bottom, 6)
                    convActionRow(title: "重命名", systemImage: "pencil",
                                  destructive: false) {
                        renameText = conv.title
                        renaming = conv
                    }
                    convActionRow(title: "删除对话", systemImage: "trash",
                                  destructive: true) {
                        actionConv = nil
                        deleting = conv
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .frame(maxWidth: .infinity)
        .background {
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: 30, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: 30,
                style: .continuous)
            shape.fill(.regularMaterial)
            shape.fill(LiquidGlass.solid)
            shape.fill(RadialGradient(
                colors: [store.selectedFamily.primary.opacity(0.32), Color.clear],
                center: .top, startRadius: 0, endRadius: 320))
        }
        .overlay {
            UnevenRoundedRectangle(
                topLeadingRadius: 30, bottomLeadingRadius: 0,
                bottomTrailingRadius: 0, topTrailingRadius: 30,
                style: .continuous)
                .strokeBorder(LiquidGlass.edge, lineWidth: 0.9)
        }
        .clipShape(UnevenRoundedRectangle(
            topLeadingRadius: 30, bottomLeadingRadius: 0,
            bottomTrailingRadius: 0, topTrailingRadius: 30,
            style: .continuous))
        .shadow(color: Color.black.opacity(0.42), radius: 34, y: -14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .transition(.move(edge: .bottom))
    }

    private func convActionRow(title: String, systemImage: String,
                               destructive: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                Text(title)
                    .font(.app(.body, weight: .bold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(destructive ? Color.red : Color.primary)
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(LiquidGlass.solidStrong)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
            }
            .contentShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func saveRename() {
        if let conv = renaming { store.renameConversation(conv, title: renameText) }
        renaming = nil
        actionConv = nil
    }

    private func row(_ conv: Conversation) -> some View {
        // 点三点或长按弹 convSheet 底部操作窗（草图同款），
        // 不用系统 Menu/contextMenu；抽屉全程不收起
        HStack(spacing: 4) {
            HStack(spacing: 11) {
                // 标题标注固定为命名/第一句回复那家，不跟最后一句或当前选中走
                MessageFamilyAvatar(family: conv.labelFamily, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(conv.title)
                        .font(.system(size: 15.5, weight: .semibold))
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
            .contentShape(Rectangle())
            .gesture(
                LongPressGesture(minimumDuration: 0.52, maximumDistance: 12)
                    .onEnded { _ in actionConv = conv }
                    .exclusively(before: TapGesture().onEnded {
                        store.selectConversation(conv)
                        onClose()
                    }))
            .accessibilityLabel(conv.title)
            .accessibilityAction(named: "重命名或删除") { actionConv = conv }
            Button {
                actionConv = conv
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("更多操作")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .background {
            // 草图 .conv：扁平行 radius18，仅当前对话渐变底
            if conv.id == store.currentConversation?.id {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(
                        colors: [(conv.labelFamily?.primary ?? store.selectedFamily.primary).opacity(0.30),
                                 (conv.labelFamily?.secondary ?? store.selectedFamily.secondary).opacity(0.08)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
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


// MARK: - 选模型华丽液态玻璃组件（单 API / 多 API / 长按直达三处统一）
// 英雄卡（头像光圈 + 家族色极光 + 镜面高光）+ 玻璃搜索胶囊 +
// 模型玻璃卡（选中渐变光圈 + 打钩徽标 + 倍率胶囊）+ 思考强度胶囊。
// 真原生 SwiftUI，LazyVStack + Equatable 行，弹窗动画不卡；
// 不用老旧原生 List/Form 观感，功能与原来一致。

/// 倍率徽标（草图定版配色）：低倍率绿、1 倍以上橙、2 倍以上
/// 红警告；查不到如实显示「倍率 未知」灰徽章，绝不编造。
/// compact 用于顶栏胶囊/设置行，大号用于选模型列表
struct RatioBadge: View {
    let ratio: Double?
    var family: AIFamily? = nil
    var compact = false

    private var gradient: [Color] {
        guard let ratio, ratio > 0 else {
            return [Color(.systemGray), Color(.systemGray2)]
        }
        if ratio >= 2 {
            return [Color(red: 0xE1 / 255, green: 0x1D / 255, blue: 0x48 / 255),
                    Color(red: 0xFB / 255, green: 0x71 / 255, blue: 0x85 / 255)]
        }
        if ratio >= 1 {
            return [Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x06 / 255),
                    Color(red: 0xF5 / 255, green: 0x9E / 255, blue: 0x0B / 255)]
        }
        return [Color(red: 0x05 / 255, green: 0x96 / 255, blue: 0x69 / 255),
                Color(red: 0x34 / 255, green: 0xD3 / 255, blue: 0x99 / 255)]
    }

    var body: some View {
        Group {
            if compact {
                // 草图 .mc-ratio：10.5px padding 2.5/8 radius999
                Text(ratio.map { "倍率 \(ProviderConfig.ratioText($0))" } ?? "倍率 未知")
                    .font(.system(size: 10.5, weight: .heavy))
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background {
                        Capsule().fill(LinearGradient(
                            colors: gradient, startPoint: .topLeading,
                            endPoint: .bottomTrailing))
                    }
                    .shadow(color: Color.black.opacity(0.30), radius: 6, y: 3)
            } else {
                // 草图 .ratio-badge：min-width64 padding6/10 radius14，
                // 上行「倍率」10px、下行数值 17.5px
                VStack(spacing: 0) {
                    Text("倍率")
                        .font(.system(size: 10, weight: .bold))
                        .opacity(0.88)
                    Text(ratio.map { ProviderConfig.ratioText($0) } ?? "未知")
                        .font(.system(size: 17.5, weight: .bold))
                        .lineLimit(1)
                }
                .frame(minWidth: 64)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(
                            colors: gradient, startPoint: .topLeading,
                            endPoint: .bottomTrailing))
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color.white.opacity(0.28), Color.clear],
                            startPoint: .top, endPoint: .center))
                }
                .shadow(color: Color.black.opacity(0.25), radius: 10, y: 4)
            }
        }
        .foregroundStyle(.white)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(ratio.map {
            "倍率 \(ProviderConfig.ratioText($0))" + ($0 >= 2 ? "，高倍率，额度消耗翻倍" : "")
        } ?? "倍率未知")
    }
}

struct ModelSearchField: View {
    @Binding var text: String
    var family: AIFamily? = nil
    var prompt: String = "搜索模型"
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .font(.system(size: 15))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(.regularMaterial)
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(LiquidGlass.solidMuted)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    focused ? (family?.readableTint ?? Color.accentColor).opacity(0.75)
                            : LiquidGlass.edge,
                    lineWidth: focused ? 1.4 : 0.8)
        }
    }
}

/// 模型玻璃卡行：图标光球 + 模型名完整显示（- 显示为 .）+
/// 默认/当前徽标 + 倍率胶囊 + 选中打钩光圈。Equatable 跳过无关重绘。
struct ModelRowCard: View, Equatable {
    static func == (a: ModelRowCard, b: ModelRowCard) -> Bool {
        a.model == b.model && a.selected == b.selected
            && a.family == b.family && a.ratio == b.ratio
            && a.selectedBadge == b.selectedBadge
    }
    let model: String
    let selected: Bool
    var family: AIFamily? = nil
    var ratio: Double? = nil
    var selectedBadge: String = "默认"
    let action: () -> Void

    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }
    private var readable: Color { family?.readableTint ?? Color(.systemGray) }

    var body: some View {
        // 草图 .model-opt：padding15/16 radius19 gap12 margin-bottom10，
        // 左模型名17.5+副行12.5，右 ratio-badge + check-fab28
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    ModelNameView(model: model, family: family, fontSize: 17.5)
                    if let ratio, ratio >= 2 {
                        Text("高倍率，额度消耗翻倍")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(Color(red: 0xFB/255, green: 0x71/255,
                                                   blue: 0x85/255))
                    } else if selected {
                        Text(selectedBadge)
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(readable)
                    } else {
                        Text(model)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                RatioBadge(ratio: ratio, family: family)
                ZStack {
                    Circle().fill(LinearGradient(
                        colors: [primary, secondary],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(family?.onTint ?? Color.white)
                }
                .frame(width: 28, height: 28)
                .opacity(selected ? 1 : 0)
                .scaleEffect(selected ? 1 : 0.5)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background {
                let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
                shape.fill(.regularMaterial)
                shape.fill(LiquidGlass.solidStrong)
                if selected {
                    shape.fill(LinearGradient(
                        colors: [primary.opacity(0.42),
                                 secondary.opacity(0.12)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                shape.fill(LinearGradient(
                    colors: [Color.white.opacity(selected ? 0.32 : 0.20), Color.clear],
                    startPoint: .top, endPoint: .center))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
            }
            .contentShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(prettyModelText(model))\(selected ? "，已选为\(selectedBadge)" : "")")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// 思考强度胶囊组（替代老旧分段控件）：选中胶囊家族色渐变 + 镜面
/// 高光，切换时选中底以 matchedGeometry 滑动（只动 transform/opacity）。
/// 不支持拦截由调用方在 onSelect 里处理：拒绝时 selection 不变、
/// 胶囊自动弹回原档，调用方弹液态玻璃提示。
struct ThinkingEffortCapsules: View {
    let selection: ThinkingEffort?
    var family: AIFamily? = nil
    let onSelect: (ThinkingEffort?) -> Void

    private var options: [(label: String, value: ThinkingEffort?)] {
        [("默认", nil)] + ThinkingEffort.allCases.map { ($0.label, Optional($0)) }
    }

    var body: some View {
        // 草图思考强度 = .seg（玻璃槽 padding4 gap4 radius16，
        // 选中渐变块 h40 radius12 font14.5）
        SketchSeg(options: options.map(\.label),
                  selectedIndex: options.firstIndex { $0.value == selection } ?? 0,
                  family: family ?? .claude) { index in
            onSelect(options[index].value)
        }
    }
}

/// 玻璃卡片容器（选模型/每家 API 编辑的分区统一华丽玻璃）
struct GlassCard<Content: View>: View {
    var family: AIFamily? = nil
    var cornerRadius: CGFloat = 22
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: cornerRadius,
                                             style: .continuous)
                shape.fill(.regularMaterial)
                shape.fill(LiquidGlass.solidStrong)
                if let family {
                    shape.fill(LinearGradient(
                        colors: [family.primary.opacity(0.16),
                                 family.secondary.opacity(0.06),
                                 Color.clear],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                shape.fill(LinearGradient(
                    colors: [Color.white.opacity(0.28), Color.clear],
                    startPoint: .top, endPoint: .center))
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.60),
                                     (family?.readableTint ?? LiquidGlass.edge).opacity(0.45),
                                     LiquidGlass.edge],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.9)
            }
            .shadow(color: (family?.primary ?? Color.black).opacity(0.15),
                    radius: 11, y: 5)
    }
}

/// 玻璃输入框（接口地址/密钥等，替代 Form 老旧行观感）
struct GlassTextField: View {
    let prompt: String
    @Binding var text: String
    var family: AIFamily? = nil
    var secure = false
    var keyboard: UIKeyboardType = .default
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if secure {
                SecureField(prompt, text: $text)
            } else {
                TextField(prompt, text: $text)
                    .keyboardType(keyboard)
            }
        }
        .font(.system(size: 15.5))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .focused($focused)
        .padding(.horizontal, 15)
        .frame(minHeight: 50)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(.regularMaterial)
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(LiquidGlass.solid)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    focused ? (family?.readableTint ?? Color.accentColor).opacity(0.75)
                            : LiquidGlass.edge,
                    lineWidth: focused ? 1.4 : 0.8)
        }
    }
}

// MARK: - 选模型（华丽液态玻璃：英雄卡 + 搜索胶囊 + 模型玻璃卡）

struct ModelPickerView: View {
    @EnvironmentObject private var store: ChatStore
    /// 关闭底部玻璃窗（草图 .sheet，非系统半全屏）
    let onClose: () -> Void
    @State private var search = ""
    @State private var detecting = false
    @State private var detectError = ""
    @State private var toast = ""
    @State private var toastTask: Task<Void, Never>?
    @State private var effortSelection: ThinkingEffort? = nil
    /// 倍率实时查询状态：打开选模型就向中转站查询（经后台，不耗额度）
    @State private var ratioUpdatedAt: Date? = nil
    @State private var ratioQueryFailed = false
    /// 过滤结果缓存：搜索词/模型列表变化时才重算，不在每次重绘全表扫
    @State private var filteredModels: [String] = []

    private var family: AIFamily { store.selectedFamily }

    /// 全部模型（去重保序；当前选中的哪怕不在已读列表里也立即显示）
    private var allModels: [String] {
        var seen = Set<String>()
        var all: [String] = []
        if !store.currentModel.isEmpty {
            all.append(store.currentModel)
            seen.insert(store.currentModel)
        }
        for model in store.currentModels where seen.insert(model).inserted {
            all.append(model)
        }
        return all
    }

    private func refreshFiltered() {
        let all = allModels
        filteredModels = search.isEmpty
            ? all
            : all.filter { modelMatchesSearch($0, query: search) }
    }

    /// 倍率查询状态条：查询中/已更新时间/未知/高倍率警告 + 刷新倍率
    private var ratioStatusBar: some View {
        let current = store.currentConfig.currentRatio
        return HStack(spacing: 8) {
            Circle()
                .fill(detecting ? Color.orange
                      : ratioQueryFailed ? Color.red : Color.green)
                .frame(width: 9, height: 9)
                .shadow(color: (detecting ? Color.orange : Color.green).opacity(0.7),
                        radius: 4)
            Text(ratioStatusText(current: current))
                .font(.app(.footnote, weight: .semibold))
                .foregroundStyle(current.map { $0 >= 2 } == true ? Color.red : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { detect() } label: {
                Text(detecting ? "查询中…" : "刷新倍率")
                    .font(.app(.footnote, weight: .bold))
                    .foregroundStyle(family.onTint)
                    .padding(.horizontal, 13)
                    .frame(height: 33)
                    .background {
                        Capsule().fill(LinearGradient(
                            colors: [family.primary, family.secondary],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
            }
            .buttonStyle(.plain)
            .disabled(detecting || !store.currentConfig.isConfigured)
            .opacity(detecting || !store.currentConfig.isConfigured ? 0.5 : 1)
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 9)
        .background {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            shape.fill(.regularMaterial)
            shape.fill(LiquidGlass.solid)
            shape.fill(LinearGradient(
                colors: [family.primary.opacity(0.14), Color.clear],
                startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
        }
    }

    private func ratioStatusText(current: Double?) -> String {
        if detecting { return "正在向中转站查询倍率…" }
        if !store.currentConfig.isConfigured { return "倍率 未查询 · 先填好接口地址和密钥" }
        if ratioQueryFailed { return "倍率 未知 · 查询失败，点刷新倍率重试" }
        if let current, current >= 2 {
            return "当前模型高倍率 \(ProviderConfig.ratioText(current)) · 额度消耗翻倍"
        }
        if let ratioUpdatedAt {
            let f = DateFormatter()
            f.dateFormat = "HH:mm:ss"
            return "倍率已更新 \(f.string(from: ratioUpdatedAt)) · 中转站实时"
        }
        return "倍率 · 中转站实时"
    }

    var body: some View {
        // 草图 modelSheet 骨架：sheet-head（头像+外号+原名+选模型版本）
        // → 倍率状态条 → 搜索 → 模型列表 → 思考强度，底部玻璃窗内滚动
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 13) {
                    FamilyAvatar(family: family, size: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text(family.nickname)
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(.primary)
                            Text(family.originalName)
                                .font(.app(.subheadline))
                                .foregroundStyle(.secondary)
                        }
                        Text("选模型版本")
                            .font(.app(.subheadline))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    RatioBadge(ratio: store.currentConfig.currentRatio,
                               family: family)
                }
                .padding(.top, 8)
                ratioStatusBar
                ModelSearchField(text: $search, family: family)
                if !detectError.isEmpty, !filteredModels.isEmpty {
                    Label(detectError, systemImage: "exclamationmark.triangle.fill")
                        .font(.app(.footnote, weight: .semibold))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                if filteredModels.isEmpty {
                    emptyState
                } else {
                    ForEach(filteredModels, id: \.self) { model in
                        ModelRowCard(
                            model: model,
                            selected: model == store.currentModel,
                            family: family,
                            ratio: store.currentConfig.ratio(for: model),
                            selectedBadge: "当前") {
                            store.selectModel(model)
                            onClose()
                        }
                        .equatable()
                    }
                }
                thinkingCard
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .bottom) {
            if !toast.isEmpty {
                LiquidGlassToast(text: toast, family: family)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toast)
        .tint(family.readableTint)
        .onAppear {
            effortSelection = store.currentThinkingEffort
            refreshFiltered()
            // 打开选模型就实时查询模型列表 + 倍率（不耗对话额度），
            // 避免倍率变了主人不知情；已选模型不被覆盖
            if store.currentConfig.isConfigured {
                detect()
            }
        }
        .onChange(of: search) { _, _ in refreshFiltered() }
        .onChange(of: store.currentModels) { _, _ in refreshFiltered() }
        .onChange(of: store.currentModel) { _, _ in refreshFiltered() }
    }

    /// 思考强度玻璃卡（当前这家单独保存同步；默认 = 不指定、模型自己定。
    /// 已实证不支持的模型选低/中/高直接拦截：胶囊弹回原档 + 页内
    /// 液态玻璃悬浮提示，不静默不生效、不假装生效）
    private var thinkingCard: some View {
        GlassCard(family: family, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "brain.head.profile")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(family.readableTint)
                    Text("思考强度")
                        .font(.app(.subheadline, weight: .bold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    DeliveryCapsule(
                        text: effortSelection?.label ?? "默认",
                        systemImage: "sparkles", family: family)
                }
                ThinkingEffortCapsules(selection: effortSelection, family: family) { newValue in
                    if store.setThinkingEffort(newValue) {
                        effortSelection = newValue
                    } else {
                        effortSelection = store.currentThinkingEffort
                        showLocalToast("当前模型不支持调整思考强度")
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        GlassCard(family: family, cornerRadius: 24) {
            VStack(spacing: 12) {
                Image(systemName: detecting ? "antenna.radiowaves.left.and.right" : "cpu")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(family.readableTint)
                Text(search.isEmpty ? "暂无模型" : "没有找到模型")
                    .font(.app(.headline, weight: .bold))
                    .foregroundStyle(.primary)
                Text(!search.isEmpty
                     ? "换个关键词试试"
                     : (store.currentConfig.isConfigured
                        ? (detecting ? "正在读取模型列表…" : "点右上角刷新，重新读取模型列表")
                        : "先在设置里填好接口地址和密钥"))
                    .font(.app(.subheadline))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if detecting {
                    ProgressView()
                } else if store.currentConfig.isConfigured, search.isEmpty {
                    LiquidGlassPrimaryButton(title: "读取模型",
                                             systemImage: "arrow.clockwise",
                                             family: family) { detect() }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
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
            let detectFamily: AIFamily? = store.mode == .multi ? store.selectedFamily : nil
            if let cfg = await store.detectModels(family: detectFamily,
                                                  config: store.currentConfig, silent: true) {
                // 只合并列表与倍率，保留此刻的选择（读取期间刚选的模型不被旧快照覆盖）
                store.applyDetectedModels(family: detectFamily, detected: cfg)
                ratioUpdatedAt = Date()
                ratioQueryFailed = cfg.ratios?.isEmpty != false
                    && cfg.currentRatio == nil
            } else {
                ratioQueryFailed = true
                detectError = store.lastDetectError.isEmpty
                    ? "读取失败，点右上角重试" : store.lastDetectError
            }
            detecting = false
            refreshFiltered()
        }
    }
}

// MARK: - 设置（原生 insetGrouped List）

struct SettingsView: View {
    @EnvironmentObject private var store: ChatStore
    /// 返回聊天页（草图 .page 右侧滑入全屏页，非半全屏 sheet）
    let onClose: () -> Void
    @AppStorage("appearanceMode") private var appearanceMode = "system"

    // 草图 settingsPage：page-head 返回钮+居中标题 + 玻璃卡片分组，
    // 不用 insetGrouped List/系统导航标题/半全屏 sheet
    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground(family: store.selectedFamily)
                VStack(spacing: 0) {
                    // NavigationStack 已让出状态栏安全区，这里只留
                    // 小间距；旧版再加 52 顶部空白翻倍（主人截图）
                    SketchPageHeader(title: "设置",
                                     family: store.selectedFamily,
                                     topPadding: 8,
                                     onBack: onClose)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            accountCard
                            modeCard
                            appearanceCard
                            providersCard
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 34)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(store.selectedFamily.readableTint)
    }

    private func card<Content: View>(_ title: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        // 草图 .set-card：radius22 padding16，h3 16px margin-bottom12
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.primary)
                .padding(.bottom, 12)
            VStack(alignment: .leading, spacing: 0) { content() }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            shape.fill(.regularMaterial)
            shape.fill(LinearGradient(
                colors: [store.selectedFamily.primary.opacity(0.14),
                         LiquidGlass.solid.opacity(0.55)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.fill(LinearGradient(
                colors: [Color.white.opacity(0.28), Color.clear],
                startPoint: .top, endPoint: .center))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
        }
        .shadow(color: Color.black.opacity(0.10), radius: 12, y: 5)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.app(.body)).foregroundStyle(.primary)
            Spacer(minLength: 0)
            Text(value).font(.app(.subheadline)).foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 10)
    }

    private var accountCard: some View {
        card("账号云同步") {
            if store.isLoggedIn {
                infoRow("账号", store.username)
                if !store.syncStatus.isEmpty { infoRow("同步", store.syncStatus) }
                infoRow("我的数据",
                        "\(store.visibleConversations.count) 段对话 · \(store.messageCount) 条消息 · \(store.artifactCount) 个产物")
                Button {
                    Task { await store.syncNow() }
                } label: {
                    HStack(spacing: 8) {
                        if store.isSyncing { ProgressView().controlSize(.small) }
                        Text(store.isSyncing ? "同步中…" : "立即同步")
                            .font(.app(.body, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.isSyncing)
                Button("退出登录", role: .destructive) { store.logout() }
                    .font(.app(.body))
                    .padding(.vertical, 10)
            } else {
                if !store.syncStatus.isEmpty {
                    Label(store.syncStatus, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.app(.subheadline))
                        .padding(.vertical, 10)
                }
                NavigationLink {
                    AccountView()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "person.crop.circle")
                        Text("登录 / 注册").font(.app(.body, weight: .semibold))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var modeCard: some View {
        card("模式") {
            SketchSeg(options: ["单 API", "多 API"],
                      selectedIndex: store.mode == .single ? 0 : 1,
                      family: store.selectedFamily) { index in
                store.setMode(index == 0 ? .single : .multi)
            }
            .padding(.vertical, 10)
            Text(store.mode == .single
                 ? "单 API：一个中转站，实时读取模型列表切换。"
                 : "多 API：八家各填各的，聊天页顶部切换。")
                .font(.app(.footnote)).foregroundStyle(.secondary)
                .padding(.bottom, 10)
        }
    }

    private var appearanceCard: some View {
        card("外观") {
            SketchSeg(options: ["跟随系统", "浅色", "深色"],
                      selectedIndex: appearanceMode == "light" ? 1
                          : appearanceMode == "dark" ? 2 : 0,
                      family: store.selectedFamily) { index in
                appearanceMode = ["system", "light", "dark"][index]
            }
            .padding(.vertical, 10)
        }
    }

    private var providersCard: some View {
        card(store.mode == .single ? "中转站" : "八家 AI") {
            if store.mode == .single {
                NavigationLink {
                    ProviderEditView(family: nil)
                } label: {
                    providerRow(family: nil, config: store.single)
                }
                .buttonStyle(.plain)
            } else {
                ForEach(AIFamily.allCases) { family in
                    NavigationLink {
                        ProviderEditView(family: family)
                    } label: {
                        providerRow(family: family,
                                    config: store.providers[family] ?? ProviderConfig())
                    }
                    .buttonStyle(.plain)
                    if family != AIFamily.allCases.last {
                        Divider().opacity(0.4).padding(.leading, 48)
                    }
                }
            }
        }
    }

    private func providerRow(family: AIFamily?, config: ProviderConfig) -> some View {
        HStack(spacing: 12) {
            if let family {
                FamilyAvatar(family: family, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(family.nickname)
                            .font(.app(.body, weight: .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(family.originalName)
                            .font(.app(.caption2))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    if config.model.isEmpty {
                        Text("未选模型")
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                    } else {
                        ModelNameView(model: config.model, family: family,
                                      fontSize: 12, flat: true, compact: true)
                    }
                }
            } else {
                Image(systemName: "server.rack")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("中转站").font(.app(.body, weight: .medium))
                    if config.model.isEmpty {
                        Text("未选模型")
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                    } else {
                        ModelNameView(model: config.model,
                                      family: AIFamily.matching(modelID: config.model),
                                      fontSize: 12, flat: true, compact: true)
                    }
                }
            }
            Spacer(minLength: 0)
            if config.isConfigured {
                RatioBadge(ratio: config.currentRatio, family: family, compact: true)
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
    /// 长按 AI 直接弹出的底部玻璃窗形态（草图 apiSheet）；
    /// 从设置页推入时为 false，走 page-head 返回
    var isSheet = false
    /// 底部玻璃窗关闭回调（保存成功后关窗）；推入形态用 dismiss 返回
    var onClose: () -> Void = {}

    @State private var baseUrl = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var thinkingEffort: ThinkingEffort? = nil
    @State private var models: [String] = []
    @State private var ratios: [String: Double]? = nil
    @State private var storedRatio: Double? = nil
    private var currentRatio: Double? {
        if let r = ratios?[model], r > 0 { return r }
        return storedRatio
    }
    @State private var status = ""
    @State private var busy = false
    @State private var saveError = ""
    @State private var loaded = false
    @State private var toast = ""
    @State private var toastTask: Task<Void, Never>?

    /// 草稿里这个模型是否已实证不支持调整思考强度
    private var draftThinkingUnsupported: Bool {
        draftConfig().isThinkingUnsupported(model: model)
    }

    private var title: String { family.map { "\($0.nickname) API" } ?? "中转站" }
    private var savedConfig: ProviderConfig {
        family.map { store.providers[$0] ?? ProviderConfig() } ?? store.single
    }

    private var glassFamily: AIFamily { family ?? store.selectedFamily }

    var body: some View {
        ZStack {
            // 底部玻璃窗内由窗体玻璃面打底；设置页推入时用氛围底
            if !isSheet {
                AmbientBackground(family: glassFamily)
            }
            VStack(spacing: 0) {
                if !isSheet {
                    SketchPageHeader(title: title, family: glassFamily,
                                     onBack: { dismiss() })
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        // 草图 apiSheet sheet-head：头像+外号+原名+API 设置
                        HStack(spacing: 13) {
                            FamilyAvatar(family: glassFamily, size: 56)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 7) {
                                    Text(family?.nickname ?? "中转站")
                                        .font(.system(size: 21, weight: .bold))
                                        .foregroundStyle(.primary)
                                    if let family {
                                        Text(family.originalName)
                                            .font(.app(.subheadline))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text("API 设置")
                                    .font(.app(.subheadline))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            RatioBadge(ratio: currentRatio, family: glassFamily)
                        }
                        .padding(.top, 8)
                        interfaceCard
                        modelCard
                        thinkingCard
                        saveButton
                    }
                    .padding(.horizontal, isSheet ? 20 : 16)
                    .padding(.top, isSheet ? 0 : 16)
                    .padding(.bottom, 30)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear(perform: loadOnce)
            if !saveError.isEmpty {
                LiquidGlassDialog(
                    family: glassFamily,
                    title: "保存失败",
                    message: saveError,
                    systemImage: "exclamationmark.triangle.fill",
                    iconTint: .red,
                    showsContent: false,
                    onDismiss: { saveError = "" },
                    content: { EmptyView() },
                    actions: {
                        LiquidGlassDialogButton(title: "好", kind: .primary,
                                                family: glassFamily) {
                            saveError = ""
                        }
                    })
                .zIndex(1)
            }
            if !toast.isEmpty {
                VStack {
                    Spacer()
                    LiquidGlassToast(text: toast, family: glassFamily)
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
        .tint(glassFamily.readableTint)
    }

    private func sectionTitle(_ text: String, systemImage: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(glassFamily.readableTint)
            Text(text)
                .font(.app(.subheadline, weight: .bold))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
    }

    private var interfaceCard: some View {
        GlassCard(family: glassFamily) {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("接口", systemImage: "link")
                GlassTextField(prompt: "接口地址，如 https://…/v1",
                               text: $baseUrl, family: glassFamily,
                               keyboard: .URL)
                GlassTextField(
                    prompt: savedConfig.apiKey.isEmpty ? "API 密钥" : "已保存，留空不改",
                    text: $apiKey, family: glassFamily, secure: true)
            }
        }
    }

    private var modelCard: some View {
        GlassCard(family: glassFamily) {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("模型", systemImage: "cpu")
                Button { detect() } label: {
                    HStack(spacing: 8) {
                        if busy {
                            ProgressView().controlSize(.small)
                            Text("校验中…")
                        } else {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                            Text("检测模型")
                        }
                    }
                    .font(.app(.body, weight: .bold))
                    .foregroundStyle(glassFamily.onTint)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(
                                colors: [glassFamily.primary, glassFamily.secondary],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(
                                colors: [Color.white.opacity(0.30), Color.clear],
                                startPoint: .top, endPoint: .center))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.55), lineWidth: 0.9)
                    }
                    .shadow(color: glassFamily.primary.opacity(0.32), radius: 9, y: 4)
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy || baseUrl.isEmpty)
                .opacity(busy || baseUrl.isEmpty ? 0.50 : 1)

                if !status.isEmpty {
                    Label(status, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.app(.subheadline, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !models.isEmpty {
                    NavigationLink {
                        ModelChoiceList(models: models, selected: $model,
                                        family: glassFamily,
                                        ratios: ratios,
                                        storedRatio: storedRatio,
                                        headerTopPadding: isSheet ? 8 : 52)
                    } label: {
                        defaultModelRow(showChevron: true)
                    }
                    .buttonStyle(.plain)
                } else if !model.isEmpty {
                    defaultModelRow(showChevron: false)
                }
                HStack(spacing: 8) {
                    Text("自动读取倍率")
                        .font(.app(.subheadline, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    RatioBadge(ratio: currentRatio, family: glassFamily)
                }
            }
        }
    }

    private func defaultModelRow(showChevron: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(
                        colors: [glassFamily.primary, glassFamily.secondary],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 40, height: 40)
                Image(systemName: "sparkles")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(glassFamily.onTint)
            }
            .overlay { Circle().strokeBorder(Color.white.opacity(0.60), lineWidth: 0.9) }
            .shadow(color: glassFamily.primary.opacity(0.35), radius: 7, y: 3)
            VStack(alignment: .leading, spacing: 4) {
                Text("默认模型")
                    .font(.app(.footnote, weight: .semibold))
                    .foregroundStyle(.secondary)
                if model.isEmpty {
                    Text("未选")
                        .font(.app(.body, weight: .bold))
                        .foregroundStyle(.primary)
                } else {
                    ModelNameView(model: model, family: glassFamily, fontSize: 16)
                }
            }
            Spacer(minLength: 0)
            if !model.isEmpty {
                DeliveryCapsule(text: "默认", systemImage: "checkmark",
                                family: glassFamily)
            }
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.secondary.opacity(0.65))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            shape.fill(.regularMaterial)
            shape.fill(LiquidGlass.solid)
            shape.fill(LinearGradient(
                colors: [glassFamily.primary.opacity(0.16), Color.clear],
                startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(glassFamily.readableTint.opacity(0.45), lineWidth: 0.9)
        }
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var thinkingCard: some View {
        GlassCard(family: glassFamily) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "brain.head.profile")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(glassFamily.readableTint)
                    Text("思考强度")
                        .font(.app(.subheadline, weight: .bold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    DeliveryCapsule(text: thinkingEffort?.label ?? "默认",
                                    systemImage: "sparkles", family: glassFamily)
                }
                ThinkingEffortCapsules(selection: thinkingEffort,
                                       family: glassFamily) { newValue in
                    // 已实证不支持的模型选低/中/高直接拦截提示，
                    // 胶囊弹回原档，不保存假生效的强度
                    if newValue != nil, draftThinkingUnsupported {
                        showLocalToast("当前模型不支持调整思考强度")
                    } else {
                        thinkingEffort = newValue
                    }
                }
            }
        }
    }

    private var saveButton: some View {
        Button { save() } label: {
            HStack(spacing: 8) {
                if busy {
                    ProgressView().controlSize(.small)
                    Text("校验中…")
                } else {
                    Image(systemName: "checkmark.circle.fill")
                    Text("保存")
                }
            }
            .font(.app(.body, weight: .bold))
            .foregroundStyle(glassFamily.onTint)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(
                        colors: [glassFamily.primary, glassFamily.secondary],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color.white.opacity(0.32), Color.clear],
                        startPoint: .top, endPoint: .center))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.60), lineWidth: 0.9)
            }
            .shadow(color: glassFamily.primary.opacity(0.36), radius: 11, y: 5)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(busy || baseUrl.isEmpty)
        .opacity(busy || baseUrl.isEmpty ? 0.50 : 1)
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
        ratios = cfg.ratios
        storedRatio = cfg.currentRatio
        // 密钥不回填明文，留空表示不改
    }

    private func draftConfig() -> ProviderConfig {
        var cfg = savedConfig
        cfg.baseUrl = baseUrl.trimmingCharacters(in: .whitespaces)
        if !apiKey.isEmpty { cfg.apiKey = apiKey }
        cfg.model = model
        cfg.thinkingEffort = thinkingEffort
        cfg.models = models
        cfg.ratios = ratios
        cfg.ratio = currentRatio
        return cfg
    }

    private func detect() {
        busy = true
        status = ""
        let modelAtStart = model
        Task { @MainActor in
            if let cfg = await store.detectModels(family: family, config: draftConfig()) {
                models = cfg.models
                ratios = cfg.ratios
                storedRatio = cfg.currentRatio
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
                if isSheet { onClose() } else { dismiss() }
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
    var family: AIFamily? = nil
    var ratios: [String: Double]? = nil
    var storedRatio: Double? = nil
    var headerTopPadding: CGFloat = 52
    private func ratio(for model: String) -> Double? {
        if let r = ratios?[model], r > 0 { return r }
        return model == selected ? storedRatio : nil
    }
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var filteredModels: [String] = []

    private var glassFamily: AIFamily { family ?? .claude }

    private var dedupedModels: [String] {
        var seen = Set<String>()
        return models.filter { seen.insert($0).inserted }
    }

    private func refreshFiltered() {
        let all = dedupedModels
        filteredModels = search.isEmpty
            ? all
            : all.filter { modelMatchesSearch($0, query: search) }
    }

    var body: some View {
        ZStack {
            AmbientBackground(family: glassFamily)
            VStack(spacing: 0) {
                SketchPageHeader(title: "选择默认模型", family: glassFamily,
                                 topPadding: headerTopPadding,
                                 onBack: { dismiss() })
                ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 13) {
                        FamilyAvatar(family: glassFamily, size: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(glassFamily.nickname)
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(.primary)
                            Text("选模型版本")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        RatioBadge(ratio: ratio(for: selected),
                                   family: glassFamily)
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    ModelSearchField(text: $search, family: glassFamily)
                    if filteredModels.isEmpty {
                        GlassCard(family: glassFamily, cornerRadius: 24) {
                            VStack(spacing: 10) {
                                Image(systemName: "cpu")
                                    .font(.system(size: 32, weight: .semibold))
                                    .foregroundStyle(glassFamily.readableTint)
                                Text("没有找到模型")
                                    .font(.app(.headline, weight: .bold))
                                    .foregroundStyle(.primary)
                                Text("换个关键词试试")
                                    .font(.app(.subheadline))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        }
                    } else {
                        ForEach(filteredModels, id: \.self) { model in
                            ModelRowCard(
                                model: model,
                                selected: model == selected,
                                family: glassFamily,
                                ratio: ratio(for: model),
                                selectedBadge: "默认") {
                                selected = model
                                dismiss()
                            }
                            .equatable()
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .tint(glassFamily.readableTint)
        .onAppear { refreshFiltered() }
        .onChange(of: search) { _, _ in refreshFiltered() }
        .onChange(of: models) { _, _ in refreshFiltered() }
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
        ZStack {
            AmbientBackground(family: store.selectedFamily)
            VStack(spacing: 0) {
                SketchPageHeader(title: "账号云同步",
                                 family: store.selectedFamily,
                                 onBack: { dismiss() })
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        GlassCard(family: store.selectedFamily, cornerRadius: 22) {
                            SketchSeg(options: ["登录", "注册"],
                                      selectedIndex: isRegister ? 1 : 0,
                                      family: store.selectedFamily) { index in
                                isRegister = index == 1
                            }
                        }
                        GlassCard(family: store.selectedFamily, cornerRadius: 22) {
                            VStack(spacing: 12) {
                                fieldRow(ok: usernameOK) {
                                    GlassTextField(prompt: "用户名（最少2位）",
                                                   text: $username,
                                                   family: store.selectedFamily)
                                        .textContentType(.username)
                                }
                                fieldRow(ok: passwordOK) {
                                    GlassTextField(prompt: "密码（最少6位）",
                                                   text: $password,
                                                   family: store.selectedFamily,
                                                   secure: true)
                                        .textContentType(isRegister ? .newPassword : .password)
                                }
                            }
                        }
                        if !error.isEmpty {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                                .font(.app(.subheadline, weight: .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 4)
                        }
                        Button { submit() } label: {
                            HStack(spacing: 8) {
                                if busy { ProgressView().controlSize(.small) }
                                Text(busy ? (isRegister ? "注册中…" : "登录中…")
                                          : (isRegister ? "注册" : "登录"))
                            }
                            .font(.system(size: 16.5, weight: .bold))
                            .foregroundStyle(store.selectedFamily.onTint)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [store.selectedFamily.primary,
                                                 store.selectedFamily.secondary],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing))
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [Color.white.opacity(0.30), Color.clear],
                                        startPoint: .top, endPoint: .center))
                            }
                            .shadow(color: store.selectedFamily.primary.opacity(0.32),
                                    radius: 14, y: 7)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSubmit)
                        .opacity(canSubmit ? 1 : 0.45)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 34)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .tint(store.selectedFamily.readableTint)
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
    /// 返回聊天页（草图 productsPage 右侧滑入全屏页）
    let onClose: () -> Void
    /// nil = 还在后台收集；收集完（含空）才显示列表/空状态
    @State private var items: [Artifact]? = nil
    /// 类型筛选：nil = 全部
    @State private var filter: ArtifactKind? = nil
    /// 派生数据只在 items/filter 变化时算一次存起来：旧版 kindCounts
    /// 与 shown 是计算属性，body 每重绘一次（store 任何字段变化
    /// 都会触发）就全表 filter 两遍，产物越多滚动越卡。
    @State private var kindCounts: [ArtifactKind: Int] = [:]
    @State private var shown: [Artifact] = []

    private func recomputeDerived() {
        var counts: [ArtifactKind: Int] = [:]
        for item in items ?? [] { counts[item.kind, default: 0] += 1 }
        kindCounts = counts
        if let items, let filter {
            shown = items.filter { $0.kind == filter }
        } else {
            shown = items ?? []
        }
    }
    private func count(of kind: ArtifactKind?, in counts: [ArtifactKind: Int]) -> Int {
        guard let kind else { return items?.count ?? 0 }
        return counts[kind] ?? 0
    }

    var body: some View {
        ZStack {
            AmbientBackground(family: store.selectedFamily)
            VStack(spacing: 0) {
            SketchPageHeader(
                title: items.map { "全部产物 \($0.count)" } ?? "全部产物",
                family: store.selectedFamily, onBack: onClose)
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
                    SketchEmptyState(
                        title: "还没有产物",
                        systemImage: "square.stack.3d.up",
                        message: "AI 交付的代码、网页、图片、视频、音频和文件会出现在这里",
                        family: store.selectedFamily)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // 整体布局重设计（2027-01-01）：类型导航固定在
                    // 标题栏下方一整条（不再混在列表里左对齐漂移），
                    // 产物卡单列居中、统一 16 边距与卡宽，手机上
                    // 左右严格对称；大屏内容封顶 560 居中不拉散。
                    VStack(spacing: 0) {
                        typeNav
                        ScrollView {
                            LazyVStack(alignment: .center, spacing: 16) {
                                if shown.isEmpty {
                                    SketchEmptyState(
                                        title: "该类型暂无产物",
                                        systemImage: filter?.systemImage ?? "square.stack.3d.up",
                                        family: store.selectedFamily)
                                        .padding(.top, 40)
                                        .frame(maxWidth: .infinity, alignment: .center)
                                } else {
                                    ForEach(shown) { artifact in
                                        ArtifactCard(artifact: artifact)
                                            .equatable()
                                            .frame(maxWidth: .infinity, alignment: .center)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 34)
                            .frame(maxWidth: AppLayout.contentMaxWidth)
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .refreshable {
                            // 下拉先拉云端合并，再强制重新收集，看到的是最新全量
                            await store.syncNow(manual: false)
                            items = await store.artifacts(force: true)
                            recomputeDerived()
                        }
                    }
                }
            }
            }
        }
        .tint(store.selectedFamily.readableTint)
        // 打开时收集一次；对话指纹变了（新交付/同步合并/删除）自动刷新，
        // 收集在后台线程，不卡打开动画和滚动
        .task(id: store.artifactsFingerprint) {
            items = await store.artifacts()
            recomputeDerived()
            if let filter, count(of: filter, in: kindCounts) == 0 {
                self.filter = nil
                recomputeDerived()
            }
        }
        .onChange(of: filter) { _, _ in recomputeDerived() }
    }

    /// 类型筛选行（草图 filter-row：居中横排、gap 8、下边距 16，
    /// 无整条容器底；类型多时横向可拖，全部 + 有产物的类型带数量）
    private var typeNav: some View {
        let counts = kindCounts
        let present = ArtifactKind.allCases.filter { (counts[$0] ?? 0) > 0 }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                typeChip(kind: nil, counts: counts)
                ForEach(present) { kind in
                    typeChip(kind: kind, counts: counts)
                }
            }
            .padding(.horizontal, 16)
            .containerRelativeFrame(.horizontal, alignment: .center)
        }
        .padding(.top, 14)
        .padding(.bottom, 16)
    }

    private func typeChip(kind: ArtifactKind?,
                          counts: [ArtifactKind: Int]) -> some View {
        let selected = filter == kind
        let family = store.selectedFamily
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { filter = kind }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: kind?.systemImage ?? "sparkles")
                    .font(.footnote.weight(.semibold))
                Text(kind?.label ?? "全部")
                    .font(.system(size: 14, weight: .semibold))
                Text("\(count(of: kind, in: counts))")
                    .font(.app(.caption, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(
                        selected ? Color.white.opacity(0.28) : LiquidGlass.solidMuted,
                        in: Capsule())
            }
            .foregroundStyle(selected ? family.onTint : Color.primary)
            .padding(.horizontal, 15)
            .frame(height: 38)
            .background {
                if selected {
                    Capsule().fill(LinearGradient(
                        colors: [family.primary, family.secondary],
                        startPoint: .leading, endPoint: .trailing))
                    Capsule().fill(LinearGradient(
                        colors: [Color.white.opacity(0.28), Color.clear],
                        startPoint: .top, endPoint: .center))
                } else {
                    Capsule().fill(LiquidGlass.solidStrong)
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
        .accessibilityLabel("\(kind?.label ?? "全部")，\(count(of: kind, in: counts)) 个")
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
            && a.artifact.code?.utf8.count == b.artifact.code?.utf8.count
            && a.artifact.url == b.artifact.url
    }
    let artifact: Artifact
    /// 行数/字符数/日期只算一次：以前每次重绘都把整份代码切分计数
    private let cachedLineCount: Int
    private let cachedCharCount: Int
    private let cachedDateText: String

    init(artifact: Artifact) {
        self.artifact = artifact
        // 行数/字符数收集产物时已在后台算好存进 Artifact；
        // 以前每次构造卡片（列表每次重绘）都把整份代码重扫一遍
        self.cachedLineCount = artifact.cachedLineCount
        self.cachedCharCount = artifact.cachedCharCount
        // 日期文本缓存：卡片每次构造都跑 DateFormatter 是列表
        // 滚动的隐藏成本（格式化比布局还贵），同分钟直接命中
        if artifact.createdAt > 0 {
            let key = Int(artifact.createdAt / 60000)
            if let hit = Self.dateTextCache[key] {
                self.cachedDateText = hit
            } else {
                let text = Self.dateFormatter.string(
                    from: Date(timeIntervalSince1970: artifact.createdAt / 1000))
                Self.dateTextCache[key] = text
                self.cachedDateText = text
            }
        } else {
            self.cachedDateText = ""
        }
    }

    @State private var expanded = false      // 代码折叠展开
    @State private var showSource = false    // HTML 预览/源码切换
    @State private var showFull = false      // 全屏（HTML/大图/视频/代码）
    @State private var copied = false

    private var family: AIFamily? { artifact.family }
    private var accent: Color { family?.readableTint ?? Color(.systemGray) }
    private var primary: Color { family?.tint ?? Color(.systemGray) }
    private var secondary: Color { family?.secondary ?? Color(.systemGray4) }

    private static var dateTextCache: [Int: String] = [:]
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private var dateText: String { cachedDateText }

    var body: some View {
        // 卡片整体加高（草图定版）：内衬与间距加大，预览区更高
        VStack(alignment: .center, spacing: 16) {
            header
                .frame(maxWidth: .infinity, alignment: .leading)
            preview
                .frame(maxWidth: .infinity, alignment: .center)
            actions
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .center)
        .liquidGlass(family: family, cornerRadius: AppLayout.cardRadius, strong: true)
        .fullScreenCover(isPresented: $showFull) { fullscreen }
    }

    // MARK: 卡头（交付标题栏两排自适应 + 交付者）

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 与气泡/全屏同一套：宽时一排，窄时第一排标题完整、
            // 第二排类型/行数/日期胶囊，不再一排挤不开截断
            DeliveryHeader(
                title: artifact.title,
                typeText: badgeText,
                typeIcon: artifact.kind.systemImage,
                metaText: artifact.code != nil
                    ? "\(cachedLineCount) 行 · \(cachedCharCount) 字符 · \(fmtFileSize(artifact.byteCount))"
                    : nil,
                family: family,
                titleFont: .system(size: 16.5, weight: .bold),
                stacked: true) {
                if !dateText.isEmpty {
                    DeliveryCapsule(text: dateText, systemImage: "clock",
                                    family: family, filled: false)
                }
            }
            HStack(alignment: .center, spacing: 8) {
                MessageFamilyAvatar(family: family, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    // 交付者外号 + 模型美化名（固定身份，谁交付显示谁）
                    HStack(spacing: 5) {
                        Text(family?.nickname ?? "AI")
                            .font(.app(.subheadline, weight: .semibold))
                            .foregroundStyle(accent)
                        if let model = artifact.model, !model.isEmpty {
                            ModelNameView(model: model, family: family,
                                          fontSize: 12.5, flat: true, compact: true)
                        }
                    }
                    if artifact.code == nil {
                        FileSizeChip(url: artifact.url, family: family)
                    }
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
                // 卡片内 WKWebView 直接运行动画/脚本（延迟创建 + 复用池，
                // 快速滑动不白建网页进程）；关网页自身滚动让产物列表能滑，
                // 全屏打开后滚动和捏合放大都恢复。预览区上方是独立标题栏，
                // 宿主不叠加覆盖，交付页顶部完整露出。
                DeferredWebPreview(html: artifact.code ?? "", url: artifact.url,
                                   family: family, height: 460)
            }
        case .image:
            if let url = artifact.url {
                DownsampledRemoteImage(url: url, maxPixel: 1020, placeholderHeight: 240)
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(maxHeight: 420)
                .background(LiquidGlass.solidMuted)
                .clipShape(RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous)
                        .strokeBorder(LiquidGlass.edge, lineWidth: 0.8)
                }
                .onTapGesture { showFull = true }
                .accessibilityLabel("图片，点开看大图")
            }
        case .video:
            if let url = artifact.url {
                // 自制液态玻璃播放器（与对话卡/全屏同一套）
                LiquidGlassVideoPlayer(url: url, family: family)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .frame(height: 300)
            }
        case .audio:
            if let url = artifact.url {
                AudioWaveformPlayer(url: url, title: artifact.title, family: family)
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LiquidGlass.solidMuted,
                            in: RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous))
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
                .frame(height: expanded ? 420 : 180)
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
                    Text(expanded ? "收起代码" : "展开代码（\(cachedLineCount) 行）")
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
        .frame(maxWidth: .infinity, alignment: .center)
        .clipShape(RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppLayout.previewRadius, style: .continuous)
                .strokeBorder(accent.opacity(0.35), lineWidth: 0.8)
        }
    }

    // MARK: 操作

    private var actions: some View {
        // 主操作独占一整排，次操作两列等宽排布；保存图片/视频与
        // 下载功能相同，只保留一个「保存/下载」按钮（草图定版）
        VStack(spacing: 10) {
            primaryButton
                .frame(maxWidth: .infinity)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10),
                                GridItem(.flexible(), spacing: 10)],
                      spacing: 10) {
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
                    SaveDownloadButton(code: code, filename: artifact.title,
                                       family: family)
                    ShareLink(item: code) { ghostLabel("分享", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                } else if let url = artifact.url {
                    if artifact.kind != .audio {
                        SaveDownloadButton(url: url, filename: artifact.title,
                                           family: family)
                    }
                    ShareLink(item: url) { ghostLabel("分享", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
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
            // 播放走卡内波形播放器，主按钮是唯一的保存/下载
            if let url = artifact.url {
                SaveDownloadButton(url: url, filename: artifact.title,
                                   family: family, prominent: true)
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
            .frame(maxWidth: .infinity)
    }

    // MARK: 全屏（复用气泡里同一套：HTML 运行可捏合、图片大图捏合、
    // 视频全屏捏合、代码全屏全选复制）

    @ViewBuilder
    private var fullscreen: some View {
        switch artifact.kind {
        case .html:
            HTMLPreviewView(title: artifact.title,
                            html: artifact.code ?? "", url: artifact.url,
                            family: family, typeText: badgeText)
        case .image:
            if let url = artifact.url {
                ZoomableImageView(url: url, family: family,
                                  byteCount: artifact.byteCount) { showFull = false }
            }
        case .video:
            if let url = artifact.url {
                ZoomableVideoView(url: url, family: family,
                                  byteCount: artifact.byteCount) { showFull = false }
            }
        case .code:
            FullCodeView(title: artifact.title, code: artifact.code ?? "",
                         family: family, typeText: badgeText)
        case .audio, .file:
            EmptyView()
        }
    }

}
