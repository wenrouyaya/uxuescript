import SwiftUI

/// Replaces TheAPIPanel + useLLMProviders: provider/model selection, custom OpenAI-compatible
/// providers, endpoint, API key (Keychain / file fallback), connection test, concurrency and batch size.
struct AISettingsView: View {
    @AppStorage(DynamicFontSettings.defaultsKey) private var dynamicFontOCR = true
    @AppStorage(DeepSeekWebSearch.defaultsKey) private var deepSeekWebSearch = false
    @EnvironmentObject private var app: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.pageVisit) private var visit
    /// 1.3 Beta (39): open drawers (SettingsDrawer.swift); every group starts folded.
    @State private var openDrawers: Set<AIDrawer> = []
    /// 1.3 (46): per-drawer open counter. It is bumped only on fold → open, so the drawer title icon
    /// and every row icon replay on each new open (and never on close).
    @State private var drawerReplay: [AIDrawer: Int] = [:]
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
    /// Build 18: every destructive action asks first, every time (no 「不再询问」).
    @State private var pendingDelete: PendingDelete?

    enum PendingDelete: Identifiable {
        case provider(id: String, name: String)
        case model(index: Int, name: String)
        case apiKey(providerID: String)

        var id: String {
            switch self {
            case .provider(let id, _): return "provider-\(id)"
            case .model(let index, _): return "model-\(index)"
            case .apiKey(let id): return "key-\(id)"
            }
        }

        var title: String {
            switch self {
            case .provider(_, let name): return "删除服务商「\(name)」？"
            case .model(_, let name): return "删除模型「\(name)」？"
            case .apiKey: return "删除 API Key？"
            }
        }

        var message: String {
            switch self {
            case .provider: return "服务商将整体移除 · 接口、模型与 API Key 一并清除，操作不可恢复。"
            case .model: return "模型将退出当前服务商列表，操作不可恢复。"
            case .apiKey: return "API Key 清空后自动答题暂不可用，重新配置即可恢复。"
            }
        }
    }

    private var provider: LLMProvider? { app.activeProvider }
    private var providerID: String { app.activeProviderID }

    /// 1.3 Beta (44): model names come and go, so every model row keeps the same model glyph and
    /// takes the next colour of this palette instead (no two adjacent rows look the same).
    private static let modelIconColors: [Color] = [
        .indigo, .blue, .teal, .green, .orange, .purple, .pink, .red, .brown, .cyan,
    ]

    private func modelIconColor(_ index: Int) -> Color {
        let colors = Self.modelIconColors
        return colors[((index % colors.count) + colors.count) % colors.count]
    }

    var body: some View {
        NavigationStack {
            page
            .alert(message?.title ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(message?.body ?? "")
            }
            .alert("新建自定义服务商", isPresented: $showingNewProvider) {
                TextField("名称", text: $newProviderName)
                Button("取消", role: .cancel) { UXSHaptic.play(.soft) }
                Button("新建") { addProvider() }
            } message: {
                Text("自定义接口需兼容 OpenAI Chat Completions 协议；创建后至「模型」添加可用模型。")
            }
            .alert("重命名服务商", isPresented: $showingRename) {
                TextField("名称", text: $renameDraft)
                Button("取消", role: .cancel) { UXSHaptic.play(.soft) }
                Button("保存") {
                    // Save a pending key draft under the old id first; the rename moves it.
                    saveKeyDraft(explicit: false, showAlert: true)
                    run { try app.renameProvider(providerID, to: renameDraft) }
                }
            }
            .alert("添加模型", isPresented: $showingNewModel) {
                TextField("模型 ID，例如 glm-4.7-flash", text: $newModelName)
                Button("取消", role: .cancel) { UXSHaptic.play(.soft) }
                Button("添加") { addModel() }
            } message: {
                Text("模型 ID 需与服务商控制台保持一致，逐字精确。")
            }
            .alert(pendingDelete?.title ?? "", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                   presenting: pendingDelete) { item in
                Button("取消", role: .cancel) { UXSHaptic.play(.soft) }
                Button("删除", role: .destructive) { performDelete(item) }
            } message: { item in
                Text(item.message)
            }
            .alert("重命名模型", isPresented: Binding(get: { editingModel != nil }, set: { if !$0 { editingModel = nil } })) {
                TextField("模型 ID", text: $modelDraft)
                Button("取消", role: .cancel) { UXSHaptic.play(.soft) }
                Button("保存") { renameModel() }
            }
        }
    }

    /// Build 18: the page and its lifecycle hooks, split out of `body` (the added delete
    /// confirmation made the single expression too slow to type-check).
    private var page: some View {
        VStack(spacing: 0) {
            UXSTopBar("AI 设置", leading: .home)
            GlassPageStack {
                // 1.2 Beta (27): 「答题方式」 API / DeepSeek 网页版（实验）, default API.
                // 1.3 Beta (39): each group is a drawer (title row + summary; tap to open / fold).
                SolverModeSection(order: 0, open: isOpen(.solver), replay: replay(.solver), toggle: { toggleDrawer(.solver) })
                    .environment(\.drawerReplay, replay(.solver))
                providerSection
                connectionSection
                globalSection
                // 1.2 Beta (30): 本地答案缓存 (default on; clear asks first).
                AnswerCacheSection(order: 5, open: isOpen(.cache), replay: replay(.cache), toggle: { toggleDrawer(.cache) })
                    .environment(\.drawerReplay, replay(.cache))
            }
        }
        .workspacePage(.ai)
        // 1.4.5 (55): 识别本页题目紧凑胶囊放在固定顶栏右侧空闲区。
        .overlay(alignment: .topTrailing) {
            if let session = app.activeSession {
                ManualAnswerDock(session: session, placement: .topBarTrailing)
            }
        }
        // 1.3 (46): result feedback — success / error / warning, only when a result message changes.
        .uxsHaptic(trigger: message?.title) { _, new in
            guard let new else { return nil }
            if new.contains("成功") || new.contains("已保存") { return .success }
            if new.contains("失败") || new.contains("未保存") || new.contains("未配置") { return .error }
            return .warning
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar {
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
    }

    // MARK: Sections

    // MARK: Drawers (1.3 Beta (39))

    private func isOpen(_ drawer: AIDrawer) -> Bool { openDrawers.contains(drawer) }
    private func replay(_ drawer: AIDrawer) -> Int { drawerReplay[drawer] ?? 0 }

    /// Opens / folds one group with the system spring (none under 减弱动态效果 / 「全部动画」 off).
    /// 1.3 (46): rewritten trigger — every fold → open bumps this drawer's replay token and clears
    /// only its own page-visit marks (the page-level `visit` is now really provided by UXSApp), so
    /// both the mounted title row and the rebuilt content rows replay; closing only folds.
    private func toggleDrawer(_ drawer: AIDrawer) {
        let wasOpen = openDrawers.contains(drawer)
        if !wasOpen {
            drawerReplay[drawer, default: 0] += 1
            visit?.reset(keysMatching: drawer.iconNamespace)
        }
        UXSHaptic.play(wasOpen ? .soft : .light)
        let reduce = !app.config.features.animates(reduceMotion: systemReduceMotion)
        withAnimation(AIDrawer.animation(reduceMotion: reduce)) {
            if wasOpen {
                openDrawers.remove(drawer)
            } else {
                openDrawers.insert(drawer)
            }
        }
    }

    private var providerSummary: String {
        guard let provider else { return "未选择" }
        let model = provider.chosenModel.flatMap { index in
            index >= 0 && index < provider.models.count ? provider.models[index] : nil
        }
        let displayName = providerID == "deepseek" && !provider.isCustom ? "DeepSeek（新功能）" : provider.name
        return model.map { "\(displayName) · \($0)" } ?? displayName
    }

    private var connectionSummary: String {
        app.apiKeySource(for: providerID) == .none ? "API Key 未配置" : "API Key 已配置"
    }

    private var globalSummary: String {
        "并发 \(app.config.general.concurrency) · 每批 \(app.config.general.batchSize)"
    }

    private var providerFooter: String {
        let models = provider?.isCustom == true ? SettingsFooters.customModels : SettingsFooters.builtinModels
        return "\(SettingsFooters.provider)\n\(models)"
    }

    private var providerSection: some View {
        let open = isOpen(.provider)
        return GlassSection(nil, footer: open ? providerFooter : nil, order: 1) {
            DrawerHeaderRow(title: AIDrawer.provider.title, summary: providerSummary, open: open,
                            symbol: "square.grid.2x2.fill", color: .purple, replay: replay(.provider)) { toggleDrawer(.provider) }
            if open {
                providerRows
                modelRows
            }
        }
        .environment(\.rowIconNamespace, AIDrawer.provider.iconNamespace)
        .environment(\.drawerReplay, replay(.provider))
        .uxsHaptic(.selection, trigger: providerID)
    }

    @ViewBuilder
    private var providerRows: some View {
            MenuPickerRow("服务商", selection: Binding(get: { providerID }, set: { id in
                run { try app.switchProvider(id) }
            })) {
                ForEach(app.sortedProviders) { item in
                    Text(item.provider.isCustom ? "\(item.provider.name)（自定义）" : (item.id == "deepseek" ? "DeepSeek（新功能）" : item.provider.name)).tag(item.id)
                }
            } label: {
                SettingsIcon("服务商", symbol: "person.2.fill", color: .purple)
            }
            .iconRow()
            if let provider, provider.isCustom {
                MenuPickerRow("协议", selection: Binding(get: { provider.proto }, set: { value in
                    let id = providerID
                    run { try app.updateCustomProvider(id) { $0.proto = value } }
                })) {
                    ForEach(LLMProtocol.allCases) { item in Text(item.title).tag(item) }
                } label: {
                    SettingsIcon("协议", symbol: "arrow.up.and.down.text.horizontal", color: .indigo)
                }
                .iconRow()
                Button {
                    renameDraft = provider.name
                    showingRename = true
                } label: {
                    SettingsIcon("重命名服务商", symbol: "textformat", color: .gray)
                }
                .cellButton()
                .iconRow()
                Button("删除服务商", role: .destructive) {
                    // Build 18: asks first (`performDelete` does the removal on 删除).
                    UXSHaptic.play(.rigid)
                    pendingDelete = .provider(id: providerID, name: provider.name)
                }
                .cellButton()
            }
            Button {
                newProviderName = ""
                showingNewProvider = true
            } label: {
                SettingsIcon("新建自定义服务商", symbol: "person.crop.circle.badge.plus", color: .green)
            }
            .cellButton()
            .iconRow()
    }

    @ViewBuilder
    private var modelRows: some View {
            if let provider {
                if provider.models.isEmpty {
                    Text("暂无模型").foregroundStyle(.secondary)
                }
                ForEach(Array(provider.models.enumerated()), id: \.offset) { index, model in
                    Button {
                        UXSHaptic.play(.selection)
                        app.switchModel(index)
                    } label: {
                        HStack {
                            SettingsIcon(model, symbol: "square.stack.3d.up.fill",
                                         color: modelIconColor(index))
                                .foregroundStyle(.primary)
                            Spacer()
                            if provider.chosenModel == index {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                    .cellButton()
                    .iconRow()
                    .rowSwipeActions(provider.isCustom ? modelActions(index: index, model: model) : [])
                }
                Toggle(isOn: $dynamicFontOCR) {
                    HStack(spacing: 8) {
                        SettingsIcon("动态字体识别", symbol: "text.bubble.fill", color: .teal,
                                     replay: dynamicFontOCR ? 1 : 0)
                        Text("实验")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.teal.opacity(0.18), in: Capsule())
                            .foregroundStyle(.teal)
                    }
                }
                .toggleStyle(RowToggleStyle())
                .cellButton()
                .iconRow()
                .uxsHaptic(trigger: dynamicFontOCR) { _, new in new ? .light : .soft }
                Text("实验性：静态字体表未命中时，在本机识别混淆字形；识别失败或超时会自动回退原解密结果，不影响答题与联网搜索。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
                if providerID == "deepseek" && !provider.isCustom {
                    Toggle(isOn: $deepSeekWebSearch) {
                        HStack(spacing: 8) {
                            SettingsIcon("联网搜索", symbol: "magnifyingglass", color: .orange,
                                         replay: deepSeekWebSearch ? 1 : 0)
                            Text("实验")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.orange.opacity(0.18), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                    }
                    .toggleStyle(RowToggleStyle())
                    .cellButton()
                    .iconRow()
                    .uxsHaptic(trigger: deepSeekWebSearch) { _, new in new ? .light : .soft }
                    let model = provider.chosenModel.flatMap { $0 >= 0 && $0 < provider.models.count ? provider.models[$0] : nil }
                    Text("实验性：仅 DeepSeek 官方接口的 deepseek-flash 验证过。模型可能不发起搜索、搜索无结果或失败，网页资料也可能过时或有误；遇到这些情况会自动按普通模式继续。联网会增加等待时间，并可能产生额外费用。\(model != nil && model != "deepseek-flash" ? "当前模型尚未验证，建议使用 deepseek-flash。" : "")")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                }
                if provider.isCustom {
                    Button {
                        newModelName = ""
                        showingNewModel = true
                    } label: {
                        SettingsIcon("添加模型", symbol: "sparkle", color: .green)
                    }
                    .cellButton()
                    .iconRow()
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
                        HStack(spacing: 8) {
                            SettingsIcon("从 Ollama 获取模型列表", symbol: "arrow.up.and.down.circle.fill", color: .blue)
                            if fetching { ProgressView().controlSize(.small) }
                        }
                    }
                    .disabled(fetching)
                    .cellButton()
                    .iconRow()
                }
            }
    }

    /// Swipe actions of a custom model row: 删除 at the trailing edge, then 重命名.
    private func modelActions(index: Int, model: String) -> [RowSwipeAction] {
        [
            RowSwipeAction("删除", role: .destructive) {
                UXSHaptic.play(.rigid)
                pendingDelete = .model(index: index, name: model)
            },
            RowSwipeAction("重命名") {
                modelDraft = model
                editingModel = index
            },
        ]
    }

    private var connectionSection: some View {
        let open = isOpen(.connection)
        return GlassSection(nil, footer: open ? "\(SettingsFooters.connection)\n\(RunNotices.aiFooter)" : nil, order: 3) {
            DrawerHeaderRow(title: AIDrawer.connection.title, summary: connectionSummary, open: open,
                            symbol: "checkmark.seal.fill", color: .green, replay: replay(.connection)) { toggleDrawer(.connection) }
            if open, let provider {
                let editable = provider.isCustom || providerID == "ollama"
                LabeledContent {
                    TextField("https://api.example.com/v1/chat/completions", text: $endpointDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.done)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .focused($fieldFocus, equals: .endpoint)
                        .disabled(!editable)
                        .foregroundStyle(editable ? Color.primary : Color.secondary)
                        .onSubmit(saveEndpoint)
                } label: {
                    SettingsIcon("接口地址", symbol: "paperplane.fill", color: .blue)
                }
                .iconRow()
                if editable {
                    Button("保存接口地址", action: saveEndpoint)
                        .cellButton()
                }
                // Build 12: a titled row (the bare SecureField rendered as an empty, tall row on
                // device — no visible placeholder). Title leading, field trailing, one line high.
                LabeledContent {
                    SecureField("粘贴 API Key", text: $keyDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .focused($keyFocused)
                        .onSubmit(saveKey)
                } label: {
                    SettingsIcon("API Key", symbol: "lock.shield.fill", color: .green)
                }
                .iconRow()
                HStack {
                    Button("保存 API Key", action: saveKey)
                        .cellButton()
                    Spacer()
                    keyStatus
                }
                Button {
                    UXSHaptic.play(.medium)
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
            }
        }
        .environment(\.rowIconNamespace, AIDrawer.connection.iconNamespace)
        .environment(\.drawerReplay, replay(.connection))
    }

    private var globalSection: some View {
        let open = isOpen(.global)
        return GlassSection(nil, footer: open ? SettingsFooters.global : nil, order: 4) {
            DrawerHeaderRow(title: AIDrawer.global.title, summary: globalSummary, open: open,
                            symbol: "timer", color: .teal, replay: replay(.global)) { toggleDrawer(.global) }
            if open { globalRows }
        }
        .environment(\.rowIconNamespace, AIDrawer.global.iconNamespace)
        .environment(\.drawerReplay, replay(.global))
    }

    @ViewBuilder
    private var globalRows: some View {
            LabeledContent {
                TextField("10", text: $concurrencyDraft)
                    .keyboardType(.numberPad)
                    .focused($fieldFocus, equals: .concurrency)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveGeneral)
            } label: {
                SettingsIcon("请求并发数", symbol: "gauge.with.needle", color: .teal)
            }
            .iconRow()
            LabeledContent {
                TextField("5", text: $batchDraft)
                    .keyboardType(.numberPad)
                    .focused($fieldFocus, equals: .batch)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveGeneral)
            } label: {
                SettingsIcon("每批题数", symbol: "number", color: .orange)
            }
            .iconRow()
            Button("保存") {
                fieldFocus = nil
                saveGeneral()
            }
            .cellButton()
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
            message = ("配置没改成功", Solver.describe(error))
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
                message = ("API Key 没保存", text)
            } else {
                logWarn("API Key 未保存: \(text)")
            }
            return false
        }
    }

    private func saveKey() {
        let id = keyDraftOwner
        // Build 18: an empty field over a saved key deletes it — ask first.
        if keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, app.apiKey(for: id) != nil {
            UXSHaptic.play(.rigid)
            pendingDelete = .apiKey(providerID: id)
            return
        }
        commitKey(id)
    }

    private func commitKey(_ id: String) {
        let wasConfigured = app.apiKey(for: id) != nil
        guard saveKeyDraft(explicit: true, showAlert: true) else { return }
        switch app.apiKeySource(for: id) {
        case .keychain:
            message = ("API Key 已保存", "已经放进 iOS 钥匙串。")
        case .file:
            message = ("API Key 已保存", "系统钥匙串不可用（自签环境常见），已安全存至应用内受保护文件。")
        case .none:
            if wasConfigured {
                message = ("API Key 已清除", "当前服务商还没有配置 API Key。")
            } else {
                message = ("还没配置 API Key", "请先输入至少 12 个 ASCII 字符的 API Key。")
            }
        }
    }

    private func saveEndpoint() {
        guard let provider else { return }
        if providerID == "ollama" && !provider.isCustom {
            app.setOllamaEndpoint(endpointDraft)
            UXSHaptic.play(.medium)
            reloadDrafts()
            return
        }
        let id = providerID
        let url = endpointDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        run { try app.updateCustomProvider(id) { $0.baseUrl = url } }
        if app.config.providers[id]?.baseUrl == url { UXSHaptic.play(.medium) }
    }

    /// Non-zero u32, like the desktop `nonZeroU32` schema.
    private func saveGeneral() {
        guard let concurrency = UInt32(concurrencyDraft.trimmingCharacters(in: .whitespaces)), concurrency > 0,
              let batch = UInt32(batchDraft.trimmingCharacters(in: .whitespaces)), batch > 0 else {
            message = ("请求配置没改成", "请输入大于 0 的整数")
            reloadDrafts()
            return
        }
        var general = app.config.general
        general.concurrency = Int(concurrency)
        general.batchSize = Int(batch)
        app.setGeneral(general)
        UXSHaptic.play(.medium)
        reloadDrafts()
    }

    /// Focus left 并发数 / 每批题数: save when the numbers changed; invalid input only restores
    /// those two fields (other drafts such as the endpoint stay as typed).
    private func saveGeneralIfChanged() {
        let general = app.config.general
        guard let concurrency = Int(concurrencyDraft.trimmingCharacters(in: .whitespaces)), concurrency > 0,
              let batch = Int(batchDraft.trimmingCharacters(in: .whitespaces)), batch > 0,
              concurrency <= Int(UInt32.max), batch <= Int(UInt32.max) else {
            message = ("请求配置没改成", "请输入大于 0 的整数")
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
        UXSHaptic.play(.medium)
        let name = newProviderName.trimmingCharacters(in: .whitespaces)
        let provider = LLMProvider(name: name, isCustom: true, proto: .openAIChatCompletions,
                                   baseUrl: "https://api.example.com/v1", models: [], chosenModel: nil, extraBody: nil)
        run {
            try app.upsertProvider(provider)
            try app.switchProvider(name)
        }
    }

    private func addModel() {
        UXSHaptic.play(.medium)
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
        UXSHaptic.play(.medium)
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

    /// Runs a destructive action after its confirmation.
    private func performDelete(_ item: PendingDelete) {
        UXSHaptic.play(.heavy)
        switch item {
        case .provider(let id, _):
            // Remove by id (the dictionary key the API key is stored under), not by name.
            run {
                if let first = app.sortedProviders.first(where: { $0.id != id }) {
                    try app.switchProvider(first.id)
                }
                try app.removeProvider(id)
            }
        case .model(let index, _):
            deleteModel(index)
        case .apiKey(let id):
            guard keyDraftOwner == id else { return }
            keyDraft = ""
            commitKey(id)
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
