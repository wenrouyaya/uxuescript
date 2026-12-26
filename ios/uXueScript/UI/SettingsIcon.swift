import SwiftUI
#if DEBUG
import os
#endif

/// Row title with a small SF Symbol in a rounded-square colour badge, like iOS Settings.
/// 1.2 (31): the symbol is an `AnimatedSymbol` — its own choreography (IconChoreography) plays when the
/// row first scrolls into view (once per page visit) and again when the badge is tapped.
struct SettingsIcon: View {
    let title: String
    let symbol: String
    var color: Color = .blue
    /// 1.2 (32): changed by the row's own action (e.g. its switch) → the icon's clip restarts.
    var replay: Int = 0
    /// 1.3 Beta (44): drawer rows get a namespace so closing / re-opening a drawer can reset only
    /// their own once-per-visit marks (without replaying every other icon on the page).
    var iconKey: String? = nil
    @Environment(\.rowIconNamespace) private var namespace
    /// 1.3 (46): bumped by the enclosing AI drawer on every open; combined with `replay` so every row
    /// inside replays on the next open (the drawer content is rebuilt or kept with a new token).
    @Environment(\.drawerReplay) private var drawerReplay
    /// 1.3.2 (49): in dark mode the badge fill is muted and slightly darkened so the white glyph
    /// carries the recognition instead of a glowing background. Geometry, animation, timing and
    /// the 60 % visibility gate stay untouched.
    @Environment(\.colorScheme) private var colorScheme

    init(_ title: String, symbol: String, color: Color = .blue, replay: Int = 0, iconKey: String? = nil) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.replay = replay
        self.iconKey = iconKey
    }

    var body: some View {
        // Fixed geometry (28 pt badge, 14 pt gap) so the row's own separator can start exactly at
        // the title (`RowMetrics.iconTextLeading`), like iOS Settings.
        HStack(alignment: .center, spacing: RowMetrics.iconSpacing) {
            // 1.2 (32): the badge never takes touches — the whole row's tap is the row's action.
            AnimatedSymbol(symbol: symbol, id: namespace + (iconKey.map { $0 + "." } ?? "") + title,
                           replay: replay + drawerReplay, size: RowMetrics.partIconSize,
                           drawerDrop: drawerReplay > 0 && iconKey != "header")
                .font(.system(size: 14, weight: colorScheme == .dark ? .bold : .semibold))
                .foregroundStyle(.white)
                .shadow(color: colorScheme == .dark ? .black.opacity(0.35) : .clear,
                        radius: 1, x: 0, y: 1)
                .frame(width: RowMetrics.iconColumn, height: RowMetrics.iconColumn)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(color)
                        .saturation(colorScheme == .dark ? 0.75 : 1)
                        .brightness(colorScheme == .dark ? -0.03 : 0)
                )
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
        // 1.2 (35): drawn as its own part icon too (was a whole-glyph clip = a shake).
        AnimatedSymbol(symbol: symbol, id: id, replay: 0, size: RowMetrics.plainPartIconSize)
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
    /// 1.2 (34): icons measured before the page's `onAppear` (during the push) also wait for the push.
    private var nextSlot = Date().addingTimeInterval(PageVisit.pushDelay)

    /// Icons wait this long after a page appears (its push / entrance), then start 70 ms apart.
    static let pushDelay: TimeInterval = 0.6

    func begin() {
        played.removeAll()
        // 1.2 (31, probe): icons wait for the page's push / entrance (0.6 s; 1.2 (32): never during a push / pop) before the first plays,
        // so building the page and playing icons do not land in the same frames.
        nextSlot = Date().addingTimeInterval(Self.pushDelay)
        token += 1
    }

    /// True the first time `id` asks during this visit.
    func claim(_ id: String) -> Bool { played.insert(id).inserted }

    /// Icons that come into view together start `step` apart (1.2 (35): the unified stagger, MotionTiming).
    func staggerDelay(step: TimeInterval = MotionTiming.iconStep) -> TimeInterval {
        let now = Date()
        let slot = max(now, nextSlot)
        nextSlot = slot.addingTimeInterval(step)
        return slot.timeIntervalSince(now)
    }

    /// 1.3 Beta (44): forget the once-per-visit marks of one drawer namespace, so its icons play
    /// again the next time the drawer opens (still gated by viewport visibility).
    func reset(keysMatching prefix: String) {
        played = played.filter { !$0.hasPrefix(prefix) }
    }
}

