import SwiftUI

/// Build 19: 设置 → 视频倍速 and the 课程 cover's 倍速 sheet. The NATIVE SwiftUI `Slider` (iOS 26:
/// Liquid Glass thumb that lifts on press, tick marks drawn by the system for a stepped slider)
/// over the four stops 不调整 / 1.0× / 1.5× / 2.0× (index 0…3, step 1, snaps). Nothing drawn over
/// it and no gesture modifiers on it; the four labels sit under the track. Tint comes from the
/// page's palette (`.paletteTint()` on the page). Build 20: no haptic of our own — the stepped system
/// slider gives its own feedback (native components only, user preference 2026-12-20).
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
