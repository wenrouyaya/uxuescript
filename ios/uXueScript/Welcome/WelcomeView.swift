import SwiftUI

/// 欢迎区, laid out like the Lock Screen: small date above a large rounded clock, the greeting
/// beneath, then the account capsule, a 「今天」 summary card per account (swipeable) and the button
/// into the workspace. Shows only the app's own labels (「账号 N」 or the user's 备注), never the
/// 学习通 name or phone number.
///
/// App entries (cold launch, back after the background rule) open with a short 「欢迎回来」 intro
/// phase of this same page: the text sharpens in, holds, then dissolves while the page's items float
/// in one by one. It is not a layer or a screen of its own; the workspace underneath keeps loading.
struct WelcomeView: View {
    /// The welcome layer is in front (drives the background drift and the reveal).
    var active: Bool

    @EnvironmentObject private var app: AppModel
    @ObservedObject private var layer = LayerModel.shared
    @State private var offset: CGFloat = 0
    @State private var page: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Intro phase (「欢迎回来」).
    private enum IntroStage { case start, shown, gone }
    @State private var playedIntro = 0
    @State private var introRunning = false
    @State private var introStage: IntroStage = .start
    @State private var introGeneration = 0
    /// Centre of the big clock (global), so the intro sits near it and dissolves into it. A plain
    /// reference: scrolling updates it without re-rendering the page; the intro reads it when its
    /// stage changes.
    @State private var clockSpot = ClockSpot()
    /// 「今天」 numbers start from 0 and roll up to today's values on each reveal.
    @State private var countFromZero = true

    /// 0 = big clock, 1 = collapsed into the small header.
    private var collapse: CGFloat { min(1, max(0, (offset - 30) / 90)) }

    private var introPending: Bool { layer.introEntries > playedIntro }
    /// The page's content waits while 「欢迎回来」 is on screen.
    private var holding: Bool { introPending || (introRunning && introStage != .gone) }
    private var animations: Bool { app.config.welcome.pageAnimations && !reduceMotion }
    private var revealLive: Bool { active && !holding }

    var body: some View {
        ZStack(alignment: .top) {
            AmbientBackground(animated: active)

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    GeometryReader { geo in
                        let y = geo.frame(in: .named("welcomeScroll")).minY
                        Color.clear
                            .onAppear { offset = -y }
                            .onChange(of: y) { _, value in offset = -value }
                    }
                    .frame(height: 0)

                    header
                        .opacity(1 - collapse)
                        .scaleEffect(1 - 0.12 * collapse, anchor: .top)
                        .blur(radius: reduceMotion ? 0 : 6 * collapse)
                        .padding(.horizontal, 20)

                    accountRow
                        .padding(.horizontal, 20)
                        .padding(.top, 32)
                        .revealRow(order: 3)

                    cards
                        .padding(.top, 16)
                        .revealRow(order: 4)

                    dots
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                        .revealRow(order: 5)

                    Spacer(minLength: 160)
                }
                .padding(.top, 40)
            }
            .coordinateSpace(name: "welcomeScroll")
            .scrollIndicators(.hidden)
            .opacity(holding ? 0 : 1)

