import SwiftUI
import UIKit
import WebKit
import AVKit

// MARK: - 原生界面规范
// 按 iOS Human Interface Guidelines 重做，不套网页版：
// NavigationStack + 系统工具栏、List/Form（insetGrouped）、系统语义色（自动深/浅色）、
// Dynamic Type 字阶、SF Symbols、原生 Menu / swipeActions / contextMenu / searchable / sheet。
// 品牌只保留：八家头像与代表色（作 tint）、班马楷体（按系统字阶缩放）。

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
            .background(family.tint.opacity(0.16))
            .clipShape(Circle())
            .overlay {
                Circle().strokeBorder(family.readableTint.opacity(0.35), lineWidth: 1)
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

/// sheet 液态玻璃背景：超薄材质透出下层 + 家族色渐变 + 顶部镜面高光
struct LiquidGlassSheetBackground: View {
    let family: AIFamily
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(
                colors: [family.primary.opacity(0.22),
                         family.secondary.opacity(0.10),
                         Color.clear],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(
                colors: [Color.white.opacity(0.28), Color.clear],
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
    /// sheet 内的 List/Form：隐藏系统底色，让玻璃背景透出来
    func liquidGlassScroll() -> some View {
        self.scrollContentBackground(.hidden)
            .toolbarBackground(.hidden, for: .navigationBar)
    }
    /// sheet 内列表行：半透明玻璃行底，不再是整块不透明系统色
    func liquidGlassRow() -> some View {
        listRowBackground(Color.primary.opacity(0.05))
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
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay {
                                Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
                            }
                    }
                    Text(title)
                        .font(.app(.title3, weight: .semibold))
                        .multilineTextAlignment(.center)
                    if let message {
                        Text(message)
                            .font(.app(.subheadline))
                            .foregroundStyle(.secondary)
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
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(
                        colors: [family.primary.opacity(0.20),
                                 family.secondary.opacity(0.08),
                                 Color.clear],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color.white.opacity(0.30), Color.clear],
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
            .shadow(color: .black.opacity(0.18), radius: 24, y: 12)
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
        case .cancel: return [Color.white.opacity(0.38), Color.white.opacity(0.14)]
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
                        .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
                }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 主界面

struct ContentView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var draft = ""
    @State private var showHistory = false
    @State private var showSettings = false
    @State private var showModels = false
    @State private var toast = ""
    @State private var toastTask: Task<Void, Never>?
    @FocusState private var composerFocused: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.mode == .multi {
                    familyStrip
                    Divider()
                }
                messageList
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .tint(store.selectedFamily.readableTint)
        }
        .sheet(isPresented: $showHistory) { HistoryView().liquidGlassSheet(family: store.selectedFamily) }
        .sheet(isPresented: $showSettings) { SettingsView().liquidGlassSheet(family: store.selectedFamily) }
        .sheet(isPresented: $showModels) { ModelPickerView().liquidGlassSheet(family: store.selectedFamily) }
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
        ToolbarItem(placement: .topBarLeading) {
            Button { showHistory = true } label: {
                Image(systemName: "list.bullet")
            }
            .accessibilityLabel("历史对话")
        }
        ToolbarItem(placement: .principal) {
            Button { showModels = true } label: {
                VStack(spacing: 1) {
                    HStack(spacing: 4) {
                        Text(store.selectedFamily.nickname)
                            .font(.app(.headline, weight: .semibold))
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(store.currentModel.isEmpty ? "未选模型" : dispModel(store.currentModel))
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .accessibilityLabel("选择模型")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                store.newConversation()
                composerFocused = true
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .accessibilityLabel("新对话")
            Button { showSettings = true } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("设置")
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
        .background(Color(.systemBackground))
    }

    private func familyChip(_ family: AIFamily) -> some View {
        let selected = family == store.selectedFamily
        let configured = store.providers[family]?.isConfigured == true
        return Button {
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
                            .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 2))
                    }
                }
                Text(family.nickname)
                    .font(.app(.caption, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? family.readableTint : .secondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 56, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                store.selectFamily(family)
                showSettings = true
            } label: {
                Label("设置\(family.nickname)的 API", systemImage: "key")
            }
        }
        .accessibilityLabel("\(family.nickname) \(family.originalName)")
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
                            // 每条回复只认消息自己的固定身份，不传对话/当前选中兜底
                            MessageRow(message: message)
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
                            Button {
                                store.continueOutput()
                            } label: {
                                Label("继续输出", systemImage: "play.fill")
                                    .font(.app(.subheadline, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .padding(.leading, 44)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { _, _ in scrollToBottom(proxy) }
            .onChange(of: messages.last?.content.count ?? 0) { _, _ in
                if store.isSending { scrollToBottom(proxy, animated: false) }
            }
            .onChange(of: store.pendingHandoverFamily) { _, pending in
                if pending != nil {
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("handover-pending", anchor: .bottom)
                        }
                    }
                }
            }
            .onAppear { scrollToBottom(proxy, animated: false) }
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
            Rectangle().fill(Color(.separator))
                .frame(minWidth: 8, maxWidth: .infinity)
                .frame(height: 0.5)
            HStack(spacing: 6) {
                FamilyAvatar(family: family, size: 20)
                Text(text)
                    .font(.app(.footnote, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay {
                Capsule().strokeBorder(family.readableTint.opacity(0.55), lineWidth: 0.8)
            }
            .layoutPriority(2)
            Rectangle().fill(Color(.separator))
                .frame(minWidth: 8, maxWidth: .infinity)
                .frame(height: 0.5)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(text)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        guard let last = messages.last else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(last.id, anchor: .bottom) }
        } else {
            proxy.scrollTo(last.id, anchor: .bottom)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            FamilyAvatar(family: store.selectedFamily, size: 88)
            Text(store.selectedFamily.nickname)
                .font(.app(.title2, weight: .semibold))
            Text(store.selectedFamily.tagline)
                .font(.app(.subheadline))
                .foregroundStyle(.secondary)
            if !store.isConfigured {
                Button("去设置 API") { showSettings = true }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 72)
        .padding(.horizontal, 32)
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
                Text(toast)
                    .font(.app(.footnote, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
                    }
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("发消息给\(store.selectedFamily.nickname)…", text: $draft, axis: .vertical)
                    .font(.app(.body))
                    .lineLimit(1...6)
                    .focused($composerFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color(.separator), lineWidth: 0.5)
                    }
                    .submitLabel(.send)
                    .onSubmit(sendDraft)
                if store.isSending {
                    Button {
                        store.stopGenerating()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(store.selectedFamily.readableTint)
                    }
                    .accessibilityLabel("停止生成")
                } else {
                    Button(action: sendDraft) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(canSend ? store.selectedFamily.readableTint : Color(.systemGray3))
                    }
                    .disabled(!canSend)
                    .accessibilityLabel("发送")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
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
    }
    let message: ChatMessage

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
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LinearGradient(
                                colors: UserBubble.rainbow,
                                startPoint: .leading, endPoint: .trailing))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
                    }
                    .shadow(color: Color.purple.opacity(0.25), radius: 6, y: 2)
            }
        } else {
            HStack(alignment: .top, spacing: 10) {
                MessageFamilyAvatar(family: family, size: 30)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(family?.nickname ?? "AI")
                            .font(.app(.footnote, weight: .semibold))
                            .foregroundStyle(readable)
                        if let model = message.model, !model.isEmpty {
                            Text(dispModel(model))
                                .font(.app(.caption))
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Group {
                        if message.content.isEmpty {
                            ProgressView().controlSize(.small)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                        } else {
                            RichContentView(text: message.content, family: family)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background { assistantBubble }
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.55),
                                             readable.opacity(0.45),
                                             Color(.separator)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 0.9)
                    }
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                }
                Spacer(minLength: 0)
            }
            // 气泡内链接/代码图标跟随这条消息那家的强调色，不跟当前选中走
            .tint(readable)
        }
    }

    /// 助手气泡：液态玻璃磨砂底（静态渐变，不用大面积材质免掉帧），完整四角
    private var assistantBubble: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemBackground))
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(
                    colors: [primary.opacity(0.16),
                             secondary.opacity(0.07),
                             Color.clear],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color.white.opacity(0.20), Color.clear],
                    startPoint: .top, endPoint: .center))
        }
    }
}

