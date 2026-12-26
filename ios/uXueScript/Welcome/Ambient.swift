import SwiftUI
import UIKit

/// Shared motion values (Reduce Motion is checked at each use).
enum Motion {
    static let layerSpring = Animation.spring(response: 0.55, dampingFraction: 0.86)
    /// Welcome → workspace: the welcome fades out quickly (no ghosting over the page) while the
    /// page's own entrance starts at once, overlapping the tail of the island melt
    /// (`PageRevealTiming.afterWelcome` = 0).
    static let toWorkspace = Animation.easeOut(duration: LayerTiming.toWorkspace)
    /// Workspace → welcome.
    static let toWelcome = Animation.easeInOut(duration: LayerTiming.toWelcome)
}

/// Colour helpers for the 「背景配色」 themes (`ThemeSpec`, Welcome/Themes.swift).
enum TimeTint {
    static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Build 19: the SYSTEM colour scheme, set once at RootView (outside every theme override), so
/// themed subtrees that force light / dark text still know whether the system is in dark mode.
private struct SystemDarkKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var systemDark: Bool {
        get { self[SystemDarkKey.self] }
        set { self[SystemDarkKey.self] = newValue }
    }
}

/// Build 20: the ONE place the shown 「背景配色」 theme is resolved. Inputs are pushed in from
/// outside any view update (RootView `.onAppear` / `.onChange`, scene activation, a timer at the next
/// full hour for 随时间 / 每日轮换); `spec` is republished only when its `ThemeKey` really changes.
/// Views only read it — no view resolves a theme in its body, inside a TimelineView or per frame
/// (build 19 did, on every themed page, which together with the forced colour scheme on the tab
/// navigation stacks froze the app on 「进去看看」).
@MainActor
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()

    @Published private(set) var spec: ThemeSpec
    private(set) var key: ThemeKey
    private var preset: BackgroundPreset = .timeOfDay
    private var custom = CustomTheme()
    private var systemDark = false
    private var timer: Timer?

    private init() {
        let key = ThemeResolver.key(preset: .timeOfDay, custom: CustomTheme(), systemDark: false, date: Date())
        self.key = key
        spec = ThemeResolver.spec(for: key)
    }

    /// New settings or system appearance (called from RootView's onAppear / onChange, never from a body).
    func update(welcome: WelcomeConfig, systemDark: Bool) {
        preset = welcome.background
        custom = welcome.customTheme
        self.systemDark = systemDark
        refresh()
    }

    /// Re-resolves for the current time; publishes only on a real change.
    func refresh(now: Date = Date()) {
        let next = ThemeResolver.key(preset: preset, custom: custom, systemDark: systemDark, date: now)
        if next != key {
            key = next
            spec = ThemeResolver.spec(for: next)
        }
        schedule(after: now)
    }

    /// 随时间 / 每日轮换 change with the clock: one timer at the next full hour (+1 s), nothing else.
    private func schedule(after now: Date) {
        timer?.invalidate()
        timer = nil
        guard preset == .timeOfDay || preset == .daily else { return }
        let fire = ThemeResolver.nextBoundary(after: now).addingTimeInterval(1)
        let timer = Timer(fire: fire, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { ThemeStore.shared.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

/// Build 21: inputs of 「背景流动」 that are not view environment (the setting, Low Power Mode, the
/// welcome ↔ workspace cross-fade). Written only from RootView callbacks / notifications, and only
/// when a value changes.
@MainActor
final class BackgroundFlow: ObservableObject {
    static let shared = BackgroundFlow()

    @Published private(set) var gate = FlowGate()
    private var settle: DispatchWorkItem?

    private init() {
        gate.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                BackgroundFlow.shared.set(lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
            }
        }
    }

    func set(enabled: Bool) {
        if gate.enabled != enabled { gate.enabled = enabled }
    }

    func set(lowPower: Bool) {
        if gate.lowPower != lowPower { gate.lowPower = lowPower }
    }

    /// The layer changed: hold every drift still until the cross-fade is over. Build 22: token-based
    /// (`FlowGate.beginHold` / `endHold`) — only the latest change's timer ends the hold.
    func layerChanged() {
        let token = gate.beginHold()
        DispatchQueue.main.asyncAfter(deadline: .now() + FlowHoldTiming.hold) {
            MainActor.assumeIsolated { BackgroundFlow.shared.endHold(token) }
        }
    }

    func endHold(_ token: Int) {
        var next = gate
        next.endHold(token)
        if next != gate { gate = next }
    }

    /// Scene active again: no fade can still be running.
    func sceneBecameActive() {
        if gate.transitioning { gate.clearHold() }
    }
}

/// How long a layer change holds the backgrounds still: the longer cross-fade + 0.15 s.
enum FlowHoldTiming {
    static let hold: TimeInterval = max(LayerTiming.toWorkspace, LayerTiming.toWelcome) + 0.15
}

/// Build 22: the background's own `FlowClock`, kept per background view (a reference in @State, so
/// advancing it never re-renders anything; it is written only from onAppear / onChange, never body).
final class FlowClockBox {
    var clock = FlowClock()
}

/// The theme's mesh background (build 21: soft pastel / deep variant of the theme for the system
/// appearance; 纯白 / 纯黑 flat). Opaque, so it fully covers what is behind it. `animated` = this
/// background is on the page in front (the welcome or the selected native tab); it then flows
/// (「背景流动」, `FlowGate`: setting on, scene active, no Low Power Mode / Reduce Motion, no layer
/// cross-fade) at 30 fps, and holds its last frame while paused. A solid colour with Reduce
/// Transparency. Never placed over or inside the 课程 web view.
struct AmbientBackground: View {
    /// This background is on the page in front (the welcome or the selected native tab).
    var animated: Bool = false
    /// Build 22: this background can flow at all (the welcome and the workspace pages). It keeps its
    /// timeline while not in front — paused on its last pose — so going back to it never snaps it to
    /// the rest pose and back (that jump would show under the welcome's cross-fade).
    var flows: Bool = false
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject private var flow = BackgroundFlow.shared
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.features) private var motionFeatures
    /// 1.2 (31): 「全部动画」 off counts as reduced motion (native views only).
    private var reduceMotion: Bool { !motionFeatures.animates(reduceMotion: systemReduceMotion) }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    /// Build 17: the welcome layer is cross-fading (`WelcomeLayerTransition`) — the drift holds
    /// still (same timeline, no jump), so no mesh re-render lands in the fade's frames.
    @Environment(\.welcomeLeaving) private var leaving
    @State private var clock = FlowClockBox()

    private var running: Bool {
        flow.gate.allows(onScreen: animated, reduceMotion: reduceMotion, sceneActive: scenePhase == .active) && !leaving
    }

    var body: some View {
        let spec = theme.spec
        let running = self.running
        Group {
            if reduceTransparency {
                TimeTint.color(ThemeMath.blend(spec.veilColour, over: spec.base, max(spec.veil, 0.5)))
            } else if (flows || animated) && !reduceMotion && !spec.solid {
                // Motion only: the colours come from the store (resolved once per change). Paused =
                // the flow clock stops, so the last pose stays and resuming continues from it.
                let box = clock
                TimelineView(.animation(minimumInterval: FlowMotion.frameInterval, paused: !running)) { context in
                    ThemeMesh(spec: spec, time: box.clock.time(now: context.date.timeIntervalSinceReferenceDate))
                }
            } else {
                ThemeMesh(spec: spec)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { clock.clock.set(running: running, now: Date.timeIntervalSinceReferenceDate) }
        .onChange(of: running) { _, value in
            clock.clock.set(running: value, now: Date.timeIntervalSinceReferenceDate)
        }
        .onDisappear { clock.clock.set(running: false, now: Date.timeIntervalSinceReferenceDate) }
    }
}

/// A theme's 3 × 3 mesh (four blobs around the base) under its veil; flat for 纯白 / 纯黑. Also the
/// thumbnails of the 「背景配色」 picker (time 0 = rest pose, designed colours). Build 22: visible
/// flow — points sway 13–18 %, blob colours breathe ±15 % toward their neighbours (`FlowMotion`).
struct ThemeMesh: View {
    let spec: ThemeSpec
    var time: TimeInterval = 0

    private func drift(_ index: Int) -> Float {
        Float(FlowMotion.offset(index, time: time))
    }

    var body: some View {
        if spec.solid {
            TimeTint.color(ThemeMath.blend(spec.veilColour, over: spec.base, spec.veil))
        } else {
            let b = FlowMotion.blobs(spec.blobs, time: time).map { Color(red: $0.x, green: $0.y, blue: $0.z) }
            let topX: Float = 0.5 + drift(0)
            let leftY: Float = 0.5 + drift(1)
            let midX: Float = 0.5 + drift(2)
            let midY: Float = 0.5 + drift(3)
            let rightY: Float = 0.5 + drift(4)
            let bottomX: Float = 0.5 + drift(5)
            let points: [SIMD2<Float>] = [
                SIMD2<Float>(0, 0), SIMD2<Float>(topX, 0), SIMD2<Float>(1, 0),
                SIMD2<Float>(0, leftY), SIMD2<Float>(midX, midY), SIMD2<Float>(1, rightY),
                SIMD2<Float>(0, 1), SIMD2<Float>(bottomX, 1), SIMD2<Float>(1, 1),
            ]
            let colors: [Color] = [b[0], b[3], b[1], b[2], TimeTint.color(spec.base), b[0], b[1], b[2], b[3]]
            MeshGradient(width: 3, height: 3, points: points, colors: colors, smoothsColors: true)
                .overlay(Rectangle().fill(TimeTint.color(spec.veilColour).opacity(spec.veil)))
        }
    }
}

/// Liquid Glass card; solid with Reduce Transparency.
struct GlassCardStyle: ViewModifier {
    var cornerRadius: CGFloat = 24
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content.background(shape.fill(Color(.secondarySystemGroupedBackground)))
        } else {
            content.glassEffect(.regular, in: shape)
        }
    }
}

/// Liquid Glass capsule (account chip, buttons), optionally tinted.
struct GlassCapsuleStyle: ViewModifier {
    var tint: Color? = nil
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Capsule().fill(tint?.opacity(0.22) ?? Color(.secondarySystemGroupedBackground)))
        } else {
            content.glassEffect(glass, in: Capsule())
        }
    }

    private var glass: Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint.opacity(0.35)) }
        if interactive { glass = glass.interactive() }
        return glass
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 24) -> some View { modifier(GlassCardStyle(cornerRadius: cornerRadius)) }
    func glassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassCapsuleStyle(tint: tint, interactive: interactive))
    }
}

