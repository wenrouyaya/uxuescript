import SwiftUI
import UIKit
import CoreMotion

// 1.2 Beta (30): the motion pieces of 「动效与触感」 (each behind its own switch in FeaturesConfig, off
// with the system 「减弱动态效果」). Native views only — none of these is ever applied to the 课程 web
// view (CourseTabView / WebStage / AccountSession) and none adds a gesture recognizer, an overlay on
// the web view or KVO.

// MARK: Environment

private struct FeaturesKey: EnvironmentKey {
    static let defaultValue = FeaturesConfig()
}

extension EnvironmentValues {
    /// The 1.2 Beta (30) switches, set once at RootView from the config.
    var features: FeaturesConfig {
        get { self[FeaturesKey.self] }
        set { self[FeaturesKey.self] = newValue }
    }
}

/// 1.2 (35): the timing every native animation plays at (「舒缓动画节奏」 × 「动画速度」), set at RootView.
struct MotionClock: Equatable {
    var calm = true
    var speed: Double = 1

    func duration(_ base: TimeInterval) -> TimeInterval { MotionTiming.duration(base, calm: calm, speed: speed) }
    func stagger(_ base: TimeInterval) -> TimeInterval { MotionTiming.stagger(base, calm: calm, speed: speed) }
}

private struct MotionClockKey: EnvironmentKey {
    static let defaultValue = MotionClock()
}

extension EnvironmentValues {
    var motionClock: MotionClock {
        get { self[MotionClockKey.self] }
        set { self[MotionClockKey.self] = newValue }
    }
}

/// Reads one switch with Reduce Motion applied (`FeaturesConfig.motion`).
private struct MotionSwitch: DynamicProperty {
    @Environment(\.features) var features
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    func on(_ key: WritableKeyPath<FeaturesConfig, Bool>) -> Bool {
        features.motion(key, reduceMotion: reduceMotion)
    }
}

// MARK: 灵动文字动画 — per-glyph rise + fade + unblur, staggered, on a spring

/// Draws each glyph of a `Text` at its own point of the entrance: later glyphs start a little later
/// (the stagger takes at most half of the animation), each rises 6 pt, fades in and sharpens from a
/// 3 pt blur. `progress` 0 → 1 is driven by a spring (≲ 0.6 s).
struct LivelyTextRenderer: TextRenderer, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var slices: [Text.Layout.RunSlice] = []
        for line in layout {
            for run in line {
                for slice in run { slices.append(slice) }
            }
        }
        let count = Double(max(slices.count, 1))
        let spread = min(0.5, 0.035 * (count - 1))
        let each = max(0.0001, 1 - spread)
        for (index, slice) in slices.enumerated() {
            let start = count > 1 ? spread * Double(index) / (count - 1) : 0
            let t = min(1, max(0, (progress - start) / each))
            if t >= 1 {
                context.draw(slice)
                continue
            }
            let eased = 1 - pow(1 - t, 3)
            var copy = context
            copy.opacity = eased
            copy.translateBy(x: 0, y: (1 - eased) * 6)
            copy.addFilter(.blur(radius: (1 - eased) * 3))
            copy.draw(slice)
        }
    }
}

private struct LivelyText: ViewModifier {
    var shown: Bool
    var delay: TimeInterval
    /// 1.2 (31): false → plain text (settings pages: only the first-screen title animates).
    var enabled = true
    /// 1.2 (31): plays at most once per page visit (`PageVisit`), e.g. when a lazy card is rebuilt.
    var once: String?
    private let motion = MotionSwitch()
    @Environment(\.pageVisit) private var visit
    @Environment(\.motionClock) private var clock
    @State private var progress: Double = 0

    func body(content: Content) -> some View {
        if enabled && motion.on(\.livelyText) {
            content
                .textRenderer(LivelyTextRenderer(progress: progress))
                .onAppear { if shown { play() } }
                .onChange(of: shown) { _, value in
                    if value { play() } else { reset() }
                }
        } else {
            content
        }
    }

    private func play() {
        if let once, let visit, !visit.claim("lively|" + once) {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { progress = 1 }
            return
        }
        reset()
        withAnimation(.spring(duration: clock.duration(0.6), bounce: 0.2).delay(delay)) { progress = 1 }
    }

    private func reset() {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { progress = 0 }
    }
}

extension View {
    /// 「灵动文字动画」 for titles / greetings / section headers (plays whenever `shown` turns true).
    func livelyText(shown: Bool = true, delay: TimeInterval = 0, enabled: Bool = true, once: String? = nil) -> some View {
        modifier(LivelyText(shown: shown, delay: delay, enabled: enabled, once: once))
    }
}

