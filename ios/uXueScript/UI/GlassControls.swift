import SwiftUI

/// Build 19: 设置 → 视频倍速 and the 课程 cover's 倍速 sheet. The NATIVE SwiftUI `Slider` (iOS 26:
/// Liquid Glass thumb that lifts on press, tick marks drawn by the system for a stepped slider)
/// over the four stops 不调整 / 1.0× / 1.5× / 2.0× (index 0…3, step 1, snaps). Nothing drawn over
/// it and no gesture modifiers on it; the four labels sit under the track. Tint comes from the
/// page's palette (`.paletteTint()` on the page). Selection haptic on every stop change.
struct SpeedStopSlider: View {
    @Binding var selection: Int

    var body: some View {
        VStack(spacing: 4) {
            Slider(value: Binding(get: { Double(selection) }, set: { value in
                let index = SpeedSliderMath.index(value)
                if index != selection { selection = index }
            }), in: SpeedSliderMath.range, step: 1)
            .accessibilityLabel("视频倍速")
            .accessibilityValue(CourseOptionStops.speedLabel(selection))
            stopLabels
                .accessibilityHidden(true)
        }
        .sensoryFeedback(.selection, trigger: selection)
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

/// Build 19: the 等待时间 wheel (设置 → 课程), opened under its row. A plain SwiftUI vertical
/// ScrollView (view-aligned paging, scroll position by id): fixed-height rows, five visible, a
/// centred selection band, hairlines between every two rows, rows shrink and fade toward the
/// edges. A tap on a row scrolls it to the centre. Selection haptic on every value change.
/// No UIKit, no gesture modifiers.
struct RuledWheel: View {
    let title: String
    let count: Int
    let label: (Int) -> String
    @Binding var selection: Int

    @State private var position: Int?
    /// The last value this wheel wrote from its own scrolling (not echoed back as a programmatic
    /// scroll, so a live update never fights the finger).
    @State private var scrolled: Int?
    /// Live updates start once the wheel has reached its initial row (the first layout can report
    /// offset 0 before the initial scroll position is applied — that must not become 不等待).
    @State private var settled = false
    @Environment(\.displayScale) private var displayScale

    init(_ title: String, count: Int, selection: Binding<Int>, label: @escaping (Int) -> String) {
        self.title = title
        self.count = count
        self.label = label
        _selection = selection
        _position = State(initialValue: RuledWheelMath.clamp(selection.wrappedValue, count: count))
    }

    var body: some View {
        let rowHeight = CGFloat(RuledWheelMath.rowHeight)
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    row(index, rowHeight: rowHeight)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.vertical, CGFloat(RuledWheelMath.margin), for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $position, anchor: .center)
        .scrollIndicators(.hidden)
        // Live value while the finger / deceleration moves the wheel: every 0.5 s row that crosses
        // the centre band updates the value (and plays the selection haptic), not only on stop.
        .onScrollGeometryChange(for: Int.self) { geometry in
            RuledWheelMath.centeredIndex(centerY: Double(geometry.visibleRect.midY), count: count)
        } action: { _, new in
            guard settled else {
                if new == RuledWheelMath.clamp(selection, count: count) { settled = true }
                return
            }
            if new != selection {
                scrolled = new
                selection = new
            }
        }
        .frame(height: CGFloat(RuledWheelMath.height))
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.07))
                .frame(height: rowHeight)
        }
        .clipped()
        .onChange(of: position) { _, new in
            guard let new else { return }
            let index = RuledWheelMath.clamp(new, count: count)
            settled = true
            if index != selection {
                scrolled = index
                selection = index
            }
        }
        .onChange(of: selection) { _, new in
            // Only a change from outside (VoiceOver, a reload) scrolls the wheel.
            if new == scrolled { return }
            if position != new { withAnimation(.snappy) { position = new } }
        }
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(label(selection))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: scrolled = nil; selection = RuledWheelMath.clamp(selection + 1, count: count)
            case .decrement: scrolled = nil; selection = RuledWheelMath.clamp(selection - 1, count: count)
            @unknown default: break
            }
        }
    }

    private func row(_ index: Int, rowHeight: CGFloat) -> some View {
        let current = index == selection
        return Button {
            scrolled = nil
            withAnimation(.snappy) { position = index }
        } label: {
            Text(label(index))
                .font(.title3.weight(current ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(current ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity)
                .frame(height: rowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .visualEffect { content, proxy in
            let distance = RuledWheelMath.distance(midY: Double(proxy.frame(in: .scrollView(axis: .vertical)).midY))
            return content
                .scaleEffect(RuledWheelMath.scale(distance: distance))
                .opacity(RuledWheelMath.opacity(distance: distance))
        }
        .overlay(alignment: .bottom) {
            if index < count - 1 {
                Rectangle()
                    .fill(.separator)
                    .frame(height: 1 / max(displayScale, 1))
                    .padding(.horizontal, 28)
            }
        }
        .id(index)
    }
}

/// Build 18: one 「背景配色」 choice in 设置: a round swatch of the palette's colours (light or dark
/// as the system is), a dot of its accent colour, the name underneath; a ring when selected.
struct PaletteSwatch: View {
    let preset: BackgroundPreset
    let selected: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let now = Date()
        let shown = preset.resolved(on: now)
        let hour = Calendar.current.component(.hour, from: now)
        let dark = scheme == .dark
        let hexes = shown.hexes(hour: hour, dark: dark)
        let accent = TimeTint.color(shown.accentHex(hour: hour, dark: dark))
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(AngularGradient(colors: (hexes.blobs + [hexes.blobs.first ?? hexes.base]).map(TimeTint.color),
                                          center: .center))
                Circle()
                    .fill(RadialGradient(colors: [TimeTint.color(hexes.base), TimeTint.color(hexes.base).opacity(0)],
                                         center: .center, startRadius: 0, endRadius: 18))
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                }
                Circle()
                    .fill(accent)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                    .offset(x: 16, y: 16)
            }
            .frame(width: 48, height: 48)
            .padding(4)
            .overlay {
                Circle()
                    .stroke(selected ? accent : Color.primary.opacity(0.12), lineWidth: selected ? 2.5 : 1)
            }
            Text(preset.title)
                .font(.caption2.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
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
        default: return nil
        }
    }
}

/// Build 19: the small swatch on the collapsed 「背景配色」 row (same colours as `PaletteSwatch`).
struct PaletteDot: View {
    let preset: BackgroundPreset
    var size: CGFloat = 22
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let now = Date()
        let shown = preset.resolved(on: now)
        let hour = Calendar.current.component(.hour, from: now)
        let hexes = shown.hexes(hour: hour, dark: scheme == .dark)
        ZStack {
            Circle()
                .fill(AngularGradient(colors: (hexes.blobs + [hexes.blobs.first ?? hexes.base]).map(TimeTint.color),
                                      center: .center))
            Circle()
                .fill(RadialGradient(colors: [TimeTint.color(hexes.base), TimeTint.color(hexes.base).opacity(0)],
                                     center: .center, startRadius: 0, endRadius: size * 0.38))
        }
        .frame(width: size, height: size)
        .overlay { Circle().stroke(Color.primary.opacity(0.12), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}