/// Progressive edge blur from public APIs: materials masked by gradients (strong at the edge,
/// fading out). Nothing with Reduce Transparency (system bars stay opaque there).
struct EdgeBlur: View {
    var edge: VerticalEdge
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            Color.clear
        } else {
            let start: UnitPoint = edge == .top ? .top : .bottom
            let end: UnitPoint = edge == .top ? .bottom : .top
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.35),
                                                 .init(color: .clear, location: 1)], startPoint: start, endPoint: end))
                Rectangle().fill(.thinMaterial)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .clear, location: 0.5)],
                                         startPoint: start, endPoint: end))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: Staggered row reveal

/// One page's reveal run: when it started and how many rows already took their turn.
/// A plain reference (not observable): rows read it when they appear, it never re-renders.
final class RevealPage {
    private(set) var startedAt: Date?
    private var next = 0

    func begin() {
        startedAt = Date()
        next = 0
    }

    /// Rows laid out right after the page was entered stagger; rows scrolled in later show at once.
    var staggering: Bool {
        guard let startedAt else { return true }
        return RevealTiming.staggers(elapsed: Date().timeIntervalSince(startedAt))
    }

    func take() -> Int {
        defer { next += 1 }
        return next
    }
}

struct RevealContext {
    var page: RevealPage?
    /// Bumped each time the page is left, so every row reveals again on the next entry.
    var epoch = 0
    /// Waiting for the page to be entered: rows of this epoch render in their start state.
    var armed = true
    /// 「页面入场动画」 on and Reduce Motion off.
    var enabled = false
    /// 「动画速度」.
    var speed: AnimationSpeed = .standard
}

