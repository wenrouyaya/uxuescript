import SwiftUI

/// Build 18: the 「课程」 cover — a native page in FRONT of the 课程 web page (a sibling above
/// `CourseTabView` in `CourseTabContainer`, never a modifier on it). Shows where the account
/// stopped, today's numbers and three quick actions. 「进入课程」 only fades the cover out and removes
/// it: no navigation, reload, JavaScript, scroll or layout change reaches the page, which keeps
/// loading and running underneath the whole time.
///
/// Buttons only (no gestures). 学习通首页 / 刷新网页 ask first while the account is 运行中
/// (`CourseCoverRules`); 倍速 only saves the option, so it never asks.
struct CourseCoverView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var layer = LayerModel.shared
    @ObservedObject private var parallax = ParallaxMotion.shared
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.features) private var motionFeatures
    /// 1.2 (31): 「全部动画」 off counts as reduced motion (native views only).
    private var reduceMotion: Bool { !motionFeatures.animates(reduceMotion: systemReduceMotion) }

    private var front: Bool { layer.layer == .workspace && app.selectedTab == .course }

    var body: some View {
        let features = app.config.features
        let flow = features.motion(\.coverFlow, reduceMotion: reduceMotion)
        let tilt = features.motion(\.coverParallax, reduceMotion: reduceMotion)
        ZStack {
            // Opaque, hit-testable base (the ambient background is not hit-tested): touches on the
            // cover never reach the web page below it.
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            // 1.2 Beta (30): 「封面流动背景」 (flows while the cover is in front) and 「封面视差」 (default
            // off: the background shifts a little with the phone's tilt). The cover only — the web page
            // below never gets either.
            AmbientBackground(animated: flow && front, flows: flow)
                .scaleEffect(tilt ? 1.08 : 1)
                .offset(tilt ? parallax.offset : .zero)
                .animation(tilt ? .interactiveSpring(response: 0.4, dampingFraction: 0.8) : nil, value: parallax.offset)
            if let session = app.activeSession {
                CourseCoverContent(session: session)
            }
        }
        .contentShape(Rectangle())
        .paletteTint()
        .onAppear { if tilt && front { parallax.start() } }
        .onDisappear { if tilt { parallax.stop() } }
        .onChange(of: tilt && front) { _, on in
            if on { parallax.start() } else { parallax.stop() }
        }
        // Build 21: the cover's own items float in like every native page, each time the cover is in
        // front (课程 selected in the workspace). Only the cover — the web page below is untouched.
        .pageEntrance(active: layer.layer == .workspace && app.selectedTab == .course)
        // 1.4.5 (55): 封面盖住课程页时，识别本页题目胶囊落在封面底部标签栏上方。
        .overlay(alignment: .bottom) {
            if let session = app.activeSession {
                ManualAnswerDock(session: session, placement: .bottomCenter)
            }
        }
    }
}

