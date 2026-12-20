import Foundation
import CoreGraphics

/// The two layers of the app: the full-screen welcome area and the workspace (the tabs).
enum AppLayer: String {
    case welcome, workspace
}

/// Pure rules of the layer switch (unit-tested). The workspace view hierarchy stays mounted the
/// whole time; only which layer is in front changes, so sessions, web views, keep-alive, the Live
/// Activity and the chapter tracker are never touched by a switch.
struct LayerState: Equatable {
    /// An idle app that comes back after at least this long in the background shows the welcome
    /// area again; a shorter app switch (copying an API key, …) returns to where the user was.
    static let welcomeAfterBackground: TimeInterval = 180

    private(set) var layer: AppLayer = .welcome
    private(set) var backgroundedAt: Date?
    /// Bumped on every entry to the welcome area (a new greeting is picked each time).
    private(set) var welcomeEntries = 0
    /// Bumped when an entry to the welcome area is an app entry (cold launch, or back after the
    /// background rule): those play the short 「欢迎回来」 intro phase of the welcome page. The house
    /// button does not.
    private(set) var introEntries = 0

    /// Cold launch: welcome, unless a run was restored (then straight to the workspace).
    mutating func launch(running: Bool) {
        layer = running ? .workspace : .welcome
        if layer == .welcome {
            welcomeEntries += 1
            introEntries += 1
        }
    }

    /// Returns true when the workspace is entered from the welcome area (「进去看看」/「回去看看」):
    /// that entry always opens the 进度 tab. Anything else keeps the current tab.
    @discardableResult
    mutating func enterWorkspace() -> Bool {
        let fromWelcome = layer == .welcome
        layer = .workspace
        return fromWelcome
    }

    mutating func showWelcome() {
        guard layer != .welcome else { return }
        layer = .welcome
        welcomeEntries += 1
    }

    mutating func didEnterBackground(at date: Date) {
        backgroundedAt = date
    }

    /// Back in the foreground: never forces the welcome area while any account is 运行中.
    mutating func didBecomeActive(at date: Date, running: Bool) {
        defer { backgroundedAt = nil }
        guard let since = backgroundedAt, !running, layer == .workspace,
              date.timeIntervalSince(since) >= Self.welcomeAfterBackground else { return }
        showWelcome()
        introEntries += 1
    }
}

/// Pure timing of the 「欢迎回来」 intro and the staggered row reveal (unit-tested).
enum RevealTiming {
    /// Delay between two rows floating in.
    static let step: TimeInterval = 0.04
    /// No row waits longer than this.
    static let maxDelay: TimeInterval = 0.6
    /// Rows that appear this long after the page was entered (scrolled into view later) show at
    /// once instead of waiting their turn.
    static let window: TimeInterval = 0.3
    /// Row start offset / blur.
    static let offset: Double = 10
    static let blur: Double = 8

    static func delay(index: Int) -> TimeInterval {
        min(Double(max(0, index)) * step, maxDelay)
    }

    static func staggers(elapsed: TimeInterval) -> Bool {
        elapsed >= 0 && elapsed < window
    }
}

enum IntroTiming {
    /// Sharpen in, hold, dissolve (full motion); the total stays within 1.2–1.8 s.
    static let sharpen: TimeInterval = 0.55
    static let hold: TimeInterval = 0.5
    static let dissolve: TimeInterval = 0.45
    /// Reduce Motion: plain fades.
    static let fade: TimeInterval = 0.25
    static let reducedHold: TimeInterval = 0.7
    /// Tap to skip.
    static let skip: TimeInterval = 0.2

    static func total(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? fade + reducedHold + fade : sharpen + hold + dissolve
    }

    /// 「欢迎回来」 or 「欢迎回来，称呼」.
    static func text(nickname: String) -> String {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "欢迎回来" : "欢迎回来，\(name)"
    }
}

