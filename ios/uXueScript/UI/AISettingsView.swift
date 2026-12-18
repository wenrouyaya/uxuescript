import SwiftUI

/// Replaces TheAPIPanel + useLLMProviders: provider/model selection, custom OpenAI-compatible
/// providers, endpoint, API key (Keychain), connection test, concurrency and batch size.
struct AISettingsView: View {
    @EnvironmentObject private var app: AppModel
    @State private var keyDraft = ""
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
            .navigationTitle("AI 设置")
            .onAppear(perform: reloadDrafts)
            .onChange(of: app.activeProviderID) { _, _ in reloadDrafts() }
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
                Button("保存") { run { try app.renameProvider(providerID, to: renameDraft) } }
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
                run { try app.switchProvider(app.config.providers[id]?.name ?? id) }
            })) {
                ForEach(app.sortedProviders) { item in
                    Text(item.provider.isCustom ? "\(item.provider.name)（自定义）" : item.provider.name).tag(item.id)
                }
            }
            if let provider, provider.isCustom {
                Picker("协议", selection: Binding(get: { provider.proto }, set: { value in
                    var copy = provider
                    copy.proto = value
                    run { try app.upsertProvider(copy) }
                })) {
                    ForEach(LLMProtocol.allCases) { item in Text(item.title).tag(item) }
                }
                Button("重命名服务商") {
                    renameDraft = provider.name
                    showingRename = true
                }
                Button("删除服务商", role: .destructive) {
                    run {
                        let name = provider.name
                        if let first = app.sortedProviders.first(where: { $0.id != providerID }) {
                            try app.switchProvider(first.provider.name)
                        }
                        try app.removeProvider(name)
                    }
                }
            }
            Button {
                newProviderName = ""
                showingNewProvider = true
            } label: {
                Label("新建自定义服务商", systemImage: "plus")
            }
        } header: {
            Text("服务商")
        } footer: {
            Text("从列表选择用于 AI 答题的服务商。含图片的题目需要所选模型支持视觉输入。")
        }
    }

    private var modelSection: some View {
        Section {
            if let provider {
                if provider.models.isEmpty {
                    Text("暂无模型").foregroundStyle(.secondary)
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
                    .swipeActions(edge: .trailing) {
                        if provider.isCustom {
                            Button("删除", role: .destructive) { deleteModel(index) }
                            Button("重命名") {
                                modelDraft = model
                                editingModel = index
                            }
                        }
                    }
                }
                if provider.isCustom {
                    Button {
                        newModelName = ""
                        showingNewModel = true
                    } label: {
                        Label("添加模型", systemImage: "plus")
                    }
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
                }
            }
        } header: {
            Text("模型")
        } footer: {
            Text(provider?.isCustom == true ? "左滑模型可重命名或删除。" : "内置服务商的模型列表随版本更新。")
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
                    .disabled(!editable)
                    .foregroundStyle(editable ? Color.primary : Color.secondary)
                    .onSubmit(saveEndpoint)
                if editable {
                    Button("保存接口地址", action: saveEndpoint)
                }
                SecureField("API Key", text: $keyDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(saveKey)
                HStack {
                    Button("保存 API Key", action: saveKey)
                    Spacer()
                    Text(app.apiKey(for: providerID) == nil ? "未配置" : "已配置")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button {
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
            }
        } header: {
            Text("接口")
        } footer: {
            Text("Endpoint 填写完整的请求地址。API Key 保存在 iOS 钥匙串，需至少 12 个 ASCII 字符；留空保存即清除。")
        }
    }

    private var globalSection: some View {
        Section {
            LabeledContent("请求并发数") {
                TextField("10", text: $concurrencyDraft)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveGeneral)
            }
            LabeledContent("每批题数") {
                TextField("5", text: $batchDraft)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveGeneral)
            }
            Button("保存", action: saveGeneral)
        } header: {
            Text("全局")
        } footer: {
            Text("并发：同时发送的答题请求上限，默认 10；遇到限流后本次求解降为串行重试。每批题数默认 5，题目较长或含图片时可减小。修改从下一次求解生效。")
        }
    }

    // MARK: Actions

    private func reloadDrafts() {
        keyDraft = app.apiKey(for: providerID) ?? ""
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

    private func saveKey() {
        run { try app.setKey(keyDraft) }
    }

    private func saveEndpoint() {
        guard let provider else { return }
        if providerID == "ollama" && !provider.isCustom {
            app.setOllamaEndpoint(endpointDraft)
            reloadDrafts()
            return
        }
        var copy = provider
        copy.baseUrl = endpointDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        run { try app.upsertProvider(copy) }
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
        guard var copy = provider else { return }
        let name = newModelName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        copy.models.append(name)
        run {
            try app.upsertProvider(copy)
            app.switchModel(copy.models.count - 1)
        }
    }

    private func renameModel() {
        guard var copy = provider, let index = editingModel, index < copy.models.count else { return }
        copy.models[index] = modelDraft.trimmingCharacters(in: .whitespaces)
        editingModel = nil
        run { try app.upsertProvider(copy) }
    }

    private func deleteModel(_ index: Int) {
        guard var copy = provider, index < copy.models.count else { return }
        var chosen = copy.chosenModel
        if chosen == index {
            chosen = nil
        } else if let current = chosen, current > index {
            chosen = current - 1
        }
        copy.models.remove(at: index)
        copy.chosenModel = chosen
        run { try app.upsertProvider(copy) }
    }
}
