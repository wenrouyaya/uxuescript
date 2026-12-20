import Foundation

/// Build 19: 「背景配色」 themes — saturated iOS-wallpaper-style mesh gradients plus 纯白 / 纯黑,
/// 随时间, 每日轮换 and 自定义. Pure data + colour maths (Foundation only, unit-tested). Used for the
/// welcome area, the 课程 cover and the native workspace pages — NEVER for the 课程 web page or its
/// hosting (no tint / colour scheme on the TabView or RootView).

/// WCAG colour maths on 0xRRGGBB values.
enum ThemeMath {
    static func channel(_ hex: UInt32, _ shift: UInt32) -> Double { Double((hex >> shift) & 0xFF) }

    static func luminance(_ hex: UInt32) -> Double {
        func lin(_ v: Double) -> Double { let c = v / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(channel(hex, 16)) + 0.7152 * lin(channel(hex, 8)) + 0.0722 * lin(channel(hex, 0))
    }

    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// `fg` over `bg` at `alpha` (sRGB, like a translucent layer).
    static func blend(_ fg: UInt32, over bg: UInt32, _ alpha: Double) -> UInt32 {
        var out: UInt32 = 0
        for shift: UInt32 in [16, 8, 0] {
            let value = alpha * channel(fg, shift) + (1 - alpha) * channel(bg, shift)
            out |= UInt32(min(max(value.rounded(), 0), 255)) << shift
        }
        return out
    }

    /// Text colours: white on dark themes, iOS label black-ish on light ones.
    static let lightText: UInt32 = 0xFFFFFF
    static let darkText: UInt32 = 0x1C1C1E

    /// Minimum contrast of the text with every mesh colour under the veil (large text, WCAG 3:1).
    static let minTextContrast = 3.0
    /// Minimum contrast of the accent with a glass card on the theme (non-text UI, WCAG 3:1).
    static let minAccentContrast = 3.0
    /// Extra black veil on white-text gradient themes when the system is in dark mode.
    static let darkModeDim = 0.1

    /// Smallest veil (black under white text, white under dark text; 0…0.6 in 0.01 steps) that
    /// gives every colour at least `minTextContrast` with the text.
    static func veil(for colours: [UInt32], lightText: Bool) -> Double {
        let text = lightText ? Self.lightText : darkText
        let veilColour: UInt32 = lightText ? 0x000000 : 0xFFFFFF
        for step in 0...60 {
            let v = Double(step) / 100
            if colours.allSatisfy({ contrast(text, blend(veilColour, over: $0, v)) >= minTextContrast }) { return v }
        }
        return 0.6
    }

    /// 自动 text: the choice that needs the lighter veil (ties → white text on darker bases).
    static func prefersLightText(_ colours: [UInt32]) -> Bool {
        let white = veil(for: colours, lightText: true)
        let dark = veil(for: colours, lightText: false)
        if white == dark { return (colours.map(luminance).reduce(0, +) / Double(max(colours.count, 1))) < 0.4 }
        return white < dark
    }

    /// The glass card colour the tests and the accent check assume: dark glass (black ~25 %) over
    /// the veiled base on white-text themes, light glass (white ~65 %) on dark-text themes.
    static func card(base: UInt32, veil: Double, lightText: Bool) -> UInt32 {
        let veiled = blend(lightText ? 0x000000 : 0xFFFFFF, over: base, veil)
        return blend(lightText ? 0x000000 : 0xFFFFFF, over: veiled, lightText ? 0.25 : 0.65)
    }

    /// The accent moved toward white (white-text themes) or black (dark-text themes) just enough
    /// to reach `minAccentContrast` on the card.
    static func readableAccent(_ accent: UInt32, card: UInt32, lightText: Bool) -> UInt32 {
        let target: UInt32 = lightText ? 0xFFFFFF : 0x000000
        for step in 0...100 {
            let candidate = blend(target, over: accent, Double(step) / 100)
            if contrast(candidate, card) >= minAccentContrast { return candidate }
        }
        return target
    }
}

/// Text colour of 自定义.
enum ThemeText: String, Codable, CaseIterable, Identifiable {
    case auto, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "自动"
        case .light: return "浅色字"
        case .dark: return "深色字"
        }
    }
}

