import Foundation

/// Where an account's course run was last seen (welcome card 「上次停在」). Built only from the
/// app's own state (course status events, chapter tracker) — never from extra 学习通 requests.
struct LastPosition: Codable, Equatable {
    var course: String
    var chapter: String
    var completed: Int
    var total: Int
    var updatedAt: Date
}

/// Per-account statistics of one local calendar day: study time (seconds the account was 运行中),
/// chapters completed and questions answered automatically. Reset at local midnight; the last
/// position is kept across days.
struct AccountDailyStats: Codable, Equatable {
    /// Local day key "yyyy-MM-dd" these counters belong to.
    var day: String
    var studySeconds: Double = 0
    var chapters: Int = 0
    var questions: Int = 0
    var last: LastPosition?

    init(day: String) { self.day = day }

    /// Gaps longer than this between two samples are not counted (app or page was suspended).
    static let maxSampleGap: TimeInterval = 60

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Counters as of `now`: zeros (last position kept) once the stored day has passed.
    func current(at now: Date, calendar: Calendar = .current) -> AccountDailyStats {
        let today = Self.dayKey(now, calendar: calendar)
        if today == day { return self }
        var fresh = AccountDailyStats(day: today)
        fresh.last = last
        return fresh
    }

    mutating func roll(to now: Date, calendar: Calendar = .current) {
        self = current(at: now, calendar: calendar)
    }

    /// Adds the running time between two samples. A gap longer than `maxSampleGap` counts as
    /// `maxSampleGap`; an interval that crosses midnight only counts its part after midnight.
    mutating func addStudy(from start: Date, to end: Date, calendar: Calendar = .current) {
        guard end > start else { return }
        roll(to: end, calendar: calendar)
        var from = max(start, end.addingTimeInterval(-Self.maxSampleGap))
        let midnight = calendar.startOfDay(for: end)
        if from < midnight { from = midnight }
        let seconds = end.timeIntervalSince(from)
        if seconds > 0 { studySeconds += seconds }
    }

    mutating func addChapters(_ count: Int, at now: Date, calendar: Calendar = .current) {
        guard count > 0 else { return }
        roll(to: now, calendar: calendar)
        chapters += count
    }

    mutating func addQuestions(_ count: Int, at now: Date, calendar: Calendar = .current) {
        guard count > 0 else { return }
        roll(to: now, calendar: calendar)
        questions += count
    }

    /// "1时42分" / "42分" / "0分".
    static func durationText(_ seconds: Double) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes >= 60 { return String(format: "%d时%02d分", minutes / 60, minutes % 60) }
        return "\(minutes)分"
    }

    /// Chapters newly finished between two tracker readings of the same course run: only an
    /// increase within the same chapter list (same total) counts.
    static func chapterDelta(oldCompleted: Int, oldTotal: Int, newCompleted: Int, newTotal: Int) -> Int {
        guard oldTotal > 0, oldTotal == newTotal, newCompleted > oldCompleted else { return 0 }
        return newCompleted - oldCompleted
    }
}
