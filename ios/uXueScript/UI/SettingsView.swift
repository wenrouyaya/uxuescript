import SwiftUI

/// Replaces TheCourseConfigPanel + TheGeneralPanel + the account tab strip.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    /// Build 19: 倍速 = the native Slider over four stops; 等待时间 = a row that opens the ruled wheel
    /// under it (build 20: the native wheel Picker again); 背景配色 = a row that opens the swatch grid. One expandable row open at a time.
    /// No keyboard. Saved shortly after a change.
    @State private var speedIndex = 0
    @State private var waitIndex = CourseOptionStops.waitIndex(CourseOptionStops.waitDefault)
    @State private var openWheel: ExpandableRow?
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

    /// The rows of 设置 that open inline under themselves; at most one is open.
    enum ExpandableRow: Hashable { case wait, palette }

    /// Build 25: 恢复出厂设置 asks twice (first 「继续」, then the red 「恢复出厂设置」).
    enum ResetAction: Identifiable {
        case clear, factory, factoryFinal
        var id: Int {
            switch self {
            case .clear: return 0
            case .factory: return 1
            case .factoryFinal: return 2
            }
        }
    }

    private let logLevels = ["INFO", "DEBUG", "ERROR"]

    var body: some View {
        NavigationStack {
            GlassPageStack {
                courseSection
                automationSection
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
            // Build 18: every destructive action asks every time — title names what goes, one line
            // on the consequence, 取消 (default) / red action.
            .alert(resetTitle, isPresented: Binding(get: { confirmAction != nil }, set: { if !$0 { confirmAction = nil } }),
                   presenting: confirmAction) { action in
                Button("取消", role: .cancel) {}
                switch action {
                case .factory:
                    // First step: only 「继续」; the reset itself needs the second confirm.
                    Button("继续", role: .destructive) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { confirmAction = .factoryFinal }
                    }
                case .clear, .factoryFinal:
                    Button(action == .clear ? "清除" : "恢复出厂设置", role: .destructive) {
                        runReset(factory: action == .factoryFinal)
                    }
                }
            } message: { action in
                switch action {
                case .clear:
                    Text("所有账号会退出登录、网页数据被删除，只留一个新账号；其他设置不变。")
                case .factory:
                    Text("所有账号、网页数据和设置（含 API Key）都会删除并恢复默认，免责声明也需要重新阅读并同意。")
                case .factoryFinal:
                    Text("再确认一次：恢复出厂设置后无法撤销。确定要继续吗？")
                }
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
            .alert("删除「\(closing?.name ?? "账号")」？", isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }),
                   presenting: closing) { account in
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    do { try app.close(account.id) } catch { self.error = Solver.describe(error) }
                }
            } message: { _ in
                Text("这个账号会退出登录并删除它的网页数据，正在运行的任务会停止，无法恢复。")
            }
            .alert("账号备注", isPresented: Binding(get: { noting != nil }, set: { if !$0 { noting = nil } })) {
                TextField("例如：我的账号", text: $noteDraft)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    if let account = noting { app.setNote(account.id, to: noteDraft) }
                    noting = nil
                }
            } message: {
                Text("显示在欢迎页和课程封面上，代替「账号 N」；留空就显示「账号 N」。")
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
        GlassSection("课程", footer: "视频倍速：左右拖动滑块选择，「不调整」就按网页原来的速度；任务点要求观看时长时默认取消倍速（可在下方「观看时长任务保留倍速」改）。等待时间：每次填题、开始任务或发送验证请求前先等一会儿，0–10 秒（0 为不等待），默认 1 秒，实际会上下浮动 25%。轻点「等待时间」展开滚轮，上下滚动选择，再点一次收起。「自动静音」让课程视频静音播放（开启后台保活时改为 1% 音量）。改完自动保存，下次打开课程页面时生效；「使用旧版主页」在下次点主页或重启后生效。「网页可滚动修复」（默认开启）让内容被裁掉、无法滑动的课程网页可以上下滚动；如果用户发现网页排版异常，可以关掉它，重启应用后生效。", order: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SettingsIcon("视频倍速", symbol: "gauge.with.dots.needle.67percent", color: .blue)
                    Spacer(minLength: 8)
                    Text(CourseOptionStops.speedLabel(speedIndex))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: speedIndex)
                }
                SpeedStopSlider(selection: $speedIndex)
            }
            .iconRow()
            expandRow(.wait, title: "等待时间", symbol: "timer", color: .orange,
                      value: CourseOptionStops.waitLabel(atIndex: waitIndex))
            if openWheel == .wait {
                // Build 20: the native wheel picker again (system haptics, selection band, rows) —
                // replaces build 19's custom ruled ScrollView wheel (user preference: native controls).
                Picker("等待时间", selection: $waitIndex) {
                    ForEach(0...CourseOptionStops.waitMaxIndex, id: \.self) { index in
                        Text(CourseOptionStops.waitLabel(atIndex: index)).tag(index)
                    }
                }
                .pickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .frame(height: 180)
                .clipped()
                // Build 21: hairlines at the selection band edges and a light tick when the value
                // changes (SwiftUI updates the binding when a row settles in the band).
                .overlay { WaitWheelHairlines() }
                .sensoryFeedback(.selection, trigger: waitIndex)
                .transition(.opacity)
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
            // Build 25: separate small page script for clipped / unscrollable course pages.
            Toggle(isOn: Binding(get: { app.config.device.pageScrollFix }, set: { value in
                var device = app.config.device
                device.pageScrollFix = value
                app.setDevice(device)
            })) {
                SettingsIcon("网页可滚动修复", symbol: "arrow.up.and.down.text.horizontal", color: .teal)
            }
            .iconRow()
        }
        .onChange(of: speedIndex) { _, _ in scheduleSave() }
        .onChange(of: waitIndex) { _, _ in scheduleSave() }
    }

    /// 1.1 (26): the four new automation switches, all default OFF, passed to the page scripts with
    /// the other course options (read when a course / 作业 page loads). The footer explains each one:
    /// what it does, the default, when to turn it on, and the risk.
    private var automationSection: some View {
        GlassSection("任务点与提交", footer: AutomationText.footer, order: 1) {
            optionToggle("讨论任务点自动回帖", symbol: "bubble.left.and.bubble.right.fill", color: .indigo,
                         value: \.autoDiscuss)
            optionToggle("观看时长任务保留倍速", symbol: "forward.fill", color: .blue,
                         value: \.keepSpeedOnWatchDuration)
            optionToggle("作业全部作答后自动提交", symbol: "paperplane.fill", color: .orange,
                         value: \.autoSubmitWork)
            optionToggle("提交前复核", symbol: "checklist", color: .green,
                         value: \.reviewBeforeSubmit)
        }
    }

    private func optionToggle(_ title: String, symbol: String, color: Color,
                              value: WritableKeyPath<OptionsConfig, Bool>) -> some View {
        Toggle(isOn: Binding(get: { app.config.options[keyPath: value] }, set: { newValue in
            var options = app.config.options
            options[keyPath: value] = newValue
            app.setOptions(options)
        })) {
            SettingsIcon(title, symbol: symbol, color: color)
        }
        .iconRow()
    }

    /// Like an iOS Settings / Clock date row: title (icon badge) on the left, the current value on
    /// the right (accent colour while open). Tapping toggles the inline content under it; opening
    /// one row closes the other (设置 has one open row at a time).
    private func expandRow<Accessory: View>(_ row: ExpandableRow, title: String, symbol: String, color: Color,
                                            value: String,
                                            @ViewBuilder accessory: () -> Accessory) -> some View {
        let open = openWheel == row
        return Button {
            toggle(row)
        } label: {
            HStack(spacing: 8) {
                SettingsIcon(title, symbol: symbol, color: color)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(value)
                    .monospacedDigit()
                    .foregroundStyle(open ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: value)
                accessory()
            }
        }
        .cellButton()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityHint(open ? "轻点收起" : "轻点展开选择")
        .iconRow()
    }

    private func expandRow(_ row: ExpandableRow, title: String, symbol: String, color: Color, value: String) -> some View {
        expandRow(row, title: title, symbol: symbol, color: color, value: value) { EmptyView() }
    }

    private func toggle(_ row: ExpandableRow) {
        let was = openWheel
        withAnimation(.snappy(duration: 0.3)) { openWheel = was == row ? nil : row }
        // Closing the 等待时间 wheel (by its row or by opening another) saves at once.
        if was == .wait { saveOptions() }
    }

    private var accountsSection: some View {
        GlassSection("账号", footer: "每个账号的网页数据各自独立，登录互不影响，最多 \(AppModel.accountLimit) 个。左滑（或长按）可以重命名、写备注或删除；备注会显示在欢迎页和课程封面上。", order: 2) {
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
                            Image(systemName: "checkmark").foregroundStyle(.tint)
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
                    .labelStyle(.rowIcon)
            }
            .disabled(app.accounts.count >= AppModel.accountLimit)
            .cellButton()
            .iconRow()
        }
    }

    /// Trailing swipe actions of an account row, the first at the trailing edge (like the old
    /// `swipeActions`: 关闭 · 重命名 · 备注).
    private func accountActions(_ account: AccountTab) -> [RowSwipeAction] {
        var actions: [RowSwipeAction] = []
        if app.accounts.count > 1 {
            actions.append(RowSwipeAction("删除", role: .destructive) { closing = account })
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
        GlassSection("欢迎区与外观", footer: "称呼会加在欢迎语前面，比如「小明，早上好呀 ☀️」，只存在本机。「页面入场动画」让欢迎页和进度、AI 设置、设置、日志页的卡片依次浮现，「动画速度」调快慢（「欢迎回来」开场不受影响；系统开启「减弱动态效果」时不播放）。「背景流动」让当前页面的背景缓缓流动（低电量模式、减弱动态效果或在课程网页时自动暂停）。轻点「背景配色」展开选择：推荐、浅色柔和、深色、纯白 / 纯黑，或者用「自定义」挑 2–4 个颜色；每套配色在浅色模式显示柔和浅色、深色模式自动换成深色版本，按钮和进度条跟着变色，「随时间」早中晚自动换，「每日轮换」每天换一套。课程网页本身不会变色。", order: 3) {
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
            // Build 21: 「背景流动」 — the background mesh drifts slowly on the page in front.
            Toggle(isOn: Binding(get: { app.config.welcome.backgroundFlow }, set: { value in
                var welcome = app.config.welcome
                welcome.backgroundFlow = value
                app.setWelcome(welcome)
            })) {
                SettingsIcon("背景流动", symbol: "water.waves", color: .cyan)
            }
            .iconRow()
            // Build 19: one row (name + small swatch); tap → the grouped theme previews open inline
            // under it (推荐 / 渐变 / 纯色 / 自定义). A pick applies at once and the panel stays open
            // (like an inline picker) until the row is tapped again or another row opens.
            expandRow(.palette, title: "背景配色", symbol: "paintpalette.fill", color: .pink,
                      value: app.config.welcome.background.title) {
                ThemeDot()
                    .animation(.smooth(duration: 0.35), value: app.config.welcome.background)
            }
            if openWheel == .palette {
                ThemePickerPanel()
                    .transition(.opacity)
            }
        }
    }

    private var deviceSection: some View {
        GlassSection("运行", footer: "iOS 会暂停后台应用里的网页。「静音音频」只让应用本身留在后台；「后台保活（实验性）」在课程网页里播放听不见的声音，并让课程视频以 1% 音量播放，尽量让网页在后台和锁屏时继续运行，但不能保证一定有效。运行时每 10 秒在「日志 → 保活」记一次心跳，可用来检查后台有没有被暂停；如果听到课程声音，请关掉这一项。运行中灵动岛和锁屏会显示实时进度（可在系统设置 → uXueScript → 实时活动中关闭）。「运行完成通知」（默认开启）在一次运行结束时发一条通知，写明完成了几节、几处出错或卡住被跳过；运行中途不打扰，用户自己停止的运行不提醒，点通知只会打开应用。第一次开启时系统会询问是否允许通知。", order: 4) {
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
            // Build 25: one local notification with a summary when a run ends.
            Toggle(isOn: Binding(get: { app.config.device.runNotification }, set: { value in
                var device = app.config.device
                device.runNotification = value
                app.setDevice(device)
            })) {
                SettingsIcon("运行完成通知", symbol: "bell.badge.fill", color: .red)
            }
            .iconRow()
        }
    }

    private var generalSection: some View {
        GlassSection("通用", footer: "「跳过读秒」（默认关闭）开启后，课程、作业和考试的确认弹窗不再倒计时，可以立即点按，但仍需用户自己选择；不影响考试平台本身的计时。「日志级别」决定「日志」页记录得多详细。清除网页数据每次都会先确认；恢复出厂设置要确认两次，之后需要重新阅读并同意免责声明。", order: 5) {
            Toggle(isOn: Binding(get: { app.config.general.skipCountdown }, set: { value in
                var general = app.config.general
                general.skipCountdown = value
                app.setGeneral(general)
            })) {
                SettingsIcon("跳过读秒", symbol: "forward.end.fill", color: .orange)
            }
            .iconRow()
            // Build 26: an icon like the other rows of 通用, so its title lines up with 跳过读秒.
            MenuPickerRow("日志级别", selection: Binding(get: { app.config.logLevel.uppercased() }, set: { app.setLogLevel($0) })) {
                ForEach(logLevels, id: \.self) { Text($0).tag($0) }
            } label: {
                SettingsIcon("日志级别", symbol: "list.bullet.rectangle", color: .gray)
            }
            .iconRow()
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

    /// Build 18: two rows — the version, and 「关于 uXueScript」 (everything else on its own page).
    private var aboutSection: some View {
        GlassSection("关于", order: 6) {
            LabeledContent("版本", value: "\(AppInfo.version) (\(AppInfo.build))")
            NavigationLink {
                AboutView()
            } label: {
                HStack {
                    Text("关于 uXueScript").foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .cellButton()
        }
    }

    private var resetTitle: String {
        switch confirmAction {
        case .clear?: return "清除网页数据？"
        case .factory?: return "恢复出厂设置？"
        case .factoryFinal?: return "真的要恢复出厂设置吗？"
        case nil: return ""
        }
    }

    private func runReset(factory: Bool) {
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

/// 1.1 (26): the 「任务点与提交」 footer — plain words, 「用户」 / 「本软件」, never 「你」.
enum AutomationText {
    static let footer = """
    以下四项默认都关闭，改完后在下次打开课程或作业页面时生效。
    「讨论任务点自动回帖」：遇到章节里的讨论任务点时，本软件打开话题页回一条帖：话题下已有回复就原样复制最近一条别人的回复，还没有回复就让「AI 设置」里选的模型按话题写一条简短的回答；已经回复过的话题不会重复回复，回完自动回到章节继续。适合课程要求“参与讨论”才算完成的情况。风险：回帖会以用户的账号公开显示，复制的内容可能与别人重复，AI 写的内容可能不准确，请用户自行判断是否合适；关闭时讨论任务点会被跳过。
    「观看时长任务保留倍速」：有些视频任务点只要求“观看时长”，默认会为它们取消倍速、按原速播放；开启后这类任务点也按「视频倍速」播放，标注“不可倍速”的任务点仍按原速。适合用户确认课程按播放进度而不是实际时间计算的情况。风险：如果平台按实际观看时间统计，倍速播放可能不被计为完成。
    「作业全部作答后自动提交」：作业页每道题都填好并暂存后，本软件自动点提交；只要有一道题需要人工处理，就只暂存、不提交。适合用户已经核对过模型答案质量的情况。风险：提交后通常不能再修改，模型答案可能有错。
    「提交前复核」：开启后，本软件在任何自动提交之前（章节测验、开启了上一项的作业），先弹出复核页列出填好的答案，用户点「确认提交」才提交，点「暂不提交」就留给用户自己处理。建议和自动提交一起打开。风险：运行中需要用户在场确认，没人确认时会一直等待。
    """
}