// MARK: - 富内容：正文 / 代码块 / 媒体（分段解析在 Models.parseRichSegments，
// 未闭合围栏、续写重启围栏、裸 HTML 都修复成代码交付，旧历史也能看）

struct RichContentView: View {
    let text: String
    let family: AIFamily?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 用序号作 id：内容 hash 作 id 会在流式/合并时让代码卡反复重建甚至空白
            ForEach(Array(parseRichSegments(text).enumerated()), id: \.offset) { _, segment in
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
        guard text.contains("http") else { return [] }
        let pattern = "https?://[^\\s)\"'<>]+"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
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

struct MediaRow: View {
    let url: URL
    @State private var showFullImage = false
    private var ext: String { url.pathExtension.lowercased() }

    var body: some View {
        Group {
            if ["png", "jpg", "jpeg", "webp", "gif", "bmp"].contains(ext) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    ProgressView().frame(height: 140)
                }
                .frame(maxHeight: 260)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                    .frame(height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if ["mp3", "wav", "m4a", "aac", "ogg"].contains(ext) {
                VideoPlayer(player: AVPlayer(url: url))
                    .frame(height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                    .background(Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }
}

// MARK: - 代码块（原生卡片：标题行 + 系统 Menu 操作 + 等宽滚动区）

struct CodeBlockView: View {
    let lang: String
    let code: String
    let family: AIFamily?
    private var primary: Color { family?.readableTint ?? Color(.systemGray) }
    @State private var showFullCode = false
    @State private var showPreview = false
    @State private var copied = false

    private var isHTML: Bool {
        ["html", "htm"].contains(lang.lowercased())
            || code.lowercased().contains("<html") || code.lowercased().contains("<!doctype html")
    }
    private var lineCount: Int { code.split(separator: "\n", omittingEmptySubsequences: false).count }
    private var title: String { deliveryTitle(lang: lang, code: code) }

    private func headerButton(_ systemImage: String, label: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(primary)
                .frame(width: 34, height: 34)
                .background(Color.primary.opacity(0.06), in: Circle())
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
                CodeTextView(code: code)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 240)
            }
        }
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(.separator), lineWidth: 0.5)
        }
        .fullScreenCover(isPresented: $showFullCode) {
            FullCodeView(title: title, code: code)
        }
        .fullScreenCover(isPresented: $showPreview) {
            HTMLPreviewView(title: title, html: code)
        }
    }
}

/// 代码文本视图（UITextView）：超长行/大段 HTML 也完整渲染、可选中复制，
/// 流式增长时只在内容变化时更新并保留滚动位置，不整卡重建。
struct CodeTextView: UIViewRepresentable {
    let code: String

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
        view.text = code
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        guard view.text != code else { return }
        let offset = view.contentOffset
        view.text = code
        view.layoutIfNeeded()
        // 保留主人正在看的位置；内容变长不把视图拽回顶部
        let maxY = max(0, view.contentSize.height - view.bounds.height)
        view.contentOffset = CGPoint(x: offset.x, y: min(offset.y, maxY))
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
    let html: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebView(html: html)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { dismiss() }
                    }
                }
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
                        .background(Color.white.opacity(0.16),
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.40), lineWidth: 0.8)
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
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if conv.id == store.currentConversation?.id {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                }
            }
            .padding(.vertical, 4)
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
        .liquidGlassRow()
    }

    private func metaLine(_ conv: Conversation) -> String {
        let date = Date(timeIntervalSince1970: conv.updatedAt / 1000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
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

    private var models: [String] {
        var all = store.currentModels
        // 当前选中的模型哪怕不在已读列表里也立即显示，不用先刷新才看得到
        if !store.currentModel.isEmpty, !all.contains(store.currentModel) {
            all.insert(store.currentModel, at: 0)
        }
        guard !search.isEmpty else { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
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
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .liquidGlassRow()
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
        .tint(store.selectedFamily.readableTint)
        .presentationDetents([.medium, .large])
        .onAppear {
            // 列表没读过就自动读一次，不用主人手动刷新；已选模型不被覆盖
            if store.currentConfig.isConfigured, store.currentModels.isEmpty {
                detect()
            }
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
                    } footer: {
                        Text("每家单独填写、单独保存；保存前会校验接口，填错不保存。")
                    }
                }
                Section("关于") {
                    LabeledContent("版本", value: "1.0")
                        .liquidGlassRow()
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
                    .foregroundStyle(.tertiary)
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

    @State private var baseUrl = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var models: [String] = []
    @State private var ratioText = ""
    @State private var status = ""
    @State private var busy = false
    @State private var saveError = ""
    @State private var loaded = false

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
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: saveError.isEmpty)
    }

    private func loadOnce() {
        guard !loaded else { return }
        loaded = true
        let cfg = savedConfig
        baseUrl = cfg.baseUrl
        model = cfg.model
        models = cfg.models
        ratioText = cfg.ratioText
        // 密钥不回填明文，留空表示不改
    }

    private func draftConfig() -> ProviderConfig {
        var cfg = savedConfig
        cfg.baseUrl = baseUrl.trimmingCharacters(in: .whitespaces)
        if !apiKey.isEmpty { cfg.apiKey = apiKey }
        cfg.model = model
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
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .liquidGlassRow()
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