private struct CourseCoverContent: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var session: AccountSession
    @ObservedObject private var store = DailyStatsStore.shared
    @ObservedObject private var cover = CourseCoverModel.shared
    /// Build 22: how the latest run started / ended (from the Live Activity controller).
    @ObservedObject private var board = CoverRunBoard.shared
    @State private var pending: CourseWebAction?
    @State private var choosingSpeed = false
    /// 1.2 (33): taps on 「进入课程」 (its arrow icon replays from frame 0).
    @State private var enterTaps = 0
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.features) private var motionFeatures
    /// 1.2 (31): 「全部动画」 off counts as reduced motion (native views only).
    private var reduceMotion: Bool { !motionFeatures.animates(reduceMotion: systemReduceMotion) }
    /// 1.2 Beta (30): re-reads the run state when a cancelled / interrupted banner expires (3 s).
    @State private var tick = 0
    /// 1.2 Beta (30): 「完成庆祝」 burst and 「数字递增」 progress.
    @State private var showBurst = false
    @State private var completions = 0
    @State private var countFraction: Double = 1
    @Namespace private var glass

    private var features: FeaturesConfig { app.config.features }

    private func motion(_ key: WritableKeyPath<FeaturesConfig, Bool>) -> Bool {
        features.motion(key, reduceMotion: reduceMotion)
    }

    /// 1.2 Beta (30): 运行中 as the cover shows it — after 主页 / 刷新 / ‹ › stopped the run, only a fresh
    /// start counts (the old page's leftovers never keep the cover on 运行中 / 「如需停止…」).
    private var running: Bool {
        let stopped = board.navigationStops[session.id] != nil
        let fresh = session.progress.state == .executing || session.task.returnTrip != nil || session.task.exam != nil
        return CoverRunRules.effectiveRunning(running: session.liveSnapshot.running, navigationStopped: stopped, freshStart: fresh)
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = tick >= 0 ? max(context.date, Date()) : context.date
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    header
                        .revealItem(.text, delay: 0)
                    hero(now: now)
                        .revealItem(.card, delay: PageRevealTiming.cardDelay(section: 1))
                    today(now: now)
                        .revealItem(.card, delay: PageRevealTiming.cardDelay(section: 2))
                    tiles
                        .revealItem(.card, delay: PageRevealTiming.cardDelay(section: 3))
                    Text("网页后台持续加载 · 点「进入课程」即刻衔接")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                        .revealItem(.text, delay: PageRevealTiming.cardDelay(section: 4))
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .task(id: board.records[session.id]?.endedAt) {
            // A cancelled / interrupted run shows ≤ 3 s, then the cover looks again (idle).
            guard let wait = CoverRunRules.nextRefresh(record: board.records[session.id], now: Date()) else { return }
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            tick += 1
        }
        .onChange(of: board.records[session.id]?.outcome) { _, outcome in
            guard outcome == .completed else { return }
            completions += 1
            if motion(\.celebration) {
                showBurst = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { showBurst = false }
            }
        }
        .uxsHaptic(.success, trigger: completions)
        .alert(CourseCoverRules.confirmTitle,
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { action in
            Button(CourseCoverRules.cancelTitle, role: .cancel) {}
            Button(CourseCoverRules.confirmButton(action), role: .destructive) { perform(action) }
        } message: { action in
            Text(CourseCoverRules.confirmMessage(action))
        }
        .sheet(isPresented: $choosingSpeed) {
            CourseSpeedSheet(initial: CourseOptionStops.speedIndex(app.config.options.lockSpeed))
                .environmentObject(app)
        }
    }

    // MARK: Actions

    private func tap(_ action: CourseWebAction) {
        if CourseCoverRules.needsConfirm(action, running: session.liveSnapshot.running) {
            // 1.3 (46): warning before an action that would interrupt the running task.
            UXSHaptic.play(.warning)
            pending = action
        } else {
            perform(action)
        }
    }

    private func perform(_ action: CourseWebAction) {
        switch action {
        case .enter:
            UXSHaptic.play(.medium)
            // Only the cover changes (fades out, then leaves the hierarchy). Nothing is sent to
            // the web page.
            withAnimation(reduceMotion ? .linear(duration: 0.15) : .easeOut(duration: CourseCoverTiming.fadeOut)) {
                cover.enter()
            }
        case .home:
            UXSHaptic.play(session.liveSnapshot.running ? .heavy : .medium)
            session.goHome(app.homeURL)
            hideCover(after: action)
        case .reload:
            UXSHaptic.play(session.liveSnapshot.running ? .heavy : .medium)
            session.reload()
            hideCover(after: action)
        case .back:
            UXSHaptic.play(.light)
            session.goBack()
        case .forward:
            UXSHaptic.play(.light)
            session.goForward()
        case .speed:
            UXSHaptic.play(.light)
            choosingSpeed = true
        }
    }

    /// Build 22: 学习通首页 / 刷新网页 on the cover go straight to the web page after their action
    /// (the same fade as 「进入课程」; only the cover changes).
    private func hideCover(after action: CourseWebAction) {
        guard CourseCoverRules.hidesCover(action) else { return }
        withAnimation(reduceMotion ? .linear(duration: 0.15) : .easeOut(duration: CourseCoverTiming.fadeOut)) {
            cover.enter()
        }
    }

    // MARK: Parts

    private var header: some View {
        HStack(alignment: .center) {
            Text("课程")
                .font(.largeTitle.weight(.bold))
                .livelyText()
            Spacer(minLength: 12)
            if app.accounts.count > 1 {
                Menu {
                    ForEach(app.accounts) { account in
                        Button {
                            app.select(account.id)
                        } label: {
                            if app.isActive(account.id) {
                                Label(app.displayLabel(for: account.id), systemImage: "checkmark")
                            } else {
                                Text(app.displayLabel(for: account.id))
                            }
                        }
                    }
                } label: {
                    chip(menu: true)
                }
                .accessibilityHint("切换账号")
            } else {
                chip(menu: false)
            }
        }
        .padding(.top, 8)
    }

    /// 「账号 N」 or the user's 备注 only — never a name read from the page.
    private func chip(menu: Bool) -> some View {
        HStack(spacing: 6) {
            Text("\(app.accountNumber(session.id))")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(.tint))
            Text(app.displayLabel(for: session.id))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            if menu {
                CoverIcon(symbol: "chevron.up.chevron.down", base: 12, style: .caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .glassCapsule()
        // 1.7.1: the whole capsule is the menu hit target, not only the text / avatar inside it.
        .contentShape(Capsule())
    }

    private var position: CoverPosition {
        let stats = store.today(session.id)
        let chapter = session.chapterTracker.chapter
        return CoverPosition.resolve(running: running,
                                     liveCourse: session.progress.metadata?.title,
                                     liveChapter: chapter.title, liveCompleted: chapter.completed,
                                     liveTotal: chapter.total, last: stats.last)
    }

    private func runState(now: Date) -> CoverRunState {
        let snapshot = session.liveSnapshot
        return CoverRunState.of(running: running, waitingConfirm: snapshot.waitingConfirm,
                                courseFinished: session.progress.state == .finished,
                                record: board.records[session.id], now: now)
    }

    private func hero(now: Date) -> some View {
        let state = runState(now: now)
        return Group {
            if state == .idle {
                idleHero
            } else {
                runHero(state)
            }
        }
        .animation(.snappy, value: state)
    }

    /// Build 22: the script is running / paused / just finished or failed — what it is doing now.
    /// Only state the app already has (Live Activity input, chapter tracker, run start / end).
    private func runHero(_ state: CoverRunState) -> some View {
        let snapshot = session.liveSnapshot
        let place = position
        let line = CoverRunLine.of(kind: snapshot.kind.rawValue, step: snapshot.step,
                                   completed: place.completed, total: place.total,
                                   finished: state == .finished)
        let record = board.records[session.id]
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                RunPill(state: state)
                Spacer(minLength: 8)
                if state.isLive, !motion(\.glassMorph), let started = record?.startedAt, record?.outcome == nil {
                    Label {
                        Text(started, style: .timer)
                            .monospacedDigit()
                    } icon: {
                        CoverIcon(symbol: "clock", base: 17, style: .subheadline)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("已运行 \(started, style: .relative)"))
                }
            }
            if let detail = state.detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Build 25: the run's summary (same text as its end notification).
            if !state.isLive, let summary = record?.summary, !summary.isEmpty {
                Label {
                    Text(summary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    CoverIcon(symbol: "list.bullet.clipboard", base: 17, style: .subheadline)
                }
                .font(.subheadline.weight(.medium))
                // Build 25 (user): in-page hints never animate.
                .transaction { $0.animation = nil }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(state.isLive ? "正在学习" : "刚才在学")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(place.course.isEmpty ? "课程" : place.course)
                    .font(.title.weight(.bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if !place.chapter.isEmpty {
                    Text(place.chapter)
                        .font(.title3)
                        .lineLimit(3)
                }
            }
            if state.isLive {
                HStack(spacing: 8) {
                    Label(line.taskType ?? line.kind, systemImage: Self.taskSymbol(line.taskType, kind: snapshot.kind))
                        .contentTransition(motion(\.symbolMotion) ? .symbolEffect(.replace) : .identity)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassCapsule()
                    if let step = line.stepDetail {
                        Text(step)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            if let fraction = line.fraction, let section = line.section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(section)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((fraction * 100).rounded(.down)))%")
                            .fontWeight(.semibold)
                            .foregroundStyle(.tint)
                            .rollingNumber(fraction)
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                    HStack(spacing: 12) {
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                            .animation(.snappy, value: fraction)
                        // 1.2 Beta (30): 「进度环动画」.
                        if motion(\.progressRing) {
                            ProgressRing(value: fraction, lineWidth: 4)
                                .frame(width: 26, height: 26)
                        }
                    }
                }
            }
            runButtons(state: state, started: record?.outcome == nil ? record?.startedAt : nil)
            // Build 25: how to stop a running task (both actions ask 「AI 正在运行」 first).
            if state.isLive {
                Text(RunNotices.cancelHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transaction { $0.animation = nil }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 28)
        // 1.2 Beta (30): 「运行中光晕」 and the silent 「完成庆祝」 (cover only).
        .overlay {
            RunningShimmer(cornerRadius: 28, active: state == .running && motion(\.shimmer))
        }
        .overlay(alignment: .top) {
            if showBurst && state == .finished {
                CompletionBurst()
                    .transition(.opacity)
            }
        }
    }

    /// 「进入课程」 and, while running, the elapsed-time capsule. 1.2 Beta (30) 「液态玻璃运行按钮」: both in
    /// one GlassEffectContainer, so the capsule buds out of / melts into the glass when the run
    /// starts / ends (otherwise the time stays in the card's header).
    @ViewBuilder
    private func runButtons(state: CoverRunState, started: Date?) -> some View {
        let morph = motion(\.glassMorph)
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    enterTaps += 1
                    tap(.enter)
                } label: {
                    HStack(spacing: 8) {
                        Text("进入课程")
                        CoverIcon(symbol: "arrow.right", base: 20, style: .headline, tap: enterTaps)
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                if morph, state.isLive, let started {
                    Label {
                        Text(started, style: .timer)
                            .monospacedDigit()
                    } icon: {
                        CoverIcon(symbol: "clock", base: 17, style: .subheadline)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .glassEffect(.regular.tint(.green.opacity(0.18)).interactive(), in: .capsule)
                    .glassEffectID("run-timer", in: glass)
                    .accessibilityLabel(Text("已运行 \(started, style: .relative)"))
                }
            }
        }
    }

    private static func taskSymbol(_ type: String?, kind: LiveRunKind) -> String {
        switch type {
        case "视频": return "play.rectangle"
        case "音频": return "waveform"
        case "文档": return "doc.text"
        case "章节测验": return "checklist"
        case "课堂回看": return "person.2.wave.2"
        default:
            switch kind {
            case .course: return "book"
            case .work: return "pencil.and.list.clipboard"
            case .exam: return "doc.questionmark"
            case .manual: return "text.viewfinder"
            }
        }
    }

    private var idleHero: some View {
        let running = self.running
        let place = position
        let status = CourseCoverStatus.of(running: running, loading: session.isLoading, hasRecord: place.hasRecord)
        return VStack(alignment: .leading, spacing: 14) {
            StatusPill(status: status)
            if place.hasRecord {
                VStack(alignment: .leading, spacing: 6) {
                    Text(running ? "正在学习" : "上次停在")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !place.course.isEmpty {
                        Text(place.course)
                            .font(.title.weight(.bold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    if !place.chapter.isEmpty {
                        Text(place.chapter)
                            .font(.title3)
                            .lineLimit(3)
                    }
                }
                if place.total > 0 {
                    VStack(spacing: 8) {
                        HStack {
                            Text(place.chapterLine)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(place.percent)%")
                                .fontWeight(.semibold)
                                .foregroundStyle(.tint)
                                .rollingNumber(Double(place.percent))
                        }
                        .font(.subheadline)
                        .monospacedDigit()
                        CoverProgressBar(value: place.fraction)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("暂无学习记录")
                        .font(.title2.weight(.bold))
                    Text("进入课程并打开章节，学习进度将在此自动落位。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button {
                enterTaps += 1
                tap(.enter)
            } label: {
                HStack(spacing: 8) {
                    Text("进入课程")
                    CoverIcon(symbol: "arrow.right", base: 20, style: .headline, tap: enterTaps)
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 28)
        .animation(.snappy, value: status)
    }

    private func today(now: Date) -> some View {
        let stats = store.today(session.id, now: now)
        let minutes = max(0, Int(stats.studySeconds / 60))
        return VStack(alignment: .leading, spacing: 12) {
            Text("今天")
                .font(.headline)
            // 1.2 Beta (30): 「数字递增」 — the three numbers count up from 0 when the cover appears.
            CountUp(fraction: countFraction) { f in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    StatTile(value: durationValue(Self.scaled(minutes, f)), caption: "学习时长")
                    StatTile(value: value(Self.scaled(stats.chapters, f), unit: "节"), caption: "完成章节")
                    StatTile(value: value(Self.scaled(stats.questions, f), unit: "道"), caption: "自动答题")
                }
            }
            .modifier(CountUpDriver(fraction: $countFraction))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 24)
    }

    private var tiles: some View {
        let speed = CourseOptionStops.speedLabel(CourseOptionStops.speedIndex(app.config.options.lockSpeed))
        return HStack(spacing: 10) {
            QuickTile(title: "学习通首页", accessibility: "学习通首页") { taps in
                CoverIcon(symbol: "house", base: 27, style: .title2, tap: taps)
            } action: { tap(.home) }
            QuickTile(title: "刷新网页", accessibility: "刷新网页") { taps in
                CoverIcon(symbol: "arrow.clockwise", base: 27, style: .title2, tap: taps)
            } action: { tap(.reload) }
            QuickTile(title: "倍速", accessibility: "视频倍速 \(speed)") { _ in
                Text(speed)
                    .font(.system(speedStyle(speed), design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } action: { tap(.speed) }
        }
    }

    private static func scaled(_ value: Int, _ fraction: Double) -> Int {
        fraction >= 1 ? value : Int((Double(value) * fraction).rounded(.down))
    }

    /// 「不调整」 is longer than 「1.5×」: one size smaller.
    private func speedStyle(_ label: String) -> Font.TextStyle {
        label.count > 4 ? .body : .title3
    }

    private func number(_ n: Int) -> Text {
        Text("\(n)").font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit()
    }

    private func unit(_ u: String) -> Text {
        Text(u).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func value(_ n: Int, unit u: String) -> Text {
        Text("\(number(n))\(unit(" " + u))")
    }

    /// Same numbers as the 进度 「今日学习」 card.
    private func durationValue(_ minutes: Int) -> Text {
        if minutes >= 60 {
            return Text("\(number(minutes / 60))\(unit(" 时 "))\(number(minutes % 60))\(unit(" 分"))")
        }
        return Text("\(number(minutes))\(unit(" 分"))")
    }
}

/// Build 22: 运行中 / 已暂停 / 已完成 / 出错了, with a softly pulsing dot while running (static with
/// Reduce Motion).
private struct RunPill: View {
    let state: CoverRunState
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.features) private var motionFeatures
    /// 1.2 (31): 「全部动画」 off counts as reduced motion (native views only).
    private var reduceMotion: Bool { !motionFeatures.animates(reduceMotion: systemReduceMotion) }

    var body: some View {
        let color: Color = {
            switch state {
            case .running: return .green
            case .paused: return .orange
            case .finished: return .blue
            case .error: return .red
            case .idle: return .secondary
            }
        }()
        HStack(spacing: 6) {
            Image(systemName: "circle.fill")
                .font(.system(size: 8))
                .foregroundStyle(color)
                .symbolEffect(.pulse, options: .repeating, isActive: state.pulses && !reduceMotion)
            Text(state.title ?? "")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(color.opacity(0.15)))
        .accessibilityElement(children: .combine)
    }
}

private struct StatusPill: View {
    let status: CourseCoverStatus

    var body: some View {
        let color: Color = {
            switch status {
            case .running: return .green
            case .loading: return .orange
            case .resumable: return .green
            case .empty: return .secondary
            }
        }()
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(status.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(color.opacity(0.15)))
    }
}

private struct StatTile: View {
    let value: Text
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            value
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct QuickTile<Icon: View>: View {
    let title: String
    let accessibility: String
    /// 1.2 (33): gets the tile's tap count (its icon replays from frame 0 on each tap).
    @ViewBuilder var icon: (Int) -> Icon
    let action: () -> Void

    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            VStack(spacing: 8) {
                // 1.2 (33): 「封面图标动效」 = the part-drawn icon clip (CoverIcon), no symbol effect.
                icon(taps)
                    .foregroundStyle(.tint)
                    .frame(height: 28)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 92)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        // 1.2 Beta (30): 「按压回弹」. 1.3 (46): the haptic is now chosen by the action in `perform`.
        .buttonStyle(BounceButtonStyle())
        .glassCard(cornerRadius: 22)
        .accessibilityLabel(accessibility)
    }
}

private struct CoverProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(.tint)
                    .frame(width: geo.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 8)
        .animation(.snappy, value: value)
    }
}

/// The cover's 倍速 chooser: the same native slider as 设置 → 视频倍速 (build 19). Saves the option
/// only (read by the page on its next load) — nothing is sent to the page.
struct CourseSpeedSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    /// 1.2 (31): measured content height → content-sized sheet (was a fixed 280 pt).
    @State private var contentHeight: CGFloat = 0

    init(initial: Int) {
        _index = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("视频倍速").font(.headline)
                    Spacer(minLength: 8)
                    Text(CourseOptionStops.speedLabel(index))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: index)
                }
                .revealItem(.text, delay: 0)
                SpeedStopSlider(selection: $index)
                    // Glass thumb: fades / rises without blur (like the glass cards).
                    .revealItem(.card, delay: PageRevealTiming.cardDelay(section: 1))
                Text(SettingsFooters.speedSheet)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .revealItem(.text, delay: PageRevealTiming.cardDelay(section: 2))
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .frame(maxHeight: .infinity, alignment: .top)
            // Build 21: same entrance as every native page.
            .pageEntrance()
            .navigationTitle("视频倍速")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .paletteTint()
        // Navigation bar (inline title + 完成) above the measured content.
        .presentationDetents([.height(CGFloat(SheetFit.height(content: Double(contentHeight), chrome: 64, fallback: 280)))])
        .onChange(of: index) { _, _ in save() }
        .onDisappear(perform: save)
    }

    private func save() {
        var options = app.config.options
        guard index != CourseOptionStops.speedIndex(options.lockSpeed) else { return }
        options.lockSpeed = CourseOptionStops.speed(at: index)
        app.setOptions(options)
    }
}

/// The toolbar's way back to the cover (课程 toolbar, plain SwiftUI Button). Only the cover fades
/// in; the web page is not touched.
struct CourseCoverButton: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.features) private var motionFeatures
    /// 1.2 (31): 「全部动画」 off counts as reduced motion (native views only).
    private var reduceMotion: Bool { !motionFeatures.animates(reduceMotion: systemReduceMotion) }

    var body: some View {
        Button {
            withAnimation(reduceMotion ? .linear(duration: 0.15) : .easeInOut(duration: CourseCoverTiming.fadeIn)) {
                CourseCoverModel.shared.show()
            }
        } label: {
            Image(systemName: "rectangle.stack")
        }
        .accessibilityLabel("课程封面")
    }
}

/// Build 18: the 课程 tab content — the unchanged `CourseTabView` (toolbar + web stage) with the
/// cover as a SIBLING above it. Only the cover is transitioned; the web layer gets no transform,
/// opacity, blur, frame or modifier of any kind.
struct CourseTabContainer: View {
    @ObservedObject private var cover = CourseCoverModel.shared
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.features) private var motionFeatures
    /// 1.2 (31): 「全部动画」 off counts as reduced motion (native views only).
    private var reduceMotion: Bool { !motionFeatures.animates(reduceMotion: systemReduceMotion) }

    var body: some View {
        ZStack {
            CourseTabView()
            if cover.shown {
                CourseCoverView()
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.02)))
                    .zIndex(1)
            }
        }
    }
}

/// 1.2 (33, user: 课程封面的图标不动): a 课程封面 icon — our own part drawing (PartIconLibrary) that plays
/// once when the cover appears (after its fade-in) and again, from frame 0, when its button is tapped.
/// 「封面图标动效」 + 「全部动画」 + 减弱动态效果 decide whether it moves; it never takes touches, so the
/// button's tap always acts. Native cover only — nothing here touches the course web page.
private struct CoverIcon: View {
    let symbol: String
    var tap: Int = 0
    @ScaledMetric private var size: CGFloat
    @State private var shown = 0

    init(symbol: String, base: CGFloat, style: Font.TextStyle, tap: Int = 0) {
        self.symbol = symbol
        self.tap = tap
        _size = ScaledMetric(wrappedValue: base, relativeTo: style)
    }

    var body: some View {
        AnimatedSymbol(symbol: symbol, id: "cover." + symbol, replay: shown + tap, size: size,
                       motionKey: \.symbolMotion, autoPlay: false)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + CourseCoverTiming.fadeIn + 0.12) { shown += 1 }
            }
    }
}
