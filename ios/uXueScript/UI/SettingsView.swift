import SwiftUI

/// Replaces TheCourseConfigPanel + TheGeneralPanel + the account tab strip.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    /// Build 18: 倍速 = glass segmented control (tap or drag the thumb); 等待时间 = the inline wheel
    /// (tap the row) plus quick chips. No keyboard, no slider. Saved shortly after a change.
    @State private var speedIndex = 0
    @State private var waitIndex = CourseOptionStops.waitIndex(CourseOptionStops.waitDefault)
    @State private var openWheel: CourseWheel?
    @State private var saveToken = 0
    /// Bumped by a quick chip tap (selection haptic).
    @State private var chipTaps = 0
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

    enum CourseWheel: Hashable { case wait }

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
            // Build 18: every destructive action asks every time — title names what goes, one line
            // on the consequence, 取消 (default) / red action.
            .alert(confirmAction == .factory ? "恢复出厂设置？" : "清除网页数据？",
                   isPresented: Binding(get: { confirmAction != nil }, set: { if !$0 { confirmAction = nil } })) {
                Button("取消", role: .cancel) {}
                Button(confirmAction == .factory ? "重置" : "清除", role: .destructive) {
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
                     ? "所有账号、网页数据和设置（含 API Key）都会删除并恢复默认，无法撤销。"
                     : "所有账号会退出登录、网页数据被删除，只留一个新账号；其他设置不变。")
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
        GlassSection("课程", footer: "视频倍速：轻点或拖动玻璃小块选择，「不调整」就按网页原来的速度；任务点要求观看时长时会自动取消倍速。等待时间：每次填题、开始任务或发送验证请求前先等一会儿，0–10 秒（0 为不等待），默认 1 秒，实际会上下浮动 25%。轻点「等待时间」展开滚轮，或点下面的快捷时间。「自动静音」让课程视频静音播放（开启后台保活时改为 1% 音量）。改完自动保存，下次打开课程页面时生效；「使用旧版主页」在下次点主页或重启后生效。", order: 0) {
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
                GlassSegmentedControl(title: "视频倍速",
                                      labels: (0...CourseOptionStops.speedMaxIndex).map { CourseOptionStops.speedLabel($0) },
                                      selection: $speedIndex)
            }
            .iconRow()
            wheelRow(.wait, title: "等待时间", symbol: "timer", color: .orange,
                     value: CourseOptionStops.waitLabel(atIndex: waitIndex))
            waitChips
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
        .sensoryFeedback(.selection, trigger: chipTaps)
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
                    .foregroundStyle(open ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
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

    /// Build 18: quick 等待时间 chips (0 / 1 / 3 / 5 / 10 秒); a tap opens the wheel and rolls it there.
    private var waitChips: some View {
        HStack(spacing: 8) {
            ForEach(CourseOptionStops.waitChips, id: \.self) { seconds in
                let index = CourseOptionStops.waitChipIndex(seconds)
                let current = waitIndex == index
                Button {
                    chipTaps += 1
                    withAnimation(.snappy(duration: 0.3)) {
                        openWheel = .wait
                        waitIndex = index
                    }
                } label: {
                    Text(CourseOptionStops.waitChipLabel(seconds))
                        .font(.footnote.weight(current ? .semibold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(current ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .glassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("等待 \(CourseOptionStops.waitChipLabel(seconds))")
            }
            Spacer(minLength: 0)
        }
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
        GlassSection("账号", footer: "每个账号的网页数据各自独立，登录互不影响，最多 \(AppModel.accountLimit) 个。左滑（或长按）可以重命名、写备注或删除；备注会显示在欢迎页和课程封面上。", order: 1) {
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
        GlassSection("欢迎区与外观", footer: "称呼会加在欢迎语前面，比如「小明，早上好呀」，只存在本机。「页面入场动画」让欢迎页和进度、AI 设置、设置、日志页的卡片依次浮现，「动画速度」调快慢（「欢迎回来」开场不受影响；系统开启「减弱动态效果」时不播放）。「背景配色」同时决定背景和按钮、进度条的颜色：「随时间」随早晚变化，「每日轮换」每天换一套。课程网页本身不会变色。", order: 2) {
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
            // Build 18: swatches instead of a text menu (8 palettes + 随时间 + 每日轮换 + 暮灰).
            VStack(alignment: .leading, spacing: 12) {
                SettingsIcon("背景配色", symbol: "paintpalette.fill", color: .pink)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 12) {
                    ForEach(BackgroundPreset.allCases) { preset in
                        Button {
                            var welcome = app.config.welcome
                            guard welcome.background != preset else { return }
                            welcome.background = preset
                            withAnimation(.smooth(duration: 0.35)) { app.setWelcome(welcome) }
                        } label: {
                            PaletteSwatch(preset: preset, selected: app.config.welcome.background == preset)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .sensoryFeedback(.selection, trigger: app.config.welcome.background)
            }
            .iconRow()
        }
    }

    private var deviceSection: some View {
        GlassSection("运行", footer: "iOS 会暂停后台应用里的网页。「静音音频」只让应用本身留在后台；「后台保活（实验性）」在课程网页里播放听不见的声音，并让课程视频以 1% 音量播放，尽量让网页在后台和锁屏时继续运行，但不能保证一定有效。运行时每 10 秒在「日志 → 保活」记一次心跳，可用来检查后台有没有被暂停；如果听到课程声音，请关掉这一项。运行中灵动岛和锁屏会显示实时进度（可在系统设置 → uXueScript → 实时活动中关闭）。", order: 3) {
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
        GlassSection("通用", footer: "「日志级别」决定「日志」页记录得多详细。清除网页数据、恢复出厂设置每次都会先确认。", order: 4) {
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

    /// Build 18: two rows — the version, and 「关于 uXueScript」 (everything else on its own page).
    private var aboutSection: some View {
        GlassSection("关于", order: 5) {
            LabeledContent("版本", value: "正式版 \(AppInfo.version) (\(AppInfo.build))")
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
