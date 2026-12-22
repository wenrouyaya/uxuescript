import SwiftUI

/// Row title with a small SF Symbol in a rounded-square colour badge, like iOS Settings.
/// 1.2 (31): the symbol is an `AnimatedSymbol` — its own choreography (IconChoreography) plays when the
/// row first scrolls into view (once per page visit) and again when the badge is tapped.
struct SettingsIcon: View {
    let title: String
    let symbol: String
    var color: Color = .blue
    @State private var taps = 0

    init(_ title: String, symbol: String, color: Color = .blue) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        // Fixed geometry (28 pt badge, 14 pt gap) so the row's own separator can start exactly at
        // the title (`RowMetrics.iconTextLeading`), like iOS Settings.
        HStack(alignment: .center, spacing: RowMetrics.iconSpacing) {
            AnimatedSymbol(symbol: symbol, id: title, replay: taps)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: RowMetrics.iconColumn, height: RowMetrics.iconColumn)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color))
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { taps += 1 })
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

/// 1.2 (31): a plain (badge-less) animated symbol for rows that draw their own icon (关于 › 功能介绍,
/// 免责声明, 使用说明 groups); a tap on it replays its choreography.
struct TappableAnimatedSymbol: View {
    let symbol: String
    let id: String
    @State private var taps = 0

    var body: some View {
        AnimatedSymbol(symbol: symbol, id: id, replay: taps)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { taps += 1 })
            .accessibilityHidden(true)
    }
}

// MARK: Page visit (once per visit, only when visible)

/// One visit of a page: which icons already played (each plays once per visit, when it first becomes
/// visible) and the stagger of icons that appear together.
@MainActor
final class PageVisit: ObservableObject {
    @Published private(set) var token = 0
    private var played = Set<String>()
    private var nextSlot = Date.distantPast

    func begin() {
        played.removeAll()
        // 1.2 (31, probe): icons wait for the page's push / entrance (≈ 0.45 s) before the first plays,
        // so building the page and playing icons do not land in the same frames.
        nextSlot = Date().addingTimeInterval(0.45)
        token += 1
    }

    /// True the first time `id` asks during this visit.
    func claim(_ id: String) -> Bool { played.insert(id).inserted }

    /// Icons that come into view together start 70 ms apart.
    func staggerDelay() -> TimeInterval {
        let now = Date()
        let slot = max(now, nextSlot)
        nextSlot = slot.addingTimeInterval(0.07)
        return slot.timeIntervalSince(now)
    }
}

private struct PageVisitKey: EnvironmentKey {
    static let defaultValue: PageVisit? = nil
}

private struct PageVisitTokenKey: EnvironmentKey {
    static let defaultValue = 0
}

private struct ScrollMovingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var pageVisit: PageVisit? {
        get { self[PageVisitKey.self] }
        set { self[PageVisitKey.self] = newValue }
    }

    var pageVisitToken: Int {
        get { self[PageVisitTokenKey.self] }
        set { self[PageVisitTokenKey.self] = newValue }
    }

    /// 1.2 (31): the page's scroll view is moving (finger or deceleration). Icons that come into view
    /// meanwhile start when it settles, so no icon animation runs during a scroll.
    var scrollMoving: Bool {
        get { self[ScrollMovingKey.self] }
        set { self[ScrollMovingKey.self] = newValue }
    }
}

private struct PageVisitScope: ViewModifier {
    @StateObject private var visit = PageVisit()

    func body(content: Content) -> some View {
        content
            .environment(\.pageVisit, visit)
            .environment(\.pageVisitToken, visit.token)
            .onAppear { visit.begin() }
    }
}

extension View {
    /// A page whose icons / first title play once per visit (each appearance of the page is a visit).
    func pageVisitScope() -> some View { modifier(PageVisitScope()) }
}

// MARK: Animated symbol

/// The symbol's own transform during a choreography (keyframeAnimator value).
struct IconPose {
    var rotation: Double = 0
    var scale: Double = 1
    var x: Double = 0
    var y: Double = 0
}

