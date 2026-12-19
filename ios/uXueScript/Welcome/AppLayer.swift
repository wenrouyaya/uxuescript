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

    /// Cold launch: welcome, unless a run was restored (then straight to the workspace).
    mutating func launch(running: Bool) {
        layer = running ? .workspace : .welcome
        if layer == .welcome { welcomeEntries += 1 }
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
    }
}
