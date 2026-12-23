import Foundation

/// 1.2 (35) 「混音播放（实验）」 (default off): pure rules, unit-tested (Tests/LiveRunStateTests).
/// With the switch off nothing here ever asks for an action, so the app behaves exactly as 1.2 (34).
enum MixPlaybackPolicy {
    /// Active only while the switch is on AND a task runs.
    static func active(enabled: Bool, running: Bool) -> Bool { enabled && running }

    /// What the controller does when its active state changes.
    enum Transition: Equatable {
        /// Nothing (off stays off, on stays on).
        case none
        /// Start observing, assert the mix category, hide Now Playing / remote commands.
        case activate
        /// Stop observing, give the remote commands back (the session itself is left to KeepAlive).
        case deactivate
    }

    static func transition(wasActive: Bool, nowActive: Bool) -> Transition {
        switch (wasActive, nowActive) {
        case (false, true): return .activate
        case (true, false): return .deactivate
        default: return .none
        }
    }

    /// The category the session must be in while active (raw AVAudioSession names, so this file stays
    /// Foundation-only).
    static let category = "AVAudioSessionCategoryPlayback"

    /// Whether the session drifted (WebKit set its own category / dropped `.mixWithOthers` when the video
    /// started) and must be re-asserted.
    static func needsReassert(active: Bool, category current: String, mixesWithOthers: Bool) -> Bool {
        active && (current != category || !mixesWithOthers)
    }

    /// Re-asserting changes the category, which posts another notification: at most `maxInWindow`
    /// re-asserts per `window` seconds, ≥ `minGap` apart (never a tight loop).
    static let minGap: TimeInterval = 1
    static let maxInWindow = 5
    static let window: TimeInterval = 10
    /// Periodic check while active (Now Playing info re-cleared, session re-checked).
    static let checkInterval: TimeInterval = 10

    struct Limiter: Equatable {
        var stamps: [Date] = []

        mutating func allow(at now: Date) -> Bool {
            stamps = stamps.filter { now.timeIntervalSince($0) < MixPlaybackPolicy.window }
            if let last = stamps.last, now.timeIntervalSince(last) < MixPlaybackPolicy.minGap { return false }
            guard stamps.count < MixPlaybackPolicy.maxInWindow else { return false }
            stamps.append(now)
            return true
        }
    }
}
