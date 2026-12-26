import SwiftUI

// 1.2 (31): the sub-pages of 设置 (SettingsLayout). Every row of builds 1–30 is here, on exactly one
// page, with its stored key and default unchanged. Each card's footer is collapsed behind 「说明」.

// MARK: 账号

struct AccountSettingsPage: View {
    @EnvironmentObject private var app: AppModel
    @State private var error: String?
    @State private var renaming: AccountTab?
    @State private var renameDraft = ""
    @State private var showingNewAccount = false
    @State private var newAccountName = ""
    @State private var closing: AccountTab?
    @State private var noting: AccountTab?
    @State private var noteDraft = ""

    var body: some View {
        SettingsSubPage(.account) {
            GlassSection(SettingsLayout.accountsSection, explain: SettingsFooters.accounts(limit: AppModel.accountLimit), order: 0) {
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
                    HStack(spacing: RowMetrics.iconSpacing) {
                        TappableAnimatedSymbol(symbol: SettingsSymbols.symbol("newAccount"), id: "newAccount")
                            .frame(width: RowMetrics.iconColumn, alignment: .center)
                        Text("新建账号")
                    }
                }
                .disabled(app.accounts.count >= AppModel.accountLimit)
                .cellButton()
                .iconRow()
            }
        }
        .alert("没成功", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
        .alert("改个账号名", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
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
            Text("账号将退出登录 · 网页数据与运行任务一并清除，操作不可恢复。")
        }
        .alert("账号备注", isPresented: Binding(get: { noting != nil }, set: { if !$0 { noting = nil } })) {
            TextField("例如：我的账号", text: $noteDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                if let account = noting { app.setNote(account.id, to: noteDraft) }
                noting = nil
            }
        } message: {
            Text("备注将呈现于欢迎页与课程封面，替代默认「账号 N」；留空保持默认。")
        }
        .alert("新建账号", isPresented: $showingNewAccount) {
            TextField("名称", text: $newAccountName)
            Button("取消", role: .cancel) {}
            Button("新建") {
                do { try app.openAccount(name: newAccountName) } catch { self.error = Solver.describe(error) }
            }
        }
    }

    /// Trailing swipe actions of an account row, the first at the trailing edge (删除 · 重命名 · 备注).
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
}

// MARK: 运行 (课程 options, keep-alive, 跳过读秒)

struct RunSettingsPage: View {
    @Environment(\.motionClock) private var clock
    @EnvironmentObject private var app: AppModel
    /// Build 19: 倍速 = the native Slider over four stops; 等待时间 = a row that opens the native wheel.
    @State private var speedIndex = 0
    @State private var waitIndex = CourseOptionStops.waitIndex(CourseOptionStops.waitDefault)
    @State private var wheelOpen = false
    @State private var saveToken = 0

