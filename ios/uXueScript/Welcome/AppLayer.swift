import Foundation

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

    mutating func enterWorkspace() {
        layer = .workspace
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
