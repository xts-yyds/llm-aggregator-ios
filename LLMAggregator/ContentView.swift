import SwiftUI
import WebKit
import AVKit
import UIKit

// MARK: - 液态玻璃

struct LiquidGlass: ViewModifier {
    var cornerRadius: CGFloat = 24
    var tint: Color? = nil
    var showsBorder: Bool = true

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tint.opacity(0.26))
                    }
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.04), .clear],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay {
                if showsBorder {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.12)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing),
                                      lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(0.14), radius: 16, x: 0, y: 8)
    }
}

extension View {
    func liquidGlass(cornerRadius: CGFloat = 24, tint: Color? = nil, showsBorder: Bool = true) -> some View {
        modifier(LiquidGlass(cornerRadius: cornerRadius, tint: tint, showsBorder: showsBorder))
    }
}

// MARK: - 动态背景（八家 Q 版形象本地素材、透明底、呼吸浮动）

struct AnimatedBackground: View {
    let family: AIFamily
    @State private var floating = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [family.secondary.opacity(0.85), family.primary.opacity(0.72), .white.opacity(0.92)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(family.primary.opacity(0.42)).frame(width: 340).blur(radius: 70)
                .offset(x: floating ? -90 : -130, y: floating ? -260 : -300)
            Circle().fill(family.secondary.opacity(0.52)).frame(width: 300).blur(radius: 70)
                .offset(x: floating ? 140 : 110, y: floating ? 240 : 280)
            Image(family.assetName)
                .resizable().scaledToFit()
                .frame(height: 360)
                .opacity(0.92)
                .offset(x: 82, y: floating ? 126 : 140)
                .scaleEffect(floating ? 1.02 : 0.99)
                .shadow(color: family.primary.opacity(0.32), radius: 24, y: 14)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.55), value: family)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { floating = true }
        }
    }
}

// MARK: - 主界面（最新网页手机版：单胶囊顶栏 + AI娘可折叠 + 悬浮输入胶囊）

