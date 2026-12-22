import SwiftUI

/// Row title with a small SF Symbol in a rounded-square colour badge, like iOS Settings.
/// 1.2 (31): the symbol is an `AnimatedSymbol` — its own choreography (IconChoreography) plays when the
/// row first scrolls into view (once per page visit) and again when the badge is tapped.
struct SettingsIcon: View {
    let title: String
    let symbol: String
    var color: Color = .blue
    /// 1.2 (32): changed by the row's own action (e.g. its switch) → the icon's clip restarts.
    var replay: Int = 0

    init(_ title: String, symbol: String, color: Color = .blue, replay: Int = 0) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.replay = replay
    }

    var body: some View {
        // Fixed geometry (28 pt badge, 14 pt gap) so the row's own separator can start exactly at
        // the title (`RowMetrics.iconTextLeading`), like iOS Settings.
        HStack(alignment: .center, spacing: RowMetrics.iconSpacing) {
            // 1.2 (32): the badge never takes touches — the whole row's tap is the row's action.
            AnimatedSymbol(symbol: symbol, id: title, replay: replay)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: RowMetrics.iconColumn, height: RowMetrics.iconColumn)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

/// 1.2 (31): a plain (badge-less) animated symbol for rows that draw their own icon (关于 › 功能介绍,
/// 免责声明, 使用说明 groups). 1.2 (32): it takes no touches (no tap-to-replay gesture any more); the
/// row's own tap is never intercepted.
struct TappableAnimatedSymbol: View {
    let symbol: String
    let id: String

    var body: some View {
        AnimatedSymbol(symbol: symbol, id: id)
            .allowsHitTesting(false)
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
        // 1.2 (31, probe): icons wait for the page's push / entrance (0.6 s; 1.2 (32): never during a push / pop) before the first plays,
        // so building the page and playing icons do not land in the same frames.
        nextSlot = Date().addingTimeInterval(0.6)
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

/// The glyph's pose in one frame of its clip (keyframeAnimator value). 1.2 (32): transforms, opacity
/// and a reveal mask only — never an SF Symbols effect.
struct IconPose {
    var rotation: Double = 0
    var scale: Double = 1
    var x: Double = 0
    var y: Double = 0
    var fxRotation: Double = 0
    var fxScale: Double = 1
    var fxX: Double = 0
    var fxY: Double = 0
}

/// 1.2 (32): the glyph's look in one frame of its clip: fade, draw-on reveal, cross-fade to the swap
/// symbol (a second keyframeAnimator, so neither builder holds more than 8 tracks).
struct IconLook {
    var opacity: Double = 1
    var reveal: Double = 1
    var mix: Double = 0
}

/// 1.2 (32): an SF Symbol that plays its choreography as a fixed CLIP (`IconClip`) on a STATIC glyph —
/// plain `Image(systemName:)`, no `symbolEffect`, no symbol content transition (build 31's live SF
/// Symbols effects crashed RenderBox on iOS 27.0.1). It never takes touches (`allowsHitTesting(false)`):
/// the row's own tap always acts (navigate / toggle) and, for in-place rows, `replay` changes as a side
/// effect and restarts the clip from frame 0 (a restart replaces a running clip, never stacks). Plays once
/// per page visit when it first scrolls into view, after the push and after scrolling stops; the finished
/// clip rests on the normal icon. Off with 「图标动效」, 「全部动画」 or 「减弱动态效果」 → a still symbol.
struct AnimatedSymbol: View {
    let symbol: String
    let id: String
    var replay: Int = 0

    @Environment(\.features) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pageVisit) private var visit
    @Environment(\.pageVisitToken) private var visitToken
    @Environment(\.scrollMoving) private var scrollMoving

    @State private var plays = 0
    @State private var visible = false
    @State private var pending = false
    @State private var work = 0

    private var choreo: IconChoreo? {
        features.motion(\.settingsIconMotion, reduceMotion: reduceMotion) ? IconChoreography.choreo(symbol) : nil
    }

    var body: some View {
        Group {
            if let choreo {
                animated(choreo, IconClip.make(choreo))
            } else {
                Image(systemName: symbol)
            }
        }
        .allowsHitTesting(false)
    }

    private func animated(_ c: IconChoreo, _ clip: IconClip) -> some View {
        let anchor = Self.anchor(c.anchor)
        return Image(systemName: symbol)
            .keyframeAnimator(initialValue: IconLook(), trigger: plays) { _, look in
                ZStack {
                    // The own glyph and (for a morph) the other one cross-fade; both static images.
                    Image(systemName: symbol)
                        .opacity(1 - look.mix)
                    if let other = clip.swapSymbol {
                        Image(systemName: other)
                            .opacity(look.mix)
                            .scaleEffect(0.8 + 0.2 * look.mix)
                    }
                }
                .mask(alignment: .leading) {
                    Rectangle().scaleEffect(x: max(0, min(1, look.reveal)), y: 1, anchor: .leading)
                }
                .opacity(look.opacity)
            } keyframes: { _ in
                KeyframeTrack(\IconLook.opacity) { for key in clip.opacity { Self.frame(key) } }
                KeyframeTrack(\IconLook.reveal) { for key in clip.reveal { Self.frame(key) } }
                KeyframeTrack(\IconLook.mix) { for key in clip.mix { Self.frame(key) } }
            }
            .keyframeAnimator(initialValue: IconPose(), trigger: plays) { content, pose in
                content
                    .rotationEffect(.degrees(pose.rotation + pose.fxRotation), anchor: anchor)
                    .scaleEffect(pose.scale * pose.fxScale, anchor: anchor)
                    .offset(x: pose.x + pose.fxX, y: pose.y + pose.fxY)
            } keyframes: { _ in
                KeyframeTrack(\IconPose.rotation) { for key in clip.rotation { Self.frame(key) } }
                KeyframeTrack(\IconPose.scale) { for key in clip.scale { Self.frame(key) } }
                KeyframeTrack(\IconPose.x) { for key in clip.x { Self.frame(key) } }
                KeyframeTrack(\IconPose.y) { for key in clip.y { Self.frame(key) } }
                KeyframeTrack(\IconPose.fxRotation) { for key in clip.fxRotation { Self.frame(key) } }
                KeyframeTrack(\IconPose.fxScale) { for key in clip.fxScale { Self.frame(key) } }
                KeyframeTrack(\IconPose.fxX) { for key in clip.fxX { Self.frame(key) } }
                KeyframeTrack(\IconPose.fxY) { for key in clip.fxY { Self.frame(key) } }
            }
        .onScrollVisibilityChange(threshold: 0.6) { isVisible in
            visible = isVisible
            if !isVisible {
                pending = false
                work += 1
            } else if scrollMoving {
                pending = true
            } else {
                appear()
            }
        }
        .onChange(of: scrollMoving) { _, moving in
            if !moving, pending, visible {
                pending = false
                appear()
            }
        }
        .onChange(of: visitToken) { _, _ in
            // A new visit of a page that kept this icon on screen (e.g. back from a sub-page).
            if visible { appear() }
        }
        // The row's own action changed something in place (a switch): restart from frame 0.
        .onChange(of: replay) { _, _ in start(after: 0) }
        .onDisappear { work += 1 }
    }

    private static func frame(_ key: IconKey) -> SpringKeyframe<Double> {
        SpringKeyframe(key.value, duration: key.duration, spring: key.spring ? .bouncy : .smooth)
    }

    private func appear() {
        if let visit {
            guard visit.claim(id + "|" + symbol) else { return }
            start(after: visit.staggerDelay())
        } else {
            start(after: 0.05)
        }
    }

    /// One clip = one trigger change; a newer start cancels a pending older one.
    private func start(after delay: TimeInterval) {
        work += 1
        let token = work
        if delay <= 0 {
            plays += 1
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard token == work, visible else { return }
            plays += 1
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