    var body: some View {
        SettingsSubPage(.run) {
            GlassSection(SettingsLayout.courseSection, explain: SettingsFooters.course, order: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        SettingsIcon("视频倍速", symbol: SettingsSymbols.symbol("lockSpeed"), color: .blue)
                        Spacer(minLength: 8)
                        Text(CourseOptionStops.speedLabel(speedIndex))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    SpeedStopSlider(selection: $speedIndex)
                }
                .iconRow()
                ExpandValueRow(title: "等待时间", symbol: SettingsSymbols.symbol("switchingCd"), color: .orange,
                               value: CourseOptionStops.waitLabel(atIndex: waitIndex), open: wheelOpen) {
                    let was = wheelOpen
                    withAnimation(.snappy(duration: clock.duration(0.3))) { wheelOpen.toggle() }
                    // Closing the 等待时间 wheel saves at once.
                    if was { saveOptions() }
                }
                if wheelOpen {
                    // Build 20: the native wheel picker (system haptics, selection band, rows).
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
                    // Build 21: hairlines at the selection band edges and a light tick on a change.
                    .overlay { WaitWheelHairlines() }
                    .sensoryFeedback(.selection, trigger: waitIndex)
                    .transition(.opacity)
                }
                BoolSettingRow(title: "自动静音", id: "muteWebview", color: .pink,
                               value: Binding(get: { app.config.options.muteWebview }, set: { value in
                                   var options = app.config.options
                                   options.muteWebview = value
                                   app.setOptions(options)
                               }))
                BoolSettingRow(title: "使用旧版主页", id: "oldHome", color: .gray,
                               value: Binding(get: { app.config.general.oldHome }, set: { value in
                                   var general = app.config.general
                                   general.oldHome = value
                                   app.setGeneral(general)
                               }))
                // Build 25: separate small page script for clipped / unscrollable course pages.
                BoolSettingRow(title: "网页可滚动修复", id: "pageScrollFix", color: .teal,
                               value: Binding(get: { app.config.device.pageScrollFix }, set: { value in
                                   var device = app.config.device
                                   device.pageScrollFix = value
                                   app.setDevice(device)
                               }))
                // 1.2 Beta (30): 「学习总览」 (default off) — 1.2 (31): its card is in the 进度 tab.
                FeatureRows(page: .run, section: SettingsLayout.courseSection)
            }
            .onChange(of: speedIndex) { _, _ in scheduleSave() }
            .onChange(of: waitIndex) { _, _ in scheduleSave() }

            GlassSection(SettingsLayout.runSection, explain: SettingsFooters.device, order: 1) {
                BoolSettingRow(title: "运行时保持屏幕常亮", id: "keepScreenOn", color: .blue,
                               value: Binding(get: { app.config.device.keepScreenOn }, set: { value in
                                   var device = app.config.device
                                   device.keepScreenOn = value
                                   app.setDevice(device)
                               }))
                BoolSettingRow(title: "后台保活（静音音频 · 实验性）", id: "backgroundAudio", color: .green,
                               value: Binding(get: { app.config.device.backgroundAudio }, set: { value in
                                   var device = app.config.device
                                   device.backgroundAudio = value
                                   app.setDevice(device)
                               }))
                BoolSettingRow(title: "后台保活（实验性）", id: "pageKeepAlive", color: .green,
                               value: Binding(get: { app.config.device.pageKeepAlive }, set: { value in
                                   var device = app.config.device
                                   device.pageKeepAlive = value
                                   app.setDevice(device)
                               }))
                // 1.2 (35): 「混音播放（实验）」 (default off).
                FeatureRows(page: .run, section: SettingsLayout.runSection)
                // 1.2 Beta (30) HARD RULE: no 「运行完成通知」 — the app sends no notifications.
            }

            GlassSection(SettingsLayout.generalSection, explain: SettingsPageFooters.readCountdown, order: 2) {
                BoolSettingRow(title: "跳过读秒", id: "skipCountdown", color: .orange,
                               value: Binding(get: { app.config.general.skipCountdown }, set: { value in
                                   var general = app.config.general
                                   general.skipCountdown = value
                                   app.setGeneral(general)
                               }))
            }
        }
        .onAppear {
            clampSavedOptions()
            reloadDrafts()
        }
        .onDisappear {
            // A wheel change still waiting for its debounce is saved now; the wheel closes.
            saveOptions()
            wheelOpen = false
        }
    }

    /// Assigns only what changed, so entering the page does not re-render it in its first frame.
    private func reloadDrafts() {
        let speed = CourseOptionStops.speedIndex(app.config.options.lockSpeed)
        let wait = CourseOptionStops.waitIndex(app.config.options.switchingCd)
        if speedIndex != speed { speedIndex = speed }
        if waitIndex != wait { waitIndex = wait }
    }

    /// Build 16: a saved 倍速 that is not one of the stops becomes the nearest stop (above 2.0 → 2.0);
    /// 等待时间 above 10 s becomes 10 s. Written back only when it changes something.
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

    /// Saves the selections (only what changed): 倍速 stop → nil / 1.0 / 1.5 / 2.0, 等待时间 index 0 →
    /// nil (不等待), else 0.5…10 s. A wheel still where the saved value puts it leaves that value alone.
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

// MARK: AI (任务点与提交)

