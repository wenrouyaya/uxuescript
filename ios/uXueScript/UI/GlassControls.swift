import SwiftUI

/// Build 18: segmented control with a Liquid Glass thumb (「玻璃小块」) — 设置 → 视频倍速 and the
/// 课程 cover's 倍速 sheet. Tap a segment, or drag the thumb and let go: it snaps to the nearest
/// stop. The thumb springs between segments and stretches a little while it moves. A selection
/// haptic plays on every stop change. SwiftUI only (one DragGesture, no UIKit recognizers); never
/// used on or above the 课程 web view.
struct GlassSegmentedControl: View {
    let title: String
    let labels: [String]
    @Binding var selection: Int
    var height: CGFloat = 40

    @State private var dragCenter: CGFloat?
    @State private var dragOrigin: CGFloat?
    @State private var draggingThumb = false
    @State private var stretch: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var spring: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.62)
    }

    var body: some View {
        GeometryReader { geo in
            let width = Double(geo.size.width)
            let count = max(labels.count, 1)
            let segment = CGFloat(width / Double(count))
            let rest = CGFloat(GlassSegmentMath.center(of: selection, width: width, count: count))
            let center = dragCenter ?? rest
            let hovered = GlassSegmentMath.nearest(center: Double(center), width: width, count: count)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(Color.primary.opacity(0.07))
                Color.clear
                    .frame(width: max(0, segment - 6), height: max(0, geo.size.height - 6))
                    .glassCapsule()
                    .scaleEffect(x: 1 + stretch, y: 1 - stretch * 0.45)
                    .offset(x: center - segment / 2 + 3, y: 3)
                HStack(spacing: 0) {
                    ForEach(labels.indices, id: \.self) { index in
                        Text(labels[index])
                            .font(.subheadline.weight(index == hovered ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(index == hovered ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: segment, height: geo.size.height)
                    }
                }
                .allowsHitTesting(false)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if dragOrigin == nil {
                            dragOrigin = rest
                            draggingThumb = abs(value.startLocation.x - rest) <= segment / 2
                        }
                        guard draggingThumb, let origin = dragOrigin, abs(value.translation.width) >= 2 || dragCenter != nil else { return }
                        dragCenter = CGFloat(GlassSegmentMath.clampCenter(Double(origin + value.translation.width), width: width, count: count))
                        if !reduceMotion {
                            withAnimation(.smooth(duration: 0.12)) {
                                stretch = CGFloat(GlassSegmentMath.stretch(velocity: Double(value.velocity.width)))
                            }
                        }
                    }
                    .onEnded { value in
                        let target: Int
                        if draggingThumb, let dragCenter {
                            target = GlassSegmentMath.nearest(center: Double(dragCenter), width: width, count: count)
                        } else {
                            target = GlassSegmentMath.index(at: Double(value.location.x), width: width, count: count)
                        }
                        if target != selection, dragCenter == nil, !reduceMotion {
                            stretch = CGFloat(GlassSegmentMath.tapStretch)
                        }
                        withAnimation(spring) {
                            selection = target
                            dragCenter = nil
                            stretch = 0
                        }
                        dragOrigin = nil
                        draggingThumb = false
                    }
            )
            .sensoryFeedback(.selection, trigger: hovered)
        }
        .frame(height: height)
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(labels.indices, id: \.self) { index in
                    Text(labels[index]).tag(index)
                }
            }
            .pickerStyle(.segmented)
        }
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
