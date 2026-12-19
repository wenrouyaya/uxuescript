import SwiftUI
import UIKit

/// Shared motion values (Reduce Motion is checked at each use).
enum Motion {
    static let layerSpring = Animation.spring(response: 0.55, dampingFraction: 0.86)
    static let entranceSpring = Animation.spring(response: 0.6, dampingFraction: 0.8)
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

/// Lively entrance: content springs and blurs in each time the page appears (fade only with
/// Reduce Motion).
struct EntranceEffect: ViewModifier {
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let still = shown || reduceMotion
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: still ? 0 : 10)
            .offset(y: still ? 0 : 18)
            .scaleEffect(still ? 1 : 0.985)
            .onAppear {
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Motion.entranceSpring) { shown = true }
            }
            .onDisappear { shown = false }
    }
}

/// Row background of the glass workspace lists.
struct GlassRowBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            Color(.secondarySystemGroupedBackground)
        } else {
            Rectangle().fill(.regularMaterial)
        }
    }
}

extension View {
    /// Non-web workspace page (进度 / AI 设置 / 设置 / 日志): ambient background behind a list whose
    /// own background is hidden, glass rows, keyboard dismissed by scrolling, spring entrance.
    /// The system bars give the scroll-edge blur (soft scroll edge effect on iOS 26).
    func workspacePage() -> some View {
        self
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background { AmbientBackground(animated: false) }
            .modifier(EntranceEffect())
    }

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
