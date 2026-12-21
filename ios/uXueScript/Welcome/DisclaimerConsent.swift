import Foundation

/// Build 25: the forced read of 《免责声明与隐私政策》. One persisted value, `disclaimerSeen` = 0 / 1
/// (UserDefaults, device only; missing = 0, also for upgrades from builds ≤ 24). 0 → after the
/// launch 「欢迎回来」 intro the disclaimer covers the app until the user taps 「我已阅读并同意」,
/// which stays disabled for `countdown` seconds and cannot be skipped; then 1 → never forced again
/// (still readable in 关于 › 免责声明, no countdown). 恢复出厂设置 sets it back to 0; deleting the app
/// clears it too. Pure logic, unit-tested; `DisclaimerGate` (WelcomeStores.swift) wraps it.
enum DisclaimerConsent {
    static let key = "disclaimerSeen"
    static let countdown = 3
    static let agreeTitle = "我已阅读并同意"

    /// 1 = agreed; anything else (0, missing, garbage) = must read.
    static func needsForcedRead(_ stored: Int?) -> Bool { stored != 1 }

    /// Button title while counting down: 「我已阅读并同意（3）」 … then plain.
    static func buttonTitle(remaining: Int) -> String {
        remaining > 0 ? "\(agreeTitle)（\(remaining)）" : agreeTitle
    }

    static func canAgree(remaining: Int) -> Bool { remaining <= 0 }

    /// Seconds left after `elapsed` seconds on screen (time-based, never negative, never above the start).
    static func remaining(elapsed: TimeInterval) -> Int {
        guard elapsed.isFinite, elapsed > 0 else { return countdown }
        return max(0, countdown - Int(elapsed.rounded(.down)))
    }

    static func read(_ defaults: UserDefaults = .standard) -> Int? {
        defaults.object(forKey: key) == nil ? nil : defaults.integer(forKey: key)
    }

    static func markSeen(_ defaults: UserDefaults = .standard) { defaults.set(1, forKey: key) }

    static func reset(_ defaults: UserDefaults = .standard) { defaults.set(0, forKey: key) }
}
