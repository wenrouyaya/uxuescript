import SwiftUI

/// Replaces TheAPIPanel + useLLMProviders: provider/model selection, custom OpenAI-compatible
/// providers, endpoint, API key (Keychain / file fallback), connection test, concurrency and batch size.
struct AISettingsView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var keyDraft = ""
    /// Provider id the key draft belongs to; a draft is only ever saved under this id.
    @State private var keyDraftOwner = ""
    @FocusState private var keyFocused: Bool
    @FocusState private var fieldFocus: Field?

    enum Field: Hashable { case endpoint, concurrency, batch }
    @State private var endpointDraft = ""
    @State private var concurrencyDraft = ""
    @State private var batchDraft = ""
    @State private var testing = false
    @State private var fetching = false
    @State private var message: (title: String, body: String)?
    @State private var showingNewProvider = false
    @State private var newProviderName = ""
    @State private var showingRename = false
    @State private var renameDraft = ""
    @State private var showingNewModel = false
    @State private var newModelName = ""
    @State private var editingModel: Int?
    @State private var modelDraft = ""

    private var provider: LLMProvider? { app.activeProvider }
    private var providerID: String { app.activeProviderID }

    var body: some View {
        NavigationStack {
            Form {
                providerSection
                modelSection
                connectionSection
                globalSection
            }
            .workspacePage()
            .navigationTitle("AI 设置")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { WelcomeButton() }
                KeyboardDoneToolbar(visible: keyFocused || fieldFocus != nil) {
                    keyFocused = false
                    fieldFocus = nil
                }
            }
            .onChange(of: fieldFocus) { old, new in
                // Number pads have no return key: leaving 并发数 / 每批题数 saves them.
                if (old == .concurrency || old == .batch) && new != .concurrency && new != .batch {
                    saveGeneralIfChanged()
                }
            }
            .onAppear(perform: reloadDrafts)
            .onDisappear { _ = saveKeyDraft(explicit: false, showAlert: false) }
            .onChange(of: app.activeProviderID) { _, _ in reloadDrafts() }
            .onChange(of: keyFocused) { _, focused in
                if !focused { saveKeyDraft(explicit: false, showAlert: true) }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { saveKeyDraft(explicit: false, showAlert: false) }
            }
            .alert(message?.title ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(message?.body ?? "")
            }
            .alert("新建自定义服务商", isPresented: $showingNewProvider) {
                TextField("名称", text: $newProviderName)
                Button("取消", role: .cancel) {}
                Button("新建") { addProvider() }
            } message: {
                Text("自定义接口需兼容 OpenAI Chat Completions 格式（也可在下方切换协议），并在模型中添加该服务支持的模型。")
            }
            .alert("重命名服务商", isPresented: $showingRename) {
                TextField("名称", text: $renameDraft)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    // Save a pending key draft under the old id first; the rename moves it.
                    saveKeyDraft(explicit: false, showAlert: true)
                    run { try app.renameProvider(providerID, to: renameDraft) }
                }
            }
            .alert("添加模型", isPresented: $showingNewModel) {
                TextField("模型 ID，例如 glm-4.7-flash", text: $newModelName)
                Button("取消", role: .cancel) {}
                Button("添加") { addModel() }
            } message: {
                Text("填写服务商控制台中的模型 ID，名称需完全一致。")
            }
            .alert("重命名模型", isPresented: Binding(get: { editingModel != nil }, set: { if !$0 { editingModel = nil } })) {
                TextField("模型 ID", text: $modelDraft)
                Button("取消", role: .cancel) {}
                Button("保存") { renameModel() }
            }
        }
    }

    // MARK: Sections

    private var providerSection: some View {
        Section {
            Picker("服务商", selection: Binding(get: { providerID }, set: { id in
                run { try app.switchProvider(id) }
            })) {
                ForEach(app.sortedProviders) { item in
                    Text(item.provider.isCustom ? "\(item.provider.name)（自定义）" : item.provider.name).tag(item.id)
                }
            }
            .revealCell(.first)
            if let provider, provider.isCustom {
                Picker("协议", selection: Binding(get: { provider.proto }, set: { value in
                    let id = providerID
                    run { try app.updateCustomProvider(id) { $0.proto = value } }
                })) {
                    ForEach(LLMProtocol.allCases) { item in Text(item.title).tag(item) }
                }
                .revealCell(.middle)
                Button("重命名服务商") {
                    renameDraft = provider.name
                    showingRename = true
                }
                .cellButton()
                .revealCell(.middle)
                Button("删除服务商", role: .destructive) {
                    // Remove by id (the dictionary key the API key is stored under), not by name.
                    let id = providerID
                    run {
                        if let first = app.sortedProviders.first(where: { $0.id != id }) {
                            try app.switchProvider(first.id)
                        }
                        try app.removeProvider(id)
                    }
                }
                .cellButton()
                .revealCell(.middle)
            }
            Button {
                newProviderName = ""
                showingNewProvider = true
            } label: {
                Label("新建自定义服务商", systemImage: "plus")
            }
            .cellButton()
            .revealCell(.last)
        } header: {
            Text("服务商").revealHeader()
        } footer: {
            Text("从列表选择用于 AI 答题的服务商。含图片的题目需要所选模型支持视觉输入。").revealHeader()
        }
    }

    private var modelSection: some View {
        Section {
            if let provider {
                let rows = ModelRows(models: provider.models.count, custom: provider.isCustom, ollama: providerID == "ollama")
                if provider.models.isEmpty {
                    Text("暂无模型").foregroundStyle(.secondary)
                        .revealCell(rows.position(rows.emptyRow))
                }
                ForEach(Array(provider.models.enumerated()), id: \.offset) { index, model in
                    Button {
                        app.switchModel(index)
                    } label: {
                        HStack {
                            Text(model).foregroundStyle(.primary)
                            Spacer()
                            if provider.chosenModel == index {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .cellButton()
                    .swipeActions(edge: .trailing) {
                        if provider.isCustom {
                            Button("删除", role: .destructive) { deleteModel(index) }
                            Button("重命名") {
                                modelDraft = model
                                editingModel = index
                            }
                        }
                    }
                    .revealCell(rows.position(rows.modelRow(index)))
                }
                if provider.isCustom {
                    Button {
                        newModelName = ""
                        showingNewModel = true
                    } label: {
                        Label("添加模型", systemImage: "plus")
                    }
                    .cellButton()
                    .revealCell(rows.position(rows.addRow))
                }
                if providerID == "ollama" {
                    Button {
                        fetching = true
                        Task {
                            do {
                                try await app.fetchOllamaModels()
                            } catch {
                                message = ("获取模型失败", Solver.describe(error))
                            }
                            fetching = false
                        }
                    } label: {
                        Label(fetching ? "正在获取…" : "从 Ollama 获取模型列表", systemImage: "arrow.down.circle")
                    }
                    .disabled(fetching)
                    .cellButton()
                    .revealCell(rows.position(rows.ollamaRow))
                }
            }
        } header: {
            Text("模型").revealHeader()
        } footer: {
            Text(provider?.isCustom == true ? "左滑模型可重命名或删除。" : "内置服务商的模型列表随版本更新。").revealHeader()
        }
    }

    private var connectionSection: some View {
        Section {
            if let provider {
                let editable = provider.isCustom || providerID == "ollama"
                TextField("https://api.example.com/v1/chat/completions", text: $endpointDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .focused($fieldFocus, equals: .endpoint)
                    .disabled(!editable)
                    .foregroundStyle(editable ? Color.primary : Color.secondary)
                    .onSubmit(saveEndpoint)
                    .revealCell(.first)
                if editable {
                    Button("保存接口地址", action: saveEndpoint)
                        .cellButton()
                        .revealCell(.middle)
                }
                SecureField("API Key", text: $keyDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($keyFocused)
                    .onSubmit(saveKey)
                    .revealCell(.middle)
                HStack {
                    Button("保存 API Key", action: saveKey)
                        .cellButton()
                    Spacer()
                    keyStatus
                }
                .revealCell(.middle)
                Button {
                    // Typing a key and tapping 测试连接 directly must test with that key.
                    guard saveKeyDraft(explicit: false, showAlert: true) else { return }
                    testing = true
                    Task {
                        do {
                            try await app.testConnection()
                            message = ("连接成功", "模型已返回有效答案。")
                        } catch {
                            message = ("连接失败", Solver.describe(error))
                        }
                        testing = false
                    }
                } label: {
                    HStack {
                        Text(testing ? "测试中…" : "测试连接")
                        if testing { Spacer(); ProgressView() }
                    }
                }
                .disabled(testing)
                .cellButton()
                .revealCell(.last)
            }
        } header: {
            Text("接口").revealHeader()
        } footer: {
            Text("Endpoint 填写完整的请求地址。API Key 需至少 12 个 ASCII 字符，输入后点「测试连接」、离开输入框或切换服务商时自动保存；保存在 iOS 钥匙串（签名不支持钥匙串时改存应用内受保护文件）。清空输入框后点「保存 API Key」即清除。").revealHeader()
        }
    }

    private var globalSection: some View {
        Section {
            LabeledContent("请求并发数") {
                TextField("10", text: $concurrencyDraft)
                    .keyboardType(.numberPad)
                    .focused($fieldFocus, equals: .concurrency)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveGeneral)
            }
            .revealCell(.first)
            LabeledContent("每批题数") {
                TextField("5", text: $batchDraft)
                    .keyboardType(.numberPad)
                    .focused($fieldFocus, equals: .batch)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveGeneral)
            }
            .revealCell(.middle)
            Button("保存") {
                fieldFocus = nil
                saveGeneral()
            }
            .cellButton()
            .revealCell(.last)
        } header: {
            Text("全局").revealHeader()
        } footer: {
            Text("并发：同时发送的答题请求上限，默认 10；遇到限流后本次求解降为串行重试。每批题数默认 5，题目较长或含图片时可减小。修改从下一次求解生效。").revealHeader()
        }
    }

    /// 已配置 / 未配置, the store it came from, and whether the field holds an unsaved edit.
    private var keyStatus: some View {
        let source = app.apiKeySource(for: providerID)
        let stored = app.apiKey(for: providerID) ?? ""
        let draft = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let unsaved = keyDraftOwner == providerID && draft != stored && !(draft.isEmpty && stored.isEmpty)
        return VStack(alignment: .trailing, spacing: 2) {
            if source == .none {
                Label("未配置", systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
            } else {
                Label(source == .file ? "已配置（本地文件）" : "已配置", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            if unsaved {
                Text("有未保存的修改").foregroundStyle(.orange)
            }
        }
        .font(.caption)
    }

    // MARK: Actions

    private func reloadDrafts() {
        syncKeyDraft()
        endpointDraft = provider?.baseUrl ?? ""
        concurrencyDraft = String(app.config.general.concurrency)
        batchDraft = String(app.config.general.batchSize)
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            message = ("配置命令执行失败", Solver.describe(error))
        }
        reloadDrafts()
    }

    /// When the active provider changed, auto-save the old provider's draft under its own id,
    /// then load the new provider's key.
    private func syncKeyDraft() {
        guard keyDraftOwner != providerID else { return }
        saveKeyDraft(explicit: false, showAlert: true)
        keyDraft = app.apiKey(for: providerID) ?? ""
        keyDraftOwner = providerID
    }

    /// Saves the key draft under `keyDraftOwner` when it differs from the stored key.
    /// Automatic saves (explicit = false) never clear a stored key with an empty field.
    /// Returns false when the draft could not be saved (validation or storage error).
    @discardableResult
    private func saveKeyDraft(explicit: Bool, showAlert: Bool) -> Bool {
        let id = keyDraftOwner
        guard !id.isEmpty, app.config.providers[id] != nil else { return true }
        let draft = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let stored = app.apiKey(for: id) ?? ""
        if draft == stored { return true }
        if draft.isEmpty && !explicit { return true }
        do {
            try app.setKey(draft, for: id)
            if keyDraftOwner == id { keyDraft = app.apiKey(for: id) ?? "" }
            return true
        } catch {
            let text = Solver.describe(error)
            if showAlert {
                message = ("API Key 未保存", text)
            } else {
                logWarn("API Key 未保存: \(text)")
            }
            return false
        }
    }

    private func saveKey() {
        let id = keyDraftOwner
        let wasConfigured = app.apiKey(for: id) != nil
        guard saveKeyDraft(explicit: true, showAlert: true) else { return }
        switch app.apiKeySource(for: id) {
        case .keychain:
            message = ("API Key 已保存", "已保存到 iOS 钥匙串。")
        case .file:
            message = ("API Key 已保存", "钥匙串不可用（常见于自签安装），已保存到应用内受保护的本地文件。")
        case .none:
            if wasConfigured {
                message = ("API Key 已清除", "当前服务商未配置 API Key。")
            } else {
                message = ("未配置 API Key", "请先输入至少 12 个 ASCII 字符的 API Key。")
            }
        }
    }

    private func saveEndpoint() {
        guard let provider else { return }
        if providerID == "ollama" && !provider.isCustom {
            app.setOllamaEndpoint(endpointDraft)
            reloadDrafts()
            return
        }
        let id = providerID
        let url = endpointDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        run { try app.updateCustomProvider(id) { $0.baseUrl = url } }
    }

    /// Non-zero u32, like the desktop `nonZeroU32` schema.
    private func saveGeneral() {
        guard let concurrency = UInt32(concurrencyDraft.trimmingCharacters(in: .whitespaces)), concurrency > 0,
              let batch = UInt32(batchDraft.trimmingCharacters(in: .whitespaces)), batch > 0 else {
            message = ("全局请求配置操作失败", "请输入大于 0 的整数")
            reloadDrafts()
            return
        }
        var general = app.config.general
        general.concurrency = Int(concurrency)
        general.batchSize = Int(batch)
        app.setGeneral(general)
        reloadDrafts()
    }

    /// Focus left 并发数 / 每批题数: save when the numbers changed; invalid input only restores
    /// those two fields (other drafts such as the endpoint stay as typed).
    private func saveGeneralIfChanged() {
        let general = app.config.general
        guard let concurrency = Int(concurrencyDraft.trimmingCharacters(in: .whitespaces)), concurrency > 0,
              let batch = Int(batchDraft.trimmingCharacters(in: .whitespaces)), batch > 0,
              concurrency <= Int(UInt32.max), batch <= Int(UInt32.max) else {
            message = ("全局请求配置操作失败", "请输入大于 0 的整数")
            concurrencyDraft = String(general.concurrency)
            batchDraft = String(general.batchSize)
            return
        }
        guard concurrency != general.concurrency || batch != general.batchSize else { return }
        var updated = general
        updated.concurrency = concurrency
        updated.batchSize = batch
        app.setGeneral(updated)
    }

    private func addProvider() {
        let name = newProviderName.trimmingCharacters(in: .whitespaces)
        let provider = LLMProvider(name: name, isCustom: true, proto: .openAIChatCompletions,
                                   baseUrl: "https://api.example.com/v1", models: [], chosenModel: nil, extraBody: nil)
        run {
            try app.upsertProvider(provider)
            try app.switchProvider(name)
        }
    }

    private func addModel() {
        guard let current = provider else { return }
        let name = newModelName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let id = providerID
        let index = current.models.count
        run {
            try app.updateCustomProvider(id) { $0.models.append(name) }
            app.switchModel(index)
        }
    }

    private func renameModel() {
        guard let current = provider, let index = editingModel, index < current.models.count else { return }
        let id = providerID
        let name = modelDraft.trimmingCharacters(in: .whitespaces)
        editingModel = nil
        run {
            try app.updateCustomProvider(id) { provider in
                if index < provider.models.count { provider.models[index] = name }
            }
        }
    }

    private func deleteModel(_ index: Int) {
        guard let current = provider, index < current.models.count else { return }
        let id = providerID
        run {
            try app.updateCustomProvider(id) { provider in
                guard index < provider.models.count else { return }
                var chosen = provider.chosenModel
                if chosen == index {
                    chosen = nil
                } else if let selected = chosen, selected > index {
                    chosen = selected - 1
                }
                provider.models.remove(at: index)
                provider.chosenModel = chosen
            }
        }
    }
}

/// Rows of the 模型 section, in order: 「暂无模型」 (no models), the models, 「添加模型」 (custom),
/// 「从 Ollama 获取」 (ollama). Gives each row its place for its own cell background.
private struct ModelRows {
    let models: Int
    let custom: Bool
    let ollama: Bool

    var emptyRow: Int { 0 }
    func modelRow(_ index: Int) -> Int { (models == 0 ? 1 : 0) + index }
    var addRow: Int { (models == 0 ? 1 : models) }
    var ollamaRow: Int { addRow + (custom ? 1 : 0) }
    var count: Int { ollamaRow + (ollama ? 1 : 0) }

    func position(_ row: Int) -> CellPosition { CellPosition.of(index: row, count: count) }
}