/// Entrance of the workspace pages (unit-tested), build 12: short and deterministic so fast tab
/// switches stay snappy. Each section's glass card (with its header / footer text) fades and rises
/// in; the rows inside only rise (no opacity, no blur — the card's fade carries them), cascading a
/// little. Starts in the same frame as the switch; leaving snaps back at once. The whole entrance
/// ends within `total` (≤ 0.5 s).
enum PageRevealTiming {
    static let cardStep: TimeInterval = 0.05
    static let rowLead: TimeInterval = 0.03
    static let rowStep: TimeInterval = 0.025
    static let maxDelay: TimeInterval = 0.2
    /// Duration of each element's animation (`.smooth`, no bounce).
    static let duration: TimeInterval = 0.3
    /// Extra start delay when the page is entered from the welcome area, so its cards come in
    /// once the welcome has mostly faded (`LayerTiming.toWorkspace`).
    static let afterWelcome: TimeInterval = 0.08
    static let cardOffset: CGFloat = 14
    static let cardScale: CGFloat = 0.985
    static let rowOffset: CGFloat = 6

    static func cardDelay(section: Int) -> TimeInterval {
        min(Double(max(0, section)) * cardStep, maxDelay)
    }

    static func rowDelay(section: Int, row: Int) -> TimeInterval {
        min(Double(max(0, section)) * cardStep + rowLead + Double(max(0, row)) * rowStep, maxDelay)
    }

    /// Upper bound of the whole entrance from a tab switch (last element starts at `maxDelay`).
    static var total: TimeInterval { maxDelay + duration }
}

/// Hex colours of one ambient background: a base and four blobs of a 3 × 3 mesh.
struct BackgroundHexes: Equatable {
    var base: UInt32
    var blobs: [UInt32]
}

/// Time of day of the 随时间 palette.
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

