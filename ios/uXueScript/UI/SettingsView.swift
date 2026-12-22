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
    /// 1.2 Beta (30): 「卡片放大进入」 sources for 使用说明 / 关于.
    @Namespace private var zoom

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
                // 1.2 Beta (30): one switch per new look / behaviour (user rule).
                FeatureGroupSection(group: .motion, footer: SettingsFooters.motion, order: 4)
                FeatureGroupSection(group: .liveActivity, footer: SettingsFooters.liveActivity, order: 5)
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
        GlassSection("课程", footer: SettingsFooters.course, order: 0) {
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
            // 1.2 Beta (30): 「学习总览」 (default off) — the 课程 toolbar button.
            ForEach(FeatureCatalog.entries(in: .course), id: \.id) { entry in
                FeatureToggleRow(entry: entry)
            }
        }
        .onChange(of: speedIndex) { _, _ in scheduleSave() }
        .onChange(of: waitIndex) { _, _ in scheduleSave() }
    }

    /// 1.1 (26): the four new automation switches, all default OFF, passed to the page scripts with
    /// the other course options (read when a course / 作业 page loads). 1.2 Beta (28): the footer is
    /// one short line; what each switch does, its default and risk are in 设置 › 使用说明.
    private var automationSection: some View {
        GlassSection("任务点与提交", footer: SettingsFooters.automation, order: 1) {
            optionToggle("讨论任务点自动回帖", symbol: "bubble.left.and.bubble.right.fill", color: .indigo,
                         value: \.autoDiscuss)
            optionToggle("观看时长任务保留倍速", symbol: "forward.fill", color: .blue,
                         value: \.keepSpeedOnWatchDuration)
            optionToggle("作业全部作答后自动提交", symbol: "paperplane.fill", color: .orange,
                         value: \.autoSubmitWork)
            optionToggle("提交前复核", symbol: "checklist", color: .green,
                         value: \.reviewBeforeSubmit)
            // 1.2 Beta (29): upstream issue #72, default off.
            optionToggle("无任务点标记的测验也作答", symbol: "questionmark.square.dashed", color: .purple,
                         value: \.answerUnmarkedQuiz)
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
        GlassSection("账号", footer: SettingsFooters.accounts(limit: AppModel.accountLimit), order: 2) {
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
        GlassSection("欢迎区与外观", footer: SettingsFooters.welcome, order: 3) {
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
            // 1.2 Beta (29): 「滑动收纳底栏」 (default on) — the tab bar shrinks while a page scrolls down.
            Toggle(isOn: Binding(get: { app.config.welcome.tabBarMinimize }, set: { value in
                var welcome = app.config.welcome
                welcome.tabBarMinimize = value
                app.setWelcome(welcome)
            })) {
                SettingsIcon("滑动收纳底栏", symbol: "dock.arrow.down.rectangle", color: .blue)
            }
            .iconRow()
            // 1.2 Beta (30): 「回到前台时显示欢迎」 (default 3 分钟 = the earlier rule).
            MenuPickerRow("回到前台时显示欢迎", selection: Binding(get: { app.config.welcome.welcomeReturn }, set: { value in
                var welcome = app.config.welcome
                guard welcome.welcomeReturn != value else { return }
                welcome.welcomeReturn = value
                app.setWelcome(welcome)
            })) {
                ForEach(WelcomeReturn.allCases) { option in
                    Text(option.title).tag(option)
                }
            } label: {
                SettingsIcon("回到前台时显示欢迎", symbol: "hand.wave.fill", color: .orange)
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
        GlassSection("运行", footer: SettingsFooters.device, order: 6) {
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
            // 1.2 Beta (30) HARD RULE: no 「运行完成通知」 any more — the app sends no notifications.
        }
    }

    private var generalSection: some View {
        GlassSection("通用", footer: SettingsFooters.general, order: 7) {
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

    /// Build 18: the version and 「关于 uXueScript」. 1.2 Beta (28): 「使用说明」 first (the detail that
    /// used to fill the footers); every row has the same icon badge column as the rest of 设置.
    private var aboutSection: some View {
        GlassSection("关于", footer: SettingsFooters.guideRow, order: 8) {
            NavigationLink {
                UsageGuideView()
                    .zoomTransition(zoomOn, id: "guide", in: zoom)
            } label: {
                chevronRow { SettingsIcon("使用说明", symbol: "book.fill", color: .indigo) }
                    .zoomSource(zoomOn, id: "guide", in: zoom)
            }
            .cellButton()
            .iconRow()
            LabeledContent {
                Text(AppInfo.displayVersion)
            } label: {
                SettingsIcon("版本", symbol: "number", color: .gray)
            }
            .iconRow()
            NavigationLink {
                AboutView()
                    .zoomTransition(zoomOn, id: "about", in: zoom)
            } label: {
                chevronRow { SettingsIcon("关于 uXueScript", symbol: "info.circle.fill", color: .blue) }
                    .zoomSource(zoomOn, id: "about", in: zoom)
            }
            .cellButton()
            .iconRow()
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var zoomOn: Bool { app.config.features.motion(\.zoomTransition, reduceMotion: reduceMotion) }

    private func chevronRow<RowLabel: View>(@ViewBuilder _ label: () -> RowLabel) -> some View {
        HStack {
            label().foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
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
