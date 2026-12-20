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
        let spec = preset.spec(on: Date(), systemDark: systemDark, custom: app.config.welcome.customTheme)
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
                .lineLimit(1)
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
    @EnvironmentObject private var app: AppModel
    @Environment(\.systemDark) private var systemDark

    var body: some View {
        TimelineView(.everyMinute) { context in
            ThemeMesh(spec: app.theme(at: context.date, systemDark: systemDark))
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay { Circle().stroke(Color.primary.opacity(0.14), lineWidth: 1) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
