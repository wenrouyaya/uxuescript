import Foundation

/// Build 19: 「背景配色」 themes — mesh gradients plus 纯白 / 纯黑 (build 21: soft pastel / deep set,
/// each with an automatic light and dark variant),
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

    /// Smallest veil (black under white text, white under dark text; 0…0.6 in 0.01 steps) that
    /// gives every colour at least `minTextContrast` with the text.
    static func veil(for colours: [UInt32], lightText: Bool, cap: Double = 0.6) -> Double {
        let text = lightText ? Self.lightText : darkText
        let veilColour: UInt32 = lightText ? 0x000000 : 0xFFFFFF
        let last = Int((min(max(cap, 0), 0.6) * 100).rounded())
        for step in 0...last {
            let v = Double(step) / 100
            if colours.allSatisfy({ contrast(text, blend(veilColour, over: $0, v)) >= minTextContrast }) { return v }
        }
        return Double(last) / 100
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

/// Build 21: OKLab / OKLCH (Björn Ottosson's matrices) on 0xRRGGBB, for the soft theme variants.
/// Hue in radians. Out-of-gamut results lose chroma (0.005 steps, bounded) until they fit sRGB.
enum OKLCH {
    struct Value: Equatable {
        var l: Double
        var c: Double
        var h: Double
    }

    private static func lin(_ v: Double) -> Double {
        let c = v / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func gamma(_ x: Double) -> Double {
        x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
    }

    static func of(_ hex: UInt32) -> Value {
        let r = lin(ThemeMath.channel(hex, 16)), g = lin(ThemeMath.channel(hex, 8)), b = lin(ThemeMath.channel(hex, 0))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return Value(l: lightness, c: (a * a + bb * bb).squareRoot(), h: atan2(bb, a))
    }

    private static func linear(_ lightness: Double, _ chroma: Double, _ hue: Double) -> [Double] {
        let a = chroma * cos(hue), b = chroma * sin(hue)
        let l1 = lightness + 0.3963377774 * a + 0.2158037573 * b
        let m1 = lightness - 0.1055613458 * a - 0.0638541728 * b
        let s1 = lightness - 0.0894841775 * a - 1.2914855480 * b
        let l = l1 * l1 * l1, m = m1 * m1 * m1, s = s1 * s1 * s1
        return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
    }

    static func hex(_ value: Value) -> UInt32 {
        let lightness = min(max(value.l, 0), 1)
        var chroma = max(value.c, 0)
        for _ in 0..<60 {
            if linear(lightness, chroma, value.h).allSatisfy({ $0 >= -1e-4 && $0 <= 1 + 1e-4 }) { break }
            chroma = max(chroma - 0.005, 0)
        }
        var out: UInt32 = 0
        for (index, x) in linear(lightness, chroma, value.h).enumerated() {
            let byte = min(max((gamma(min(max(x, 0), 1)) * 255).rounded(), 0), 255)
            out |= UInt32(byte) << UInt32(16 - 8 * index)
        }
        return out
    }
}

/// Build 21: every theme's automatic light and dark variant (user, 2026-12-20: 「做柔和一些」 — b20's
/// saturated meshes under a veil looked neon / milky). The system appearance picks the variant:
/// - light (dark text), build 22 (user: light mode 「闪眼睛」): dimmed pastel — blobs spread over OKLCH
///   L 0.77–0.86 by their designed lightness order (contrast for the flow to show), chroma 0.06–0.07
///   (greys stay grey); base (centre) L 0.86, chroma ≤ 0.04. Nothing in the mesh is
///   brighter than L 0.88 (`lightCap`) — no near-white centre — and the flow's colour breathing
///   only mixes these colours, so it never goes brighter either;
/// - dark (white text): deep — base L ≤ 0.17, chroma ≤ 0.035; blobs at L 0.36–0.54 (light colours mapped
///   down into that band), chroma ≤ 0.12, laid over the base at 60 % (dimmed spots, deep base);
/// - every colour then nudged toward white / black until the text has ≥ 3.2:1 on it, so the veil
///   (capped at 0.25) is 0 in practice — no grey milk;
/// - accent: the designed hue at L 0.56 (light) / 0.78 (dark), chroma 0.08–0.16, then made readable
///   on the glass card (≥ 3:1).
/// 纯白 / 纯黑: flat; in the other appearance they show the system grouped background colour.
enum ThemeVariant {
    static let lightLightness = 0.77...0.86
    static let lightChroma = 0.06...0.07
    static let lightBaseLightness = 0.86
    static let lightBaseChroma = 0.04
    /// Build 22: no light-mode mesh colour is brighter than this (OKLCH L).
    static let lightCap = 0.88
    static let darkLightness = 0.36...0.54
    static let darkChroma = 0.12
    static let darkBaseLightness = 0.17
    static let darkBaseChroma = 0.035
    static let darkSpotOpacity = 0.6
    static let minContrast = 3.2
    static let veilCap = 0.25

    /// Build 22: light blobs spread over the whole band by their designed lightness order (darkest →
    /// L 0.77 … lightest → L 0.86), so the mesh has enough internal contrast for the flow to show —
    /// b22's first cut mapped the designed L linearly and pastel blobs all landed within ±0.01.
    static func lightRanks(_ colours: [UInt32]) -> [Int] {
        let order = colours.indices.sorted { a, b in
            let la = OKLCH.of(colours[a]).l, lb = OKLCH.of(colours[b]).l
            return la != lb ? la < lb : a < b
        }
        var ranks = Array(repeating: 0, count: colours.count)
        for (rank, index) in order.enumerated() { ranks[index] = rank }
        return ranks
    }

    static func lightBlob(_ colour: UInt32, rank: Int, count: Int) -> UInt32 {
        let v = OKLCH.of(colour)
        let t = count > 1 ? Double(min(max(rank, 0), count - 1)) / Double(count - 1) : 1
        let l = lightLightness.lowerBound + t * (lightLightness.upperBound - lightLightness.lowerBound)
        // Greys stay grey; coloured blobs get a calm, even chroma.
        let c = v.c < 0.02 ? v.c : min(max(v.c, lightChroma.lowerBound), lightChroma.upperBound)
        return OKLCH.hex(.init(l: l, c: c, h: v.h))
    }

    static func darkBlob(_ colour: UInt32) -> UInt32 {
        let v = OKLCH.of(colour)
        let low = darkLightness.lowerBound, high = darkLightness.upperBound
        let l = v.l <= 0.6 ? min(max(v.l, low), high) : low + (v.l - 0.6) / 0.4 * (high - low)
        return OKLCH.hex(.init(l: l, c: min(v.c, darkChroma), h: v.h))
    }

    static func lightBase(_ colour: UInt32) -> UInt32 {
        let v = OKLCH.of(colour)
        return OKLCH.hex(.init(l: lightBaseLightness, c: min(v.c, lightBaseChroma), h: v.h))
    }

    /// Build 22: never brighter than `lightCap` (lowers OKLCH L, keeps hue).
    static func capped(_ colour: UInt32) -> UInt32 {
        let v = OKLCH.of(colour)
        guard v.l > lightCap - 0.004 else { return colour }
        return OKLCH.hex(.init(l: lightCap - 0.01, c: v.c, h: v.h))
    }

    static func darkBase(_ colour: UInt32) -> UInt32 {
        let v = OKLCH.of(colour)
        return OKLCH.hex(.init(l: min(v.l, darkBaseLightness), c: min(v.c, darkBaseChroma), h: v.h))
    }

    /// The colour moved toward white (dark text) / black (white text) until the text reaches `minContrast`.
    static func readable(_ colour: UInt32, dark: Bool) -> UInt32 {
        let text = dark ? ThemeMath.lightText : ThemeMath.darkText
        let target: UInt32 = dark ? 0x000000 : 0xFFFFFF
        for step in 0...50 {
            let candidate = ThemeMath.blend(target, over: colour, Double(step * 2) / 100)
            if ThemeMath.contrast(text, candidate) >= minContrast { return candidate }
        }
        return target
    }

    static func accent(_ colour: UInt32, dark: Bool) -> UInt32 {
        let v = OKLCH.of(colour)
        return OKLCH.hex(.init(l: dark ? 0.78 : 0.56, c: min(max(v.c, 0.08), 0.16), h: v.h))
    }

    /// The designed theme as shown in the system appearance (`dark` = system dark mode, white text).
    static func spec(_ designed: ThemeSpec, dark: Bool) -> ThemeSpec {
        if designed.solid {
            let light = ThemeMath.luminance(designed.base) > 0.5
            let flat: UInt32 = dark ? (light ? 0x1C1C1E : designed.base) : (light ? designed.base : 0xF2F2F7)
            return ThemeSpec(base: flat, blobs: Array(repeating: flat, count: 4), accent: designed.rawAccent,
                             lightText: dark, solid: true, veil: 0)
        }
        let base: UInt32
        let blobs: [UInt32]
        if dark {
            base = readable(darkBase(designed.base), dark: true)
            blobs = designed.blobs.map { readable(ThemeMath.blend(darkBlob($0), over: base, darkSpotOpacity), dark: true) }
        } else {
            base = capped(readable(lightBase(designed.base), dark: false))
            let ranks = lightRanks(designed.blobs)
            blobs = designed.blobs.indices.map { i in
                capped(readable(lightBlob(designed.blobs[i], rank: ranks[i], count: designed.blobs.count), dark: false))
            }
        }
        let veil = ThemeMath.veil(for: [base] + blobs, lightText: dark, cap: veilCap)
        return ThemeSpec(base: base, blobs: blobs, accent: accent(designed.rawAccent, dark: dark),
                         lightText: dark, veil: veil)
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
    /// mode, dark in light mode; nothing overrides the colour scheme). Build 21: always the theme's
    /// automatic soft variant for that appearance (`ThemeVariant`: pastel light / deep dark).
    func forSystem(dark: Bool) -> ThemeSpec { ThemeVariant.spec(self, dark: dark) }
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

/// Groups in the expanded 「背景配色」 row. Build 21: 推荐 / 浅色柔和 / 深色 / 纯色 / 自定义.
enum ThemeGroup: String, CaseIterable, Identifiable {
    case recommended, pastel, deep, solid, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .recommended: return "推荐"
        case .pastel: return "浅色柔和"
        case .deep: return "深色"
        case .solid: return "纯色"
        case .custom: return "自定义"
        }
    }
    var presets: [BackgroundPreset] { BackgroundPreset.allCases.filter { $0.group == self } }
}

/// 「背景配色」 choice (设置 → 欢迎区与外观). Stored by raw value; removed ids (build-18 palettes,
/// build-19/20 neon themes) decode as the nearest soft theme, unknown values as 随时间 (unit-tested).
/// Build 21: soft set (user, 2026-12-20: 「做柔和一些，多做一点，把不好看的颜色都优化」) — 17 pastel +
/// 7 deep gradients; each shows a pastel variant in light mode and a deep one in dark mode.
enum BackgroundPreset: String, Codable, CaseIterable, Identifiable {
    case timeOfDay = "time", daily
    case cottonCandy, peachSorbet, mintLavender, lemonSky, seaGlass, blushButter
    case powderPetal, sunnyMeadow, orchard, prelude, protege, flax
    case snowyMint, lavender, babyBlue, warmGrit, sunset
    case aurora, borealis, navyNight, twilight, ember, deepSea, violetSunset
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

    /// Removed ids → nearest soft theme; unknown → 随时间.
    static func migrate(_ raw: String) -> BackgroundPreset {
        if let value = BackgroundPreset(rawValue: raw) { return value }
        switch raw {
        // build 18 palettes
        case "peach": return .peachSorbet
        case "seaSalt": return .seaGlass
        case "mint": return .snowyMint
        case "lemonSoda": return .lemonSky
        case "sakura": return .cottonCandy
        case "dusk": return .warmGrit
        // build 19/20 neon themes (dropped in build 21)
        case "lagoon": return .deepSea
        case "lime": return .lemonSky
        case "oceanBreeze": return .seaGlass
        case "peachSoda": return .peachSorbet
        case "silk": return .sunset
        case "neon": return .twilight
        case "cobalt": return .navyNight
        case "goldRose", "watermelon": return .blushButter
        default: return .timeOfDay
        }
    }

    var title: String {
        switch self {
        case .timeOfDay: return "随时间"
        case .daily: return "每日轮换"
        case .cottonCandy: return "棉花糖"
        case .peachSorbet: return "蜜桃雪葩"
        case .mintLavender: return "薄荷薰衣草"
        case .lemonSky: return "柠檬晴空"
        case .seaGlass: return "海玻璃"
        case .blushButter: return "奶油腮红"
        case .powderPetal: return "粉雾花瓣"
        case .sunnyMeadow: return "晴日草地"
        case .orchard: return "春日果园"
        case .prelude: return "序曲"
        case .protege: return "奶茶"
        case .flax: return "亚麻"
        case .snowyMint: return "雪薄荷"
        case .lavender: return "雾紫"
        case .babyBlue: return "婴儿蓝"
        case .warmGrit: return "暖砂"
        case .sunset: return "晚霞"
        case .aurora: return "极光"
        case .borealis: return "北极光"
        case .navyNight: return "午夜蓝"
        case .twilight: return "暮色"
        case .ember: return "余烬"
        case .deepSea: return "深海"
        case .violetSunset: return "紫夜"
        case .white: return "纯白（浅色模式）"
        case .black: return "纯黑（深色模式）"
        case .custom: return "自定义"
        }
    }

    var group: ThemeGroup {
        switch self {
        case .timeOfDay, .daily, .cottonCandy, .seaGlass, .aurora, .deepSea: return .recommended
        case .borealis, .navyNight, .twilight, .ember, .violetSunset: return .deep
        case .white, .black: return .solid
        case .custom: return .custom
        default: return .pastel
        }
    }

    /// Fixed gradient themes (每日轮换 cycles through these; 纯白 / 纯黑 / 自定义 excluded).
    static let rotation: [BackgroundPreset] = [
        .cottonCandy, .peachSorbet, .mintLavender, .lemonSky, .seaGlass, .blushButter, .powderPetal, .sunnyMeadow, .orchard, .prelude, .protege, .flax, .snowyMint, .lavender, .babyBlue, .warmGrit, .sunset, .aurora, .borealis, .navyNight, .twilight, .ember, .deepSea, .violetSunset,
    ]

    /// 随时间: morning 蜜桃雪葩, afternoon 海玻璃, evening / night 极光.
    static func timeOfDayTheme(hour: Int) -> BackgroundPreset {
        switch DayPeriod.of(hour: hour) {
        case .morning: return .peachSorbet
        case .afternoon: return .seaGlass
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

    /// The theme shown at `date` in the system appearance (its automatic soft variant).
    func spec(on date: Date, systemDark: Bool, custom: CustomTheme, calendar: Calendar = .current) -> ThemeSpec {
        let shown = resolved(on: date, calendar: calendar)
        let base = shown == .custom ? custom.spec : (shown.fixedSpec ?? BackgroundPreset.aurora.fixedSpec!)
        return base.forSystem(dark: systemDark)
    }

    /// The built-in themes as designed (nil for 随时间 / 每日轮换 / 自定义, which resolve to another).
    /// Pastel themes are designed light (dark text), deep ones dark (white text); `forSystem` derives
    /// the variant actually shown.
    var fixedSpec: ThemeSpec? { BackgroundPreset.specs[self] }

    private static let specs: [BackgroundPreset: ThemeSpec] = {
        func g(_ base: UInt32, _ blobs: [UInt32], _ accent: UInt32, light: Bool) -> ThemeSpec {
            ThemeSpec(base: base, blobs: blobs, accent: accent, lightText: light)
        }
        return [
            .cottonCandy: g(0xFEE2EF, [0xFCC5DE, 0xDDCBF5, 0xB2DFFA, 0xF3D6EC], 0xD0679C, light: false),
            .peachSorbet: g(0xFFE8D9, [0xFED0B2, 0xFCBFC2, 0xF0BCD8, 0xFDE2C8], 0xE07A4F, light: false),
            .mintLavender: g(0xDEF7EB, [0xBDEFD7, 0xB7DEF3, 0xD7C9F3, 0xD2F3E4], 0x3F9A7C, light: false),
            .lemonSky: g(0xFBF6DB, [0xF6EDB7, 0xC6ECD6, 0xB2DFFA, 0xFAF3CF], 0x3D8FC4, light: false),
            .seaGlass: g(0xE1F8F1, [0xC3F0E3, 0xB5E4ED, 0xBECDF6, 0xD4F5EC], 0x2F8F9D, light: false),
            .blushButter: g(0xFDF7E1, [0xFBEFC2, 0xFDD0B8, 0xF8BBC3, 0xFDE4C4], 0xD9677A, light: false),
            .powderPetal: g(0xF4F3CB, [0xEAC0CB, 0xE6CEF3, 0xD3E4F0, 0xC5EECD], 0xB45F8A, light: false),
            .sunnyMeadow: g(0xE9A7B3, [0xF5DF90, 0xB3D8EB, 0xDAC0E8, 0xA4D494], 0x5A9A4A, light: false),
            .orchard: g(0xF7E68F, [0xB6DFEA, 0xDBCCEE, 0x9ADB8A, 0xEAB1C0], 0x4E9F5E, light: false),
            .prelude: g(0xE9EDFC, [0xD3DAF8, 0xD8C4E6, 0xC0E3F3, 0xE3E7FB], 0x6A70C8, light: false),
            .protege: g(0xF3EEF8, [0xE7DDF0, 0xF2E4D8, 0xD6C7DD, 0xEFE6E0], 0x9A6F8A, light: false),
            .flax: g(0xF6F2E8, [0xEDE4D0, 0xD4C9AD, 0xC1D0C2, 0xE8DFCB], 0x8A7A4A, light: false),
            .snowyMint: g(0xEAFBF4, [0xD3F1E7, 0xC8E8DB, 0xEAFBF4, 0xBFE6D6], 0x3A9A7A, light: false),
            .lavender: g(0xF6F4FF, [0xEDE9FE, 0xC4B5FD, 0xDDD6FE, 0xD8CFFC], 0x7C5CD6, light: false),
            .babyBlue: g(0xF0F7FF, [0xCFE6FF, 0xA5CCFF, 0xDBEAFE, 0xBCD9FF], 0x3B7DD8, light: false),
            .warmGrit: g(0xF5EDE3, [0xE3B9A0, 0xC9CDB0, 0xEBC2B3, 0xE8D9C6], 0xB8704A, light: false),
            .sunset: g(0xFEEADA, [0xFCD5B5, 0xF9BFC6, 0xE2C8F0, 0xFBE3B8], 0xE0704F, light: false),
            .aurora: g(0x0B0D1A, [0x3B4FB8, 0x7C5BC9, 0x2B8FA8, 0x4B3F9E], 0x8FA2FF, light: true),
            .borealis: g(0x06121F, [0x0F5C4D, 0x1F8F6B, 0x5B4BA8, 0x14705C], 0x3FCF9A, light: true),
            .navyNight: g(0x01040D, [0x040F2B, 0x0B2463, 0x1E4FD8, 0x0E2A6E], 0x6F9BFF, light: true),
            .twilight: g(0x0B0D1A, [0x2A2560, 0x4A3A8A, 0x1E6F86, 0x3A2F78], 0x9A8CFF, light: true),
            .ember: g(0x1A1414, [0x5A2A20, 0xA2502E, 0xC88A3A, 0x6E3424], 0xFF9A5A, light: true),
            .deepSea: g(0x020617, [0x12304A, 0x1F6F78, 0x3358D5, 0x16405E], 0x4FC3D0, light: true),
            .violetSunset: g(0x120E24, [0x5B3F9E, 0x8A4F9E, 0x3A4F9E, 0x6B3F8A], 0xC79BFF, light: true),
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

/// Build 21: 「背景流动」 — when the mesh may drift (pure, unit-tested). Only the page in front
/// (the welcome, or the selected native workspace tab — never 课程, whose web page is in front)
/// flows, and only with the setting on, the scene active, Low Power Mode and Reduce Motion off and
/// no welcome ↔ workspace cross-fade running.
///
/// Build 22: the cross-fade hold is token-based — each layer change starts a new hold and only the
/// LATEST hold's end clears it (a quick 进去看看 → 回主页 can never leave it stuck, nor clear it
/// early), and coming back to the foreground clears any hold left over.
struct FlowGate: Equatable {
    var enabled = true
    var lowPower = false
    private(set) var transitioning = false
    private(set) var holdToken = 0

    init(enabled: Bool = true, lowPower: Bool = false, transitioning: Bool = false) {
        self.enabled = enabled
        self.lowPower = lowPower
        self.transitioning = transitioning
    }

    func allows(onScreen: Bool, reduceMotion: Bool, sceneActive: Bool) -> Bool {
        enabled && onScreen && !reduceMotion && sceneActive && !lowPower && !transitioning
    }

    /// A layer cross-fade starts; returns the token its end must present.
    mutating func beginHold() -> Int {
        holdToken &+= 1
        transitioning = true
        return holdToken
    }

    /// The cross-fade `token` is over (stale tokens are ignored).
    mutating func endHold(_ token: Int) {
        if token == holdToken { transitioning = false }
    }

    /// Back in the foreground (any fade has long finished): no hold.
    mutating func clearHold() {
        transitioning = false
    }
}

/// Build 22: the flow's own clock — advances only while the flow runs, so pausing holds the frame
/// and resuming continues from that exact pose (no jump), however long the pause was. Starts at 0
/// = the rest pose (the still background), so a background that starts flowing starts from what
/// was already on screen.
struct FlowClock: Equatable {
    private(set) var banked: Double = 0
    private(set) var runningSince: Double?

    var running: Bool { runningSince != nil }

    mutating func set(running: Bool, now: Double) {
        guard now.isFinite else { return }
        if running {
            if runningSince == nil { runningSince = now }
        } else if let since = runningSince {
            banked += max(0, now - since)
            runningSince = nil
        }
    }

    /// Flow seconds at wall-clock `now`.
    func time(now: Double) -> Double {
        guard let since = runningSince, now.isFinite else { return banked }
        return banked + max(0, now - since)
    }
}

/// Build 22 (user: b21 「完全没有流动效果」 — 4.5 % over 26–40 s was invisible): the drift, like an
/// iOS aurora wallpaper — each of the six moving mesh points sways 13–18 % of the screen on its own
/// 14–22 s sine (no two periods equal, so the pattern never visibly repeats), and each blob's colour
/// breathes toward its neighbour (±15 % mix, 15–23 s) — 「流光」. Time 0 = the rest pose / designed
/// colours (static pages, thumbnails). At most ~0.27 % of the screen per 30 fps frame.
enum FlowMotion {
    /// Moving points: top x, left y, centre x, centre y, right y, bottom x.
    static let periods: [Double] = [17, 21, 14, 19, 22, 16]
    static let amplitudes: [Double] = [0.16, 0.14, 0.18, 0.15, 0.13, 0.17]
    /// Colour breathing of the four blobs.
    static let colourPeriods: [Double] = [18, 23, 15, 20]
    static let colourMix = 0.15
    /// Drawing rate of the flowing mesh.
    static let frameInterval = 1.0 / 30

    /// Offset (fraction of the screen) of moving point `index` at flow time `time` (0 = rest).
    static func offset(_ index: Int, time: Double) -> Double {
        let i = ((index % periods.count) + periods.count) % periods.count
        guard time.isFinite else { return 0 }
        return amplitudes[i] * sin(2 * Double.pi * time / periods[i])
    }

    /// Mix of blob `index` at `time`: > 0 toward the next blob, < 0 toward the previous (|m| ≤ 15 %).
    static func mix(_ index: Int, time: Double) -> Double {
        let n = colourPeriods.count
        let i = ((index % n) + n) % n
        guard time.isFinite else { return 0 }
        return colourMix * sin(2 * Double.pi * time / colourPeriods[i])
    }

    /// sRGB channels 0…1.
    static func rgb(_ hex: UInt32) -> SIMD3<Double> {
        SIMD3(Double((hex >> 16) & 0xFF), Double((hex >> 8) & 0xFF), Double(hex & 0xFF)) / 255
    }

    /// The blobs at `time`, as sRGB 0…1 (unrounded, so the breathing has no 8-bit steps). Each is
    /// a convex mix of two theme colours in sRGB, so it is never brighter (luminance) than the
    /// brighter of the two — the light-mode cap holds while it breathes.
    static func blobs(_ blobs: [UInt32], time: Double) -> [SIMD3<Double>] {
        let n = blobs.count
        guard n > 1 else { return blobs.map(rgb) }
        return (0..<n).map { i in
            let m = mix(i, time: time)
            let other = blobs[(i + (m >= 0 ? 1 : n - 1)) % n]
            let a = abs(m)
            return rgb(blobs[i]) * (1 - a) + rgb(other) * a
        }
    }
}

/// Build 26: theme counts shown in 关于 › 功能介绍 (read from the real list, never typed by hand):
/// 24 soft gradients (17 浅色柔和 + 7 深色) plus 纯白 and 纯黑 = 26 fixed themes; 随时间 / 每日轮换 /
/// 自定义 are modes on top of them and are not counted.
enum ThemeCatalog {
    static var gradientThemeCount: Int { BackgroundPreset.rotation.count }
    static var solidThemeCount: Int { BackgroundPreset.allCases.filter { $0.group == .solid }.count }
    static var fixedThemeCount: Int { gradientThemeCount + solidThemeCount }
}
