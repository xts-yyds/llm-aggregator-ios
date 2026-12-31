import SwiftUI

// MARK: - 液态玻璃

struct LiquidGlass: ViewModifier {
    var cornerRadius: CGFloat = 24
    var tint: Color? = nil
    /// 选中反馈不要描边时传 false
    var showsBorder: Bool = true

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tint.opacity(0.28))
                    }
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.04), .clear],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay {
                if showsBorder {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.15)],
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

// MARK: - 动态背景（八家 Q 版形象 + 光晕 + 呼吸浮动）

struct AnimatedBackground: View {
    let family: AIFamily
    @State private var floating = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [family.secondary.opacity(0.85), family.primary.opacity(0.75), .white.opacity(0.9)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(family.primary.opacity(0.45)).frame(width: 340).blur(radius: 70)
                .offset(x: floating ? -90 : -130, y: floating ? -260 : -300)
            Circle().fill(family.secondary.opacity(0.55)).frame(width: 300).blur(radius: 70)
                .offset(x: floating ? 140 : 110, y: floating ? 240 : 280)
            Image(family.assetName)
                .resizable().scaledToFit()
                .frame(height: 380)
                .opacity(0.92)
                .offset(x: 78, y: floating ? 118 : 132)
                .scaleEffect(floating ? 1.02 : 0.99)
                .shadow(color: family.primary.opacity(0.35), radius: 24, y: 14)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.55), value: family)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { floating = true }
        }
    }
}

// MARK: - 主界面