/// 「背景配色」 (设置 → 欢迎区与外观, build 12; build 18: 8 palettes + 每日轮换, each with its own
/// accent colour): the ambient background of the welcome area, the 课程 cover and the non-web
/// workspace pages. Light variants are visibly coloured pastels; dark variants are deep and
/// desaturated, never pure black. Unknown / missing values decode as 随时间 (unit-tested). Never
/// applied to the 课程 web page or its hosting.
enum BackgroundPreset: String, Codable, CaseIterable, Identifiable {
    case timeOfDay = "time", daily, lavender, peach, sunset, seaSalt, mint, sakura, lemonSoda, aurora, dusk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .timeOfDay: return "随时间"
        case .daily: return "每日轮换"
        case .lavender: return "薰衣草"
        case .peach: return "蜜桃"
        case .sunset: return "日落橙粉"
        case .seaSalt: return "海盐蓝"
        case .mint: return "抹茶"
        case .sakura: return "樱花"
        case .lemonSoda: return "柠檬汽水"
        case .aurora: return "极光夜空"
        case .dusk: return "暮灰"
        }
    }

    /// The palettes 每日轮换 rotates through (one per local day).
    static let rotation: [BackgroundPreset] = [.lavender, .peach, .sunset, .seaSalt, .mint, .sakura, .lemonSoda, .aurora]

    /// 每日轮换 → the palette of that local day (same all day, next one tomorrow); others → self.
    func resolved(on date: Date, calendar: Calendar = .current) -> BackgroundPreset {
        guard self == .daily else { return self }
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        // Days since 2000-01-01 from the date's own Y/M/D (time zone independent).
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let day = utc.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) ?? date
        let epoch = utc.date(from: DateComponents(year: 2000, month: 1, day: 1))!
        let days = Int((day.timeIntervalSince(epoch) / 86_400).rounded(.down))
        let count = Self.rotation.count
        return Self.rotation[((days % count) + count) % count]
    }

    func hexes(hour: Int, dark: Bool) -> BackgroundHexes {
        switch (self, dark) {
        case (.timeOfDay, _):
            switch (DayPeriod.of(hour: hour), dark) {
            case (.morning, false): return BackgroundHexes(base: 0xF6E3D3, blobs: [0xF3C29E, 0xF6D9A8, 0xE8BFD6, 0xF9D2BE])
            case (.afternoon, false): return BackgroundHexes(base: 0xDCE8F7, blobs: [0xA9CBEE, 0xBFE3EC, 0xC9C3F0, 0xD5E6F8])
            case (.night, false): return BackgroundHexes(base: 0xDFDAF3, blobs: [0xB7AEEA, 0xA9C4EE, 0xD6B9EA, 0xCBC6F1])
            case (.morning, true): return BackgroundHexes(base: 0x1C1916, blobs: [0x46372A, 0x3B3127, 0x382D36, 0x2A2420])
            case (.afternoon, true): return BackgroundHexes(base: 0x121820, blobs: [0x213447, 0x1D2D39, 0x292C44, 0x18222D])
            case (.night, true): return BackgroundHexes(base: 0x0C0F1E, blobs: [0x1D244E, 0x2A1E48, 0x152748, 0x141831])
            }
        case (.daily, _): return BackgroundPreset.lavender.hexes(hour: hour, dark: dark)
        case (.lavender, false): return BackgroundHexes(base: 0xE4DBF7, blobs: [0xC4AEF2, 0xDCC2F4, 0xB3C2F2, 0xEBCFEF])
        case (.lavender, true): return BackgroundHexes(base: 0x1B1731, blobs: [0x412F72, 0x51336B, 0x2C3369, 0x2B2445])
        case (.peach, false): return BackgroundHexes(base: 0xFCE3D6, blobs: [0xF8B9A0, 0xFAD3B4, 0xF4BFCF, 0xFCDDC2])
        case (.peach, true): return BackgroundHexes(base: 0x2A1B18, blobs: [0x62392E, 0x584030, 0x582F40, 0x3B2722])
        case (.sunset, false): return BackgroundHexes(base: 0xFDE1D2, blobs: [0xF9AE8C, 0xF7C1A0, 0xF2A9C4, 0xFBD49E])
        case (.sunset, true): return BackgroundHexes(base: 0x2A1619, blobs: [0x6A2F2A, 0x6B3A22, 0x5E2645, 0x3A1E28])
        case (.seaSalt, false): return BackgroundHexes(base: 0xD8EAF6, blobs: [0x9FCDEC, 0xB9E4F0, 0xAEC7F0, 0xCDEBF4])
        case (.seaSalt, true): return BackgroundHexes(base: 0x0F1F2B, blobs: [0x1E4D68, 0x1B4554, 0x243B64, 0x153243])
        case (.mint, false): return BackgroundHexes(base: 0xE1EFD9, blobs: [0xB9DCA4, 0xCFE6BC, 0xAFD8C0, 0xE4EDC2])
        case (.mint, true): return BackgroundHexes(base: 0x13211A, blobs: [0x2C5236, 0x384E2A, 0x1E4A3E, 0x1B3324])
        case (.sakura, false): return BackgroundHexes(base: 0xFCE4EC, blobs: [0xF6B8CD, 0xF9CFDD, 0xEABCE6, 0xFDD8D8])
        case (.sakura, true): return BackgroundHexes(base: 0x261822, blobs: [0x5C2E47, 0x5A2F3A, 0x4A2C56, 0x37202E])
        case (.lemonSoda, false): return BackgroundHexes(base: 0xF6F6D6, blobs: [0xF1E79A, 0xD9EFB0, 0xA9E2D8, 0xF6EBB8])
        case (.lemonSoda, true): return BackgroundHexes(base: 0x1A1E14, blobs: [0x4A4A1E, 0x2E4A2A, 0x1C4A46, 0x2A2E1A])
        case (.aurora, false): return BackgroundHexes(base: 0xDDE7F2, blobs: [0xA8E0D2, 0xB6C4F2, 0xD2B8EE, 0xB8E6E8])
        case (.aurora, true): return BackgroundHexes(base: 0x0A0F1E, blobs: [0x12404A, 0x1D2A5C, 0x3A1F56, 0x0F3346])
        case (.dusk, false): return BackgroundHexes(base: 0xE3DEE8, blobs: [0xC7BED6, 0xD9CFC6, 0xBCC6D6, 0xDCD3E2])
        case (.dusk, true): return BackgroundHexes(base: 0x1C1B21, blobs: [0x3A3744, 0x403A34, 0x323947, 0x2A2A31])
        }
    }

    /// Build 18: the palette's accent for native UI (buttons, pills, progress bars, toggles,
    /// selected rows). Light accents are deep enough for white text on them and for accent text
    /// on the background; dark accents are lighter (unit-tested contrast).
    func accentHex(hour: Int, dark: Bool) -> UInt32 {
        switch self {
        case .timeOfDay:
            switch DayPeriod.of(hour: hour) {
            case .morning: return dark ? 0xD46B25 : 0xA5531D
            case .afternoon: return dark ? 0x2583D4 : 0x1F6DB2
            case .night: return dark ? 0x7068D9 : 0x5147D1
            }
        case .daily: return BackgroundPreset.lavender.accentHex(hour: hour, dark: dark)
        case .lavender: return dark ? 0x9C7FE1 : 0x6D41D2
        case .peach: return dark ? 0xDD7D5F : 0xB14625
        case .sunset: return dark ? 0xE5786C : 0xB62F20
        case .seaSalt: return dark ? 0x56A0E1 : 0x1F6BAD
        case .mint: return dark ? 0x4DB255 : 0x367D3C
        case .sakura: return dark ? 0xD96892 : 0xC03065
        case .lemonSoda: return dark ? 0x13AE95 : 0x0E816D
        case .aurora: return dark ? 0x6088D7 : 0x3162C4
        case .dusk: return dark ? 0x8885AD : 0x646090
        }
    }
}