struct AutomationSettingsPage: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        SettingsSubPage(.ai) {
            // 1.1 (26): the automation switches, all default OFF, passed to the page scripts with the
            // other course options (read when a course / 作业 page loads).
            GlassSection(SettingsLayout.automationSection, explain: SettingsPageFooters.ai, order: 0) {
                optionToggle("讨论任务点自动回帖", id: "autoDiscuss", color: .indigo, value: \.autoDiscuss)
                optionToggle("观看时长任务保留倍速", id: "keepSpeedOnWatchDuration", color: .blue, value: \.keepSpeedOnWatchDuration)
                optionToggle("作业全部作答后自动提交", id: "autoSubmitWork", color: .orange, value: \.autoSubmitWork)
                // 1.3 Beta (39): 「是否询问我提交」 (key reviewBeforeSubmit kept; default on; never for chapter quizzes).
                optionToggle("是否询问我提交", id: "reviewBeforeSubmit", color: .green, value: \.reviewBeforeSubmit)
                // 1.3 Beta (41): exam auto-submit (default off; off asks 「是否提交？」 first) and detection prompt (default on).
                optionToggle("考试自动交卷", id: "autoSubmitExam", color: .mint, value: \.autoSubmitExam)
                optionToggle("检测到题目先提示", id: "promptOnDetectedQuestions", color: .yellow, value: \.promptOnDetectedQuestions)
                // 1.2 Beta (29): upstream issue #72, default off.
                optionToggle("无任务点标记的测验也作答", id: "answerUnmarkedQuiz", color: .purple, value: \.answerUnmarkedQuiz)
                // 1.3 Beta (39): experimental, default off; also shows the 课程 toolbar's 「识别本页题目并作答」.
                optionToggle("其他任务点里的题也作答（实验）", id: "answerOtherTasks", color: .teal, value: \.answerOtherTasks)
            }
            // 1.5 (57): 答题过程显示 (five switches, default on).
            GlassSection(SettingsLayout.answerFlowSection, explain: SettingsFooters.answerFlow, order: 1) {
                FeatureRows(page: .ai, section: SettingsLayout.answerFlowSection)
            }
        }
    }

    private func optionToggle(_ title: String, id: String, color: Color,
                              value: WritableKeyPath<OptionsConfig, Bool>) -> some View {
        BoolSettingRow(title: title, id: id, color: color,
                       value: Binding(get: { app.config.options[keyPath: value] }, set: { newValue in
                           var options = app.config.options
                           options[keyPath: value] = newValue
                           app.setOptions(options)
                       }))
    }
}

// MARK: 动画

struct MotionSettingsPage: View {
    @EnvironmentObject private var app: AppModel

    private var master: Bool { app.config.features.allMotion }

    var body: some View {
        SettingsSubPage(.motion) {
            // 「全部动画」 first.
            GlassSection(SettingsLayout.masterSection, explain: SettingsPageFooters.master, order: 0) {
                FeatureRows(page: .motion, section: SettingsLayout.masterSection)
            }
            ForEach(Array(SettingsLayout.motionSections.dropFirst().enumerated()), id: \.offset) { index, section in
                GlassSection(section.title, explain: Self.footer(index: index, title: section.title), order: index + 1) {
                    if section.title == SettingsLayout.pageMotionSection {
                        pageAnimationRows
                    }
                    FeatureRows(page: .motion, section: section.title)
                }
            }
        }
    }

    private static func footer(index: Int, title: String) -> String? {
        if index == 0 { return SettingsFooters.motion }
        if title == SettingsLayout.iconMotionSection { return SettingsPageFooters.iconMotion }
        return nil
    }

    /// The older animation settings stored in 欢迎区与外观's config (keys unchanged).
    @ViewBuilder
    private var pageAnimationRows: some View {
        BoolSettingRow(title: "页面入场动画", id: "pageAnimations", color: .indigo,
                       value: Binding(get: { app.config.welcome.pageAnimations }, set: { value in
                           var welcome = app.config.welcome
                           welcome.pageAnimations = value
                           app.setWelcome(welcome)
                       }))
            .disabled(!master)
            .opacity(master ? 1 : 0.5)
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
            SettingsIcon("动画速度", symbol: SettingsSymbols.symbol("animationSpeed"), color: .teal)
        }
        .iconRow()
        .disabled(!master || !app.config.welcome.pageAnimations)
        .opacity(master && app.config.welcome.pageAnimations ? 1 : 0.5)
        // Build 21: 「背景流动」 — the background mesh drifts slowly on the page in front.
        BoolSettingRow(title: "背景流动", id: "backgroundFlow", color: .cyan,
                       value: Binding(get: { app.config.welcome.backgroundFlow }, set: { value in
                           var welcome = app.config.welcome
                           welcome.backgroundFlow = value
                           app.setWelcome(welcome)
                       }))
            .disabled(!master)
            .opacity(master ? 1 : 0.5)
    }
}

