import SwiftUI

/// 欢迎区, laid out like a Lock Screen widget page: a large rounded clock, a date capsule, the
/// greeting, the account capsule, a 「今天」 glass widget per account (swipe left / right to switch
/// accounts), and the entry controls. Shows only the app's own labels (「账号 N」 or the user's 备注),
/// never the 学习通 name or phone number.
///
/// Entering the workspace (swipe up or swipe down):
/// 1. the 进度 tab is selected silently while this opaque page still covers the workspace, so the
///    page is built in its hidden start state;
/// 2. the page follows the finger, then the whole welcome content springs up into the Dynamic
///    Island area — scaling toward the island while a progressive blur turns it into a soft orb
///    that melts into the capsule, and the drifting background fades to the shared one;
/// 3. `LayerModel.enterWorkspace()` reveals the workspace and its `WorkspacePage` entrance staggers
///    the cards in — the welcome collapses first, then the next level enters.
///
/// App entries (cold launch, back after the background rule) still open with the short 「欢迎回来」
/// intro phase of this same page.
struct WelcomeView: View {
    /// The welcome layer is in front (drives the background drift and the reveal).
    var active: Bool

    @EnvironmentObject private var app: AppModel
    @ObservedObject private var layer = LayerModel.shared
    @State private var page: UUID?
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.features) private var motionFeatures
    /// 1.2 (31): 「全部动画」 off counts as reduced motion (native views only).
    private var reduceMotion: Bool { !motionFeatures.animates(reduceMotion: systemReduceMotion) }

    // Intro phase (「欢迎回来」).
    private enum IntroStage { case start, shown, gone }
    /// Intro entries already played. Kept in LayerModel (build 14): the welcome view is now
    /// re-created on every entry and must not replay an intro it already showed.
    private var playedIntro: Int {
        get { layer.playedIntro }
        nonmutating set { layer.playedIntro = newValue }
    }
    @State private var introRunning = false
    @State private var introStage: IntroStage = .start
    @State private var introGeneration = 0
    /// Centre of the big clock (global), so the intro sits near it and dissolves into it. A plain
    /// reference: scrolling updates it without re-rendering the page; the intro reads it when its
    /// stage changes.
    @State private var clockSpot = ClockSpot()
    /// 「今天」 numbers start from 0 and roll up to today's values on each reveal.
    @State private var countFromZero = true
    /// Build 15: the page's items have floated in (from a blur, one after another).
    @State private var entered = false

    // Entry gesture / island collapse.
    @State private var entryProgress: CGFloat = 0
    /// Signed, real-time vertical offset of the page and the blurred orb during the drag.
    @State private var dragOffset: CGFloat = 0
    /// Offset from the page centre to the Dynamic Island centre (set once from geometry).
    @State private var islandOffset: CGFloat = -420
    /// Welcome page height (safe area), used to scale the 「欢迎页收拢速度」 drag distance.
    @State private var pageHeight: CGFloat = 760
    @State private var dragAxis: Axis?
    @State private var thresholdHaptic = false
    @State private var entering = false
    @State private var entryGeneration = 0

    private var introPending: Bool { layer.introEntries > playedIntro }
    /// The page's content waits while 「欢迎回来」 is on screen.
    private var holding: Bool { introPending || (introRunning && introStage != .gone) }
    private var animations: Bool { app.config.welcome.pageAnimations && !reduceMotion }
    private var revealLive: Bool { active && !holding }
    private var speed: AnimationSpeed { app.config.welcome.animationSpeed }
    /// 「舒缓动画节奏」 × 「动画速度」, used by the collapse spring as well as the item entrances.
    private var calm: Bool { app.config.features.calmMotion }
    private var entryDuration: TimeInterval {
        WelcomeEntry.collapseDuration(calm: calm, speed: speed.scale)
    }
    private var orbSpeed: WelcomeOrbSpeed { app.config.welcome.orbSpeed }
    /// Drag distance (pt) for full condensation, per 「欢迎页收拢速度」; upward and downward swipes use
    /// the same symmetric distance.
    private var fullDragDistance: CGFloat {
        min(520, max(170, pageHeight * orbSpeed.fullDistanceFraction))
    }

    /// One item's float-in (see `WelcomeFloat`).
    private func float(_ order: Int, clock: Bool = false) -> WelcomeFloat {
        WelcomeFloat(shown: entered, order: order, animated: app.config.welcome.pageAnimations, reduceMotion: reduceMotion,
                     speed: speed, blur: clock ? WelcomeEntrance.clockBlur : WelcomeEntrance.itemBlur,
                     calm: calm)
    }

    var body: some View {
        GeometryReader { geo in
            let pageCenterY = geo.size.height / 2
            let p = Double(entryProgress)
            let speed = orbSpeed
            // The drag itself drives the page almost all the way down to an orb; the release only
            // finishes the melt into the island.
            let collapse = WelcomeEntry.collapseProgress(entryProgress)
            let contentOpacity = 1 - WelcomeEntry.fade(progress: collapse)
            ZStack(alignment: .top) {
                AmbientBackground(animated: active && !entering, flows: true)
                    .opacity(1 - WelcomeEntry.backgroundFade(progress: collapse))
                    .ignoresSafeArea()

                ZStack(alignment: .top) {
                    pageContent
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                        .scaleEffect(x: 1 - WelcomeEntry.horizontalCollapse * collapse,
                                     y: 1 - WelcomeEntry.verticalCollapse * collapse,
                                     anchor: .center)
                        .offset(y: dragOffset)
                        .blur(radius: WelcomeEntry.blur(progress: collapse))
                        .opacity(contentOpacity)
                        .allowsHitTesting(!entering)

                    if !holding && p > speed.orbStart {
                        islandOrb
                            .scaleEffect(WelcomeEntry.orbScale(progress: p, speed: speed))
                            .blur(radius: WelcomeEntry.orbBlur(progress: p, speed: speed))
                            .opacity(WelcomeEntry.orbOpacity(progress: p, speed: speed))
                            .position(x: geo.size.width / 2, y: pageCenterY + dragOffset)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .opacity(holding ? 0 : 1)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onGeometryChange(for: CGFloat.self) { proxy in
                let islandY = 30 - proxy.frame(in: .global).minY
                return islandY - proxy.size.height / 2
            } action: { value in
                if abs(value - islandOffset) > 0.5 { islandOffset = value }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { value in
                if abs(value - pageHeight) > 0.5 { pageHeight = value }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(entryGesture)
            .accessibilityAction(named: Text("进入工作区")) {
                guard !entering, !holding else { return }
                completeEntry()
            }
            .overlay {
                if introPending || introRunning {
                    intro
                }
            }
            .onAppear {
                page = app.config.tabs.active
                playIntro()
                if revealLive {
                    startCountUp()
                    enter()
                }
            }
            .onChange(of: layer.introEntries) { _, _ in playIntro() }
            .onChange(of: revealLive) { _, live in
                if live {
                    startCountUp()
                    enter()
                }
            }
            .onChange(of: app.config.tabs.active) { _, id in
                if page != id { withAnimation(.snappy) { page = id } }
            }
            .onChange(of: page) { _, id in
                // Swiping the cards switches the account (the workspace shows it too).
                if let id, !app.isActive(id) { app.select(id) }
            }
            .onDisappear { entryGeneration += 1 }
        }
    }

    /// The page itself, from the clock down to the footer.
    private var pageContent: some View {
        VStack(spacing: 0) {
            hero
            accountRow
                .padding(.top, 14)
                .modifier(float(3))
            cards
                .padding(.top, 16)
                .modifier(float(4))
            if app.accounts.count > 1 {
                dots
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
                    .modifier(float(5))
            }
            Spacer(minLength: 18)
            bottomBar
                .modifier(float(6))
        }
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    /// A soft glass orb at the island landing point: the blurred, shrinking page is gathered into
    /// this small sphere, which then narrows and dissolves into the Dynamic Island.
    private var islandOrb: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [
                        Color.white.opacity(0.62),
                        Color.accentColor.opacity(0.46),
                        Color.accentColor.opacity(0.16),
                    ],
                    center: UnitPoint(x: 0.34, y: 0.28),
                    startRadius: 2,
                    endRadius: 46
                )
            )
            .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
            .frame(width: 58, height: 58)
            .shadow(color: Color.accentColor.opacity(0.42), radius: 18)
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
        .accessibilityHint("点一下跳过")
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
            // Launch work that waited for the intro (web preload, page pre-warm) may start now.
            LayerModel.shared.introFinished()
        }
    }

    private func skipIntro() {
        guard introRunning, introStage != .gone else { return }
        introGeneration += 1
        dissolveIntro(duration: IntroTiming.skip)
    }

    /// Items float in (each with its own delayed animation, `WelcomeFloat`). One run-loop turn
    /// later so the start state (blurred, transparent) is rendered first. The welcome view is
    /// mounted fresh on every entry, so this runs once per entry.
    private func enter() {
        guard !entered else { return }
        DispatchQueue.main.async {
            guard revealLive, !entered else { return }
            entered = true
        }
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
            withAnimation(.smooth(duration: MotionTiming.duration(0.6, calm: calm, speed: speed.scale))) {
                countFromZero = false
            }
        }
    }

    // MARK: Header

    /// The lock-screen style hero: big clock, date capsule, two-line greeting. The block keeps the
    /// subtle burn-in drift and every item keeps its staggered blur-in (`WelcomeFloat`).
    private var header: some View {
        TimelineView(.everyMinute) { context in
            let drift = WelcomeClock.drift(context.date)
            let greeting = GreetingPicker.twoLines(layer.greetingLine, nickname: app.config.welcome.nickname)
            let spot = clockSpot
            // The spot is only read by the 「欢迎回来」 intro. Outside it, nothing is recorded, so the
            // layer's scale during the cross-fade schedules no work per frame.
            let tracking = introPending || introRunning
            VStack(alignment: .center, spacing: 0) {
                // The clock is its own view (its digit roll animation stays inside it) and is
                // flattened before the float, so the float's blur / opacity act on the finished
                // glyphs as one layer instead of going through the numericText renderer.
                WelcomeClockFace(text: WelcomeClock.clockText(context.date),
                                 spoken: Self.spokenTime(context.date),
                                 animateDigits: !reduceMotion)
                    .compositingGroup()
                    .modifier(float(0, clock: true))
                    .modifier(WelcomeLayerBlur(reduceMotion: reduceMotion))
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .global).midY
                    } action: { value in
                        guard tracking else { return }
                        // Off the current layout pass (never in the first frame's update).
                        DispatchQueue.main.async { spot.midY = value }
                    }
                HStack(spacing: 5) {
                    Circle()
                        .fill(.tint)
                        .frame(width: 4.5, height: 4.5)
                    Text(WelcomeClock.dateLine(context.date))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.66))
                        .monospacedDigit()
                }
                .padding(.horizontal, 12)
                .frame(height: 27)
                .glassCapsule()
                .padding(.top, 4)
                .modifier(float(1))
                VStack(alignment: .center, spacing: 1) {
                    Text(greeting.first)
                    if let second = greeting.second {
                        Text(second)
                    }
                }
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.62))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .accessibilityElement(children: .combine)
                // 1.2 Beta (30): 「灵动文字动画」 — the greeting's glyphs rise and sharpen one by one.
                .livelyText(delay: 0.3)
                .modifier(float(2))
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .offset(x: drift.x, y: drift.y)
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: drift.x + drift.y * 10)
        }
    }

    private var hero: some View { header }

    private static func spokenTime(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return "\(c.hour ?? 0)点\(c.minute ?? 0)分"
    }

    static func clockText(_ date: Date) -> String { WelcomeClock.clockText(date) }

    // MARK: Accounts

    private var shownID: UUID? { page ?? app.config.tabs.active }

    /// The account capsule, centred under the greeting. With several accounts it is a menu (切换账号).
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
                                    label: app.displayLabel(for: id), menu: true,
                                    animatePulse: animations)
                    }
                    .accessibilityHint("切换账号")
                } else {
                    AccountChip(session: session, number: app.accountNumber(id),
                                label: app.displayLabel(for: id), menu: false,
                                animatePulse: animations)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        } else {
            Color.clear.frame(height: 0)
        }
    }

    private var cards: some View {
        let zero = countFromZero && animations
        return TimelineView(.everyMinute) { context in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(app.accounts) { account in
                        Group {
                            if let session = app.sessions[account.id] {
                                WelcomeTodaySummary(session: session, now: context.date, zero: zero, title: "今天")
                                    .padding(20)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .glassCard(cornerRadius: 30)
                            } else {
                                Color.clear.frame(height: 1)
                            }
                        }
                        .containerRelativeFrame(.horizontal)
                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                            content
                                .scaleEffect(phase.isIdentity ? 1 : 0.94)
                                .opacity(phase.isIdentity ? 1 : 0.78)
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
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            if app.accounts.count > 1 {
                ForEach(app.accounts) { account in
                    Capsule()
                        .fill(Color.primary.opacity(account.id == shownID ? 0.46 : 0.16))
                        .frame(width: account.id == shownID ? 16 : 6, height: 6)
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7), value: shownID)
        .accessibilityHidden(true)
    }

    // MARK: Bottom

    private var bottomBar: some View {
        VStack(spacing: 7) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 10.5, weight: .bold))
                Text("上滑进入")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(.secondary.opacity(0.78))
            .accessibilityHidden(true)

            HStack(spacing: 6) {
                PulseDot(color: app.keepAliveEnabled ? Color.green : Color.secondary, animated: animations && app.keepAliveEnabled)
                    .frame(width: 6, height: 6)
                Text("后台保活 · \(app.keepAliveEnabled ? "已开启" : "已关闭")")
                Text("·")
                Text("v\(AppInfo.displayVersion)")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.tertiary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 2)
    }

    // MARK: Gesture + island collapse

    private var entryGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .local)
            .onChanged { value in
                guard !entering, !holding else { return }
                if dragAxis == nil {
                    let dx = abs(value.translation.width)
                    let dy = abs(value.translation.height)
                    guard max(dx, dy) >= 10 else { return }
                    // Vertical drags enter; horizontal drags stay with the account card pager.
                    dragAxis = dy > dx * 1.12 ? .vertical : .horizontal
                }
                guard dragAxis == .vertical else { return }
                let dy = value.translation.height
                // Real-time directional follow: up drags move the page and orb up, down drags move
                // them down; both blur and shrink with the same distance.
                dragOffset = WelcomeEntry.dragOffset(translation: dy)
                entryProgress = WelcomeEntry.dragProgress(distance: abs(dy), fullDistance: fullDragDistance)
                let passed = WelcomeEntry.shouldEnter(translation: dy, predicted: dy)
                if passed != thresholdHaptic {
                    thresholdHaptic = passed
                    if passed { UXSHaptic.play(.light) }
                }
            }
            .onEnded { value in
                defer { dragAxis = nil; thresholdHaptic = false }
                guard !entering else { return }
                if dragAxis == .vertical {
                    let dy = value.translation.height
                    let predicted = value.predictedEndTranslation.height
                    if WelcomeEntry.shouldEnter(translation: dy, predicted: predicted) {
                        UXSHaptic.play(.medium)
                        completeEntry()
                    } else {
                        cancelEntry()
                    }
                }
            }
    }

    /// Swipe committed: select 进度 silently under this still-opaque page, then collapse the
    /// welcome into the Dynamic Island area. Only after the capsule lands does the
    /// layer switch, so the workspace page entrance starts on a clean next level.
    private func completeEntry() {
        guard !entering else { return }
        entering = true
        dragAxis = nil
        layer.prepareWorkspaceFromWelcome()
        if reduceMotion {
            layer.enterWorkspace()
            return
        }
        entryGeneration += 1
        let generation = entryGeneration
        // Spring, not a fixed timing curve: the page and the blurred orb continue from the
        // finger's position into the island's centre.
        let response = WelcomeEntry.springResponse(calm: calm, speed: speed.scale)
        withAnimation(.spring(response: response, dampingFraction: 0.84)) {
            dragOffset = islandOffset
            entryProgress = 1
        }
        // Switch once the orb has nearly reached the island; the layer fade overlaps its melt.
        let wait = min(0.36, max(0.22, entryDuration * 0.92))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            MainActor.assumeIsolated {
                guard generation == entryGeneration, layer.layer == .welcome else { return }
                layer.enterWorkspace()
            }
        }
    }

    private func cancelEntry() {
        guard !entering else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.18)
                                  : .spring(response: WelcomeEntry.springResponse(calm: calm, speed: speed.scale),
                                            dampingFraction: 0.8)) {
            dragOffset = 0
            entryProgress = 0
        }
    }
}

