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

extension AppModel {
    /// The 「背景配色」 theme shown at `date`.
    func theme(at date: Date, systemDark: Bool) -> ThemeSpec {
        config.welcome.background.spec(on: date, systemDark: systemDark, custom: config.welcome.customTheme)
    }
}

/// The theme's mesh background (build 19: saturated iOS-wallpaper-style mesh + a veil that keeps
/// text readable; 纯白 / 纯黑 flat). Opaque, so it fully covers what is behind it. Static when
/// `animated` is false (the workspace pages), Reduce Motion is on or the scene is not active;
/// a solid system background with Reduce Transparency.
struct AmbientBackground: View {
    var animated: Bool = false
    @Environment(\.systemDark) private var systemDark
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
                TimelineView(.everyMinute) { context in
                    let spec = app.theme(at: context.date, systemDark: systemDark)
                    TimeTint.color(ThemeMath.blend(spec.veilColour, over: spec.base, max(spec.veil, 0.5)))
                }
            } else if drifting {
                TimelineView(.animation(minimumInterval: 1.0 / 15, paused: leaving)) { context in
                    ThemeMesh(spec: app.theme(at: context.date, systemDark: systemDark),
                              time: context.date.timeIntervalSinceReferenceDate)
                }
            } else {
                // Static: re-rendered once a minute at most (随时间 / 每日轮换 change with the clock).
                TimelineView(.everyMinute) { context in
                    ThemeMesh(spec: app.theme(at: context.date, systemDark: systemDark), time: 0)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A theme's 3 × 3 mesh (four blobs around the base) under its veil; flat for 纯白 / 纯黑. Also the
/// thumbnails of the 「背景配色」 picker (time 0 = still).
struct ThemeMesh: View {
    let spec: ThemeSpec
    var time: TimeInterval = 0

    private func wave(_ speed: Double, _ phase: Double) -> Float {
        Float(sin(time * speed + phase))
    }

    var body: some View {
        if spec.solid {
            TimeTint.color(spec.base)
        } else {
            let b = spec.blobs.map(TimeTint.color)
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
/// `.tint` shape styles). Build 19: also the theme's text appearance — white text on dark themes
/// (dark colour scheme), dark text on light ones — for this subtree only, plus the navigation bar.
/// Applied per native page (welcome, 课程 cover, 进度, AI 设置, 设置, 日志, sheets) — NEVER above the
/// 课程 web view (no tint / colour scheme on the TabView or RootView), so the web page, its hosting
/// and the tab bar keep the system look.
enum DiagFlags {
    static let env = ProcessInfo.processInfo.environment
    static let noToolbar = env["UXS_NO_TOOLBAR"] != nil
    static let noTabScheme = env["UXS_NO_TABSCHEME"] != nil
    static let noPageScheme = env["UXS_NO_PAGESCHEME"] != nil
    static let noTimeline = env["UXS_NO_TIMELINE"] != nil
    static let noSystemDark = env["UXS_NO_SYSTEMDARK"] != nil
}

struct PaletteTint: ViewModifier {
    @EnvironmentObject private var app: AppModel
    @Environment(\.systemDark) private var systemDark

    func body(content: Content) -> some View {
        if DiagFlags.noTimeline {
            styled(content, app.theme(at: Date(), systemDark: systemDark))
        } else {
            TimelineView(.everyMinute) { context in
                styled(content, app.theme(at: context.date, systemDark: systemDark))
            }
        }
    }

    @ViewBuilder private func styled(_ content: Content, _ spec: ThemeSpec) -> some View {
        let tinted = content.tint(TimeTint.color(spec.accent))
        if DiagFlags.noPageScheme {
            tinted
        } else if DiagFlags.noToolbar {
            tinted.environment(\.colorScheme, spec.lightText ? .dark : .light)
        } else {
            tinted
                .environment(\.colorScheme, spec.lightText ? .dark : .light)
                .toolbarColorScheme(spec.lightText ? .dark : .light, for: .navigationBar)
        }
    }
}

struct ThemeScheme: ViewModifier {
    @EnvironmentObject private var app: AppModel
    @Environment(\.systemDark) private var systemDark

    func body(content: Content) -> some View {
        if DiagFlags.noTabScheme {
            content
        } else if DiagFlags.noTimeline {
            content.environment(\.colorScheme, app.theme(at: Date(), systemDark: systemDark).lightText ? .dark : .light)
        } else {
            TimelineView(.everyMinute) { context in
                content.environment(\.colorScheme, app.theme(at: context.date, systemDark: systemDark).lightText ? .dark : .light)
            }
        }
    }
}

extension View {
    func themeScheme() -> some View { modifier(ThemeScheme()) }
    func paletteTint() -> some View { modifier(PaletteTint()) }
}