// MARK: 数字滚动

private struct RollingNumber: ViewModifier {
    var value: Double
    private let motion = MotionSwitch()

    func body(content: Content) -> some View {
        content.contentTransition(motion.on(\.numberRoll) ? .numericText(value: value) : .identity)
    }
}

extension View {
    /// 「数字滚动」: the digits roll to the new value.
    func rollingNumber(_ value: Double) -> some View { modifier(RollingNumber(value: value)) }
}

// MARK: 数字递增

/// Shows `build(fraction)`; `fraction` is interpolated by SwiftUI (Animatable view), so the numbers
/// count up from 0 when it animates 0 → 1.
struct CountUp<Content: View>: View, Animatable {
    var fraction: Double
    let build: (Double) -> Content

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View { build(min(1, max(0, fraction))) }
}

/// Drives a `CountUp` once per appearance when 「数字递增」 is on.
struct CountUpDriver: ViewModifier {
    @Binding var fraction: Double
    private let motion = MotionSwitch()
    @Environment(\.motionClock) private var clock

    func body(content: Content) -> some View {
        content.onAppear {
            guard motion.on(\.countUp) else { fraction = 1; return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { fraction = 0 }
            withAnimation(.easeOut(duration: clock.duration(0.9)).delay(clock.stagger(0.15))) { fraction = 1 }
        }
    }
}

// MARK: 按压回弹

struct BounceButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BounceLabel(configuration: configuration)
    }

    private struct BounceLabel: View {
        let configuration: ButtonStyleConfiguration
        private let motion = MotionSwitch()
        @Environment(\.motionClock) private var clock

        var body: some View {
            let on = motion.on(\.pressBounce)
            configuration.label
                .scaleEffect(on && configuration.isPressed ? 0.94 : 1)
                .opacity(!on && configuration.isPressed ? 0.7 : 1)
                .animation(on ? .spring(response: clock.duration(0.28), dampingFraction: 0.55) : nil, value: configuration.isPressed)
        }
    }
}

// MARK: 触感反馈

/// 1.3 (46): one vocabulary of haptic strengths, used everywhere so the same kind of control feels
/// the same (Telegram-style graded feedback). Stronger actions get a firmer tap; closing / cancelling
/// is softer than opening; results use the system success / warning / error patterns.
enum UXSHapticStyle {
    /// 最轻：标签切换、分段菜单、滚轮与选择器换项。
    case selection
    /// 轻：普通行、进入二级页、打开分组、开关开启。
    case light
    /// 更软：收起分组、取消、开关关闭。
    case soft
    /// 中等：保存、刷新、测试连接、添加、开始运行、进去看看。
    case medium
    /// 硬：删除、清空、停止运行、提交考试等重要操作。
    case rigid
    /// 最重：确认后的危险操作。
    case heavy
    case success, warning, error

    var sensoryFeedback: SensoryFeedback {
        switch self {
        case .selection: return .selection
        case .light: return .impact(weight: .light, intensity: 0.65)
        // SwiftUI's impact weights are light / medium / heavy only; UIKit's soft / rigid are used
        // in `play`, while the view modifier approximates them with weight + intensity.
        case .soft: return .impact(weight: .light, intensity: 0.3)
        case .medium: return .impact(weight: .medium, intensity: 0.8)
        case .rigid: return .impact(weight: .heavy, intensity: 0.78)
        case .heavy: return .impact(weight: .heavy, intensity: 0.95)
        case .success: return .success
        case .warning: return .warning
        case .error: return .error
        }
    }
}

/// Direct (imperative) haptic for button actions: same switch, same strengths, no sound or notification.
enum UXSHaptic {
    @MainActor
    static func play(_ style: UXSHapticStyle) {
        guard AppModel.shared.config.features.haptics else { return }
        switch style {
        case .selection:
            UISelectionFeedbackGenerator().selectionChanged()
        case .light:
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.65)
        case .soft:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.45)
        case .medium:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.8)
        case .rigid:
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.85)
        case .heavy:
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 0.95)
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

private struct Haptic<T: Equatable>: ViewModifier {
    var feedback: SensoryFeedback
    var trigger: T
    @Environment(\.features) private var features

    func body(content: Content) -> some View {
        content.sensoryFeedback(feedback, trigger: trigger) { _, _ in features.haptics }
    }
}

private struct DynamicHaptic<T: Equatable>: ViewModifier {
    var trigger: T
    var style: (T, T) -> UXSHapticStyle?
    @Environment(\.features) private var features