/// Account capsule like an iOS menu capsule: number, 「账号 N」 / 备注, live status dot, ⌃⌄ when it
/// opens the account menu.
private struct AccountChip: View {
    @ObservedObject var session: AccountSession
    let number: Int
    let label: String
    let menu: Bool
    let animatePulse: Bool

    var body: some View {
        let running = session.liveSnapshot.running
        HStack(spacing: 7) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 23, height: 23)
                .background(
                    Circle().fill(.tint)
                        .shadow(color: Color.accentColor.opacity(0.32), radius: 5, y: 3)
                )
            Text(label)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            HStack(spacing: 5) {
                PulseDot(color: running ? Color.green : Color.secondary, animated: animatePulse && running, diameter: 5.5)
                Text(running ? "运行中" : "空闲")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(running ? Color.green : Color.secondary)
                    .contentTransition(.opacity)
            }
            if menu {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 5)
        .padding(.trailing, 11)
        .frame(height: 34)
        .glassCapsule()
        .animation(animatePulse ? .snappy : nil, value: running)
    }
}

/// A dot with a soft expanding ring, used for 运行中 / 后台保活. The ring animation is optional so
/// Reduce Motion and 「页面入场动画」 off leave a still dot.
private struct PulseDot: View {
    var color: Color
    var animated: Bool
    var diameter: CGFloat = 6
    @State private var pulsing = false