/// 自定义 theme (设置 → 背景配色 → 自定义): 2–4 mesh colours, optional accent (default = the first
/// colour, made readable), text 自动 / 浅色字 / 深色字. Native settings only.
struct CustomTheme: Codable, Equatable {
    static let minColours = 2
    static let maxColours = 4
    static let defaultColours: [UInt32] = [0x6D5DFC, 0xEC4899, 0xFFB86C]

    var colours: [UInt32] = CustomTheme.defaultColours
    var accent: UInt32? = nil
    var text: ThemeText = .auto

    init(colours: [UInt32] = CustomTheme.defaultColours, accent: UInt32? = nil, text: ThemeText = .auto) {
        self.colours = colours
        self.accent = accent
        self.text = text
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        colours = (try? c.decodeIfPresent([UInt32].self, forKey: .colours)) ?? CustomTheme.defaultColours
        accent = (try? c.decodeIfPresent(UInt32.self, forKey: .accent)) ?? nil
        text = (try? c.decodeIfPresent(ThemeText.self, forKey: .text)) ?? .auto
    }

    /// 2…4 colours, each 24-bit (missing → defaults, extra dropped).
    var normalized: [UInt32] {
        var list = colours.prefix(CustomTheme.maxColours).map { $0 & 0xFFFFFF }
        var fill = CustomTheme.defaultColours.makeIterator()
        while list.count < CustomTheme.minColours, let next = fill.next() { list.append(next) }
        return Array(list)
    }

    var spec: ThemeSpec {
        let list = normalized
        // Four blobs around the first colour as the base (colours repeat when fewer than four).
        let blobs = (0..<4).map { list[($0 + 1) % list.count] }
        let light: Bool
        switch text {
        case .auto: light = ThemeMath.prefersLightText(list)
        case .light: light = true
        case .dark: light = false
        }
        return ThemeSpec(base: list[0], blobs: blobs, accent: accent ?? list[0], lightText: light)
    }
}

/// One resolved theme: mesh colours, the veil that keeps text readable, text colour, accent.
struct ThemeSpec: Equatable {
    var base: UInt32
    /// Four blob colours of the 3 × 3 mesh.
    var blobs: [UInt32]
    /// Readable accent (buttons, slider, progress bars, toggles, `.tint`).
    var accent: UInt32
    /// White text (the theme's pages use the dark colour scheme).
    var lightText: Bool
    /// Black (white text) / white (dark text) layer over the mesh.
    var veil: Double
    /// 纯白 / 纯黑: a flat colour, no mesh.
    var solid: Bool
    /// Build 20: the accent as designed (before `readableAccent`), so `forSystem` can re-derive it.
    var rawAccent: UInt32

    init(base: UInt32, blobs: [UInt32], accent: UInt32, lightText: Bool, solid: Bool = false, veil: Double? = nil) {
        self.base = base
        self.blobs = blobs
        self.lightText = lightText
        self.solid = solid
        rawAccent = accent
        // Build 20: solids get a veil too (0 for their natural text colour; needed when the system
        // appearance asks for the other one, e.g. 纯白 in dark mode).
        let v = veil ?? ThemeMath.veil(for: [base] + blobs, lightText: lightText)
        self.veil = v
        let card = solid ? (lightText ? 0x1C1C1E : 0xF2F2F7) : ThemeMath.card(base: base, veil: v, lightText: lightText)
        self.accent = ThemeMath.readableAccent(accent, card: card, lightText: lightText)
    }

    var meshColours: [UInt32] { [base] + blobs }
    var veilColour: UInt32 { lightText ? 0x000000 : 0xFFFFFF }
    var textColour: UInt32 { lightText ? ThemeMath.lightText : ThemeMath.darkText }
    var card: UInt32 {
        solid ? (lightText ? 0x1C1C1E : 0xF2F2F7) : ThemeMath.card(base: base, veil: veil, lightText: lightText)
    }