/// 「动画速度」 (设置 → 欢迎区与外观): scales the page entrances (stagger + duration) of the
/// workspace pages and the welcome items. The 「欢迎回来」 intro and the layer cross-fade keep their
/// own timing. Stored by raw value; unknown / missing values decode as 标准.
enum AnimationSpeed: String, Codable, CaseIterable, Identifiable {
    case fast, standard, gentle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: return "快"
        case .standard: return "标准"
        case .gentle: return "柔和"
        }
    }

    /// Multiplier of every entrance delay and duration.
    var scale: Double {
        switch self {
        case .fast: return 0.6
        case .standard: return 1
        case .gentle: return 1.4
        }
    }
}

extension PageRevealTiming {
    /// Whole entrance at a given 「动画速度」 (the welcome hand-off delay is not scaled).
    static func total(speed: AnimationSpeed) -> TimeInterval { total * speed.scale }
    /// Element duration at a given speed.
    static func duration(speed: AnimationSpeed) -> TimeInterval { duration * speed.scale }
    /// Card / row delay at a given speed.
    static func cardDelay(section: Int, speed: AnimationSpeed) -> TimeInterval {
        cardDelay(section: section) * speed.scale
    }
    static func rowDelay(section: Int, row: Int, speed: AnimationSpeed) -> TimeInterval {
        rowDelay(section: section, row: row) * speed.scale
    }
}

extension RevealTiming {
    /// Welcome item delay / spring response at a given 「动画速度」.
    static let response: TimeInterval = 0.42
    static func delay(index: Int, speed: AnimationSpeed) -> TimeInterval { delay(index: index) * speed.scale }
    static func response(speed: AnimationSpeed) -> TimeInterval { response * speed.scale }
}

/// Layer cross-fade durations (unit-tested).
enum LayerTiming {
    /// Welcome → workspace: fast ease-out fade of the welcome.
    static let toWorkspace: TimeInterval = 0.26
    /// Workspace → welcome.
    static let toWelcome: TimeInterval = 0.32
    /// A page left for the welcome area is reset once the welcome covers it.
    static let hideUnderWelcome: TimeInterval = toWelcome + 0.05
    /// Build 17: 「进去看看」 from another tab commits the switch to 进度 first (under the still
    /// opaque welcome) and starts the cross-fade this much later (≈ 2 frames at 60 Hz), so the
    /// switch's one-off cost never lands in an animation frame.
    static let tabSwitchLead: TimeInterval = 0.034
}

/// Vertical placement of the 「欢迎回来」 intro text (unit-tested): its rest position sits in the
/// upper-middle of the safe area (optical centre 33–38 % from its top), as close as that allows to
/// the big clock it dissolves into; while dissolving it drifts to the clock itself.
enum IntroPlacement {
    /// The allowed band (≈ 30–38 %); its upper third is the usual answer because the clock sits
    /// higher than the band on phones (≈ 16–20 %), so the rest position is the band's top.
    static let lowerBound = 0.33
    static let upperBound = 0.38
    /// Before the clock has been measured: the same spot it usually gets, so nothing jumps.
    static let fallback = 0.33

    /// Rest centre Y (same coordinate space as the inputs).
    static func restY(clockMidY: Double?, safeTop: Double, safeHeight: Double) -> Double {
        let low = safeTop + safeHeight * lowerBound
        let high = safeTop + safeHeight * upperBound
        guard let clock = clockMidY, clock.isFinite else { return safeTop + safeHeight * fallback }
        return min(max(clock, low), high)
    }