    var body: some View {
        ZStack {
            if animated {
                Circle()
                    .stroke(color.opacity(0.55), lineWidth: 1)
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(pulsing ? 2.1 : 1)
                    .opacity(pulsing ? 0.02 : 0.65)
                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulsing)
            }
            Circle()
                .fill(color)
                .frame(width: diameter, height: diameter)
                .shadow(color: color.opacity(0.45), radius: 3)
        }
        .frame(width: diameter, height: diameter)
        .onAppear { pulsing = animated }
        .onChange(of: animated) { _, value in pulsing = value }
    }
}

/// Build 16 big clock: SF Rounded semibold ~100 pt, slightly negative tracking, monospaced
/// digits, a soft primary → 75 % primary gradient (light and dark). The minute change rolls the
/// digits (`numericText`); that animation is scoped to this view only.
private struct WelcomeClockFace: View {
    @Environment(\.motionClock) private var clock
    let text: String
    let spoken: String
    let animateDigits: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 84, weight: .semibold, design: .rounded))
            .tracking(-1.5)
            .monospacedDigit()
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .foregroundStyle(LinearGradient(colors: [Color.primary.opacity(0.92), Color.primary.opacity(0.72)],
                                            startPoint: .top, endPoint: .bottom))
            .contentTransition(.numericText())
            .animation(animateDigits ? .smooth(duration: clock.duration(0.4)) : nil, value: text)
            .accessibilityLabel(spoken)
    }
}