    /// The colours actually seen under the text (mesh colours under the veil).
    var veiledColours: [UInt32] { meshColours.map { ThemeMath.blend(veilColour, over: $0, veil) } }

    /// Build 20: the theme as the app shows it — text follows the SYSTEM appearance (white in dark
    /// mode, dark in light mode; nothing overrides the colour scheme any more), and the veil /
    /// accent are re-derived for that text colour so every mesh colour stays readable (≥3:1).
    /// A theme designed for the system's text colour is returned as designed (plus the dark-mode dim).
    func forSystem(dark: Bool) -> ThemeSpec {
        if lightText == dark { return adjusted(systemDark: dark) }
        return ThemeSpec(base: base, blobs: blobs, accent: rawAccent, lightText: dark, solid: solid)
    }

    /// System dark mode: white-text gradient themes are dimmed a little; everything else as is.
    func adjusted(systemDark: Bool) -> ThemeSpec {
        guard systemDark, lightText, !solid else { return self }
        var copy = self
        copy.veil = min(0.6, veil + ThemeMath.darkModeDim)
        // Build 20: the card under the accent got darker with the veil — re-check the accent on it
        // (an accent darker than the card could otherwise drop below 3:1; found by the b20 tests).
        copy.accent = ThemeMath.readableAccent(rawAccent, card: copy.card, lightText: lightText)
        return copy
    }
}

/// Time of day of 随时间.
enum DayPeriod: Equatable {
    case morning, afternoon, night

    static func of(hour: Int) -> DayPeriod {
        switch hour {
        case 5..<11: return .morning
        case 11..<17: return .afternoon
        default: return .night
        }
    }
}

/// Groups in the expanded 「背景配色」 row.
enum ThemeGroup: String, CaseIterable, Identifiable {
    case recommended, gradient, solid, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .recommended: return "推荐"
        case .gradient: return "渐变"
        case .solid: return "纯色"
        case .custom: return "自定义"
        }
    }
    var presets: [BackgroundPreset] { BackgroundPreset.allCases.filter { $0.group == self } }
}

/// 「背景配色」 choice (设置 → 欢迎区与外观). Stored by raw value; build-18 pale palettes decode as
/// the nearest new theme, unknown values as 随时间 (unit-tested).
enum BackgroundPreset: String, Codable, CaseIterable, Identifiable {
    case timeOfDay = "time", daily
    case aurora, sunset, lagoon, lime
    case twilight, violetSunset, oceanBreeze, peachSoda, orchard, silk, lavender, neon, ember, borealis,
         warmGrit, cobalt, goldRose, watermelon
    case white, black
    case custom

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = BackgroundPreset.migrate(raw)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    /// Build 18 palette ids → nearest build-19 theme; unknown → 随时间.
    static func migrate(_ raw: String) -> BackgroundPreset {
        if let value = BackgroundPreset(rawValue: raw) { return value }
        switch raw {
        case "peach": return .peachSoda
        case "seaSalt": return .oceanBreeze
        case "mint", "lemonSoda": return .lime
        case "sakura": return .goldRose
        case "dusk": return .warmGrit
        default: return .timeOfDay
        }
    }

    var title: String {
        switch self {
        case .timeOfDay: return "随时间"
        case .daily: return "每日轮换"
        case .aurora: return "极光"
        case .sunset: return "日落"
        case .lagoon: return "海湾"
        case .lime: return "青柠"
        case .twilight: return "电光暮色"
        case .violetSunset: return "紫罗兰日落"
        case .oceanBreeze: return "海洋微风"
        case .peachSoda: return "蜜桃汽水"
        case .orchard: return "春日果园"
        case .silk: return "丝绸渐变"
        case .lavender: return "数码薰衣草"
        case .neon: return "霓虹赛博"
        case .ember: return "余烬"
        case .borealis: return "北极光"
        case .warmGrit: return "暖砂"
        case .cobalt: return "钴蓝"
        case .goldRose: return "金玫瑰"
        case .watermelon: return "西瓜"
        case .white: return "纯白"
        case .black: return "纯黑"
        case .custom: return "自定义"
        }
    }