/// Counters that trigger the discrete SF Symbols effects.
private struct IconFXCounters {
    var bounceUp = 0, bounceDown = 0
    var wiggleLeft = 0, wiggleRight = 0, wiggleClockwise = 0, wiggleUp = 0, wiggleForward = 0
    var rotateClockwise = 0, rotateCounterClockwise = 0
    var breathe = 0, pulse = 0

    mutating func fire(_ fx: IconFX) {
        switch fx {
        case .draw: break
        case .bounceUp: bounceUp += 1
        case .bounceDown: bounceDown += 1
        case .wiggleLeft: wiggleLeft += 1
        case .wiggleRight: wiggleRight += 1
        case .wiggleClockwise: wiggleClockwise += 1
        case .wiggleUp: wiggleUp += 1
        case .wiggleForward: wiggleForward += 1
        case .rotateClockwise: rotateClockwise += 1
        case .rotateCounterClockwise: rotateCounterClockwise += 1
        case .breathe: breathe += 1
        case .pulse: pulse += 1
        }
    }
}

/// An SF Symbol that plays its `IconChoreography` once per page visit when it first scrolls into the
/// visible area (`onScrollVisibilityChange`; icons off screen never animate) and whenever `replay`
/// changes (a tap). Off with 「图标动效」, 「全部动画」 or the system 「减弱动态效果」 → a still symbol.
/// Cheap at rest: no timeline, no per-frame work; the keyframes run only while playing (~1 s).
struct AnimatedSymbol: View {
    let symbol: String
    let id: String
    var replay: Int = 0

    @Environment(\.features) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pageVisit) private var visit
    @Environment(\.pageVisitToken) private var visitToken
    @Environment(\.scrollMoving) private var scrollMoving

    @State private var morph: String?
    @State private var drawHidden = false
    @State private var fx = IconFXCounters()
    @State private var plays = 0
    @State private var visible = false
    @State private var pending = false
    @State private var work = 0

    private var choreo: IconChoreo? {
        features.motion(\.settingsIconMotion, reduceMotion: reduceMotion) ? IconChoreography.choreo(symbol) : nil
    }

    var body: some View {
        if let choreo {
            animated(choreo)
        } else {
            Image(systemName: symbol)
        }
    }

    private func animated(_ c: IconChoreo) -> some View {
        let anchor = Self.anchor(c.anchor)
        let used = Set(c.steps.map(\.fx))
        // Only the effects this choreography uses are attached (fewer nodes per icon).
        return Image(systemName: morph ?? symbol)
            .modifier(SymbolFXModifier(used: used, fx: fx, drawHidden: drawHidden))
            .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp.byLayer)))
            .keyframeAnimator(initialValue: IconPose(), trigger: plays) { content, pose in
                content
                    .rotationEffect(.degrees(pose.rotation), anchor: anchor)
                    .scaleEffect(pose.scale, anchor: anchor)
                    .offset(x: pose.x, y: pose.y)
            } keyframes: { _ in
                KeyframeTrack(\IconPose.rotation) {
                    for key in c.rotation {
                        SpringKeyframe(key.value, duration: key.duration, spring: key.spring ? .bouncy : .smooth)
                    }
                }
                KeyframeTrack(\IconPose.scale) {
                    for key in c.scale {
                        SpringKeyframe(key.value, duration: key.duration, spring: key.spring ? .bouncy : .smooth)
                    }
                }
                KeyframeTrack(\IconPose.x) {
                    for key in c.x {
                        SpringKeyframe(key.value, duration: key.duration, spring: key.spring ? .bouncy : .smooth)
                    }
                }
                KeyframeTrack(\IconPose.y) {
                    for key in c.y {
                        SpringKeyframe(key.value, duration: key.duration, spring: key.spring ? .bouncy : .smooth)
                    }
                }
            }
            .onScrollVisibilityChange(threshold: 0.6) { isVisible in
                visible = isVisible
                if !isVisible {
                    pending = false
                } else if scrollMoving {
                    pending = true
                } else {
                    appear(c)
                }
            }
            .onChange(of: scrollMoving) { _, moving in
                if !moving, pending, visible {
                    pending = false
                    appear(c)
                }
            }
            .onChange(of: visitToken) { _, _ in
                // A new visit of a page that kept this icon on screen (e.g. back from a sub-page).
                if visible { appear(c) }
            }
            .onChange(of: replay) { _, _ in play(c, after: 0) }
            .onDisappear { work += 1 }
    }

    private func appear(_ c: IconChoreo) {
        if let visit {
            guard visit.claim(id + "|" + symbol) else { return }
            play(c, after: visit.staggerDelay())
        } else {
            play(c, after: 0.05)
        }
    }

    private func play(_ c: IconChoreo, after delay: TimeInterval) {
        work += 1
        let token = work
        func at(_ time: TimeInterval, _ action: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + time) {
                guard token == work else { return }
                action()
            }
        }
        at(0) {
            morph = nil
            plays += 1
        }
        for step in c.steps {
            if step.fx == .draw {
                at(step.at) {
                    var instant = Transaction()
                    instant.disablesAnimations = true
                    withTransaction(instant) { drawHidden = true }
                }
                at(step.at + 0.03) { drawHidden = false }
            } else {
                at(step.at) { fx.fire(step.fx) }
            }
        }
        if let swap = c.swap {
            at(swap.at) { withAnimation(.smooth(duration: 0.3)) { morph = swap.symbol } }
            at(swap.back) { withAnimation(.smooth(duration: 0.3)) { morph = nil } }
        }
    }

    private static func anchor(_ anchor: IconAnchor) -> UnitPoint {
        switch anchor {
        case .center: return .center
        case .bottom: return .bottom
        case .top: return .top
        case .bottomLeading: return .bottomLeading
        case .bottomTrailing: return .bottomTrailing
        }
    }
}