/// Where the big clock currently is (see `WelcomeView.intro`).
final class ClockSpot {
    var midY: CGFloat?
}

// MARK: Build 15 — float in from a blur / blur out with the layer

/// Set by `WelcomeLayerTransition` while the welcome layer is being inserted or removed. Build 17:
/// read only by the big clock (`WelcomeLayerBlur`) and the welcome's drifting background (which
/// pauses), so flipping it at the start of the cross-fade invalidates just those two views.
struct WelcomeLeavingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var welcomeLeaving: Bool {
        get { self[WelcomeLeavingKey.self] }
        set { self[WelcomeLeavingKey.self] = newValue }
    }
}

/// The welcome layer's insertion / removal (RootView): opacity + a slight scale of the welcome (the
/// foreground) only, and the `welcomeLeaving` flag. Reduce Motion → opacity only.
///
/// Build 17: build 15/16 blurred EVERY welcome item with the cross-fade — including the account
/// chip and the 「今天」 card, which are Liquid Glass, plus the bottom bar's edge
/// blur. Animating a blur radius over glass makes the GPU render each glass shape (with its
/// backdrop sampling) offscreen and re-blur it on every frame of the 0.26 s fade, so the fade
/// dropped frames. Now only the clock blurs (flattened text, no glass); everything else fades with
/// the layer as plain opacity / scale.
struct WelcomeLayerTransition: Transition {
    var motion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .environment(\.welcomeLeaving, motion && !phase.isIdentity)
            .opacity(phase.isIdentity ? 1 : 0)
            .scaleEffect(phase.isIdentity || !motion ? 1 : 1.04)
    }
}

