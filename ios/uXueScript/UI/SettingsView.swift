import SwiftUI

/// Replaces TheCourseConfigPanel + TheGeneralPanel + the account tab strip.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @State private var speedDraft = ""
    @State private var cdDraft = ""
    @State private var error: String?
    @State private var confirmAction: ResetAction?
    @State private var busy = false
    @State private var renaming: AccountTab?
    @State private var renameDraft = ""
    @State private var showingNewAccount = false
    @State private var newAccountName = ""
    @State private var closing: AccountTab?

    enum ResetAction: Identifiable {
        case clear, factory
        var id: Int { self == .clear ? 0 : 1 }
    }

    private let logLevels = ["INFO", "DEBUG", "ERROR"]

    var body: some View {
        NavigationStack {
            Form {
                courseSection
                accountsSection
                appearanceSection
                deviceSection
                generalSection
                aboutSection
            }
            .navigationTitle("设置")
            .onAppear(perform: reloadDrafts)
            .alert("操作失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
            .alert(confirmAction == .factory ? "恢复出厂设置" : "清除网页数据",
                   isPresented: Binding(get: { confirmAction != nil }, set: { if !$0 { confirmAction = nil } })) {
                Button("取消", role: .cancel) {}
                Button(confirmAction == .factory ? "确认重置" : "确认清除", role: .destructive) {
                    let factory = confirmAction == .factory
                    busy = true
                    Task {
                        do {
                            try await app.reset(factory: factory)
                        } catch {
                            self.error = Solver.describe(error)
                        }
                        busy = false
                        reloadDrafts()
                    }
                }
            } message: {
                Text(confirmAction == .factory
                     ? "将删除所有账号的登录状态与网页数据，并把所有设置（含 API Key）恢复为默认值。"
                     : "将删除所有账号的登录状态与网页数据，只保留一个新账号；其他设置保持不变。")
            }
            .alert("重命名账号", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("名称", text: $renameDraft)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    if let account = renaming { app.rename(account.id, to: renameDraft) }
                    renaming = nil
                }
            }
            // Desktop asks before deleting a course tab (its login state cannot be restored).
            .alert("确认删除标签页？", isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }),
                   presenting: closing) { account in
                Button("取消", role: .cancel) {}
                Button("确认删除", role: .destructive) {
                    do { try app.close(account.id) } catch { self.error = Solver.describe(error) }
                }
            } message: { account in
                Text("删除「\(account.name)」后，该标签页中正在运行的任务将停止，应用也将无法恢复该标签页的登录状态。")
            }
            .alert("新建账号", isPresented: $showingNewAccount) {
                TextField("名称", text: $newAccountName)
                Button("取消", role: .cancel) {}
                Button("新建") {
                    do { try app.openAccount(name: newAccountName) } catch { self.error = Solver.describe(error) }
                }
            }
        }
    }

    private var courseSection: some View {
        Section {
            LabeledContent("视频倍速") {
                TextField("留空不调整", text: $speedDraft)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveOptions)
            }
            LabeledContent("等待时间（秒）") {
                TextField("留空不等待", text: $cdDraft)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveOptions)
            }
            Button("保存倍速与等待时间", action: saveOptions)
            Toggle("自动静音", isOn: Binding(get: { app.config.options.muteWebview }, set: { value in
                var options = app.config.options
                options.muteWebview = value
                app.setOptions(options)
            }))
            Toggle("使用旧版主页", isOn: Binding(get: { app.config.general.oldHome }, set: { value in
                var general = app.config.general
                general.oldHome = value
                app.setGeneral(general)
            }))
        } header: {
            Text("课程")
        } footer: {
            Text("倍速：例如 2 表示两倍速，播放时保持该倍速；任务点有观看时长要求时自动关闭锁定。等待时间：每次填题、开始任务或发送互动题验证请求前等待，默认 1 秒，上下浮动 25%。修改在下次页面加载时生效；旧版主页在下次点击主页或启动时生效。")
        }
    }

    private var accountsSection: some View {
        Section {
            ForEach(app.accounts) { account in
                Button {
                    app.select(account.id)
                } label: {
                    HStack {
                        Text(account.name).foregroundStyle(.primary)
                        Spacer()
                        if app.isActive(account.id) {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .swipeActions(edge: .trailing) {
                    if app.accounts.count > 1 {
                        Button("关闭", role: .destructive) {
                            closing = account
                        }
                    }
                    Button("重命名") {
                        renameDraft = account.name
                        renaming = account
                    }
                }
            }
            Button {
                newAccountName = app.nextAccountName()
                showingNewAccount = true
            } label: {
                Label("新建账号", systemImage: "plus")
            }
            .disabled(app.accounts.count >= AppModel.accountLimit)
        } header: {
            Text("账号")
        } footer: {
            Text("每个账号使用独立的网页数据（登录状态互不影响），最多 \(AppModel.accountLimit) 个。左滑可重命名或关闭。")
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker("外观", selection: Binding(get: { app.config.device.appearance }, set: { value in
                var device = app.config.device
                device.appearance = value
                app.setDevice(device)
            })) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("外观")
        } footer: {
            Text("只影响应用界面；超星网页按网站原样显示，不做深色反色处理。灵动岛与锁屏实时活动跟随系统外观。")
        }
    }

    private var deviceSection: some View {
        Section {
            Toggle("运行时保持屏幕常亮", isOn: Binding(get: { app.config.device.keepScreenOn }, set: { value in
                var device = app.config.device
                device.keepScreenOn = value
                app.setDevice(device)
            }))
            Toggle("后台保活（静音音频）", isOn: Binding(get: { app.config.device.backgroundAudio }, set: { value in
                var device = app.config.device
                device.backgroundAudio = value
                app.setDevice(device)
            }))
        } header: {
            Text("运行")
        } footer: {
            Text("iOS 会暂停后台应用的网页。任务运行时建议保持应用在前台并常亮；后台保活通过播放静音音频尽量延长运行，但系统仍可能暂停视频或网页进程。")
        }
    }

    private var generalSection: some View {
        Section {
            Picker("日志级别", selection: Binding(get: { app.config.logLevel.uppercased() }, set: { app.setLogLevel($0) })) {
                ForEach(logLevels, id: \.self) { Text($0).tag($0) }
            }
            Button("清除网页数据", role: .destructive) { confirmAction = .clear }
                .disabled(busy)
            Button("恢复出厂设置", role: .destructive) { confirmAction = .factory }
                .disabled(busy)
            if let warning = app.loadWarning {
                Text(warning).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("通用")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("版本", value: AppInfo.version)
            Link("项目主页（GPL-3.0）", destination: URL(string: AppInfo.homepage)!)
        } header: {
            Text("关于")
        } footer: {
            Text("uXueScript iOS 移植版，基于 unraous/uxuescript，以 GPL-3.0 协议发布。本工具仅供自动化测试与学习交流使用，请遵守相关法律法规及平台规定。")
        }
    }

    private func reloadDrafts() {
        speedDraft = app.config.options.lockSpeed.map { Self.format($0) } ?? ""
        cdDraft = app.config.options.switchingCd.map { Self.format($0) } ?? ""
    }

    private static func format(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(value)
    }

    /// Empty disables; otherwise a positive number (desktop `optionalPositiveNumber`).
    private func saveOptions() {
        func parse(_ text: String) -> (ok: Bool, value: Double?) {
            let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            if trimmed.isEmpty { return (true, nil) }
            guard let value = Double(trimmed), value > 0, value.isFinite else { return (false, nil) }
            return (true, value)
        }
        let speed = parse(speedDraft)
        let cd = parse(cdDraft)
        guard speed.ok, cd.ok else {
            error = "请输入大于 0 的数字，或留空关闭"
            reloadDrafts()
            return
        }
        var options = app.config.options
        options.lockSpeed = speed.value
        options.switchingCd = cd.value
        app.setOptions(options)
        reloadDrafts()
    }
}