private struct PageVisitKey: EnvironmentKey {
    static let defaultValue: PageVisit? = nil
}

private struct PageVisitTokenKey: EnvironmentKey {
    static let defaultValue = 0
}

private struct RowIconNamespaceKey: EnvironmentKey {
    static let defaultValue = ""
}

private struct DrawerReplayKey: EnvironmentKey {
    static let defaultValue = 0
}

private struct ScrollMovingKey: EnvironmentKey {
    static let defaultValue = false
}

private struct SettingsEntryTokenKey: EnvironmentKey {
    static let defaultValue = 0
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

    /// 1.3 Beta (44): prefix for `SettingsIcon` play-once keys inside an expandable AI drawer.
    var rowIconNamespace: String {
        get { self[RowIconNamespaceKey.self] }
        set { self[RowIconNamespaceKey.self] = newValue }
    }

    /// 1.3 (46): the enclosing AI drawer's open counter; each open bumps it so row icons replay.
    var drawerReplay: Int {
        get { self[DrawerReplayKey.self] }
        set { self[DrawerReplayKey.self] = newValue }
    }

    /// 1.2 (31): the page's scroll view is moving (finger or deceleration). Icons that come into view
    /// meanwhile start when it settles, so no icon animation runs during a scroll.
    var scrollMoving: Bool {
        get { self[ScrollMovingKey.self] }
        set { self[ScrollMovingKey.self] = newValue }
    }

    /// 1.3 (47): bumped when a settings page is entered (root tab or pushed sub-page). Unlike the
    /// AI drawer's unconditional replay, this starts a fresh *gated* visit: icons already on screen
    /// play after the existing push/stagger timing, off-screen icons wait until they scroll in.
    var settingsEntryToken: Int {
        get { self[SettingsEntryTokenKey.self] }
        set { self[SettingsEntryTokenKey.self] = newValue }
    }
}

private struct PageVisitScope: ViewModifier {
    var trigger: Int = 0
    @StateObject private var visit = PageVisit()

    func body(content: Content) -> some View {
        content
            .environment(\.pageVisit, visit)
            .environment(\.pageVisitToken, visit.token)
            .onAppear { visit.begin() }
            .onChange(of: trigger) { _, _ in visit.begin() }
    }
}

extension View {
    /// A page whose icons / first title play once per visit (each appearance of the page is a visit).
    /// 1.3 (47): `trigger` makes a new visit explicit on tab entry / push instead of relying on
    /// `onAppear` firing again. Icons still play only through the 60 % visibility gate.
    func pageVisitScope(trigger: Int = 0) -> some View { modifier(PageVisitScope(trigger: trigger)) }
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
/// effect and restarts the clip from frame 0 (a restart replaces a running clip, never stacks). The
/// finished clip rests on the normal icon. Off with its switch (「图标动效」 / 「封面图标动效」), 「全部动画」
/// or 「减弱动态效果」 → a still icon.
/// 1.2 (33): with a `size`, symbols that have a part drawing (PartIconLibrary) are drawn as our own
/// vector icon whose parts move separately (PartIconView); amplitude / pace come from IconMotion. An icon
/// plays only when ≥ 60 % of it is inside the page's scroll viewport (IconVisibilityGate: measured
/// against the viewport of the GlassPageStack it sits in), once per page visit, after the push and when
/// scrolling has stopped; off-screen rows never play. `autoPlay: false` (课程封面) plays on `replay` only.
struct AnimatedSymbol: View {
    let symbol: String
    let id: String
    var replay: Int = 0
    /// Layout size of a part-drawn icon (nil = SF Symbol glyph clip, sized by the font).
    var size: CGFloat? = nil
    /// The switch that turns this icon's motion on (设置: 「图标动效」; 课程封面: 「封面图标动效」).
    var motionKey: WritableKeyPath<FeaturesConfig, Bool> = \.settingsIconMotion
    /// Plays when scrolled into view (pages) — false: only when `replay` changes (课程封面).
    var autoPlay = true
    /// 1.5.8 (65): AI 设置抽屉的内容行图标；标记为 true 时，图标本身的图形在第一次可见播放时
    /// 从上方落进徽标（不是徽标背景下落）。已有内置下落的图标（entersFromAbove）不再叠加。
    var drawerDrop = false