struct ContentView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var draft = ""
    @State private var showHistory = false
    @State private var showModels = false
    @State private var showSettings = false
    @State private var showAccount = false
    @State private var familyExpanded = false
    @State private var editingFamily: AIFamily? = nil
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

            if showHistory {
                Color.black.opacity(0.28).ignoresSafeArea()
                    .onTapGesture { withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { showHistory = false } }
                HistoryDrawer { showHistory = false }
                    .transition(.move(edge: .leading))
                    .zIndex(2)
            }
        }
        .sheet(isPresented: $showModels) { ModelPickerSheet() }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
        .sheet(isPresented: $showAccount) { AccountSheet() }
        .sheet(item: $editingFamily) { family in ProviderEditSheet(family: family) }
    }

    // 单个胶囊：历史 / 头像+外号+模型（点开选模型）/ 云同步 / 设置
    private var topCapsule: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { showHistory = true }
            } label: {
                Image(systemName: "sidebar.left").font(.system(size: 18, weight: .semibold))
                    .frame(width: 40, height: 44)
            }
            .buttonStyle(.plain)

            Button { showModels = true } label: {
                HStack(spacing: 8) {
                    Image(store.selectedFamily.assetName)
                        .resizable().scaledToFit().frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(store.selectedFamily.nickname)
                            .font(.banma(17, weight: .bold)).lineLimit(1)
                        Text(store.currentModel.isEmpty ? "未选模型" : dispModel(store.currentModel))
                            .font(.banma(12)).opacity(0.72)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).opacity(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button { showAccount = true } label: {
                Image(systemName: store.isLoggedIn ? "icloud.fill" : "icloud")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 40, height: 44)
            }
            .buttonStyle(.plain)

            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 40, height: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .liquidGlass(cornerRadius: 28, tint: store.selectedFamily.primary)
    }

    // AI娘切换可折叠，默认收起；展开两行四列，外号大字原名小字，长按逐家设置
    private var familySwitch: some View {
        VStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) { familyExpanded.toggle() }
            } label: {
                HStack {
                    Text("AI娘").font(.banma(15, weight: .bold))
                    Text(store.selectedFamily.nickname).font(.banma(14)).opacity(0.75)
                    Spacer()
                    Image(systemName: familyExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold)).opacity(0.65)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
            }
            .buttonStyle(.plain)

            if familyExpanded {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(AIFamily.allCases) { family in
                        familyCell(family)
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 10)
            }
        }
        .liquidGlass(cornerRadius: 24, tint: store.selectedFamily.primary)
    }

    private func familyCell(_ family: AIFamily) -> some View {
        let selected = store.selectedFamily == family
        let configured = store.providers[family]?.isConfigured ?? false
        return Button {
            store.selectFamily(family)
            withAnimation { familyExpanded = false }
        } label: {
            VStack(spacing: 1) {
                ZStack(alignment: .topTrailing) {
                    Image(family.assetName).resizable().scaledToFit().frame(height: 44)
                    if configured {
                        Circle().fill(Color.green).frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                    }
                }
                Text(family.nickname).font(.banma(14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                Text(family.originalName).font(.banma(10)).opacity(0.68).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(family.primary.opacity(0.34))
                        .shadow(color: family.primary.opacity(0.4), radius: 8, y: 3)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { editingFamily = family } label: {
                Label("\(family.nickname) API 设置", systemImage: "gearshape")
            }
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    if let conv = store.currentConversation, !conv.messages.isEmpty {
                        ForEach(conv.messages) { message in
                            MessageBubble(message: message, family: conv.family)
                                .id(message.id)
                        }
                        if store.isSending {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("生成中…").font(.banma(14)).opacity(0.75)
                                Spacer()
                            }
                            .padding(.horizontal, 6)
                        }
                        if let cid = store.continueMessageID, !store.isSending {
                            Button { store.continueOutput() } label: {
                                Text("▶ 继续输出").font(.banma(15, weight: .bold))
                                    .padding(.horizontal, 18).padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)
                            .liquidGlass(cornerRadius: 20, tint: store.selectedFamily.primary)
                            .id("continue-\(cid)")
                        }
                    } else {
                        VStack(spacing: 8) {
                            Image(store.selectedFamily.assetName)
                                .resizable().scaledToFit().frame(height: 150)
                            Text(store.selectedFamily.tagline)
                                .font(.banma(19, weight: .bold))
                        }
                        .padding(.top, 70)
                    }
                    Color.clear.frame(height: 4).id("bottom")
                }
                .padding(.vertical, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.currentConversation?.messages.last?.content) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: store.selectedConversationID) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("和\(store.selectedFamily.nickname)聊聊…", text: $draft, axis: .vertical)
                .font(.banma(16))
                .lineLimit(1...5)
                .focused($inputFocused)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.55)))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.clear, lineWidth: 0))

            if store.isSending {
                Button { store.stopGenerating() } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 34)).foregroundStyle(store.selectedFamily.primary)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    let text = draft
                    draft = ""
                    store.send(text)
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(draft.trimmingCharacters(in: .whitespaces).isEmpty
                                         ? Color.gray.opacity(0.45) : store.selectedFamily.primary)
                }
                .buttonStyle(.plain)
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(8)
        .liquidGlass(cornerRadius: 28, tint: store.selectedFamily.primary)
    }
}

// MARK: - 消息气泡（磨砂深色、文字完整显示、图片/视频/音频/文件/HTML 交付）

struct MessageBubble: View {
    let message: ChatMessage
    let family: AIFamily

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .assistant {
                Image(family.assetName).resizable().scaledToFit().frame(width: 40, height: 40)
                bubble.frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 18)
            } else {
                Spacer(minLength: 18)
                bubble.frame(maxWidth: .infinity, alignment: .trailing)
                ZStack {
                    Circle().fill(family.primary.opacity(0.85)).frame(width: 40, height: 40)
                    Text("主人").font(.banma(12, weight: .bold)).foregroundStyle(.white)
                }
            }
        }
    }

    private var bubble: some View {
        RichContentView(text: message.content.isEmpty ? "…" : message.content, family: family)
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(message.role == .user
                          ? AnyShapeStyle(family.primary.opacity(0.92))
                          : AnyShapeStyle(Color.black.opacity(0.62)))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
    }
}