// MARK: 实时活动

struct LiveActivitySettingsPage: View {
    var body: some View {
        SettingsSubPage(.liveActivity) {
            GlassSection(SettingsLayout.liveSection, explain: SettingsFooters.liveActivity, order: 0) {
                FeatureRows(page: .liveActivity, section: SettingsLayout.liveSection)
            }
        }
    }
}

// MARK: 欢迎区与外观

struct WelcomeSettingsPage: View {
    @Environment(\.motionClock) private var clock
    @EnvironmentObject private var app: AppModel
    @State private var nicknameDraft = ""
    @State private var paletteOpen = false
    @State private var waveReplay = 0
    @FocusState private var nicknameFocused: Bool

    var body: some View {
        SettingsSubPage(.welcome) {
            GlassSection(SettingsLayout.welcomeSection, explain: SettingsFooters.welcome, order: 0) {
                LabeledContent {
                    TextField("留空不显示", text: $nicknameDraft)
                        .multilineTextAlignment(.trailing)
                        .submitLabel(.done)
                        .focused($nicknameFocused)
                        .onSubmit(saveNickname)
                } label: {
                    SettingsIcon("称呼", symbol: SettingsSymbols.symbol("nickname"), color: .blue)
                }
                .iconRow()
                // 1.3 Beta (38): 「灵动底栏图标」 (default on) — animated tab images in the system bar; off = SF Symbols.
                BoolSettingRow(title: "灵动底栏图标", id: "telegramTabBar", color: .indigo,
                               value: Binding(get: { app.config.welcome.telegramTabBar }, set: { value in
                                   var welcome = app.config.welcome
                                   welcome.telegramTabBar = value
                                   app.setWelcome(welcome)
                               }))
                // 1.2 Beta (29): 「滑动收纳底栏」 (default on) — the tab bar shrinks while a page scrolls down.
                BoolSettingRow(title: "滑动收纳底栏", id: "tabBarMinimize", color: .blue,
                               value: Binding(get: { app.config.welcome.tabBarMinimize }, set: { value in
                                   var welcome = app.config.welcome
                                   welcome.tabBarMinimize = value
                                   app.setWelcome(welcome)
                               }))
                // 1.3 Beta (41): 「上滑课程网页时底栏自动收起」 (default on). System `.tabBarMinimizeBehavior`
                // only, while the 课程 tab is selected; no custom gesture and no web-view scroll observation.
                BoolSettingRow(title: "上滑课程网页时底栏自动收起", id: "courseWebTabBarMinimize", color: .teal,
                               value: Binding(get: { app.config.welcome.courseWebTabBarMinimize }, set: { value in
                                   var welcome = app.config.welcome
                                   welcome.courseWebTabBarMinimize = value
                                   app.setWelcome(welcome)
                               }))
                // 1.3 Beta (45): 「进入应用时显示欢迎页」 and its dependent 「显示「欢迎回来」提示」.
                // Turning the welcome page off also turns the prompt off; the prompt row is then
                // disabled and shown off, so it can never be enabled without the welcome page.
                BoolSettingRow(title: "进入应用时显示欢迎页", id: "showWelcomeOnLaunch", color: .orange,
                               value: Binding(get: { app.config.welcome.showWelcomeOnLaunch }, set: { value in
                                   var welcome = app.config.welcome
                                   guard welcome.showWelcomeOnLaunch != value else { return }
                                   welcome.showWelcomeOnLaunch = value
                                   if !value { welcome.showWelcomeIntro = false }
                                   app.setWelcome(welcome)
                               }))
                BoolSettingRow(title: "显示「欢迎回来」提示", id: "showWelcomeIntro", color: .purple,
                               value: Binding(get: { app.config.welcome.showWelcomeOnLaunch && app.config.welcome.showWelcomeIntro }, set: { value in
                                   var welcome = app.config.welcome
                                   guard welcome.showWelcomeOnLaunch, welcome.showWelcomeIntro != value else { return }
                                   welcome.showWelcomeIntro = value
                                   app.setWelcome(welcome)
                               }))
                .disabled(!app.config.welcome.showWelcomeOnLaunch)
                .opacity(app.config.welcome.showWelcomeOnLaunch ? 1 : 0.5)
                // 1.2 Beta (30): 「回到前台时显示欢迎」 (default 3 分钟 = the earlier rule).
                // 1.3 Beta (41): tapping open replays the wave icon (palm shakes left and right twice).
                Menu {
                    Picker("回到前台时显示欢迎", selection: Binding(get: { app.config.welcome.welcomeReturn }, set: { value in
                        var welcome = app.config.welcome
                        guard welcome.welcomeReturn != value else { return }
                        welcome.welcomeReturn = value
                        app.setWelcome(welcome)
                    })) {
                        ForEach(WelcomeReturn.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        SettingsIcon("回到前台时显示欢迎", symbol: SettingsSymbols.symbol("welcomeReturn"), color: .orange,
                                     replay: waveReplay)
                        Spacer(minLength: 8)
                        Text(app.config.welcome.welcomeReturn.title)
                            .foregroundStyle(.secondary)
                        Text("⌄")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { waveReplay &+= 1 })
                .iconRow()
                // 1.7 Beta 5: 「欢迎页收拢速度」 — how far a vertical drag travels before the welcome condenses
                // into the blurred orb; 更快 / 标准 / 更慢, upward and downward swipes alike.
                MenuPickerRow("欢迎页收拢速度", selection: Binding(get: { app.config.welcome.orbSpeed }, set: { value in
                    var welcome = app.config.welcome
                    guard welcome.orbSpeed != value else { return }
                    welcome.orbSpeed = value
                    app.setWelcome(welcome)
                })) {
                    ForEach(WelcomeOrbSpeed.allCases) { option in
                        Text(option.title).tag(option)
                    }
                } label: {
                    SettingsIcon("欢迎页收拢速度", symbol: SettingsSymbols.symbol("animationSpeed"), color: .teal)
                }
                .iconRow()
                // Build 19: one row (name + small swatch); tap → the grouped theme previews open inline.
                ExpandValueRow(title: "背景配色", symbol: SettingsSymbols.symbol("background"), color: .pink,
                               value: app.config.welcome.background.title, open: paletteOpen) {
                    withAnimation(.snappy(duration: clock.duration(0.3))) { paletteOpen.toggle() }
                } accessory: {
                    ThemeDot()
                        .animation(.smooth(duration: clock.duration(0.35)), value: app.config.welcome.background)
                }
                if paletteOpen {
                    ThemePickerPanel()
                        .transition(.opacity)
                }
            }
        }
        .toolbar {
            KeyboardDoneToolbar(visible: nicknameFocused) { nicknameFocused = false }
        }
        .onAppear {
            let nickname = app.config.welcome.nickname
            if nicknameDraft != nickname { nicknameDraft = nickname }
        }
        .onChange(of: nicknameFocused) { _, focused in
            // Leaving the field saves it.
            if !focused { saveNickname() }
        }
        .onDisappear {
            saveNickname()
            paletteOpen = false
        }
    }

    private func saveNickname() {
        var welcome = app.config.welcome
        let value = nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard welcome.nickname != value else { return }
        welcome.nickname = value
        app.setWelcome(welcome)
    }
}

// MARK: 隐私与数据

struct PrivacySettingsPage: View {
    @EnvironmentObject private var app: AppModel
    @State private var error: String?
    @State private var confirmAction: ResetAction?
    @State private var busy = false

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
        SettingsSubPage(.privacy) {
            GlassSection(SettingsLayout.dataSection, explain: SettingsPageFooters.privacy, order: 0) {
                // Build 26: an icon like the other rows.
                MenuPickerRow("日志级别", selection: Binding(get: { app.config.logLevel.uppercased() }, set: { app.setLogLevel($0) })) {
                    ForEach(logLevels, id: \.self) { Text($0).tag($0) }
                } label: {
                    SettingsIcon("日志级别", symbol: SettingsSymbols.symbol("logLevel"), color: .gray)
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
        .alert("没成功", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
        // Build 18: every destructive action asks every time — title names what goes, one line on the
        // consequence, 取消 (default) / red action.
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
                Text("全部账号退出登录 · 网页数据清空，仅保留一个全新空账号；其他设置不变。")
            case .factory:
                Text("账号、网页数据与全部设置（含 API Key）将清空并恢复默认；免责声明需重新阅读并同意。")
            case .factoryFinal:
                Text("再次确认 · 恢复出厂设置不可撤销，是否继续？")
            }
        }
    }

    private var resetTitle: String {
        switch confirmAction {
        case .clear?: return "清除网页数据？"
        case .factory?: return "恢复出厂设置？"
        case .factoryFinal?: return "确认恢复出厂设置？"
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
        }
    }
}

// MARK: 关于

struct AboutSettingsPage: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 1.2 Beta (30): 「卡片放大进入」 sources for 使用说明 / 关于.
    @Namespace private var zoom

    private var zoomOn: Bool { app.config.features.motion(\.zoomTransition, reduceMotion: reduceMotion) }

    var body: some View {
        SettingsSubPage(.about) {
            GlassSection(SettingsLayout.aboutSection, explain: SettingsFooters.guideRow, order: 0) {
                NavigationLink {
                    UsageGuideView()
                        .zoomTransition(zoomOn, id: "guide", in: zoom)
                } label: {
                    ChevronLabel { SettingsIcon("使用说明", symbol: SettingsSymbols.symbol("guide"), color: .indigo) }
                        .zoomSource(zoomOn, id: "guide", in: zoom)
                }
                .cellButton()
                .iconRow()
                NavigationLink {
                    ReleaseHistoryView()
                } label: {
                    HStack {
                        SettingsIcon("版本更新历史", symbol: SettingsSymbols.symbol("releaseHistory"), color: .orange)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Text("\(ReleaseHistory.all.count) 个版本").foregroundStyle(.secondary)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .cellButton()
                .iconRow()
                NavigationLink {
                    DisclaimerView()
                } label: {
                    ChevronLabel { SettingsIcon("免责声明", symbol: SettingsSymbols.symbol("disclaimer"), color: .red) }
                }
                .cellButton()
                .iconRow()
                LabeledContent {
                    Text(AppInfo.displayVersion)
                } label: {
                    SettingsIcon("版本", symbol: SettingsSymbols.symbol("version"), color: .gray)
                }
                .iconRow()
                NavigationLink {
                    AboutView()
                        .zoomTransition(zoomOn, id: "about", in: zoom)
                } label: {
                    ChevronLabel { SettingsIcon("关于 uXueScript", symbol: SettingsSymbols.symbol("aboutApp"), color: .blue) }
                        .zoomSource(zoomOn, id: "about", in: zoom)
                }
                .cellButton()
                .iconRow()
            }
        }
    }
}

// MARK: Rows

/// A switch row with an animated icon badge (symbol from `SettingsSymbols`).
struct BoolSettingRow: View {
    let title: String
    let id: String
    let color: Color
    @Binding var value: Bool

    var body: some View {
        Toggle(isOn: $value) {
            SettingsIcon(title, symbol: SettingsSymbols.symbol(id), color: color, replay: value ? 1 : 0)
        }
        .iconRow()
        // 1.3 (46): graded haptic — opening a switch is a firmer light tap, closing a softer one.
        .uxsHaptic(trigger: value) { _, new in new ? .light : .soft }
    }
}

/// The `FeatureCatalog` switches of one card (SettingsLayout).
struct FeatureRows: View {
    let page: SettingsPage
    let section: String

    var body: some View {
        ForEach(SettingsLayout.featureIDs(on: page, section: section), id: \.self) { id in
            if let entry = FeatureCatalog.entries.first(where: { $0.id == id }) {
                FeatureToggleRow(entry: entry)
            }
        }
    }
}