    @Environment(\.features) private var features
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pageVisit) private var visit
    @Environment(\.pageVisitToken) private var visitToken
    @Environment(\.scrollMoving) private var scrollMoving
    @Environment(\.iconViewport) private var viewport
    @Environment(\.motionClock) private var clock

    @State private var plays = 0
    /// 1.5.8 (65): glyph drop plays once per view, only when the icon's own visibility gate fires.
    @State private var dropTrigger = 0
    @State private var hasDropped = false
    /// Visibility bookkeeping that changes on every scroll frame: kept out of the view's state so
    /// scrolling never re-renders the icon (only `plays` does).
    @State private var box = IconPlayBox()

    private var motionOn: Bool { features.motion(motionKey, reduceMotion: reduceMotion) }

    /// 1.2 (35): every symbol with a part drawing is drawn as parts — also rows without a badge (b33/34
    /// drew those as a whole-glyph clip, which read as a shake).
    private var part: PartIcon? { PartIconLibrary.played[symbol] }

    private var choreo: IconChoreo? {
        motionOn ? IconChoreography.choreo(symbol) : nil
    }

    var body: some View {
        tracked
            .onChange(of: scrollMoving) { _, moving in
                apply(box.gate.scrollChanged(scrolling: moving))
            }
            .onChange(of: visitToken) { _, _ in
                // A new visit of the page (pushed, or shown again after a sub-page): plays again if on screen.
                apply(box.gate.newVisit(scrolling: scrollMoving))
            }
            .onChange(of: viewport) { _, band in
                guard let band, let frame = box.frame else { return }
                measure(frame, band)
            }
            // The row's own action changed something in place (a switch) / the cover replays: frame 0.
            .onChange(of: replay) { _, _ in
                box.work += 1
                box.gate.fired()
                Self.debugStart(id + "|" + symbol, reason: "replay")
                startPlay()
            }
            // 1.2 (34): appearing again re-decides from the last measurement (b33 zeroed the row on
            // disappear and, with an unchanged frame, nothing ever measured it again).
            .onAppear {
                apply(box.gate.appeared())
            }
            .onDisappear {
                apply(box.gate.disappeared())
            }
    }

    @ViewBuilder
    private var tracked: some View {
        if autoPlay && motionOn {
            if viewport != nil {
                // 1.2 (34): measured in window (global) coordinates, the same space as the viewport band.
                drawing
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { frame in
                        box.frame = frame
                        if let viewport { measure(frame, viewport) }
                    }
            } else {
                drawing
                    .onScrollVisibilityChange(threshold: IconVisibilityGate.threshold) { isVisible in
                        apply(box.gate.update(fraction: isVisible ? 1 : 0, scrolling: scrollMoving))
                    }
            }
        } else {
            drawing
        }
    }

    @ViewBuilder
    private var drawing: some View {
        Group {
            if let part {
                // 1.2 (35): played at the calm timing × 「动画速度」 (MotionTiming).
                PartIconView(icon: part, size: size ?? RowMetrics.plainPartIconSize, plays: plays, animated: motionOn,
                             timeScale: MotionTiming.duration(1, calm: false, speed: clock.speed) * MotionTiming.iconPace(calm: clock.calm))
            } else if let choreo {
                animated(choreo, IconClip.make(choreo))
            } else {
                Image(systemName: symbol)
            }
        }
        .modifier(DrawerGlyphDrop(trigger: dropTrigger, startsRaised: usesGlyphDrop && motionOn))
        .allowsHitTesting(false)
    }

    /// 1.5.9 (66): 抽屉内容行里，本身没有内置下落的图标不再先播分部件描线（描线前半段只有碎片，
    /// 一移动就像白点悬在徽标外面）；改为让完整的静止图形在徽标内部从上方落下。已有内置下落的
    /// 图标（archivebox.fill / tray.full.fill / film.fill）继续播原来的分部件动画。
    private var usesGlyphDrop: Bool { drawerDrop && part?.entersFromAbove != true }

    private func startPlay() {
        if usesGlyphDrop {
            guard motionOn, !hasDropped else { return }
            hasDropped = true
            dropTrigger += 1
        } else {
            plays += 1
        }
    }

    private func measure(_ frame: CGRect, _ band: IconViewport) {
        let fraction = IconVisibilityGate.measured(minY: frame.minY, maxY: frame.maxY, top: band.top, bottom: band.bottom)
        apply(box.gate.update(fraction: fraction, scrolling: scrollMoving))
    }

