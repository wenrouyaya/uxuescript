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

    /// 0 = big clock, 1 = collapsed into the small header.
    private var collapse: CGFloat { min(1, max(0, (offset - 30) / 90)) }

    private var introPending: Bool { layer.introEntries > playedIntro }
    /// The page's content waits while 「欢迎回来」 is on screen.
    private var holding: Bool { introPending || (introRunning && introStage != .gone) }
    private var animations: Bool { app.config.welcome.pageAnimations && !reduceMotion }
    private var revealLive: Bool { active && !holding }
    private var speed: AnimationSpeed { app.config.welcome.animationSpeed }

    /// One item's float-in (see `WelcomeFloat`).
    private func float(_ order: Int, clock: Bool = false) -> WelcomeFloat {
        WelcomeFloat(shown: entered, order: order, animated: app.config.welcome.pageAnimations, reduceMotion: reduceMotion,
                     speed: speed, blur: clock ? WelcomeEntrance.clockBlur : WelcomeEntrance.itemBlur,
                     calm: app.config.features.calmMotion)
    }

    var body: some View {
        ZStack(alignment: .top) {
            AmbientBackground(animated: active, flows: true)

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
                        .padding(.horizontal, 24)

                    // Build 15 (plan C): account chip, then the 「今天」 card right under it.
                    // Build 16: the chip is centred under the header; the card stays full width.
                    accountRow
                        .padding(.horizontal, 24)
                        .padding(.top, 26)
                        .modifier(float(3))

                    cards
                        .padding(.top, 12)
                        .modifier(float(4))

                    dots
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                        .modifier(float(5))

                    Spacer(minLength: 160)
                }
                .padding(.top, 56)
            }
            .coordinateSpace(name: "welcomeScroll")
            .scrollIndicators(.hidden)
            // Build 16: the container is shown at once, NOT faded with the intro's dissolve. Every
            // item inside is still transparent (WelcomeFloat) until it floats in. In build 15 the
            // container faded in on the dissolve's ease-in, so the clock (first item, no delay)
            // finished most of its blur-in while the whole page was still nearly invisible — the
            // clock looked as if it had no blur-in while the later items did.
            .opacity(holding ? 0 : 1)
            .transaction(value: holding) { $0.animation = nil }

            compactHeader
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar
                .opacity(holding ? 0 : 1)
                .transaction(value: holding) { $0.animation = nil }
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
            withAnimation(.smooth(duration: MotionTiming.duration(0.6, calm: app.config.features.calmMotion,
                                                                  speed: app.config.welcome.animationSpeed.scale))) { countFromZero = false }
        }
    }

    // MARK: Header

    /// Build 16: centred header — clock, 「周X · M月D日」, the greeting (centred lines). The clock is
    /// SF Rounded semibold ~100 pt with slightly tighter tracking and a soft primary gradient. Each
    /// item floats in from a blur (clock first) and blurs out with the layer. The block drifts a
    /// few points per minute around the centre (burn-in).
    private var header: some View {
        TimelineView(.everyMinute) { context in
            let drift = WelcomeClock.drift(context.date)
            let greeting = GreetingPicker.twoLines(layer.greetingLine, nickname: app.config.welcome.nickname)
            let spot = clockSpot
            // Build 17: the spot is only read by the 「欢迎回来」 intro. Outside it, nothing is
            // recorded, so the layer's scale during the cross-fade (which moves the clock's global
            // frame every frame) schedules no work per frame.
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
                Text(WelcomeClock.dateLine(context.date))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
                    .modifier(float(1))
                VStack(alignment: .center, spacing: 2) {
                    Text(greeting.first)
                    if let second = greeting.second {
                        Text(second)
                    }
                }
                .font(.system(size: 30, weight: .light))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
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

    private static func spokenTime(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return "\(c.hour ?? 0)点\(c.minute ?? 0)分"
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

    static func clockText(_ date: Date) -> String { WelcomeClock.clockText(date) }

    // MARK: Accounts

    private var shownID: UUID? { page ?? app.config.tabs.active }

    /// The account capsule, centred under the greeting (build 16). With several accounts it is a menu (切换账号).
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
                    // Build 18: no `.tint(.primary)` here any more — the chip's number badge uses
                    // the palette tint; every text in the chip sets its own colour.
                    .accessibilityHint("切换账号")
                } else {
                    AccountChip(session: session, number: app.accountNumber(id),
                                label: app.displayLabel(for: id), menu: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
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
                                TodaySummary(session: session, now: context.date, zero: zero, title: "今天")
                                    .padding(20)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .glassCard(cornerRadius: 22)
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
            Text("v\(AppInfo.displayVersion) · 后台保活（实验性）\(app.keepAliveEnabled ? "已开启" : "已关闭")")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 32)
        .padding(.bottom, 8)
        .background { EdgeBlur(edge: .bottom).ignoresSafeArea(edges: .bottom) }
        .modifier(float(6))
    }

    /// 「进去看看 →」 / 「回去看看 →」: enters the workspace on its 进度 tab (that is all it does).
    private var enterButton: some View {
        let label = Text(app.anyRunning ? "回去看看 →" : "进去看看 →")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        return Button {
            UXSHaptic.play(.medium)
            layer.enterWorkspace()
        } label: { label }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .foregroundStyle(.tint)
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
                .background(Circle().fill(.tint))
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
            .font(.system(size: 100, weight: .semibold, design: .rounded))
            .tracking(-2)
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
/// chip, the 「今天」 card and the 进去看看 button, which are Liquid Glass, plus the bottom bar's edge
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