    func body(content: Content) -> some View {
        content.sensoryFeedback(trigger: trigger) { old, new in
            guard features.haptics, let style = style(old, new) else { return nil }
            return style.sensoryFeedback
        }
    }
}

extension View {
    /// 「触感反馈」: a haptic when `trigger` changes (never a sound or a notification).
    func uxsHaptic<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View {
        modifier(Haptic(feedback: feedback, trigger: trigger))
    }

    /// 1.3 (46): graded haptic whose strength can depend on the new state (e.g. switch on / off).
    func uxsHaptic<T: Equatable>(trigger: T, style: @escaping (T, T) -> UXSHapticStyle?) -> some View {
        modifier(DynamicHaptic(trigger: trigger, style: style))
    }
}

// MARK: 进度环动画

struct ProgressRing: View {
    var value: Double
    var lineWidth: CGFloat = 5
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.features) private var features
    @Environment(\.motionClock) private var clock
    /// 1.2 (31): 「全部动画」 off counts as reduced motion.
    private var reduceMotion: Bool { !features.animates(reduceMotion: systemReduceMotion) }

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, value)))
                .stroke(.tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(reduceMotion ? nil : .spring(duration: clock.duration(0.8), bounce: 0.2), value: value)
        .accessibilityHidden(true)
    }
}

// MARK: 运行中光晕

/// A slowly turning light along a card's edge while a run is going (TimelineView, paused when off).
struct RunningShimmer: View {
    var cornerRadius: CGFloat
    var active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { context in
            let angle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) / 6 * 360
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    AngularGradient(colors: [.clear, .green.opacity(0.0), .green.opacity(0.55), .mint.opacity(0.35), .clear, .clear],
                                    center: .center, angle: .degrees(angle)),
                    lineWidth: 2)
                .blur(radius: 1.5)
        }
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: 完成庆祝 (silent)

/// A check mark draws itself, then a small burst of coloured particles drifts out and fades (≈1.4 s).
/// No sound, no notification.
struct CompletionBurst: View {
    @State private var draw: CGFloat = 0
    @State private var start = Date()

    private static let colors: [Color] = [.green, .mint, .yellow, .orange, .pink, .blue, .purple, .teal]

    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                Canvas { canvas, size in
                    let t = context.date.timeIntervalSince(start)
                    guard t < 1.6 else { return }
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    for i in 0..<18 {
                        let seed = Double(i) * 1.7
                        let angle = Double(i) / 18 * 2 * .pi + sin(seed) * 0.3
                        let speed = 46 + 24 * (0.5 + 0.5 * sin(seed * 3.1))
                        let p = min(1, max(0, (t - 0.25) / 1.2))
                        guard p > 0 else { continue }
                        let distance = speed * (1 - pow(1 - p, 2))
                        let x = center.x + cos(angle) * distance
                        let y = center.y + sin(angle) * distance + 18 * p * p
                        let r = 3.2 * (1 - p * 0.6)
                        canvas.opacity = 1 - p
                        canvas.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                    with: .color(Self.colors[i % Self.colors.count]))
                    }
                }
            }
            CheckShape()
                .trim(from: 0, to: draw)
                .stroke(Color.green, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 34, height: 26)
        }
        .frame(width: 140, height: 110)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            start = Date()
            withAnimation(.easeOut(duration: MotionTiming.calm(0.45))) { draw = 1 }
        }
    }

    private struct CheckShape: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            return path
        }
    }
}

// MARK: 封面视差 (CoreMotion, default off)

/// Device attitude while the cover is in front (started / stopped by the cover). Nothing is stored.
final class ParallaxMotion: ObservableObject {
    static let shared = ParallaxMotion()

    @Published private(set) var offset: CGSize = .zero
    private let manager = CMMotionManager()
    private var users = 0

    func start() {
        users += 1
        guard users == 1, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let limit = 14.0
            let x = max(-limit, min(limit, motion.attitude.roll * 30))
            let y = max(-limit, min(limit, motion.attitude.pitch * 30 - 12))
            let next = CGSize(width: x, height: y)
            if abs(next.width - self.offset.width) > 0.3 || abs(next.height - self.offset.height) > 0.3 {
                self.offset = next
            }
        }
    }

    func stop() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        manager.stopDeviceMotionUpdates()
        offset = .zero
    }
}

// MARK: 提示模糊弹入

/// Ordinary top hints (the DeepSeek 网页版 hint) pop in from a blur and fade out. The course
/// confirm cards (PromptLayer / ConfirmCard) keep their own PromptTransition and are not touched.
struct BlurPop: ViewModifier {
    var hidden: Bool