// MARK: - 富内容：文字 / 代码块（代码顶栏包住气泡）/ 媒体链接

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
                case .text(let s):
                    TextWithMedia(text: s)
                case .code(let lang, let code):
                    CodeBlockView(lang: lang, code: code, family: family)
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
            Text(text).font(.banma(16)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(urls, id: \.absoluteString) { url in
                MediaCard(url: url)
            }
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
                    ProgressView().frame(height: 140)
                }
                .frame(maxHeight: 320)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if ["mp3", "wav", "m4a", "aac", "ogg"].contains(ext) {
                VideoPlayer(player: AVPlayer(url: url)).frame(height: 64)
            } else if ["html", "htm"].contains(ext) {
                Link(destination: url) {
                    Label(url.lastPathComponent, systemImage: "globe")
                        .font(.banma(15, weight: .bold))
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.22)))
                }
            } else {
                Link(destination: url) {
                    Label(url.lastPathComponent.isEmpty ? "打开文件" : url.lastPathComponent,
                          systemImage: "doc")
                        .font(.banma(15))
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.22)))
                }
            }
        }
    }
}

// MARK: - 代码块：顶栏交付命名 + 固定胶囊行 + 内部滚动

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
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(deliveryTitle(lang: lang, code: code))
                        .font(.banma(15, weight: .bold)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Text("\(lang.isEmpty ? "text" : lang) · \(lineCount) 行")
                        .font(.banma(12)).opacity(0.75)
                }
                HStack(spacing: 7) {
                    capsule("全屏查看代码") { showFullCode = true }
                    if isHTML { capsule("全屏查看可视化界面") { showPreview = true } }
                    capsule(copied ? "已复制" : "复制") {
                        UIPasteboard.general.string = code
                        copied = true
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Color.white.opacity(0.14))

            ScrollView([.vertical, .horizontal]) {
                Text(code)
                    .font(.system(size: 13, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 330)
        }
        .background(Color.black.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(.white.opacity(0.22), lineWidth: 1))
        .fullScreenCover(isPresented: $showFullCode) {
            FullCodeView(title: deliveryTitle(lang: lang, code: code), code: code)
        }
        .fullScreenCover(isPresented: $showPreview) {
            HTMLPreviewView(title: deliveryTitle(lang: lang, code: code), html: code)
        }
    }

    private func capsule(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.banma(13, weight: .bold)).lineLimit(1)
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(Capsule().fill(family.primary.opacity(0.85)))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}

struct FullCodeView: View {
    let title: String
    let code: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView([.vertical, .horizontal]) {
                Text(code)
                    .font(.system(size: 14, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(copied ? "已复制" : "全选") {
                        UIPasteboard.general.string = code
                        copied = true
                    }
                }
            }
        }
    }
}

// HTML 交付原生 WKWebView 运行，可操作、动画正常
struct HTMLPreviewView: View {
    let title: String
    let html: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebView(html: html).ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("关闭") { dismiss() } }
                }
        }
    }
}

struct WebView: UIViewRepresentable {
    let html: String
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.allowsBackForwardNavigationGestures = true
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        var page = html
        if !page.lowercased().contains("viewport") {
            page = "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" + page
        }
        view.loadHTMLString(page, baseURL: nil)
    }
}

// MARK: - 历史抽屉（长按重命名/删除，标题完整显示，无回收站入口、无底部小字）

struct HistoryDrawer: View {
    @EnvironmentObject private var store: ChatStore
    let close: () -> Void
    @State private var renaming: Conversation? = nil
    @State private var renameText = ""
    @State private var deleting: Conversation? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("历史对话").font(.banma(20, weight: .bold))
                Spacer()
                Button {
                    store.newConversation(); close()
                } label: {
                    Image(systemName: "square.and.pencil").font(.system(size: 19, weight: .semibold))
                }
                .buttonStyle(.plain)
            }
            ScrollView {
                LazyVStack(spacing: 9) {
                    ForEach(store.visibleConversations) { conv in
                        historyCell(conv)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 300)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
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
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Image(conv.family.assetName).resizable().scaledToFit().frame(width: 26, height: 26)
                    Text(conv.family.nickname).font(.banma(13, weight: .bold))
                    if !conv.model.isEmpty {
                        Text(dispModel(conv.model)).font(.banma(11)).opacity(0.65).lineLimit(1)
                    }
                }
                Text(conv.title)
                    .font(.banma(16, weight: .bold))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !conv.lastPreview.isEmpty {
                    Text(conv.lastPreview).font(.banma(13)).opacity(0.68)
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
                Text(Date(timeIntervalSince1970: conv.updatedAt / 1000)
                    .formatted(date: .abbreviated, time: .shortened) + " · \(conv.messages.count) 条")
                    .font(.banma(11)).opacity(0.55)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected ? conv.family.primary.opacity(0.30) : Color.white.opacity(0.42))
                    .shadow(color: selected ? conv.family.primary.opacity(0.35) : .clear, radius: 8, y: 3)
            }
        }
        .buttonStyle(.plain)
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