/// The big clock blurs out / in with the layer cross-fade (no own animation: the layer transaction
/// animates it). None with Reduce Motion.
struct WelcomeLayerBlur: ViewModifier {
    var reduceMotion: Bool
    @Environment(\.welcomeLeaving) private var leaving

    func body(content: Content) -> some View {
        content.blur(radius: leaving && !reduceMotion ? WelcomeEntrance.layerBlur : 0)
    }
}

/// One welcome item: before `shown` it is transparent, blurred, slightly smaller and lower; then it
/// floats in on its own delayed animation (order × step, 「动画速度」). Reduce Motion → fade only;
/// 「页面入场动画」 off → shown at once. Build 17: no longer reads the layer flag (see
/// `WelcomeLayerTransition`).
struct WelcomeFloat: ViewModifier {
    var shown: Bool
    var order: Int
    var animated: Bool
    var reduceMotion: Bool
    var speed: AnimationSpeed
    var blur: Double
    /// 1.2 (35): 「舒缓动画节奏」.
    var calm = true

    func body(content: Content) -> some View {
        let visible = shown || !animated
        let motion = animated && !reduceMotion
        let animation: Animation? = !animated ? nil
            : reduceMotion
                ? .easeOut(duration: WelcomeEntrance.fade).delay(WelcomeEntrance.delay(order: order, speed: speed))
                : .smooth(duration: MotionTiming.duration(WelcomeEntrance.duration, calm: calm, speed: speed.scale))
                    .delay(MotionTiming.stagger(WelcomeEntrance.delay(order: order, speed: .standard), calm: calm, speed: speed.scale))
        content
            .scaleEffect(visible || !motion ? 1 : WelcomeEntrance.scale, anchor: .center)
            .offset(y: visible || !motion ? 0 : WelcomeEntrance.rise)
            .blur(radius: visible || !motion ? 0 : blur)
            .opacity(visible ? 1 : 0)
            .animation(animation, value: visible)
    }
}