    /// Centre Y while dissolving: the clock (if measured), else the rest position.
    static func dissolveY(clockMidY: Double?, restY: Double, reduceMotion: Bool) -> Double {
        guard !reduceMotion, let clock = clockMidY, clock.isFinite else { return restY }
        return clock
    }
}

/// Is a course page blank (unit-tested)? Inputs come from the web view and a small script run in
/// the page (text length, images, frames, canvases/videos) plus an optional screen sample (share
/// of pixels with the single most common colour, 0…1).
struct PageMetrics: Equatable {
    var url: String?
    var text = 0
    var images = 0
    var frames = 0
    var media = 0
    var readyState = ""
    var scriptFailed = false
    /// The last navigation of the main frame failed (and nothing committed since).
    var lastLoadFailed = false
    var uniformShare: Double?

    enum Verdict: Equatable {
        case ok
        /// No document / nothing in the DOM: 回主页.
        case emptyDocument
        /// The DOM has content but the screen is one flat colour: repaint first, then 回主页.
        case notPainted
    }

    static let uniformThreshold = 0.998

    var verdict: Verdict {
        let address = (url ?? "").trimmingCharacters(in: .whitespaces)
        if address.isEmpty || address == "about:blank" { return .emptyDocument }
        if scriptFailed || lastLoadFailed { return .emptyDocument }
        if text == 0 && images == 0 && frames == 0 && media == 0 { return .emptyDocument }
        if let share = uniformShare, share >= Self.uniformThreshold { return .notPainted }
        return .ok
    }
}

/// Launch order of the app model and the web stage (build 14, unit-tested). Build 13 created the
/// model inside the first SwiftUI body evaluation and parked the web views in the window from its
/// initializer, which re-entered that evaluation and crashed on launch. The order is now:
/// 1. `bootstrap` — exactly once, from the app delegate's didFinishLaunching (after
///    UIApplicationMain, before any SwiftUI body); creates the model and the web views, but puts
///    nothing in a window.
/// 2. `attachStage` — exactly once, after bootstrap and only when the window exists (RootView's
///    onAppear, next run-loop turn): the web stage enters the window and the preload is scheduled.
struct LaunchGate: Equatable {
    private(set) var bootstrapped = false
    private(set) var stageAttached = false

    /// True the first time only.
    mutating func bootstrap() -> Bool {
        guard !bootstrapped else { return false }
        bootstrapped = true
        return true
    }

    /// True once: when the model exists and a window is ready. A call before bootstrap (should not
    /// happen) bootstraps implicitly — the model is created by the caller's access anyway.
    mutating func attachStage(windowReady: Bool) -> Bool {
        guard !stageAttached, windowReady else { return false }
        bootstrapped = true
        stageAttached = true
        return true
    }
}

/// Build 15 welcome text (pure, unit-tested): the big clock, the 「周六 · 12月19日」 line and the
/// burn-in drift of the clock block.
enum WelcomeClock {
    private static let weekdays = ["日", "一", "二", "三", "四", "五", "六"]

    /// 「周X · M月D日」 (short weekday, no leading zeros).
    static func dateLine(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.weekday, .month, .day], from: date)
        let w = weekdays[((c.weekday ?? 1) - 1 + 7) % 7]
        return "周\(w) · \(c.month ?? 1)月\(c.day ?? 1)日"
    }

    /// 「HH:mm」, 24 h.
    static func clockText(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// Burn-in drift: the clock block moves a few points each minute along a small loop
    /// (max ±3 pt), back to the start every 8 minutes.
    static func drift(_ date: Date, calendar: Calendar = .current) -> (x: Double, y: Double) {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let step = ((c.hour ?? 0) * 60 + (c.minute ?? 0)) % 8
        let path: [(Double, Double)] = [(0, 0), (2, 1), (3, 3), (1, 3), (-1, 2), (-3, 1), (-2, -1), (-1, -1)]
        return path[step]
    }

    static let maxDrift: Double = 3
}

/// Build 15 welcome entrance: every item (clock first, then the date, greeting, account chip,
/// 「今天」 card, dots, the button) floats in from a blur — blur → 0, opacity, slight scale and rise —
/// one after another. Scaled by 「动画速度」; Reduce Motion → fade only; 「页面入场动画」 off → instant.
enum WelcomeEntrance {
    /// Start blur of the big clock / of the smaller items (pt). Build 16: the clock starts at 24 pt
    /// (14 pt was hardly visible on ~100 pt digits).
    static let clockBlur: Double = 24
    static let itemBlur: Double = 10
    static let scale: Double = 0.96
    static let rise: Double = 12
    /// Delay between two items, and one item's duration (标准).
    static let step: TimeInterval = 0.08
    static let duration: TimeInterval = 0.55
    /// Reduce Motion fade.
    static let fade: TimeInterval = 0.25
    /// Start blur when the layer itself is left / entered (clock blurs out with the cross-fade).
    static let layerBlur: Double = 12