struct ContentView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var draft = ""
    @State private var showHistory = false
    @State private var showModels = false
    @State private var showSettings = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            AnimatedBackground(family: store.selectedFamily)

            VStack(spacing: 10) {
                topBar
                modelBar
                familySwitchBar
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
    }

    // 左上角历史 / 标题 / 右上角设置
    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { showHistory = true }
            } label: {
                Image(systemName: "sidebar.left").font(.system(size: 19, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .liquidGlass(cornerRadius: 22)
            .accessibilityLabel("历史对话")

            VStack(spacing: 0) {
                Text("大模型后台").font(.banma(21, weight: .bold))
                Text(store.selectedFamily.tagline).font(.banma(13)).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)

            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 19, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .liquidGlass(cornerRadius: 22)
            .accessibilityLabel("设置")
        }
        .foregroundStyle(.primary)
    }

    // 模型条：完整名字换行显示，不截断
    private var modelBar: some View {
        Button { showModels = true } label: {
            HStack(spacing: 10) {
                Image(store.selectedFamily.assetName)
                    .resizable().scaledToFit().frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.selectedModel.isEmpty ? "还没选模型，点这里选" : store.selectedModel)
                        .font(.banma(16, weight: .semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(store.selectedFamily.displayName)
                        .font(.banma(12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if store.isLoadingModels { ProgressView() }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .liquidGlass(cornerRadius: 22)
    }

    // 八家切换常显（不填 API 也显示），选中只高亮底色、无描边
    private var familySwitchBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AIFamily.allCases) { family in
                    let selected = family == store.selectedFamily
                    Button {
                        withAnimation(.easeInOut(duration: 0.3)) { store.selectFamily(family) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(family.assetName).resizable().scaledToFit().frame(width: 26, height: 26)
                            Text(family.shortName).font(.banma(15, weight: selected ? .bold : .regular))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(selected ? family.primary.opacity(0.42) : Color.white.opacity(0.28),
                                    in: Capsule())
                        .shadow(color: selected ? family.primary.opacity(0.45) : .clear, radius: 8, y: 3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("切换到\(family.displayName)")
                }
            }
            .padding(.horizontal, 2).padding(.vertical, 3)
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if let conv = store.currentConversation, conv.messages.isEmpty {
                        VStack(spacing: 8) {
                            Image(store.selectedFamily.assetName)
                                .resizable().scaledToFit().frame(height: 150)
                            Text(store.selectedFamily.tagline).font(.banma(18, weight: .semibold))
                            Text(store.isConfigured ? "模型选好啦，发条消息试试吧" : "先去右上角设置填接口地址和密钥")
                                .font(.banma(14)).foregroundStyle(.secondary)
                        }
                        .padding(.top, 36)
                    }
                    ForEach(store.currentConversation?.messages ?? []) { message in
                        MessageBubble(message: message, family: store.selectedFamily)
                            .id(message.id)
                    }
                    if store.isSending {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("\(store.selectedFamily.shortName) 思考中…").font(.banma(14))
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .liquidGlass(cornerRadius: 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id("sending")
                    }
                }
                .padding(.vertical, 8)
            }
            .onChange(of: store.currentConversation?.messages.count) { _, _ in
                withAnimation {
                    if let last = store.currentConversation?.messages.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
            .onChange(of: store.isSending) { _, sending in
                if sending { withAnimation { proxy.scrollTo("sending", anchor: .bottom) } }
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("和 \(store.selectedFamily.shortName) 聊聊…", text: $draft, axis: .vertical)
                .font(.banma(17))
                .lineLimit(1...5)
                .focused($inputFocused)
                .padding(.horizontal, 14).padding(.vertical, 11)
            Button {
                let text = draft
                draft = ""
                Task { await store.send(text) }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(store.selectedFamily.primary, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isSending)
            .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
            .padding(.trailing, 6).padding(.bottom, 5)
            .accessibilityLabel("发送")
        }
        .liquidGlass(cornerRadius: 26)
    }
}

struct MessageBubble: View {
    let message: ChatMessage
    let family: AIFamily

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .assistant {
                Image(family.assetName).resizable().scaledToFit().frame(width: 36, height: 36)
            } else {
                Spacer(minLength: 44)
            }
            Text(message.content)
                .font(.banma(17))
                .textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(message.role == .user
                              ? AnyShapeStyle(family.primary.opacity(0.88))
                              : AnyShapeStyle(.ultraThinMaterial))
                        .overlay {
                            if message.role == .assistant {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(Color.black.opacity(0.28))
                            }
                        }
                }
                .foregroundStyle(message.role == .user ? .white : .primary)
                .shadow(color: .black.opacity(0.10), radius: 8, y: 4)
            if message.role == .user {
                Text("主人").font(.banma(13, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(family.primary, in: Circle())
            } else {
                Spacer(minLength: 44)
            }
        }
    }
}

// MARK: - 历史对话抽屉（左上角展开）

struct HistoryDrawer: View {
    @EnvironmentObject private var store: ChatStore
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("历史对话").font(.banma(22, weight: .bold))
                Spacer()
                Button {
                    store.newConversation()
                    onClose()
                } label: {
                    Image(systemName: "square.and.pencil").font(.system(size: 18, weight: .semibold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .liquidGlass(cornerRadius: 20)
                .accessibilityLabel("新对话")
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(store.conversations) { conv in
                        let selected = conv.id == store.selectedConversationID
                        Button {
                            store.selectConversation(conv)
                            onClose()
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(conv.family.assetName).resizable().scaledToFit()
                                    .frame(width: 42, height: 42)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(conv.title).font(.banma(16, weight: .semibold))
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if !conv.modelID.isEmpty {
                                        Text(conv.modelID).font(.banma(12)).foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    if let last = conv.messages.last {
                                        Text(last.content).font(.banma(13)).foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                    Text("\(conv.messages.count) 条 · \(conv.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.banma(11)).foregroundStyle(.tertiary)
                                }
                                Spacer(minLength: 2)
                                Button(role: .destructive) {
                                    store.deleteConversation(conv)
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 15))
                                        .foregroundStyle(.red.opacity(0.85))
                                        .frame(width: 34, height: 34)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("删除对话")
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        // 选中只用家族色高亮底色，不要描边边框
                        .background(selected ? conv.family.primary.opacity(0.30) : Color.white.opacity(0.30),
                                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: selected ? conv.family.primary.opacity(0.35) : .clear, radius: 10, y: 4)
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .padding(16)
        .frame(width: min(330, UIScreen.main.bounds.width * 0.86))
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.white.opacity(0.45)).frame(width: 1)
        }
        .ignoresSafeArea(edges: .vertical)
    }
}

// MARK: - 模型选择（完整名字）

struct ModelPickerSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AnimatedBackground(family: store.selectedFamily)
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if store.models.isEmpty {
                            VStack(spacing: 10) {
                                Text("还没读到模型").font(.banma(19, weight: .bold))
                                Text("在设置里填好接口地址和密钥，会自动实时读取")
                                    .font(.banma(15)).foregroundStyle(.secondary)
                                Button {
                                    Task { await store.refreshModels() }
                                } label: {
                                    Label("重新读取", systemImage: "arrow.clockwise")
                                        .font(.banma(16, weight: .semibold))
                                        .padding(.horizontal, 18).padding(.vertical, 10)
                                }
                                .buttonStyle(.plain)
                                .liquidGlass(cornerRadius: 20)
                            }
                            .padding(22)
                            .liquidGlass(cornerRadius: 26)
                        }
                        ForEach(store.models, id: \.self) { model in
                            let family = AIFamily.matching(modelID: model) ?? store.selectedFamily
                            let selected = model == store.selectedModel
                            Button {
                                store.selectModel(model)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(family.assetName).resizable().scaledToFit()
                                        .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(model).font(.banma(17, weight: selected ? .bold : .regular))
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Text(family.displayName).font(.banma(12)).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 4)
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(family.primary)
                                    }
                                }
                                .padding(13)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(selected ? family.primary.opacity(0.30) : Color.white.opacity(0.34),
                                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .shadow(color: selected ? family.primary.opacity(0.35) : .clear, radius: 10, y: 4)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("选择模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.font(.banma(16, weight: .semibold))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 设置（地址 + 密钥，填好自动实时读模型）

struct SettingsSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AnimatedBackground(family: store.selectedFamily)
                ScrollView {
                    VStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("接口地址", systemImage: "link").font(.banma(16, weight: .bold))
                            TextField("https://uuapi.io/v1（只填域名也行）", text: $store.baseURL)
                                .font(.banma(16))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(12)
                                .background(Color.white.opacity(0.45),
                                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            Label("API 密钥", systemImage: "key.fill").font(.banma(16, weight: .bold))
                            SecureField("sk-…（只存本机 Keychain）", text: $store.apiKey)
                                .font(.banma(16))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(12)
                                .background(Color.white.opacity(0.45),
                                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            Text("填好后会自动实时读取模型列表并选中第一个；密钥只存在本机 Keychain，不会上传到别处。")
                                .font(.banma(13)).foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .liquidGlass(cornerRadius: 26)

                        Button {
                            Task { await store.refreshModels() }
                        } label: {
                            HStack(spacing: 8) {
                                if store.isLoadingModels { ProgressView() }
                                Text(store.isLoadingModels ? "读取中…" : "测试连接（读取模型）")
                                    .font(.banma(17, weight: .bold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                        }
                        .buttonStyle(.plain)
                        .liquidGlass(cornerRadius: 22, tint: store.selectedFamily.primary)

                        if !store.statusMessage.isEmpty {
                            Text(store.statusMessage).font(.banma(15))
                                .multilineTextAlignment(.center)
                                .padding(14)
                                .frame(maxWidth: .infinity)
                                .liquidGlass(cornerRadius: 20)
                        }
                        if !store.errorMessage.isEmpty {
                            Text(store.errorMessage).font(.banma(14)).foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                                .padding(14)
                                .frame(maxWidth: .infinity)
                                .liquidGlass(cornerRadius: 20)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.font(.banma(16, weight: .semibold))
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: store.baseURL) { _, _ in store.scheduleModelRefresh() }
        .onChange(of: store.apiKey) { _, _ in store.scheduleModelRefresh() }
    }
}