/// 1.2 (31): attaches only the SF Symbols effects a choreography uses (the set is fixed per icon, so
/// the view structure never changes).
private struct SymbolFXModifier: ViewModifier {
    let used: Set<IconFX>
    let fx: IconFXCounters
    let drawHidden: Bool

    func body(content: Content) -> some View {
        content
            .modifier(Draw(on: used.contains(.draw), hidden: drawHidden))
            .modifier(Discrete(on: used.contains(.bounceUp), value: fx.bounceUp, effect: .bounce.up.byLayer))
            .modifier(Discrete(on: used.contains(.bounceDown), value: fx.bounceDown, effect: .bounce.down.byLayer))
            .modifier(Discrete(on: used.contains(.wiggleLeft), value: fx.wiggleLeft, effect: .wiggle.left.byLayer))
            .modifier(Discrete(on: used.contains(.wiggleRight), value: fx.wiggleRight, effect: .wiggle.right.byLayer))
            .modifier(Discrete(on: used.contains(.wiggleClockwise), value: fx.wiggleClockwise, effect: .wiggle.clockwise.byLayer))
            .modifier(Discrete(on: used.contains(.wiggleUp), value: fx.wiggleUp, effect: .wiggle.up.byLayer))
            .modifier(Discrete(on: used.contains(.wiggleForward), value: fx.wiggleForward, effect: .wiggle.forward.byLayer))
            .modifier(Discrete(on: used.contains(.rotateClockwise), value: fx.rotateClockwise, effect: .rotate.clockwise.byLayer))
            .modifier(Discrete(on: used.contains(.rotateCounterClockwise), value: fx.rotateCounterClockwise, effect: .rotate.counterClockwise.byLayer))
            .modifier(Discrete(on: used.contains(.breathe), value: fx.breathe, effect: .breathe.pulse.byLayer))
            .modifier(Discrete(on: used.contains(.pulse), value: fx.pulse, effect: .pulse.byLayer))
    }

    private struct Draw: ViewModifier {
        let on: Bool
        let hidden: Bool

        func body(content: Content) -> some View {
            if on {
                content.symbolEffect(.drawOn.byLayer, isActive: hidden)
            } else {
                content
            }
        }
    }

    private struct Discrete<Effect: SymbolEffect & DiscreteSymbolEffect>: ViewModifier {
        let on: Bool
        let value: Int
        let effect: Effect

        func body(content: Content) -> some View {
            if on {
                content.symbolEffect(effect, value: value)
            } else {
                content
            }
        }
    }
}