    static func delay(order: Int, speed: AnimationSpeed) -> TimeInterval {
        Double(max(0, order)) * step * speed.scale
    }

    static func duration(speed: AnimationSpeed) -> TimeInterval { duration * speed.scale }
}

/// Build 16: 设置 → 课程 sliders; build 17: inline wheel pickers (no keyboard). Pure, unit-tested.
/// 倍速 has exactly four stops: 「不调整」 (nil), 1.0, 1.5, 2.0 — the site rejects other decimals and
/// faster than 2.0 is risky, so any saved value above 2.0 is clamped to 2.0. 等待时间 is 0–10 s in
/// 0.5 s steps (0 = 不等待, stored as nil like the desktop's empty field), default 1 s.
enum CourseOptionStops {
    static let speeds: [Double?] = [nil, 1.0, 1.5, 2.0]
    static var speedMaxIndex: Int { speeds.count - 1 }

    /// Slider index for a saved speed: nil → 「不调整」; anything else snaps to the nearest stop
    /// (below 1.0 → 1.0, above 2.0 → 2.0).
    static func speedIndex(_ value: Double?) -> Int {
        guard let value, value.isFinite else { return 0 }
        var best = 1
        for index in 1...speedMaxIndex {
            if abs(speeds[index]! - value) < abs(speeds[best]! - value) { best = index }
        }
        return best
    }

    static func speed(at index: Int) -> Double? {
        speeds[min(max(0, index), speedMaxIndex)]
    }

    /// The saved value as the slider would store it.
    static func clampedSpeed(_ value: Double?) -> Double? { speed(at: speedIndex(value)) }

    static func speedLabel(_ index: Int) -> String {
        guard let value = speed(at: index) else { return "不调整" }
        return String(format: "%.1f×", value)
    }

    static let waitMax: Double = 10
    static let waitStep: Double = 0.5
    static let waitDefault: Double = 1

    /// Slider position for a saved wait (nil = off → 0; clamped to 0…10, rounded to 0.5 s).
    static func waitPosition(_ value: Double?) -> Double {
        guard let value, value.isFinite, value > 0 else { return 0 }
        let clamped = min(waitMax, value)
        let stepped = (clamped / waitStep).rounded() * waitStep
        return stepped > 0 ? stepped : waitStep
    }

    /// Stored value for a slider position: 0 → nil (不等待).
    static func wait(at position: Double) -> Double? {
        let stepped = waitPosition(position)
        return stepped > 0 ? stepped : nil
    }

    /// Saved value with only the 10 s cap applied (an in-range value is kept as it is).
    static func clampedWait(_ value: Double?) -> Double? {
        guard let value else { return nil }
        return value > waitMax ? waitMax : value
    }

    /// Build 17 wheel: index 0…20 ↔ 0, 0.5 … 10 s (index × 0.5).
    static var waitMaxIndex: Int { Int((waitMax / waitStep).rounded()) }

    /// Wheel index for a saved wait (nil → 0 = 不等待; clamped / rounded like `waitPosition`).
    static func waitIndex(_ value: Double?) -> Int {
        Int((waitPosition(value) / waitStep).rounded())
    }

    /// Stored value for a wheel index: 0 → nil (不等待), out of range clamped.
    static func wait(atIndex index: Int) -> Double? {
        let clamped = min(max(0, index), waitMaxIndex)
        return clamped == 0 ? nil : Double(clamped) * waitStep
    }

    static func waitLabel(atIndex index: Int) -> String {
        waitLabel(Double(min(max(0, index), waitMaxIndex)) * waitStep)
    }

    static func waitLabel(_ position: Double) -> String {
        let stepped = waitPosition(position)
        if stepped == 0 { return "不等待" }
        return stepped.rounded() == stepped ? "\(Int(stepped)) 秒" : String(format: "%.1f 秒", stepped)
    }
}
