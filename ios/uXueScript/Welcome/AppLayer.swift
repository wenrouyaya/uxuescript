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

/// Layer cross-fade durations (unit-tested).
enum LayerTiming {
    /// Welcome → workspace: fast ease-out fade of the welcome.
    static let toWorkspace: TimeInterval = 0.26
    /// Workspace → welcome.
    static let toWelcome: TimeInterval = 0.32
    /// A page left for the welcome area is reset once the welcome covers it.
    static let hideUnderWelcome: TimeInterval = toWelcome + 0.05
}

/// Launch pre-warm of the non-web pages (unit-tested): only after the 「欢迎回来」 intro and the
/// welcome's own entrance have finished, one tab per step, so nothing competes with an animation.
enum PrewarmTiming {
    /// After the intro has finished: the welcome's items float in and the 「今天」 numbers roll
    /// (≈ 0.9 s), then the pre-warm starts.
    static let afterIntro: TimeInterval = 1.1
    /// Between two tab selections (each builds / lays out one page on the main thread).
    static let step: TimeInterval = 0.15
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
