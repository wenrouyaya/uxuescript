import SwiftUI

/// Replaces TheCourseConfigPanel + TheGeneralPanel + the account tab strip.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    /// Build 17: 倍速 / 等待时间 are iOS-style inline wheel pickers (tap the row → a wheel opens
    /// under it; one open at a time). No keyboard, no slider. Saved shortly after the wheel stops.
    @State private var speedIndex = 0
    @State private var waitIndex = CourseOptionStops.waitIndex(CourseOptionStops.waitDefault)
    @State private var openWheel: CourseWheel?
    @State private var saveToken = 0
    @State private var error: String?
    @State private var confirmAction: ResetAction?
    @State private var busy = false
    @State private var renaming: AccountTab?
    @State private var renameDraft = ""
    @State private var showingNewAccount = false
    @State private var newAccountName = ""
    @State private var closing: AccountTab?
    @State private var noting: AccountTab?
    @State private var noteDraft = ""
    @State private var nicknameDraft = ""
    @FocusState private var focus: Field?

    enum Field: Hashable { case nickname }

    enum CourseWheel: Hashable { case speed, wait }

    enum ResetAction: Identifiable {
        case clear, factory
        var id: Int { self == .clear ? 0 : 1 }
    }

    private let logLevels = ["INFO", "DEBUG", "ERROR"]

    var body: some View {
        NavigationStack {
            GlassPageStack {
                courseSection
                accountsSection
                welcomeSection
                deviceSection
                generalSection
                aboutSection
            }
            .workspacePage(.settings)
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { WelcomeButton() }
                KeyboardDoneToolbar(visible: focus != nil) { focus = nil }
            }
            .onAppear {
                clampSavedOptions()
                reloadDrafts()
            }
            .onDisappear {
                commit(focus)
                // A wheel change still waiting for its debounce is saved now; the wheel closes.
                saveOptions()
                openWheel = nil
            }
            .onChange(of: focus) { old, new in
                // Leaving a field saves it (number pads have no return key).
                if let old, old != new { commit(old) }
            }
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
            .alert("账号备注", isPresented: Binding(get: { noting != nil }, set: { if !$0 { noting = nil } })) {
                TextField("例如：我的账号", text: $noteDraft)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    if let account = noting { app.setNote(account.id, to: noteDraft) }
                    noting = nil
                }
            } message: {
                Text("只显示在欢迎区，代替「账号 N」；留空则显示「账号 N」。")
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
        GlassSection("课程", footer: "倍速：不调整，或 1.0 / 1.5 / 2.0 倍速，播放时保持该倍速；任务点有观看时长要求时自动关闭锁定。等待时间：每次填题、开始任务或发送互动题验证请求前等待，0–10 秒（0 为不等待），默认 1 秒，上下浮动 25%。轻点一行展开滚轮，上下滚动选择，停下即保存；修改在下次页面加载时生效；旧版主页在下次点击主页或启动时生效。", order: 0) {
            wheelRow(.speed, title: "视频倍速", symbol: "gauge.with.dots.needle.67percent", color: .blue,
                     value: CourseOptionStops.speedLabel(speedIndex))
            if openWheel == .speed {
                wheel("视频倍速", selection: $speedIndex) {
                    ForEach(0...CourseOptionStops.speedMaxIndex, id: \.self) { index in
                        Text(CourseOptionStops.speedLabel(index)).tag(index)
                    }
                }
            }
            wheelRow(.wait, title: "等待时间", symbol: "timer", color: .orange,
                     value: CourseOptionStops.waitLabel(atIndex: waitIndex))
            if openWheel == .wait {
                wheel("等待时间", selection: $waitIndex) {
                    ForEach(0...CourseOptionStops.waitMaxIndex, id: \.self) { index in
                        Text(CourseOptionStops.waitLabel(atIndex: index)).tag(index)
                    }
                }
            }
            Toggle(isOn: Binding(get: { app.config.options.muteWebview }, set: { value in
                var options = app.config.options
                options.muteWebview = value
                app.setOptions(options)
            })) {
                SettingsIcon("自动静音", symbol: "speaker.slash.fill", color: .pink)
            }
            .iconRow()
            Toggle(isOn: Binding(get: { app.config.general.oldHome }, set: { value in
                var general = app.config.general
                general.oldHome = value
                app.setGeneral(general)
            })) {
                SettingsIcon("使用旧版主页", symbol: "house.fill", color: .gray)
            }
            .iconRow()
        }
        .onChange(of: speedIndex) { _, _ in scheduleSave() }
        .onChange(of: waitIndex) { _, _ in scheduleSave() }
    }

    /// Like an iOS Settings / Clock date row: title (icon badge) on the left, the current value on
    /// the right (accent colour while its wheel is open). Tapping toggles the wheel under it; opening
    /// one closes the other.
    private func wheelRow(_ wheel: CourseWheel, title: String, symbol: String, color: Color, value: String) -> some View {
        let open = openWheel == wheel
        return Button {
            withAnimation(.snappy(duration: 0.3)) { openWheel = open ? nil : wheel }
            // Closing a wheel saves at once (no wait for the debounce).
            if open { saveOptions() }
        } label: {
            HStack {
                SettingsIcon(title, symbol: symbol, color: color)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(value)
                    .monospacedDigit()
                    .foregroundStyle(open ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: value)
            }
        }
        .cellButton()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityHint(open ? "轻点收起滚轮" : "轻点展开滚轮选择")
        .iconRow()
    }

    /// The inline wheel under its row (`.wheel` picker, scroll up / down).
    private func wheel<Options: View>(_ title: String, selection: Binding<Int>,
                                      @ViewBuilder options: () -> Options) -> some View {
        Picker(title, selection: selection) { options() }
            .pickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .frame(height: 180)
            .clipped()
            .transition(.opacity)
    }

    private var accountsSection: some View {
        GlassSection("账号", footer: "每个账号使用独立的网页数据（登录状态互不影响），最多 \(AppModel.accountLimit) 个。左滑（或长按）可重命名、设置备注或关闭；备注只显示在欢迎区。", order: 1) {
            ForEach(app.accounts) { account in
                Button {
                    app.select(account.id)
                } label: {
                    HStack {
                        Text(account.name).foregroundStyle(.primary)
                        if let note = account.note, !note.isEmpty {
                            Text("备注：\(note)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if app.isActive(account.id) {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .cellButton()
                .rowSwipeActions(accountActions(account))
            }
            Button {
                newAccountName = app.nextAccountName()
                showingNewAccount = true
            } label: {
                Label("新建账号", systemImage: "plus")
            }
            .disabled(app.accounts.count >= AppModel.accountLimit)
            .cellButton()
        }
    }

    /// Trailing swipe actions of an account row, the first at the trailing edge (like the old
    /// `swipeActions`: 关闭 · 重命名 · 备注).
    private func accountActions(_ account: AccountTab) -> [RowSwipeAction] {
        var actions: [RowSwipeAction] = []
        if app.accounts.count > 1 {
            actions.append(RowSwipeAction("关闭", role: .destructive) { closing = account })
        }
        actions.append(RowSwipeAction("重命名") {
            renameDraft = account.name
            renaming = account
        })
        actions.append(RowSwipeAction("备注", tint: .indigo) {
            noteDraft = account.note ?? ""
            noting = account
        })
        return actions
    }

    private var welcomeSection: some View {
        GlassSection("欢迎区与外观", footer: "欢迎区的问候语会带上这个称呼，例如「小明，早上好呀」，只保存在本机。「页面入场动画」：进入欢迎区和进度、AI 设置、设置、日志页时，卡片和内容依次浮现；关闭后立即显示（「欢迎回来」开场保留）。「动画速度」：快 / 标准 / 柔和，调整入场的间隔与时长（「欢迎回来」开场不变）。「背景配色」用于欢迎区和进度、AI 设置、设置、日志页（课程网页不变）；「随时间」按早晨、下午、夜晚变化。系统开启「减弱动态效果」时始终不播放。", order: 2) {
            LabeledContent {
                TextField("留空不显示", text: $nicknameDraft)
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    .focused($focus, equals: .nickname)
                    .onSubmit(saveNickname)
            } label: {
                SettingsIcon("称呼", symbol: "person.fill", color: .blue)
            }
            .iconRow()
            Toggle(isOn: Binding(get: { app.config.welcome.pageAnimations }, set: { value in
                var welcome = app.config.welcome
                welcome.pageAnimations = value
                app.setWelcome(welcome)
            })) {
                SettingsIcon("页面入场动画", symbol: "sparkles", color: .indigo)
            }
            .iconRow()
            MenuPickerRow("动画速度", selection: Binding(get: { app.config.welcome.animationSpeed }, set: { value in
                var welcome = app.config.welcome
                guard welcome.animationSpeed != value else { return }
                welcome.animationSpeed = value
                app.setWelcome(welcome)
            })) {
                ForEach(AnimationSpeed.allCases) { speed in
                    Text(speed.title).tag(speed)
                }
            } label: {
                SettingsIcon("动画速度", symbol: "gauge.with.dots.needle.67percent", color: .teal)
            }
            .iconRow()
            .disabled(!app.config.welcome.pageAnimations)
            .opacity(app.config.welcome.pageAnimations ? 1 : 0.5)
            MenuPickerRow("背景配色", selection: Binding(get: { app.config.welcome.background }, set: { value in
                var welcome = app.config.welcome
                guard welcome.background != value else { return }
                welcome.background = value
                app.setWelcome(welcome)
            })) {
                ForEach(BackgroundPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            } label: {
                SettingsIcon("背景配色", symbol: "paintpalette.fill", color: .pink)
            }
            .iconRow()
        }
    }

    private var deviceSection: some View {
        GlassSection("运行", footer: "iOS 会暂停后台应用的网页。「静音音频」只保住应用本身；「后台保活（实验性）」在课程网页里播放听不见的音频，并让课程视频以 1% 音量（不静音）播放，尽量让网页在后台和锁屏时继续运行。运行中每 10 秒在「日志」记录一次心跳，可用来检查后台是否被暂停。如果听到课程声音，请关闭此项。", order: 3) {
            Toggle(isOn: Binding(get: { app.config.device.keepScreenOn }, set: { value in
                var device = app.config.device
                device.keepScreenOn = value
                app.setDevice(device)
            })) {
                SettingsIcon("运行时保持屏幕常亮", symbol: "sun.max.fill", color: .blue)
            }
            .iconRow()
            Toggle(isOn: Binding(get: { app.config.device.backgroundAudio }, set: { value in
                var device = app.config.device
                device.backgroundAudio = value
                app.setDevice(device)
            })) {
                SettingsIcon("后台保活（静音音频 · 实验性）", symbol: "waveform", color: .green)
            }
            .iconRow()
            Toggle(isOn: Binding(get: { app.config.device.pageKeepAlive }, set: { value in
                var device = app.config.device
                device.pageKeepAlive = value
                app.setDevice(device)
            })) {
                SettingsIcon("后台保活（实验性）", symbol: "bolt.fill", color: .green)
            }
            .iconRow()
        }
    }

    private var generalSection: some View {
        GlassSection("通用", order: 4) {
            MenuPickerRow("日志级别", selection: Binding(get: { app.config.logLevel.uppercased() }, set: { app.setLogLevel($0) })) {
                ForEach(logLevels, id: \.self) { Text($0).tag($0) }
            }
            Button("清除网页数据", role: .destructive) { confirmAction = .clear }
                .disabled(busy)
                .cellButton()
            Button("恢复出厂设置", role: .destructive) { confirmAction = .factory }
                .disabled(busy)
                .cellButton()
            if let warning = app.loadWarning {
                Text(warning).font(.footnote).foregroundStyle(.red)
            }
        }
    }

    private var aboutSection: some View {
        GlassSection("关于", footer: "uXueScript iOS 移植版，基于 unraous/uxuescript，以 GPL-3.0 协议发布。本工具仅供自动化测试与学习交流使用，请遵守相关法律法规及平台规定。", order: 5) {
            LabeledContent("版本", value: "正式版 \(AppInfo.version) (\(AppInfo.build))")
            LabeledContent("脚本版本", value: AppInfo.coreVersion)
            LabeledContent("作者", value: "柔温温 · Hark")
            Link("项目主页（GPL-3.0）", destination: URL(string: AppInfo.homepage)!)
                .cellButton()
        }
    }

    private func commit(_ field: Field?) {
        switch field {
        case .nickname?: saveNickname()
        case nil: break
        }
    }

    private func saveNickname() {
        var welcome = app.config.welcome
        let value = nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard welcome.nickname != value else { return }
        welcome.nickname = value
        app.setWelcome(welcome)
    }

    /// Assigns only what changed, so entering the page does not re-render it in its first frame.
    private func reloadDrafts() {
        let nickname = app.config.welcome.nickname
        let speed = CourseOptionStops.speedIndex(app.config.options.lockSpeed)
        let wait = CourseOptionStops.waitIndex(app.config.options.switchingCd)
        if nicknameDraft != nickname { nicknameDraft = nickname }
        if speedIndex != speed { speedIndex = speed }
        if waitIndex != wait { waitIndex = wait }
    }

    /// Build 16: a saved 倍速 that is not one of the stops (old free-text value, e.g. 3 or 1.25)
    /// becomes the nearest stop, anything above 2.0 becomes 2.0; 等待时间 above 10 s becomes 10 s.
    /// Written back only when it changes something.
    private func clampSavedOptions() {
        var options = app.config.options
        options.lockSpeed = CourseOptionStops.clampedSpeed(options.lockSpeed)
        options.switchingCd = CourseOptionStops.clampedWait(options.switchingCd)
        if options != app.config.options { app.setOptions(options) }
    }

    /// Build 17: saves 0.4 s after the wheel stops changing (one save per pick, not per tick).
    private func scheduleSave() {
        saveToken += 1
        let token = saveToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard token == saveToken else { return }
            saveOptions()
        }
    }

    /// Saves the wheel selections (only what changed): 倍速 stop → nil / 1.0 / 1.5 / 2.0,
    /// 等待时间 index 0 → nil (不等待), else 0.5…10 s.
    /// A wheel still where the saved value puts it leaves that value untouched (e.g. a saved 3.3 s
    /// shows as 3.5 s but is only rewritten when the wheel is moved).
    private func saveOptions() {
        var options = app.config.options
        if speedIndex != CourseOptionStops.speedIndex(options.lockSpeed) {
            options.lockSpeed = CourseOptionStops.speed(at: speedIndex)
        }
        if waitIndex != CourseOptionStops.waitIndex(options.switchingCd) {
            options.switchingCd = CourseOptionStops.wait(atIndex: waitIndex)
        }
        if options != app.config.options { app.setOptions(options) }
    }
}