            compactHeader
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar
                .opacity(holding ? 0 : 1)
        }
        .overlay {
            if introPending || introRunning {
                intro
            }
        }
        .modifier(RevealHost(active: revealLive, enabled: animations, tracksAppearance: false))
        .onAppear {
            page = app.config.tabs.active
            playIntro()
            if revealLive { startCountUp() }
        }
        .onChange(of: layer.introEntries) { _, _ in playIntro() }
        .onChange(of: revealLive) { _, live in
            if live { startCountUp() }
        }
        .onChange(of: app.config.tabs.active) { _, id in
            if page != id { withAnimation(.snappy) { page = id } }
        }
        .onChange(of: page) { _, id in
            // Swiping the cards switches the account (the workspace shows it too).
            if let id, !app.isActive(id) { app.select(id) }
        }
    }

    // MARK: Intro (欢迎回来)

    /// Horizontally centred, vertically in the upper-middle of the safe area (33–38 % from its top,
    /// as close to the big clock as that allows, `IntroPlacement`); while dissolving it drifts up
    /// into the clock, which reveals in the same spot. Reduce Motion: it stays put and fades.
    private var intro: some View {
        GeometryReader { geo in
            let frame = geo.frame(in: .global)
            let safeTop = Double(frame.minY + geo.safeAreaInsets.top)
            let safeHeight = Double(geo.size.height - geo.safeAreaInsets.top - geo.safeAreaInsets.bottom)
            let clock = clockSpot.midY.map { Double($0) }
            let rest = IntroPlacement.restY(clockMidY: clock, safeTop: safeTop, safeHeight: safeHeight)
            let y = introStage == .gone
                ? IntroPlacement.dissolveY(clockMidY: clock, restY: rest, reduceMotion: reduceMotion)
                : rest
            introText
                .frame(width: geo.size.width)
                .position(x: geo.size.width / 2, y: CGFloat(y) - frame.minY)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: skipIntro)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("轻点跳过")
    }

    private var introText: some View {
        let still = reduceMotion
        return Text(IntroTiming.text(nickname: app.config.welcome.nickname))
            .font(.system(.largeTitle, design: .rounded).weight(.semibold))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 32)
            .opacity(introStage == .shown ? 1 : 0)
            .scaleEffect(still ? 1 : (introStage == .start ? 0.92 : introStage == .gone ? 1.06 : 1))
            // Animated blur on this small text only (never on a page).
            .blur(radius: still ? 0 : (introStage == .start ? 14 : introStage == .gone ? 10 : 0))
    }

    private func playIntro() {
        guard introPending else { return }
        introGeneration += 1
        let generation = introGeneration
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            playedIntro = layer.introEntries
            introRunning = true
            introStage = .start
        }
        let reduced = reduceMotion
        DispatchQueue.main.async {
            guard generation == introGeneration else { return }
            withAnimation(reduced ? .easeOut(duration: IntroTiming.fade) : .easeOut(duration: IntroTiming.sharpen)) {
                introStage = .shown
            }
        }
        let shownFor = reduced ? IntroTiming.fade + IntroTiming.reducedHold : IntroTiming.sharpen + IntroTiming.hold
        DispatchQueue.main.asyncAfter(deadline: .now() + shownFor) {
            guard generation == introGeneration else { return }
            dissolveIntro(duration: reduced ? IntroTiming.fade : IntroTiming.dissolve)
        }
    }

    /// The text blurs / fades out while the page's content comes in (the reveal starts now).
    private func dissolveIntro(duration: TimeInterval) {
        let generation = introGeneration
        withAnimation(.easeIn(duration: duration)) { introStage = .gone }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            guard generation == introGeneration else { return }
            introRunning = false
        }
    }

    private func skipIntro() {
        guard introRunning, introStage != .gone else { return }
        introGeneration += 1
        dissolveIntro(duration: IntroTiming.skip)
    }

    private func startCountUp() {
        guard animations else {
            countFromZero = false
            return
        }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { countFromZero = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard revealLive else { return }
            withAnimation(.smooth(duration: 0.6)) { countFromZero = false }
        }
    }

    // MARK: Header

    private var header: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 0) {
                Text(Self.dateText(context.date))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .revealRow(order: 0)
                Text(Self.clockText(context.date))
                    .font(.system(size: 92, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .global).midY
                    } action: { value in
                        clockSpot.midY = value
                    }
                    .revealRow(order: 1)
                Text(GreetingPicker.compose(layer.greetingLine, nickname: app.config.welcome.nickname))
                    .font(.title3.weight(.medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .revealRow(order: 2)
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// The big clock, collapsed: a small centred rounded time over a progressive blur at the top edge.
    private var compactHeader: some View {
        TimelineView(.everyMinute) { context in
            Text(Self.clockText(context.date))
                .font(.system(.headline, design: .rounded))
                .monospacedDigit()
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
                .background { EdgeBlur(edge: .top).ignoresSafeArea(edges: .top) }
        }
        .opacity(collapse)
        .allowsHitTesting(false)
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: date)
    }

    static func clockText(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    // MARK: Accounts

    private var shownID: UUID? { page ?? app.config.tabs.active }

    /// The account capsule, centred. With several accounts it is a menu (切换账号).
    @ViewBuilder
    private var accountRow: some View {
        if let id = shownID, let session = app.sessions[id] {
            Group {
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
                        AccountChip(session: session, number: app.accountNumber(id),
                                    label: app.displayLabel(for: id), menu: true)
                    }
                    .tint(.primary)
                    .accessibilityHint("切换账号")
                } else {
                    AccountChip(session: session, number: app.accountNumber(id),
                                label: app.displayLabel(for: id), menu: false)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var cards: some View {
        let blurSides = !reduceMotion
        let zero = countFromZero && animations
        return TimelineView(.everyMinute) { context in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(app.accounts) { account in
                        Group {
                            if let session = app.sessions[account.id] {
                                TodayCard(session: session, now: context.date, zero: zero)
                            } else {
                                Color.clear.frame(height: 1)
                            }
                        }
                        .containerRelativeFrame(.horizontal)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content
                                .scaleEffect(phase.isIdentity ? 1 : 0.92)
                                .blur(radius: phase.isIdentity || !blurSides ? 0 : 4)
                                .opacity(phase.isIdentity ? 1 : 0.7)
                        }
                        .id(account.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var dots: some View {
        HStack(spacing: 8) {
            if app.accounts.count > 1 {
                ForEach(app.accounts) { account in
                    Capsule()
                        .fill(Color.primary.opacity(account.id == shownID ? 0.5 : 0.18))
                        .frame(width: account.id == shownID ? 16 : 8, height: 8)
                }
            }
        }
        .animation(.snappy, value: shownID)
        .accessibilityHidden(true)
    }

    // MARK: Bottom

    private var bottomBar: some View {
        VStack(spacing: 8) {
            enterButton
            Text("v\(AppInfo.version) (\(AppInfo.build)) · 后台保活 \(app.keepAliveEnabled ? "已开启" : "已关闭")")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 32)
        .padding(.bottom, 8)
        .background { EdgeBlur(edge: .bottom).ignoresSafeArea(edges: .bottom) }
        .revealRow(order: 6)
    }

    /// 「进去看看 →」 / 「回去看看 →」: enters the workspace (that is all it does).
    @ViewBuilder
    private var enterButton: some View {
        let label = Text(app.anyRunning ? "回去看看 →" : "进去看看 →")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        if #available(iOS 26.0, *) {
            Button { layer.enterWorkspace() } label: { label }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .foregroundStyle(Color.accentColor)
        } else {
            Button { layer.enterWorkspace() } label: { label }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
    }
}

/// Account capsule like an iOS menu capsule: number, 「账号 N」 / 备注, status symbol, ⌃⌄ when it
/// opens the account menu.
private struct AccountChip: View {
    @ObservedObject var session: AccountSession
    let number: Int
    let label: String
    let menu: Bool

    var body: some View {
        let running = session.liveSnapshot.running
        HStack(spacing: 8) {
            Text("\(number)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.accentColor))
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Label(running ? "运行中" : "空闲", systemImage: running ? "play.circle.fill" : "pause.circle")
                .font(.footnote.weight(.medium))
                .foregroundStyle(running ? Color.green : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
            if menu {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .padding(.vertical, 6)
        .glassCapsule()
        .animation(.snappy, value: running)
    }
}

/// 「今天」: summary tiles like Fitness / Health (large rounded value, small caption), then where
/// the account is / was. `zero` shows 0s so the values roll up on each reveal.
private struct TodayCard: View {
    @ObservedObject var session: AccountSession
    @ObservedObject private var store = DailyStatsStore.shared
    let now: Date
    let zero: Bool

    var body: some View {
        let stats = store.today(session.id, now: now)
        let running = session.liveSnapshot.running
        let minutes = zero ? 0 : max(0, Int(stats.studySeconds / 60))
        VStack(alignment: .leading, spacing: 16) {
            Text("今天")
                .font(.headline)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                tile(durationValue(minutes), "学习时长")
                tile(value(zero ? 0 : stats.chapters, unit: "节"), "完成章节")
                tile(value(zero ? 0 : stats.questions, unit: "道"), "自动答题")
            }
            Divider()
            position(stats: stats, running: running)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 22)
    }

    private func tile(_ value: Text, _ caption: String) -> some View {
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

    private func number(_ n: Int) -> Text {
        Text("\(n)").font(.system(.title2, design: .rounded).weight(.semibold)).monospacedDigit()
    }

    private func unit(_ u: String) -> Text {
        Text(u).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func value(_ n: Int, unit u: String) -> Text {
        number(n) + unit(" " + u)
    }

    /// Same numbers as `AccountDailyStats.durationText`, with small units.
    private func durationValue(_ minutes: Int) -> Text {
        if minutes >= 60 {
            return number(minutes / 60) + unit(" 时 ") + number(minutes % 60) + unit(" 分")
        }
        return number(minutes) + unit(" 分")
    }

    @ViewBuilder
    private func position(stats: AccountDailyStats, running: Bool) -> some View {
        let chapter = session.chapterTracker.chapter
        let course = running ? (session.progress.metadata?.title ?? stats.last?.course ?? "") : (stats.last?.course ?? "")
        let title = running && !chapter.title.isEmpty ? chapter.title : (stats.last?.chapter ?? "")
        let done = running && chapter.total > 0 ? chapter.completed : (stats.last?.completed ?? 0)
        let total = running && chapter.total > 0 ? chapter.total : (stats.last?.total ?? 0)
        if course.isEmpty && title.isEmpty && total == 0 {
            VStack(alignment: .leading, spacing: 4) {
                Text(running ? "正在学习" : "还没有学习记录")
                    .font(.subheadline.weight(.semibold))
                Text(running ? "正在读取课程进度…" : "进去后在「课程」页打开课程章节即可开始")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(running ? "正在学习" : "上次停在")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text([course, title].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.body)
                    .lineLimit(2)
                if total > 0 {
                    let step = running && !session.progress.task.category.isEmpty
                        ? " · 任务点 第 \(session.progress.task.index + 1) 个" : ""
                    Text("章节 \(done)/\(total)\(step)")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    ProgressBar(value: Double(done) / Double(max(total, 1)))
                        .padding(.top, 8)
                }
            }
        }
    }
}

private struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(Color.accentColor)
                    .frame(width: geo.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 6)
        .animation(.snappy, value: value)
    }
}

/// Where the big clock currently is (see `WelcomeView.intro`).
final class ClockSpot {
    var midY: CGFloat?
}