// MARK: - 模型选择（搜索、模型名点写法、打钩默认）

struct ModelPickerSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                if store.currentModels.isEmpty {
                    Text("还没读到模型，去设置里填好地址和密钥")
                        .font(.banma(15)).foregroundStyle(.secondary)
                }
                ForEach(store.currentModels.filter {
                    search.isEmpty || $0.lowercased().contains(search.lowercased())
                }, id: \.self) { model in
                    Button {
                        store.selectModel(model); dismiss()
                    } label: {
                        HStack {
                            Text(dispModel(model)).font(.banma(16))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            if model == store.currentModel {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(store.selectedFamily.primary)
                                Text("默认").font(.banma(13, weight: .bold))
                                    .foregroundStyle(store.selectedFamily.primary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .searchable(text: $search, prompt: "搜索模型")
            .navigationTitle("\(store.selectedFamily.nickname) · 选模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 设置（单/多 API，无小字说明）

struct SettingsSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: AIFamily? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section("中转站设置") {
                    Picker("模式", selection: Binding(get: { store.mode },
                                                     set: { store.setMode($0) })) {
                        Text("单 API").tag(APIMode.single)
                        Text("多 API").tag(APIMode.multi)
                    }
                    .pickerStyle(.segmented)
                }
                if store.mode == .single {
                    Section { SingleEditView() }
                } else {
                    Section {
                        ForEach(AIFamily.allCases) { family in
                            Button { editing = family } label: {
                                HStack(spacing: 10) {
                                    Image(family.assetName).resizable().scaledToFit().frame(width: 38, height: 38)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(family.nickname).font(.banma(16, weight: .bold))
                                        Text(family.originalName).font(.banma(12)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if let p = store.providers[family], p.isConfigured {
                                        if !p.ratioText.isEmpty {
                                            Text("倍率 \(p.ratioText)").font(.banma(13, weight: .bold))
                                                .foregroundStyle(family.primary)
                                        }
                                        Text("已配置").font(.banma(13)).foregroundStyle(.green)
                                    } else {
                                        Text("未配置").font(.banma(13)).foregroundStyle(.secondary)
                                    }
                                    Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !store.errorMessage.isEmpty {
                    Section { Text(store.errorMessage).font(.banma(14)).foregroundStyle(.red) }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
            .sheet(item: $editing) { family in ProviderEditSheet(family: family) }
        }
    }
}

struct SingleEditView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var config = ProviderConfig()
    @State private var loaded = false

    var body: some View {
        Group {
            TextField("接口地址", text: $config.baseUrl)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("API 密钥", text: $config.apiKey)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button {
                Task {
                    if let cfg = await store.detectModels(family: nil, config: config) {
                        config = cfg; store.saveSingle(cfg)
                    }
                }
            } label: {
                HStack {
                    Text("检测模型")
                    if store.loadingFamily == nil && !store.statusMessage.isEmpty {
                        Spacer()
                        Text(store.statusMessage).font(.banma(13)).foregroundStyle(.green)
                    }
                }
            }
            ForEach(config.models, id: \.self) { model in
                Button {
                    config.model = model; store.saveSingle(config)
                } label: {
                    HStack {
                        Text(dispModel(model)).font(.banma(15))
                        Spacer()
                        if model == config.model {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            Button("保存") { store.saveSingle(config) }
        }
        .onAppear {
            if !loaded { config = store.single; loaded = true }
        }
    }
}

struct ProviderEditSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    let family: AIFamily
    @State private var config = ProviderConfig()
    @State private var loaded = false
    @State private var search = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Image(family.assetName).resizable().scaledToFit().frame(width: 54, height: 54)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(family.nickname).font(.banma(20, weight: .bold))
                            Text(family.originalName).font(.banma(13)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !config.ratioText.isEmpty {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("倍率 \(config.ratioText)").font(.banma(16, weight: .bold))
                                    .foregroundStyle(family.primary)
                                Text("自动读取倍率").font(.banma(11)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    TextField("接口地址", text: $config.baseUrl)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField(config.apiKey.isEmpty ? "API 密钥" : "已保存", text: $config.apiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button {
                        Task {
                            if let cfg = await store.detectModels(family: family, config: config) {
                                config = cfg
                            }
                        }
                    } label: {
                        HStack {
                            Text("检测模型")
                            Spacer()
                            if store.loadingFamily == family {
                                ProgressView()
                            } else if let status = store.providerStatus[family], !status.isEmpty {
                                Text(status).font(.banma(13)).foregroundStyle(.green)
                            }
                        }
                    }
                }
                if !config.models.isEmpty {
                    Section("默认模型") {
                        TextField("搜索模型", text: $search)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        ForEach(config.models.filter {
                            search.isEmpty || $0.lowercased().contains(search.lowercased())
                        }, id: \.self) { model in
                            Button { config.model = model } label: {
                                HStack {
                                    Text(dispModel(model)).font(.banma(15))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    if model == config.model {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                        Text("默认").font(.banma(13, weight: .bold)).foregroundStyle(.green)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !store.errorMessage.isEmpty {
                    Section { Text(store.errorMessage).font(.banma(14)).foregroundStyle(.red) }
                }
                Section {
                    Button("保存 \(family.nickname)") {
                        store.saveProvider(family, config: config)
                        dismiss()
                    }
                    .font(.banma(17, weight: .bold))
                }
            }
            .navigationTitle("\(family.nickname) API")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
            .onAppear {
                if !loaded { config = store.providers[family] ?? ProviderConfig(); loaded = true }
            }
        }
    }
}

// MARK: - 账号云同步（只提示最少几位 + ✓/✕，无介绍小字；永久在线）

struct AccountSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var isRegister = false
    @State private var name = ""
    @State private var password = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                if store.isLoggedIn {
                    Section {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(store.selectedFamily.primary.opacity(0.85)).frame(width: 52, height: 52)
                                Text(String(store.username.prefix(1)).uppercased())
                                    .font(.banma(22, weight: .bold)).foregroundStyle(.white)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.username).font(.banma(19, weight: .bold))
                                Text("永久在线").font(.banma(13)).foregroundStyle(.green)
                            }
                        }
                    }
                    Section("我的数据") {
                        HStack {
                            dataCell("对话", "\(store.visibleConversations.count)")
                            dataCell("消息", "\(store.messageCount)")
                            dataCell("产物", "\(store.artifactCount)")
                        }
                        if !store.syncStatus.isEmpty {
                            Text(store.syncStatus).font(.banma(14)).foregroundStyle(.secondary)
                        }
                        Button {
                            Task { await store.syncNow() }
                        } label: {
                            HStack {
                                Text("立即同步")
                                Spacer()
                                if store.isSyncing { ProgressView() }
                            }
                        }
                    }
                    Section {
                        Button("退出登录", role: .destructive) { store.logout() }
                    }
                } else {
                    Section {
                        Picker("", selection: $isRegister) {
                            Text("登录").tag(false)
                            Text("注册").tag(true)
                        }
                        .pickerStyle(.segmented)
                        fieldRow(title: "用户名", hint: "最少2位", valid: name.trimmingCharacters(in: .whitespaces).count >= 2) {
                            TextField("用户名", text: $name)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                        }
                        fieldRow(title: "密码", hint: "最少6位", valid: password.count >= 6) {
                            SecureField("密码", text: $password)
                        }
                        if !store.errorMessage.isEmpty {
                            Text(store.errorMessage).font(.banma(14)).foregroundStyle(.red)
                        }
                        Button {
                            busy = true
                            Task {
                                let ok = await store.auth(register: isRegister,
                                                          username: name.trimmingCharacters(in: .whitespaces),
                                                          password: password)
                                busy = false
                                if ok { dismiss() }
                            }
                        } label: {
                            HStack {
                                Text(isRegister ? "注册" : "登录").font(.banma(17, weight: .bold))
                                Spacer()
                                if busy { ProgressView() }
                            }
                        }
                        .disabled(busy || name.trimmingCharacters(in: .whitespaces).count < 2 || password.count < 6)
                    }
                }
            }
            .navigationTitle("账号云同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func dataCell(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.banma(20, weight: .bold))
            Text(title).font(.banma(12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func fieldRow<Content: View>(title: String, hint: String, valid: Bool,
                                         @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            content()
            Text(hint).font(.banma(12)).foregroundStyle(.secondary)
            Image(systemName: valid ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(valid ? Color.green : Color.red)
        }
    }
}
