import SwiftUI
import UIKit

/// Build 19: 设置 → 欢迎区与外观 → 背景配色, expanded. Theme previews grouped 推荐 / 渐变 / 纯色 /
/// 自定义; a tap applies the theme at once (selection haptic). With 自定义 selected, its editor
/// follows: 2–4 colours (native ColorPicker), 文字颜色 (自动 / 浅色字 / 深色字), 强调色, and a live
/// preview. Native SwiftUI only; nothing here touches the 课程 web page.
struct ThemePickerPanel: View {
    @Environment(\.motionClock) private var clock
    @EnvironmentObject private var app: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(ThemeGroup.allCases) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 10)], spacing: 12) {
                        ForEach(group.presets) { preset in
                            Button {
                                select(preset)
                            } label: {
                                ThemeThumb(preset: preset, selected: app.config.welcome.background == preset)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            if app.config.welcome.background == .custom {
                CustomThemeEditor()
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: app.config.welcome.background)
    }

    private func select(_ preset: BackgroundPreset) {
        var welcome = app.config.welcome
        guard welcome.background != preset else { return }
        welcome.background = preset
        withAnimation(.smooth(duration: clock.duration(0.35))) { app.setWelcome(welcome) }
    }
}

/// 自定义 editor. Edits a local draft (live preview on every change); the draft is saved 0.4 s
/// after the last change and when the editor goes away.
private struct CustomThemeEditor: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.systemDark) private var systemDark
    @State private var draft = CustomTheme()
    @State private var loaded = false
    @State private var saveToken = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自定义配色")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            preview
            HStack(spacing: 12) {
                ForEach(draft.normalized.indices, id: \.self) { index in
                    ColorPicker("颜色 \(index + 1)", selection: colourBinding(index), supportsOpacity: false)
                        .labelsHidden()
                }
                Spacer(minLength: 8)
                Button {
                    var list = draft.normalized
                    list.removeLast()
                    draft.colours = list
                } label: {
                    Image(systemName: "minus.circle")
                }
                .disabled(draft.normalized.count <= CustomTheme.minColours)
                .accessibilityLabel("减少一个颜色")
                Button {
                    var list = draft.normalized
                    list.append(CustomTheme.defaultColours[list.count % CustomTheme.defaultColours.count] ^ 0x202020)
                    draft.colours = list
                } label: {
                    Image(systemName: "plus.circle")
                }
                .disabled(draft.normalized.count >= CustomTheme.maxColours)
                .accessibilityLabel("增加一个颜色")
            }
            .font(.title3)
            // Build 20: no 「文字颜色」 control — page text follows the system light / dark appearance
            // (the saved `text` value is kept for compatibility and no longer changes anything).
            HStack {
                Text("强调色")
                Spacer(minLength: 8)
                if draft.accent != nil {
                    Button("跟随颜色 1") { draft.accent = nil }
                        .font(.footnote)
                }
                ColorPicker("强调色", selection: accentBinding, supportsOpacity: false)
                    .labelsHidden()
            }
            Text("浅色模式下自动调成柔和浅色、深色模式下换成深色版本，文字始终看得清；强调色太浅或太深时会自动微调。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
        .onAppear {
            if !loaded {
                draft = app.config.welcome.customTheme
                loaded = true
            }
        }
        .onChange(of: draft) { _, _ in scheduleSave() }
        .onDisappear(perform: save)
    }

    /// Live preview: the draft's mesh with sample text and an accent button.
    private var preview: some View {
        // Build 20: as the pages show it — text follows the system light / dark appearance.
        let spec = draft.spec.forSystem(dark: systemDark)
        let text = TimeTint.color(spec.textColour)
        return ZStack {
            ThemeMesh(spec: spec)
            VStack(spacing: 6) {
                Text("15:04")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("下午好，来杯奶茶 🧋")
                    .font(.subheadline)
                Text("进去看看")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(spec.lightText ? Color.black : Color.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(TimeTint.color(spec.accent)))
            }
            .foregroundStyle(text)
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("自定义配色预览")
    }

    private func colourBinding(_ index: Int) -> Binding<Color> {
        Binding(get: {
            let list = draft.normalized
            return TimeTint.color(index < list.count ? list[index] : 0xFFFFFF)
        }, set: { colour in
            var list = draft.normalized
            guard index < list.count else { return }
            list[index] = Self.hex(colour)
            draft.colours = list
        })
    }

    private var accentBinding: Binding<Color> {
        Binding(get: {
            TimeTint.color(draft.accent ?? draft.normalized[0])
        }, set: { colour in
            draft.accent = Self.hex(colour)
        })
    }

    /// sRGB 0xRRGGBB of a picked colour (extended values clamped).
    static func hex(_ colour: Color) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(colour).getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }

    private func scheduleSave() {
        saveToken += 1
        let token = saveToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard token == saveToken else { return }
            save()
        }
    }

    private func save() {
        guard loaded else { return }
        var welcome = app.config.welcome
        guard welcome.customTheme != draft else { return }
        welcome.customTheme = draft
        app.setWelcome(welcome)
    }
}