    func body(content: Content) -> some View {
        content
            .blur(radius: hidden ? 10 : 0)
            .scaleEffect(hidden ? 0.92 : 1, anchor: .top)
            .opacity(hidden ? 0 : 1)
    }
}

extension AnyTransition {
    static var blurPop: AnyTransition {
        .modifier(active: BlurPop(hidden: true), identity: BlurPop(hidden: false))
    }
}

/// Hosts the DeepSeek hint so it can be transitioned (its view in DeepSeek/ stays unanimated).
struct TopHintHost: View {
    @ObservedObject private var web = DeepSeekWeb.shared
    private let motion = MotionSwitch()
    @Environment(\.motionClock) private var clock

    var body: some View {
        let visible = web.notice != nil && web.mode == .deepseekWeb
        let animated = motion.on(\.toastBlur)
        ZStack(alignment: .top) {
            if visible {
                DeepSeekFallbackBanner()
                    .transition(animated ? .blurPop : .identity)
            }
        }
        .animation(animated ? .spring(duration: clock.duration(0.4), bounce: 0.25) : nil, value: visible)
    }
}

// MARK: 弹性滚动 (Messages-style)

/// Lag of the cards while the page scrolls fast, from `onScrollGeometryChange` (no gesture, no
/// overlay): `lag` follows the scroll velocity (clamped); each card is offset by `lag × weight(order)`
/// and springs back when the scroll settles.
private struct ElasticLagKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var elasticLag: CGFloat {
        get { self[ElasticLagKey.self] }
        set { self[ElasticLagKey.self] = newValue }
    }
}

enum ElasticScrollMath {
    /// Maximum offset of a card, points.
    static let maxLag: CGFloat = 10
    /// Velocity (pt/s) → lag.
    static func lag(velocity: CGFloat) -> CGFloat {
        // Content moving up (finger up, offset growing) leaves the cards trailing below: +y.
        let raw = velocity / 260
        return max(-maxLag, min(maxLag, raw))
    }

    /// Cards lower on the page trail more (Messages bubbles further from the finger).
    static func weight(order: Int) -> CGFloat {
        min(1, 0.25 + CGFloat(max(0, order)) * 0.15)
    }
}

struct ElasticScroll: ViewModifier {
    private let motion = MotionSwitch()
    @Environment(\.motionClock) private var clock
    @State private var lag: CGFloat = 0
    @State private var lastOffset: CGFloat?
    @State private var lastTime: Date?

    func body(content: Content) -> some View {
        if motion.on(\.elasticScroll) {
            content
                .environment(\.elasticLag, lag)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y
                } action: { _, offset in
                    track(offset)
                }
                .onScrollPhaseChange { _, phase in
                    if phase == .idle { settle() }
                }
        } else {
            content
        }
    }

    private func track(_ offset: CGFloat) {
        let now = Date()
        defer { lastOffset = offset; lastTime = now }
        guard let lastOffset, let lastTime else { return }
        let dt = now.timeIntervalSince(lastTime)
        guard dt > 0.004 else { return }
        let next = ElasticScrollMath.lag(velocity: (offset - lastOffset) / CGFloat(dt))
        // Only meaningful changes re-render the stack.
        if abs(next - lag) > 0.6 {
            withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.7)) { lag = next }
        }
    }

    private func settle() {
        lastOffset = nil
        lastTime = nil
        guard lag != 0 else { return }
        withAnimation(.spring(response: clock.duration(0.45), dampingFraction: 0.55)) { lag = 0 }
    }
}

/// One card's share of the lag.
struct ElasticCard: ViewModifier {
    var order: Int
    @Environment(\.elasticLag) private var lag

    func body(content: Content) -> some View {
        content.offset(y: lag * ElasticScrollMath.weight(order: order))
    }
}

// MARK: 标签页模糊过渡 (native tabs only)

struct TabBlurIn: ViewModifier {
    var front: Bool
    private let motion = MotionSwitch()
    @Environment(\.motionClock) private var clock
    @State private var radius: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .blur(radius: radius)
            .onChange(of: front) { _, isFront in
                guard isFront, motion.on(\.tabBlur) else { return }
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { radius = 8 }
                withAnimation(.easeOut(duration: clock.duration(0.3))) { radius = 0 }
            }
    }
}

// MARK: 卡片放大进入

extension View {
    /// Destination of a zoom navigation from `id` (「卡片放大进入」), the system push otherwise.
    @ViewBuilder
    func zoomTransition(_ enabled: Bool, id: String, in namespace: Namespace.ID) -> some View {
        if enabled {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }

    @ViewBuilder
    func zoomSource(_ enabled: Bool, id: String, in namespace: Namespace.ID) -> some View {
        if enabled {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}
