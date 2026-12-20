import SwiftUI

/// Build 19: 设置 → 视频倍速 and the 课程 cover's 倍速 sheet. The NATIVE SwiftUI `Slider` (iOS 26:
/// Liquid Glass thumb that lifts on press) over the four stops 不调整 / 1.0× / 1.5× / 2.0× (index 0…3).
/// Nothing drawn over it and no input modifiers on it; the four labels sit under the track. Tint comes
/// from the page's palette (`.paletteTint()` on the page).
/// Build 21: continuous, not stepped — b20's `step: 1` made the thumb jump between stops (felt hard)
/// and the system fired its own ticks, also repeatedly at the ends. Now the thumb follows the finger
/// (`position`, 0…3), the nearest stop (with a little hysteresis) highlights its label and gives ONE
/// light selection haptic when it changes, and on release the thumb settles on the nearest stop with
/// a soft spring, then the selection is committed. A continuous system slider gives no per-step
/// ticks, so ours is the only one (not verified on device whether it ticks at the ends).
/// State is only written in callbacks, and only when the value differs.
struct SpeedStopSlider: View {
    @Binding var selection: Int
    @State private var position: Double
    @State private var drag: SpeedSliderDrag?
    @State private var ticks = 0

    private static let settle = Animation.spring(response: 0.35, dampingFraction: 0.85)

    init(selection: Binding<Int>) {
        _selection = selection
        _position = State(initialValue: SpeedSliderMath.snapped(Double(selection.wrappedValue)))
    }

    var body: some View {
        VStack(spacing: 4) {
            Slider(value: $position, in: SpeedSliderMath.range, onEditingChanged: editingChanged)
                .sensoryFeedback(.selection, trigger: ticks)
                .accessibilityLabel("视频倍速")
                .accessibilityValue(CourseOptionStops.speedLabel(selection))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: settle(on: min(selection + 1, CourseOptionStops.speedMaxIndex))
                    case .decrement: settle(on: max(selection - 1, 0))
                    @unknown default: break
                    }
                }
            stopLabels
                .accessibilityHidden(true)
        }
        .onAppear { follow(selection) }
        .onChange(of: position) { _, value in moved(to: value) }
        .onChange(of: selection) { _, value in follow(value) }
    }

    private func editingChanged(_ editing: Bool) {
        if editing {
            if drag == nil { drag = SpeedSliderDrag(start: selection) }
        } else {
            drag = nil
            settle(on: SpeedSliderMath.index(position))
        }
    }

    /// While dragging: highlight + one haptic per nearest-stop change. A change with no drag
    /// (e.g. a tap on the track) that leaves the thumb between stops settles at once.
    private func moved(to value: Double) {
        if var current = drag {
            guard current.move(to: value) else { return }
            drag = current
            ticks += 1
            if selection != current.nearest { selection = current.nearest }
        } else if !SpeedSliderMath.isStop(value) {
            settle(on: SpeedSliderMath.index(value))
        }
    }

    /// Thumb to the stop (soft spring), then commit.
    private func settle(on index: Int) {
        let target = Double(index)
        if position != target { withAnimation(Self.settle) { position = target } }
        if selection != index { selection = index }
    }

    /// External selection change (load / save elsewhere): move the thumb, never during a drag.
    private func follow(_ value: Int) {
        guard drag == nil else { return }
        let target = SpeedSliderMath.snapped(Double(value))
        if position != target { withAnimation(Self.settle) { position = target } }
    }

    /// 不调整 at the leading end, 2.0× at the trailing end, the middle stops under their ticks.
    private var stopLabels: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let inset: CGFloat = 14
            let last = CourseOptionStops.speedMaxIndex
            ZStack(alignment: .topLeading) {
                ForEach(0...last, id: \.self) { index in
                    let text = label(index)
                    if index == 0 {
                        text.frame(width: width, alignment: .leading)
                    } else if index == last {
                        text.frame(width: width, alignment: .trailing)
                    } else {
                        text.position(x: inset + CGFloat(SpeedSliderMath.fraction(of: index)) * (width - inset * 2),
                                      y: geo.size.height / 2)
                    }
                }
            }
        }
        .frame(height: 18)
        .allowsHitTesting(false)
    }

    private func label(_ index: Int) -> some View {
        let current = index == selection
        return Text(CourseOptionStops.speedLabel(index))
            .font(.caption.weight(current ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(current ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .lineLimit(1)
            .fixedSize()
    }
}

/// Build 19: one 「背景配色」 choice in the expanded row: a rounded mini preview of the theme's real
/// mesh (still) with a line of sample text in the theme's text colour, the name under it, a ring
/// and a checkmark when selected. 随时间 / 每日轮换 show the theme they resolve to now, with a
/// symbol; 自定义 shows the user's colours.
struct ThemeThumb: View {
    let preset: BackgroundPreset
    let selected: Bool
    @EnvironmentObject private var app: AppModel
    @Environment(\.systemDark) private var systemDark

    var body: some View {
        // Build 20: previewed as the app will show it (text follows the system appearance).
        let spec = ThemeResolver.spec(for: ThemeResolver.key(preset: preset, custom: app.config.welcome.customTheme,
                                                             systemDark: systemDark, date: Date()))
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(spacing: 6) {
            ZStack {
                ThemeMesh(spec: spec)
                VStack(spacing: 4) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .semibold))
                    } else {
                        Text("Aa")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                    }
                    Capsule()
                        .fill(TimeTint.color(spec.accent))
                        .frame(width: 22, height: 5)
                }
                .foregroundStyle(TimeTint.color(spec.textColour))
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, TimeTint.color(spec.accent))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(5)
                }
            }
            .frame(height: 78)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.14)),
                                   lineWidth: selected ? 2.5 : 1)
            }
            Text(preset.title)
                .font(.caption2.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("背景配色 \(preset.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var symbol: String? {
        switch preset {
        case .timeOfDay: return "clock"
        case .daily: return "shuffle"
        case .custom: return "paintbrush.pointed"
        default: return nil
        }
    }
}

/// Build 19: the small swatch on the collapsed 「背景配色」 row (the current theme's mesh).
struct ThemeDot: View {
    var size: CGFloat = 22
    @ObservedObject private var theme = ThemeStore.shared

    var body: some View {
        // Build 20: the resolved theme from ThemeStore (no per-minute TimelineView here).
        ThemeMesh(spec: theme.spec)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay { Circle().stroke(Color.primary.opacity(0.14), lineWidth: 1) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Build 21: hairlines over the native 等待时间 wheel Picker (non-interactive overlay) at the top and
/// bottom edges of its centre selection band, fading out toward the sides. A fixed overlay cannot follow
/// rows scrolling on the wheel's curve, so only the band edges are marked (`WaitWheelLines`).
struct WaitWheelHairlines: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let line = 1 / max(displayScale, 1)
        ZStack {
            ForEach(WaitWheelLines.offsets, id: \.self) { offset in
                Rectangle()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(height: line)
                    .offset(y: offset)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.18),
                                     .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