    private func animated(_ c: IconChoreo, _ clip: IconClip) -> some View {
        let anchor = Self.anchor(c.anchor)
        let reveals = clip.reveal.count > 1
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
                // 1.2 (33): the only mask is the draw-on reveal, and only for icons that draw on.
                .modifier(RevealMask(active: reveals, reveal: look.reveal))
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
    }

    /// 1.2 (33): springs respond at IconMotion's pace, so a slower clip still overshoots and settles.
    private static func frame(_ key: IconKey) -> SpringKeyframe<Double> {
        SpringKeyframe(key.value, duration: key.duration,
                       spring: key.spring ? .bouncy(duration: IconMotion.springResponse) : .smooth(duration: IconMotion.springResponse))
    }

    private func apply(_ action: IconVisibilityGate.Action) {
        switch action {
        case .stay:
            return
        case .cancel:
            box.work += 1
        case .schedule:
            box.work += 1
            let token = box.work
            let delay = visit?.staggerDelay(step: clock.stagger(MotionTiming.iconStep)) ?? 0.05
            let key = id + "|" + symbol
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard token == box.work, box.gate.visible, !box.gate.scrolling else { return }
                box.gate.fired()
                // Once per page visit, also across lazily rebuilt rows.
                if let visit, !visit.claim(key) { return }
                Self.debugStart(key, reason: "visible")
                startPlay()
            }
        }
    }

    /// 1.2 (34): one line per icon start in debug builds (Console, subsystem uxs.icons) for device
    /// checks; compiled out of release builds.
    private static func debugStart(_ key: String, reason: String) {
        #if DEBUG
        Logger(subsystem: "uxs.icons", category: "start").debug("icon start \(key, privacy: .public) (\(reason, privacy: .public))")
        #endif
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

/// 1.2 (33): the draw-on reveal (left → right) — the only mask an icon clip ever gets.
private struct RevealMask: ViewModifier {
    let active: Bool
    let reveal: Double

    func body(content: Content) -> some View {
        if active {
            content.mask(alignment: .leading) {
                Rectangle().scaleEffect(x: max(0, min(1, reveal)), y: 1, anchor: .leading)
            }
        } else {
            content
        }
    }
}

/// 1.5.9 (66): one clean glyph-only drop for AI 设置 drawer rows. The complete resting glyph starts
/// 5 pt above centre inside the 28 pt badge and springs down to its place; the colour badge never
/// moves, and the glyph never leaves the badge during the drop.
private struct DrawerGlyphPose {
    var y: Double = 0
    var scale: Double = 1
}

private struct DrawerGlyphDrop: ViewModifier {
    let trigger: Int
    let startsRaised: Bool

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: startsRaised ? DrawerGlyphPose(y: -5, scale: 0.9) : DrawerGlyphPose(),
                              trigger: trigger) { content, pose in
                content
                    .offset(y: pose.y)
                    .scaleEffect(pose.scale)
            } keyframes: { _ in
                KeyframeTrack(\DrawerGlyphPose.y) {
                    LinearKeyframe(-5, duration: 0.001)
                    SpringKeyframe(0, duration: 0.5, spring: .bouncy(duration: 0.42))
                }
                KeyframeTrack(\DrawerGlyphPose.scale) {
                    LinearKeyframe(0.9, duration: 0.001)
                    SpringKeyframe(1, duration: 0.5, spring: .bouncy(duration: 0.42))
                }
            }
    }
}

/// 1.2 (33): per-icon bookkeeping that must not re-render the view (frame on every scroll frame, gate,
/// pending start token).
final class IconPlayBox {
    var gate = IconVisibilityGate()
    var frame: CGRect?
    var work = 0
}

/// 1.2 (33): the visible band of a GlassPageStack's scroll view; icons measure themselves against it.
/// 1.2 (34): both in window (global) coordinates — the scroll view's own frame, without adding its
/// safe-area insets (on pushed sub-pages the inset was counted on top of a frame that already sat
/// under the bar, so the band started ~100–240 pt too low and the first rows never reached 60 %).
struct IconViewport: Equatable {
    var top: CGFloat
    var bottom: CGFloat
}

private struct IconViewportKey: EnvironmentKey {
    static let defaultValue: IconViewport? = nil
}

extension EnvironmentValues {
    var iconViewport: IconViewport? {
        get { self[IconViewportKey.self] }
        set { self[IconViewportKey.self] = newValue }
    }
}
