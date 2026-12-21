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

    var body: some View {
        ZStack {
            // Opaque, hit-testable base (the ambient background is not hit-tested): touches on the
            // cover never reach the web page below it.
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            AmbientBackground(animated: false)
            if let session = app.activeSession {
                CourseCoverContent(session: session)
            }
        }
        .contentShape(Rectangle())
        .paletteTint()
        // Build 21: the cover's own items float in like every native page, each time the cover is in
        // front (课程 selected in the workspace). Only the cover — the web page below is untouched.
        .pageEntrance(active: layer.layer == .workspace && app.selectedTab == .course)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    header
                        .revealItem(.text, delay: 0)
                    hero(now: context.date)
                        .revealItem(.card, delay: PageRevealTiming.cardDelay(section: 1))
                    today(now: context.date)
                        .revealItem(.card, delay: PageRevealTiming.cardDelay(section: 2))
                    tiles
                        .revealItem(.card, delay: PageRevealTiming.cardDelay(section: 3))
                    Text("网页在后台照常加载，点「进入课程」直接接着学")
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
                .presentationDetents([.height(280)])
        }
    }

    // MARK: Actions

    private func tap(_ action: CourseWebAction) {
        if CourseCoverRules.needsConfirm(action, running: session.liveSnapshot.running) {
            pending = action
        } else {
            perform(action)
        }
    }

    private func perform(_ action: CourseWebAction) {
        switch action {
        case .enter:
            // Only the cover changes (fades out, then leaves the hierarchy). Nothing is sent to
            // the web page.
            withAnimation(reduceMotion ? .linear(duration: 0.15) : .easeOut(duration: CourseCoverTiming.fadeOut)) {
                cover.enter()
            }
        case .home:
            session.goHome(app.homeURL)
            hideCover(after: action)
        case .reload:
            session.reload()
            hideCover(after: action)
        case .back:
            session.goBack()
        case .forward:
            session.goForward()
        case .speed:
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
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .glassCapsule()
    }

    private var position: CoverPosition {
        let stats = store.today(session.id)
        let chapter = session.chapterTracker.chapter
        return CoverPosition.resolve(running: session.liveSnapshot.running,
                                     liveCourse: session.progress.metadata?.title,
                                     liveChapter: chapter.title, liveCompleted: chapter.completed,
                                     liveTotal: chapter.total, last: stats.last)
    }

    private func runState(now: Date) -> CoverRunState {
        let snapshot = session.liveSnapshot
        return CoverRunState.of(running: snapshot.running, waitingConfirm: snapshot.waitingConfirm,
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
                if state.isLive, let started = record?.startedAt, record?.outcome == nil {
                    Label {
                        Text(started, style: .timer)
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: "clock")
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
                    Image(systemName: "list.bullet.clipboard")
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
                            .contentTransition(.numericText())
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .animation(.snappy, value: fraction)
                }
            }
            Button {
                tap(.enter)
            } label: {
                HStack(spacing: 8) {
                    Text("进入课程")
                    Image(systemName: "arrow.right")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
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
            }
        }
    }

    private var idleHero: some View {
        let running = session.liveSnapshot.running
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
                                .contentTransition(.numericText())
                        }
                        .font(.subheadline)
                        .monospacedDigit()
                        CoverProgressBar(value: place.fraction)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("还没有学习记录")
                        .font(.title2.weight(.bold))
                    Text("点「进入课程」，在网页里打开课程章节，这里就会记下你学到哪儿。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button {
                tap(.enter)
            } label: {
                HStack(spacing: 8) {
                    Text("进入课程")
                    Image(systemName: "arrow.right")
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                StatTile(value: durationValue(minutes), caption: "学习时长")
                StatTile(value: value(stats.chapters, unit: "节"), caption: "完成章节")
                StatTile(value: value(stats.questions, unit: "道"), caption: "自动答题")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 24)
    }

    private var tiles: some View {
        let speed = CourseOptionStops.speedLabel(CourseOptionStops.speedIndex(app.config.options.lockSpeed))
        return HStack(spacing: 10) {
            QuickTile(title: "学习通首页", accessibility: "学习通首页") {
                Image(systemName: "house")
                    .font(.title2.weight(.medium))
            } action: { tap(.home) }
            QuickTile(title: "刷新网页", accessibility: "刷新网页") {
                Image(systemName: "arrow.clockwise")
                    .font(.title2.weight(.medium))
            } action: { tap(.reload) }
            QuickTile(title: "倍速", accessibility: "视频倍速 \(speed)") {
                Text(speed)
                    .font(.system(speedStyle(speed), design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } action: { tap(.speed) }
        }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    @ViewBuilder var icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                icon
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
        .buttonStyle(.plain)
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
                Text("左右拖动滑块选择；「不调整」按网页原来的速度。保存后下次打开课程页面时生效，正在播放的视频不受影响。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .revealItem(.text, delay: PageRevealTiming.cardDelay(section: 2))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
