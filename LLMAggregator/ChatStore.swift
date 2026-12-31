import Foundation
import SwiftUI

@MainActor
final class ChatStore: ObservableObject {
    @Published var conversations: [Conversation] = []
    @Published var selectedConversationID: UUID?
    @Published var models: [String] = []
    @Published var selectedModel: String = ""
    @Published var selectedFamily: AIFamily = .claude
    @Published var isLoadingModels = false
    @Published var isSending = false
    @Published var statusMessage: String = ""
    @Published var errorMessage: String = ""

    @Published var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: "relay-base-url") }
    }
    /// 密钥只进 Keychain
    @Published var apiKey: String {
        didSet { KeychainStore.save(apiKey) }
    }

    private let client = APIClient()
    private var refreshTask: Task<Void, Never>?

    init() {
        baseURL = UserDefaults.standard.string(forKey: "relay-base-url") ?? ""
        apiKey = KeychainStore.load()
        selectedModel = UserDefaults.standard.string(forKey: "relay-selected-model") ?? ""
        if let raw = UserDefaults.standard.string(forKey: "relay-selected-family"),
           let family = AIFamily(rawValue: raw) {
            selectedFamily = family
        }
        loadConversations()
        if conversations.isEmpty {
            let first = Conversation(family: selectedFamily)
            conversations = [first]
            selectedConversationID = first.id
        } else {
            selectedConversationID = conversations.first?.id
        }
        if !baseURL.isEmpty && !apiKey.isEmpty {
            scheduleModelRefresh()
        }
    }

    var currentConversation: Conversation? {
        conversations.first { $0.id == selectedConversationID } ?? conversations.first
    }

    var isConfigured: Bool {
        !baseURL.trimmingCharacters(in: .whitespaces).isEmpty
            && !APIClient.cleanKey(apiKey).isEmpty
    }

    // MARK: - 对话管理

    func newConversation() {
        let conv = Conversation(modelID: selectedModel, family: selectedFamily)
        conversations.insert(conv, at: 0)
        selectedConversationID = conv.id
        persist()
    }

    func selectConversation(_ conv: Conversation) {
        selectedConversationID = conv.id
        selectedFamily = conv.family
        if !conv.modelID.isEmpty { selectedModel = conv.modelID }
    }

    func deleteConversation(_ conv: Conversation) {
        conversations.removeAll { $0.id == conv.id }
        if conversations.isEmpty {
            let fresh = Conversation(family: selectedFamily)
            conversations = [fresh]
            selectedConversationID = fresh.id
        } else if selectedConversationID == conv.id {
            selectedConversationID = conversations.first?.id
        }
        persist()
    }

    // MARK: - 模型 / 家族切换

    func selectFamily(_ family: AIFamily) {
        selectedFamily = family
        UserDefaults.standard.set(family.rawValue, forKey: "relay-selected-family")
        // 已读到模型时，自动切到这一家的第一个模型
        if let match = models.first(where: { AIFamily.matching(modelID: $0) == family }) {
            selectModel(match, updateFamily: false)
        }
        updateCurrentConversationMeta()
    }

    func selectModel(_ model: String, updateFamily: Bool = true) {
        selectedModel = model
        UserDefaults.standard.set(model, forKey: "relay-selected-model")
        if updateFamily, let family = AIFamily.matching(modelID: model) {
            selectedFamily = family
            UserDefaults.standard.set(family.rawValue, forKey: "relay-selected-family")
        }
        updateCurrentConversationMeta()
    }

    private func updateCurrentConversationMeta() {
        guard let id = currentConversation?.id,
              let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[idx].modelID = selectedModel
        conversations[idx].family = selectedFamily
        persist()
    }

    // MARK: - 实时读取模型（填好地址+密钥自动触发，防抖）

    func scheduleModelRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            await self?.refreshModels()
        }
    }

    func refreshModels() async {
        guard isConfigured else {
            statusMessage = "填好接口地址和密钥后会自动读取模型"
            return
        }
        isLoadingModels = true
        errorMessage = ""
        defer { isLoadingModels = false }
        do {
            let list = try await client.listModels(base: baseURL, key: apiKey)
            models = list
            if list.isEmpty {
                statusMessage = "连接成功，但接口没有返回模型"
            } else {
                // 自动选中：优先保留上次选的且仍存在的，否则选第一个
                if !list.contains(selectedModel) {
                    selectModel(list[0])
                } else if let family = AIFamily.matching(modelID: selectedModel) {
                    selectedFamily = family
                }
                statusMessage = "连接成功，读到 \(list.count) 个模型，当前选中 \(selectedModel)"
            }
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = "读取模型失败"
        }
    }

    // MARK: - 发送消息

    func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        guard let convID = currentConversation?.id,
              let idx = conversations.firstIndex(where: { $0.id == convID }) else { return }

        conversations[idx].messages.append(ChatMessage(role: .user, content: trimmed))
        if conversations[idx].title == "新对话" {
            conversations[idx].title = String(trimmed.prefix(30))
        }
        conversations[idx].modelID = selectedModel
        conversations[idx].family = selectedFamily
        conversations[idx].updatedAt = Date()
        moveToTop(convID)
        persist()

        guard isConfigured, !selectedModel.isEmpty else {
            appendAssistant("还没填接口地址/密钥或没选模型哦，去右上角设置里填好就能聊啦～", to: convID)
            return
        }

        isSending = true
        defer { isSending = false }
        let history = conversations.first { $0.id == convID }?.messages ?? []
        do {
            let reply = try await client.chat(base: baseURL, key: apiKey, model: selectedModel, messages: history)
            appendAssistant(reply, to: convID)
        } catch {
            appendAssistant("⚠️ \(error.localizedDescription)", to: convID)
        }
    }

    private func appendAssistant(_ text: String, to convID: UUID) {
        guard let idx = conversations.firstIndex(where: { $0.id == convID }) else { return }
        conversations[idx].messages.append(ChatMessage(role: .assistant, content: text))
        conversations[idx].updatedAt = Date()
        moveToTop(convID)
        persist()
    }

    private func moveToTop(_ convID: UUID) {
        guard let idx = conversations.firstIndex(where: { $0.id == convID }), idx != 0 else { return }
        let conv = conversations.remove(at: idx)
        conversations.insert(conv, at: 0)
    }

    // MARK: - 历史持久化（Documents/conversations.json）

    private var storageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("conversations.json")
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(conversations) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    private func loadConversations() {
        guard let data = try? Data(contentsOf: storageURL),
              let list = try? JSONDecoder().decode([Conversation].self, from: data) else { return }
        conversations = list.sorted { $0.updatedAt > $1.updatedAt }
    }
}