private struct RevealContextKey: EnvironmentKey {
    static let defaultValue = RevealContext()
}

extension EnvironmentValues {
    var reveal: RevealContext {
        get { self[RevealContextKey.self] }
        set { self[RevealContextKey.self] = newValue }
    }
}

/// Owns a page's reveal: armed while the page is away, started when it is entered (`active`
/// becomes true while on screen). Rows below use opacity / offset / a small per-row blur only;
/// nothing is applied to the page itself, and the view hierarchy is never rebuilt.
struct RevealHost: ViewModifier {
    /// Page is in front (e.g. its layer is shown and, for the welcome, its intro is done).
    var active: Bool
    var enabled: Bool
    /// The page also counts its own onAppear / onDisappear (tabs); the welcome page is always mounted.
    var tracksAppearance = true
    var speed: AnimationSpeed = .standard

    @State private var page = RevealPage()
    @State private var epoch = 0
    @State private var armed = true
    @State private var appeared = false
    @State private var pendingStop: DispatchWorkItem?

    private var live: Bool { active && (appeared || !tracksAppearance) }

    func body(content: Content) -> some View {
        content
            .environment(\.reveal, RevealContext(page: page, epoch: epoch, armed: armed, enabled: enabled,
                                                     speed: speed))
            .onAppear {
                appeared = true
                if live { start() }
            }
            .onDisappear {
                appeared = false
                stop(after: 0)
            }
            .onChange(of: active) { _, _ in
                if live { start() } else { stop(after: 0.6) }
            }
    }