    var group: ThemeGroup {
        switch self {
        case .timeOfDay, .daily, .aurora, .sunset, .lagoon, .lime: return .recommended
        case .white, .black: return .solid
        case .custom: return .custom
        default: return .gradient
        }
    }

    /// Fixed gradient themes (每日轮换 cycles through these; 纯白 / 纯黑 / 自定义 excluded).
    static let rotation: [BackgroundPreset] = [
        .aurora, .sunset, .lagoon, .lime, .twilight, .violetSunset, .oceanBreeze, .peachSoda, .orchard,
        .silk, .lavender, .neon, .ember, .borealis, .warmGrit, .cobalt, .goldRose, .watermelon,
    ]

    /// 随时间: morning 蜜桃汽水, afternoon 海洋微风, evening / night 极光.
    static func timeOfDayTheme(hour: Int) -> BackgroundPreset {
        switch DayPeriod.of(hour: hour) {
        case .morning: return .peachSoda
        case .afternoon: return .oceanBreeze
        case .night: return .aurora
        }
    }

    /// 随时间 → the theme of that hour; 每日轮换 → the theme of that local day (same all day);
    /// others → self.
    func resolved(on date: Date, calendar: Calendar = .current) -> BackgroundPreset {
        switch self {
        case .timeOfDay:
            return BackgroundPreset.timeOfDayTheme(hour: calendar.component(.hour, from: date))
        case .daily:
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC")!
            let day = utc.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) ?? date
            let epoch = utc.date(from: DateComponents(year: 2000, month: 1, day: 1))!
            let days = Int((day.timeIntervalSince(epoch) / 86_400).rounded(.down))
            let count = Self.rotation.count
            return Self.rotation[((days % count) + count) % count]
        default:
            return self
        }
    }

    /// The theme shown at `date` (system dark mode dims white-text gradients a little).
    func spec(on date: Date, systemDark: Bool, custom: CustomTheme, calendar: Calendar = .current) -> ThemeSpec {
        let shown = resolved(on: date, calendar: calendar)
        let base = shown == .custom ? custom.spec : (shown.fixedSpec ?? BackgroundPreset.aurora.fixedSpec!)
        return base.adjusted(systemDark: systemDark)
    }

    /// The built-in themes (nil for 随时间 / 每日轮换 / 自定义, which resolve to another).
    var fixedSpec: ThemeSpec? { BackgroundPreset.specs[self] }

    private static let specs: [BackgroundPreset: ThemeSpec] = {
        func g(_ base: UInt32, _ blobs: [UInt32], _ accent: UInt32, light: Bool) -> ThemeSpec {
            ThemeSpec(base: base, blobs: blobs, accent: accent, lightText: light)
        }
        return [
            .aurora: g(0x141E5A, [0x3C5AFF, 0xAA46FF, 0x28C8FF, 0xFF5AC8], 0x7896FF, light: true),
            .sunset: g(0xFF965A, [0xFF5A46, 0xFF3C8C, 0xFFBE3C, 0xC83CC8], 0xFF7838, light: true),
            .lagoon: g(0x0A5A82, [0x00C8C8, 0x146EFF, 0x00E6AA, 0x0B4F78], 0x00C8D2, light: true),
            .lime: g(0xE6FAC8, [0xAAF05A, 0x5ADCB4, 0xFFE65A, 0xD8F5B0], 0x28AA50, light: false),
            .twilight: g(0x1B1F3A, [0x3A2A7A, 0x6D42C7, 0x22D3EE, 0xFF4FA3], 0x22D3EE, light: true),
            .violetSunset: g(0x6D5DFC, [0xA855F7, 0xEC4899, 0xFFB86C, 0x7C6CFF], 0xA855F7, light: true),
            .oceanBreeze: g(0x0EA5E9, [0x0093E9, 0x80D0C7, 0xA5F3FC, 0x38BDF8], 0x0093E9, light: false),
            .peachSoda: g(0xFFD2BD, [0xFF5C34, 0xFFB23F, 0xF79AC0, 0x7A5CFF], 0xFF5C34, light: false),
            .orchard: g(0xF7E68F, [0xB6DFEA, 0xDBCCEE, 0x9ADB8A, 0xEAB1C0], 0x4E9F5E, light: false),
            .silk: g(0xFFF4E0, [0xFFB36B, 0xB9A6FF, 0x533AFD, 0xE1306C], 0x533AFD, light: false),
            .lavender: g(0xE6E0FF, [0xB8A6FF, 0x8B5CF6, 0xE0F7FA, 0xD4C8FF], 0x7C4DFF, light: false),
            .neon: g(0x0F172A, [0x2563EB, 0x06B6D4, 0xEC4899, 0x1E1B4B], 0xEC4899, light: true),
            .ember: g(0x1A1414, [0x7A2E1E, 0xE4572E, 0xFFB23F, 0x3A1A14], 0xFF7A2F, light: true),
            .borealis: g(0x06121F, [0x0F5C4D, 0x10B981, 0x8B5CF6, 0x0B2A3A], 0x10B981, light: true),
            .warmGrit: g(0xF5EDE3, [0xC9734A, 0x8A8F5B, 0xEBC2B3, 0xE8D9C6], 0xC9734A, light: false),
            .cobalt: g(0x0A1E5E, [0x1F4BFF, 0x4FA3FF, 0xCFE3FF, 0x12307A], 0x4FA3FF, light: true),
            .goldRose: g(0xEDD8DF, [0xEBA328, 0xF3E3E8, 0xAB6937, 0xE6C4CF], 0xAB6937, light: false),
            .watermelon: g(0xE4005B, [0xFF7A59, 0xC6F432, 0xFF4D7E, 0xB8004A], 0xE4005B, light: true),
            .white: ThemeSpec(base: 0xFFFFFF, blobs: [0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF], accent: 0x0A6EFF,
                              lightText: false, solid: true),
            .black: ThemeSpec(base: 0x000000, blobs: [0x000000, 0x000000, 0x000000, 0x000000], accent: 0x0A84FF,
                              lightText: true, solid: true),
        ]
    }()
}

