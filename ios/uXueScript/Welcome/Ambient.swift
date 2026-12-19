import SwiftUI
import UIKit

/// Shared motion values (Reduce Motion is checked at each use).
enum Motion {
    static let layerSpring = Animation.spring(response: 0.55, dampingFraction: 0.86)
}

/// Low-saturation colours of the ambient background by time of day: morning warm, afternoon light
/// blue, evening/night deep blue-purple (pale versions in light mode so text stays readable).
struct TimeTint: Equatable {
    var base: Color
    var blobs: [Color]

    enum Period { case morning, afternoon, night }

    static func period(hour: Int) -> Period {
        switch hour {
        case 5..<11: return .morning
        case 11..<17: return .afternoon
        default: return .night
        }
    }

    static func palette(hour: Int, dark: Bool) -> TimeTint {
        func c(_ hex: UInt32) -> Color {
            Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
        }
        switch (period(hour: hour), dark) {
        case (.morning, false): return TimeTint(base: c(0xFBF5EC), blobs: [c(0xF5DEC4), c(0xF2E7CC), c(0xEBDCE6), c(0xF7EBDD)])
        case (.afternoon, false): return TimeTint(base: c(0xEEF3F9), blobs: [c(0xCFE1F3), c(0xDCE9F1), c(0xE3E1F3), c(0xE6EFF7)])
        case (.night, false): return TimeTint(base: c(0xEDECF6), blobs: [c(0xD6D4EF), c(0xD0DBF1), c(0xE3D7ED), c(0xE7E6F4)])
        case (.morning, true): return TimeTint(base: c(0x1C1916), blobs: [c(0x46372A), c(0x3B3127), c(0x382D36), c(0x2A2420)])
        case (.afternoon, true): return TimeTint(base: c(0x121820), blobs: [c(0x213447), c(0x1D2D39), c(0x292C44), c(0x18222D)])
        case (.night, true): return TimeTint(base: c(0x0C0F1E), blobs: [c(0x1D244E), c(0x2A1E48), c(0x152748), c(0x141831)])
        }
    }
}

/// Slow-drifting blurred colour blobs (MeshGradient on iOS 18+, blurred circles before).
/// Opaque, so it fully covers what is behind it. Static when `animated` is false, Reduce Motion is
/// on or the scene is not active; a solid system background with Reduce Transparency.
struct AmbientBackground: View {
    var animated: Bool = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    private var drifting: Bool { animated && !reduceMotion && scenePhase == .active }

    var body: some View {
        Group {
            if reduceTransparency {
                Color(.systemGroupedBackground)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !drifting)) { context in
                    let date = context.date
                    let hour = Calendar.current.component(.hour, from: date)
                    BlobField(time: drifting ? date.timeIntervalSinceReferenceDate : 0,
                              tint: TimeTint.palette(hour: hour, dark: scheme == .dark))
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct BlobField: View {
    let time: TimeInterval
    let tint: TimeTint

    var body: some View {
        if #available(iOS 18.0, *) {
            mesh
        } else {
            circles
        }
    }

    private func wave(_ speed: Double, _ phase: Double) -> Float {
        Float(sin(time * speed + phase))
    }

    @available(iOS 18.0, *)
    private var mesh: some View {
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
        let colors: [Color] = [b[0], tint.base, b[1], tint.base, b[2], b[3], b[1], tint.base, b[0]]
        return MeshGradient(width: 3, height: 3, points: points, colors: colors, smoothsColors: true)
            .overlay(Rectangle().fill(tint.base.opacity(0.25)))
    }

    private var circles: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                tint.base
                Circle().fill(tint.blobs[0])
                    .frame(width: w * 0.95).position(x: w * (0.2 + 0.08 * CGFloat(wave(0.08, 0))), y: h * 0.15)
                Circle().fill(tint.blobs[1])
                    .frame(width: w * 0.9).position(x: w * (0.85 + 0.06 * CGFloat(wave(0.07, 1))), y: h * (0.45 + 0.05 * CGFloat(wave(0.06, 2))))
                Circle().fill(tint.blobs[2])
                    .frame(width: w * 1.0).position(x: w * (0.3 + 0.07 * CGFloat(wave(0.09, 3))), y: h * 0.85)
            }
            .blur(radius: 70)
        }
    }
}

/// Frosted glass card: Liquid Glass on iOS 26, else ultra-thin material with a thin highlight
/// stroke; solid with Reduce Transparency.
struct GlassCardStyle: ViewModifier {
    var cornerRadius: CGFloat = 24
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content.background(shape.fill(Color(.secondarySystemGroupedBackground)))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08)],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                                            lineWidth: 0.6))
        }
    }
}

/// Glass capsule (account chip, buttons), optionally tinted.
struct GlassCapsuleStyle: ViewModifier {
    var tint: Color? = nil
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Capsule().fill(tint?.opacity(0.22) ?? Color(.secondarySystemGroupedBackground)))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(glass, in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .background(Capsule().fill(tint?.opacity(0.18) ?? .clear))
                .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 0.6))
        }
    }

    @available(iOS 26.0, *)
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

    @State private var page = RevealPage()
    @State private var epoch = 0
    @State private var armed = true
    @State private var appeared = false
    @State private var pendingStop: DispatchWorkItem?

    private var live: Bool { active && (appeared || !tracksAppearance) }

    func body(content: Content) -> some View {
        content
            .environment(\.reveal, RevealContext(page: page, epoch: epoch, armed: armed, enabled: enabled))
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
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86).delay(RevealTiming.delay(index: index))) {
            revealedEpoch = epoch
        }
    }
}

extension View {
    /// Staggered entrance of one row (see `RevealRow`). Applied to a `Group` of rows it applies to
    /// each row separately.
    func revealRow(order: Int? = nil) -> some View { modifier(RevealRow(order: order)) }
}

/// Non-web workspace page (进度 / AI 设置 / 设置 / 日志): native grouped list, keyboard dismissed by
/// scrolling, rows reveal one by one each time the page is entered (tab switch or back from the
/// welcome area) unless 「页面入场动画」 is off or Reduce Motion is on.
private struct WorkspacePage: ViewModifier {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var layer = LayerModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .modifier(RevealHost(active: layer.layer == .workspace,
                                 enabled: app.config.welcome.pageAnimations && !reduceMotion))
    }
}

extension View {
    func workspacePage() -> some View { modifier(WorkspacePage()) }

    /// iOS 26: the tab bar shrinks while scrolling down; iOS 17–25 unchanged.
    @ViewBuilder
    func minimizingTabBar() -> some View {
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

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
