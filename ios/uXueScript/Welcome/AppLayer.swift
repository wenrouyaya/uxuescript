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

    /// Cold launch: welcome, unless a run was restored or the launch welcome page is switched off
    /// (then straight to the workspace). 1.3 Beta (45): the 「欢迎回来」 intro is only counted when
    /// the welcome page is on and its own intro switch is on.
    mutating func launch(running: Bool, showWelcomePage: Bool = true, showWelcomeIntro: Bool = true) {
        guard !running, showWelcomePage else {
            layer = .workspace
            return
        }
        layer = .welcome
        welcomeEntries += 1
        if showWelcomeIntro { introEntries += 1 }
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
    /// 1.2 Beta (30): `threshold` = 「回到前台时显示欢迎」 (nil = 不显示; default 3 分钟 as before).
    mutating func didBecomeActive(at date: Date, running: Bool, threshold: TimeInterval? = LayerState.welcomeAfterBackground,
                                 showIntro: Bool = true) {
        defer { backgroundedAt = nil }
        guard let threshold, let since = backgroundedAt, !running, layer == .workspace,
              date.timeIntervalSince(since) >= threshold else { return }
        showWelcome()
        if showIntro { introEntries += 1 }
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
    /// 1.7 Beta 3: the welcome hands off immediately, so the entrance overlaps the layer fade
    /// instead of waiting for it (was 0.08 s).
    static let afterWelcome: TimeInterval = 0
    static let cardOffset: CGFloat = 14
    static let cardScale: CGFloat = 0.985
    static let rowOffset: CGFloat = 6
    /// Build 21: text outside the glass cards (headers, footers, page titles) sharpens from this blur
    /// (the welcome's float-in style); glass cards themselves never blur (offscreen rendering).
    static let textBlur: CGFloat = 6

    static func cardDelay(section: Int) -> TimeInterval {
        min(Double(max(0, section)) * cardStep, maxDelay)
    }

    static func rowDelay(section: Int, row: Int) -> TimeInterval {
        min(Double(max(0, section)) * cardStep + rowLead + Double(max(0, row)) * rowStep, maxDelay)
    }

    /// Upper bound of the whole entrance from a tab switch (last element starts at `maxDelay`).
    static var total: TimeInterval { maxDelay + duration }
}

/// 1.2 (35, user 12:44: 「有些动画太快、不协调」) 「舒缓动画节奏」: one calmer timing scale for every native
/// animation (page entrances, row / text blur reveals, lively text, count-up, tab blur, icon clips,
/// press / hint springs). Nothing user-visible finishes in under `floor`; the quickest ones are slowed
/// 1.3–1.5×; every stagger (cards, rows, icons) is stretched by the same `staggerScale`, so the rhythm
/// is the same on every page. 「动画速度」 (快 / 标准 / 柔和) multiplies on top; Reduce Motion / 「全部动画」
/// off still means no animation. Off (`calm: false`) = the 1.2 (34) timing. ConfirmCard / PromptLayer
/// keep their own timing (PromptTransition.swift does not use this).
enum MotionTiming {
    /// Shortest user-visible animation at 标准.
    static let floor: TimeInterval = 0.35
    /// One stretch for every stagger step.
    static let staggerScale: Double = 1.4
    /// Delay between two icons that come into view together (was 70 ms).
    static let iconStep: TimeInterval = 0.07

    /// Calmer duration of a base (1.2 (34)) duration: ≤ 0.3 s → ×1.45, ≤ 0.6 s → ×1.3, ≤ 1 s → ×1.15,
    /// longer unchanged; never below `floor`.
    static func calm(_ base: TimeInterval) -> TimeInterval {
        guard base > 0 else { return base }
        let factor: Double
        switch base {
        case ...0.3: factor = 1.45
        case ...0.6: factor = 1.3
        case ...1.0: factor = 1.15
        default: factor = 1
        }
        return max(floor, base * factor)
    }

    /// A duration as played: calm scale (when on) × 「动画速度」.
    static func duration(_ base: TimeInterval, calm on: Bool, speed: Double) -> TimeInterval {
        (on ? calm(base) : base) * speed
    }

    /// A stagger delay as played.
    static func stagger(_ base: TimeInterval, calm on: Bool, speed: Double) -> TimeInterval {
        (on ? base * staggerScale : base) * speed
    }

    /// Icon clips: the extra pace on top of IconMotion.pace (icon clips are ≥ 0.75 s, so only the
    /// stagger and a gentle 1.15× apply).
    static func iconPace(calm on: Bool) -> Double { on ? 1.15 : 1 }
}

/// 1.4.1 (51): the top-bar buttons play their bounce before the action (navigation / alert /
/// share sheet) covers the bar. The lead follows 「舒缓动画节奏」 and 「动画速度」; the view passes
/// 0 when 「封面图标动效」 or Reduce Motion is off, so taps stay immediate there.
enum UXSTopTiming {
    static let maxLead: TimeInterval = 0.36
    static let tapLead: TimeInterval = 0.20
    static let destructiveLead: TimeInterval = 0.28

    static func actionLead(isDestructive: Bool, calm: Bool, speed: Double) -> TimeInterval {
        let base = isDestructive ? destructiveLead : tapLead
        let scaled = base * MotionTiming.duration(1, calm: false, speed: max(0, speed)) * MotionTiming.iconPace(calm: calm)
        return min(maxLead, max(0, scaled))
    }
}

/// 1.7 Beta 5: 「欢迎页收拢速度」 (设置 → 欢迎区与外观) — how far a vertical drag travels before the
/// welcome page condenses into the blurred orb. The three levels differ clearly: the drag distance
/// is a fraction of the page height, applied symmetrically to upward and downward swipes.
enum WelcomeOrbSpeed: String, Codable, CaseIterable, Identifiable {
    case fast, standard, slow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: return "更快"
        case .standard: return "标准"
        case .slow: return "更慢"
        }
    }

    /// Drag distance (fraction of page height) at which the page is fully condensed into the orb.
    var fullDistanceFraction: CGFloat {
        switch self {
        case .fast: return 0.28
        case .standard: return 0.46
        case .slow: return 0.64
        }
    }

    /// Progress where the orb starts to appear during the drag.
    var orbStart: Double {
        switch self {
        case .fast: return 0.22
        case .standard: return 0.28
        case .slow: return 0.34
        }
    }

    /// Progress where the orb is fully opaque during the drag.
    var orbFull: Double {
        switch self {
        case .fast: return 0.44
        case .standard: return 0.58
        case .slow: return 0.70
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
    /// Welcome → workspace: fast ease-out fade of the welcome (1.7 Beta 3: 0.22 s).
    static let toWorkspace: TimeInterval = 0.22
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

// MARK: Entry collapse math

/// Pure numbers of the swipe-to-enter gesture and the island collapse (unit-tested).
enum WelcomeEntry {
    /// A drag beyond this distance (up or down) commits on release.
    static let swipeThreshold: CGFloat = 84
    /// A quick flick commits even when the finger stopped short.
    static let predictedThreshold: CGFloat = 220
    /// How much of the finger's vertical travel the page follows during the drag.
    static let dragFollow: CGFloat = 0.82
    /// The furthest progress a finger drag previews; the release takes it the rest of the way.
    /// 1.7 Beta 4: the drag itself condenses the page into a blurred orb that follows the finger.
    static let maxDragProgress: CGFloat = 0.72
    /// At progress 1 the page has shrunk to roughly a Dynamic Island sized capsule.
    static let horizontalCollapse: CGFloat = 0.86
    static let verticalCollapse: CGFloat = 0.955
    /// Base collapse duration (标准, 舒缓 off); `calm` / speed scale it.
    static let collapseDurationBase: TimeInterval = 0.26
    static let springResponseBase: TimeInterval = 0.3
    /// Progressive blur as the page recedes into the island (0 → `maxBlur`).
    static let maxBlur: Double = 18
    /// The soft orb forms during the drag, follows the finger, then melts into the island.
    /// These are the 标准 defaults; the view passes the user's `WelcomeOrbSpeed`.
    static let orbStart: Double = WelcomeOrbSpeed.standard.orbStart
    static let orbFull: Double = WelcomeOrbSpeed.standard.orbFull
    static let orbMeltStart: Double = 0.78

    static func shouldEnter(translation: CGFloat, predicted: CGFloat) -> Bool {
        abs(translation) >= swipeThreshold || abs(predicted) >= predictedThreshold
    }

    /// Preview progress from finger distance: responds early, so the blur and the orb start moving
    /// while the finger is still down; both swipe directions use the same distance.
    static func dragProgress(distance: CGFloat, fullDistance: CGFloat = 351) -> CGFloat {
        let d = max(0, distance)
        let full = max(1, fullDistance)
        let normalized = min(1, d / full)
        return maxDragProgress * CGFloat(pow(Double(normalized), 1.05))
    }

    /// Signed, real-time page/orb offset: up drags give a negative offset, down drags positive.
    static func dragOffset(translation: CGFloat) -> CGFloat {
        translation * dragFollow
    }

    /// Page collapse (0…1) from entry progress: at the drag preview cap the page has already
    /// condensed into the blurred orb, so the finger is visibly shaping a ball, not a page.
    static func collapseProgress(_ progress: CGFloat) -> CGFloat {
        let p = min(1, max(0, progress / maxDragProgress))
        return p
    }

    /// The drifting background gives way to the shared background underneath only once the page
    /// has mostly shrunk, so the workspace does not show through during the open part of the drag.
    static func backgroundFade(progress: CGFloat) -> Double {
        let p = min(1, max(0, Double(progress)))
        let start = 0.46, end = 0.88
        if p <= start { return 0 }
        if p >= end { return 1 }
        let t = (p - start) / (end - start)
        return t * t * (3 - 2 * t)
    }

    /// Page content stays visible until it is close to the island, then fades into the capsule.
    static func fade(progress: CGFloat) -> Double {
        let p = min(1, max(0, Double(progress)))
        if p <= 0.58 { return 0 }
        return min(1, (p - 0.58) / 0.36)
    }

    /// Blur grows with the collapse: the page softens as it shrinks toward the island.
    static func blur(progress: CGFloat) -> Double {
        let p = min(1, max(0, Double(progress)))
        return maxBlur * pow(p, 1.05)
    }

    /// The blurred orb fades in as the page gathers at the island, then melts away at the end.
    static func orbOpacity(progress: Double, speed: WelcomeOrbSpeed = .standard) -> Double {
        let p = min(1, max(0, progress))
        let start = speed.orbStart, full = speed.orbFull
        if p <= start { return 0 }
        if p < full { return (p - start) / (full - start) }
        if p <= orbMeltStart { return 1 }
        return max(0, 1 - (p - orbMeltStart) / (1 - orbMeltStart))
    }

    /// The orb stays round while gathering, then narrows quickly as it merges into the capsule.
    static func orbScale(progress: Double, speed: WelcomeOrbSpeed = .standard) -> Double {
        let p = min(1, max(0, progress))
        let start = speed.orbStart
        if p <= start { return 1 }
        if p <= orbMeltStart {
            let t = (p - start) / (orbMeltStart - start)
            return 1 - 0.12 * t
        }
        let t = (p - orbMeltStart) / (1 - orbMeltStart)
        return 0.88 - 0.46 * t
    }

    /// Soft edge while the orb forms, then extra blur in the final melt into the island.
    static func orbBlur(progress: Double, speed: WelcomeOrbSpeed = .standard) -> Double {
        let p = min(1, max(0, progress))
        guard p > speed.orbStart else { return 0 }
        let melt = p <= orbMeltStart ? 0 : (p - orbMeltStart) / (1 - orbMeltStart)
        return 2.5 + 8 * melt
    }

    static func collapseDuration(calm: Bool, speed: Double) -> TimeInterval {
        let base = collapseDurationBase * (calm ? 1.12 : 1) * speed
        return min(0.5, max(0.18, base))
    }

    static func springResponse(calm: Bool, speed: Double) -> TimeInterval {
        let base = springResponseBase * (calm ? 1.1 : 1) * speed
        return min(0.6, max(0.2, base))
    }
}