/// Build 20: everything the shown theme depends on. Two equal keys always give the same spec, so
/// the theme is resolved ONCE per real change (preset, 自定义 colours, system dark mode, the hour of
/// 随时间 / the day of 每日轮换) and never per frame or per view update (build 19's freeze: every
/// themed page re-resolved it inside a TimelineView and forced its own colour scheme on the tab's
/// navigation stack).
struct ThemeKey: Equatable {
    /// The theme actually shown (随时间 / 每日轮换 already resolved for the date).
    var shown: BackgroundPreset
    /// 自定义's settings; nil for every other theme (so editing them does not touch other themes).
    var custom: CustomTheme?
    var systemDark: Bool
}

enum ThemeResolver {
    static func key(preset: BackgroundPreset, custom: CustomTheme, systemDark: Bool, date: Date,
                    calendar: Calendar = .current) -> ThemeKey {
        let shown = preset.resolved(on: date, calendar: calendar)
        return ThemeKey(shown: shown, custom: shown == .custom ? custom : nil, systemDark: systemDark)
    }

    static func spec(for key: ThemeKey) -> ThemeSpec {
        let base = key.shown == .custom
            ? (key.custom ?? CustomTheme()).spec
            : (key.shown.fixedSpec ?? BackgroundPreset.aurora.fixedSpec!)
        return base.forSystem(dark: key.systemDark)
    }

    /// When 随时间 / 每日轮换 can next change: the next full hour (always in the future, ≤ 1 h).
    static func nextBoundary(after date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.dateInterval(of: .hour, for: date)?.start ?? date
        let next = calendar.date(byAdding: .hour, value: 1, to: start) ?? date.addingTimeInterval(3600)
        return next > date ? next : date.addingTimeInterval(3600)
    }
}