    private func start() {
        pendingStop?.cancel()
        pendingStop = nil
        guard armed else { return }
        page.begin()
        armed = false
    }

    /// Leaving: re-arm without animation. A layer change waits for its cross-fade to finish so the
    /// rows do not vanish while the page is still fading out.
    private func stop(after delay: TimeInterval) {
        pendingStop?.cancel()
        pendingStop = nil
        let rearm = {
            guard !armed else { return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                epoch += 1
                armed = true
            }
        }
        if delay <= 0 {
            rearm()
        } else {
            let item = DispatchWorkItem { if !live { rearm() } }
            pendingStop = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }
}

/// One row / card / item: floats up 10 pt, sharpens from an 8 pt blur and fades in, one after
/// another (40 ms apart, at most 0.6 s). The blur is per row only, never on a whole page.
struct RevealRow: ViewModifier {
    /// Fixed position in the sequence (welcome items); nil = order of appearance (list rows).
    var order: Int?
    @Environment(\.reveal) private var context
    @State private var revealedEpoch = -1

    private var isHidden: Bool {
        guard context.enabled, let page = context.page, revealedEpoch != context.epoch else { return false }
        return context.armed || page.staggering
    }

    func body(content: Content) -> some View {
        let hidden = isHidden
        content
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden ? RevealTiming.offset : 0)
            .blur(radius: hidden ? RevealTiming.blur : 0)
            .onAppear(perform: reveal)
            .onChange(of: context.armed) { _, armed in
                if !armed { reveal() }
            }
    }

    private func reveal() {
        guard let page = context.page, !context.armed, revealedEpoch != context.epoch else { return }
        let epoch = context.epoch
        guard context.enabled, page.staggering else {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { revealedEpoch = epoch }
            return
        }
        let index = order ?? page.take()
        let speed = context.speed
        withAnimation(.spring(response: RevealTiming.response(speed: speed), dampingFraction: 0.86)
            .delay(RevealTiming.delay(index: index, speed: speed))) {
            revealedEpoch = epoch
        }
    }
}

extension View {
    /// Staggered entrance of one row (see `RevealRow`). Applied to a `Group` of rows it applies to
    /// each row separately.
    func revealRow(order: Int? = nil) -> some View { modifier(RevealRow(order: order)) }
}

// Build 14: the tab bar no longer minimises on scroll (`tabBarMinimizeBehavior(.onScrollDown)`, builds
// 8–13). It made UIKit track the scroll view of the selected tab — on 课程 that is the WKWebView's
// own scroll view — and build 7 (working 课程 taps) had the default behaviour.

/// Small house button back to the welcome area (workspace toolbars).
struct WelcomeButton: View {
    var body: some View {
        Button {
            LayerModel.shared.showWelcome()
        } label: {
            Image(systemName: "house.circle")
        }
        .accessibilityLabel("欢迎区")
    }
}

/// Build 18: the 「背景配色」 accent as the view's tint (buttons, toggles, pills, progress bars,
/// `.tint` shape styles). Build 20: plus the theme's text colour as the default foreground style
/// (`.secondary` / `.tertiary` derive from it). It NEVER sets the colour scheme or the navigation
/// bar's scheme: build 19 forced `.environment(\.colorScheme)` + `.toolbarColorScheme` (inside a
/// per-minute TimelineView) on the tab navigation stacks, and the navigation controller and the page
/// kept re-laying each other out → the main thread looped forever in SwiftUI's render on 「进去看看」
/// (watchdog 0x8BADF00D). The theme comes from `ThemeStore` (resolved once per change).
/// The system light / dark appearance drives everything else (glass, bars, system colours) —
/// user preference 2026-12-20: native appearance, no colour-scheme overrides anywhere.
/// Applied per native page (welcome layer, 课程 cover, 进度, AI 设置, 设置, 日志, sheets, 关于) —
/// never above the 课程 web view (no tint / style on the TabView or RootView).
struct PaletteTint: ViewModifier {
    @ObservedObject private var theme = ThemeStore.shared

    func body(content: Content) -> some View {
        let spec = theme.spec
        content
            .tint(TimeTint.color(spec.accent))
            .foregroundStyle(TimeTint.color(spec.textColour))
    }
}

extension View {
    func paletteTint() -> some View { modifier(PaletteTint()) }
}
