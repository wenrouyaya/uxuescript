import SwiftUI
import UIKit

/// Shared motion values (Reduce Motion is checked at each use).
enum Motion {
    static let layerSpring = Animation.spring(response: 0.55, dampingFraction: 0.86)
    /// Welcome → workspace: the welcome fades out quickly (no ghosting over the page) while the
    /// page's own entrance starts just after it (`PageRevealTiming.afterWelcome`).
    static let toWorkspace = Animation.easeOut(duration: LayerTiming.toWorkspace)
    /// Workspace → welcome.
    static let toWelcome = Animation.easeInOut(duration: LayerTiming.toWelcome)
}

/// Colours of the ambient background (「背景配色」, `BackgroundPreset`): 随时间 = morning warm,
/// afternoon light blue, evening/night blue-purple; or a fixed preset. Light variants are clearly
/// coloured pastels, dark variants deep and desaturated.
struct TimeTint: Equatable {
    static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    var base: Color
    var blobs: [Color]

    static func palette(hour: Int, dark: Bool, preset: BackgroundPreset = .timeOfDay) -> TimeTint {
        func c(_ hex: UInt32) -> Color {
            Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
        }
        let hexes = preset.hexes(hour: hour, dark: dark)
        return TimeTint(base: c(hexes.base), blobs: hexes.blobs.map(c))
    }
}

/// Slow-drifting blurred colour blobs (MeshGradient). Opaque, so it fully covers what is behind
/// it. Static when `animated` is false (the workspace pages), Reduce Motion is on or the scene is not
/// active — then it only follows the hour's tint; a solid system background with Reduce Transparency.
struct AmbientBackground: View {
    var animated: Bool = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    /// Build 17: the welcome layer is cross-fading (`WelcomeLayerTransition`) — the drift holds
    /// still (same timeline, no jump), so no mesh re-render lands in the fade's frames.
    @Environment(\.welcomeLeaving) private var leaving
    @EnvironmentObject private var app: AppModel

    private var drifting: Bool { animated && !reduceMotion && scenePhase == .active }

    var body: some View {
        Group {
            if reduceTransparency {
                Color(.systemGroupedBackground)
            } else if drifting {
                TimelineView(.animation(minimumInterval: 1.0 / 15, paused: leaving)) { context in
                    BlobField(time: context.date.timeIntervalSinceReferenceDate, tint: tint(at: context.date))
                }
            } else {
                // Static: re-rendered once a minute at most (the tint changes with the hour).
                TimelineView(.everyMinute) { context in
                    BlobField(time: 0, tint: tint(at: context.date))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func tint(at date: Date) -> TimeTint {
        TimeTint.palette(hour: Calendar.current.component(.hour, from: date), dark: scheme == .dark,
                         preset: app.config.welcome.background.resolved(on: date))
    }
}

private struct BlobField: View {
    let time: TimeInterval
    let tint: TimeTint

    private func wave(_ speed: Double, _ phase: Double) -> Float {
        Float(sin(time * speed + phase))
    }

    var body: some View {
        let b = tint.blobs
        let topX: Float = 0.5 + 0.12 * wave(0.11, 0)
        let leftY: Float = 0.5 + 0.1 * wave(0.09, 1)
        let midX: Float = 0.5 + 0.15 * wave(0.07, 2)
        let midY: Float = 0.5 + 0.12 * wave(0.08, 3)
        let rightY: Float = 0.5 + 0.1 * wave(0.1, 4)
        let bottomX: Float = 0.5 + 0.12 * wave(0.12, 5)
        let points: [SIMD2<Float>] = [
            SIMD2<Float>(0, 0), SIMD2<Float>(topX, 0), SIMD2<Float>(1, 0),
            SIMD2<Float>(0, leftY), SIMD2<Float>(midX, midY), SIMD2<Float>(1, rightY),
            SIMD2<Float>(0, 1), SIMD2<Float>(bottomX, 1), SIMD2<Float>(1, 1),
        ]
        // Build 18: four distinct blob colours around a base-coloured centre (richer than build 12's
        // base-heavy grid; every colour keeps the readable-luma limits, unit-tested).
        let colors: [Color] = [b[0], b[3], b[1], b[2], tint.base, b[0], b[1], b[2], b[3]]
        return MeshGradient(width: 3, height: 3, points: points, colors: colors, smoothsColors: true)
            // Light veil only (build 11's 25 % base veil washed the light palettes out to white).
            .overlay(Rectangle().fill(tint.base.opacity(0.08)))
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

/// Build 18: the 「背景配色」 palette's accent colour as the view's tint (buttons, toggles, pills,
/// progress bars, `.tint` shape styles). Applied per native page (welcome, 课程 cover, 进度,
/// AI 设置, 设置, 日志) and to the 课程 cover — NEVER above the 课程 web view (no tint on the
/// TabView or RootView), so the web page and its hosting keep their own tint.
struct PaletteTint: ViewModifier {
    @EnvironmentObject private var app: AppModel
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        TimelineView(.everyMinute) { context in
            content.tint(accent(at: context.date))
        }
    }

    private func accent(at date: Date) -> Color {
        let preset = app.config.welcome.background.resolved(on: date)
        let hour = Calendar.current.component(.hour, from: date)
        return TimeTint.color(preset.accentHex(hour: hour, dark: scheme == .dark))
    }
}

extension View {
    func paletteTint() -> some View { modifier(PaletteTint()) }
}
