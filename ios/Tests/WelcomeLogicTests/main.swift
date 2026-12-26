import Foundation

// Plain executable test (CI: swiftc Greetings.swift DailyStats.swift AppLayer.swift main.swift).

var failures = 0
var checks = 0
func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("FAIL (line \(line)): \(message)")
    }
}

/// Build 22: WelcomeConfig's backgroundFlow decoding rule (Config.swift is not part of this target).
struct WelcomeConfigProbe: Decodable {
    var backgroundFlow = true
    enum CodingKeys: String, CodingKey { case backgroundFlow }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        backgroundFlow = (try? c.decodeIfPresent(Bool.self, forKey: .backgroundFlow)) ?? true
    }
}

func rgbHex(_ c: SIMD3<Double>) -> UInt32 {
    func ch(_ v: Double) -> UInt32 { UInt32(min(max((v * 255).rounded(), 0), 255)) }
    return ch(c.x) << 16 | ch(c.y) << 8 | ch(c.z)
}

func rgbDistance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
    let d = a - b
    return (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
}

/// Deterministic generator (SplitMix64).
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}


var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0, _ s: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
}

// MARK: Greetings

do {
    // Slot boundaries: start inclusive, end exclusive.
    let expected: [(Int, GreetingSlot)] = [
        (0, .lateNight), (4, .lateNight), (5, .morning), (8, .morning), (9, .forenoon), (10, .forenoon),
        (11, .noon), (12, .noon), (13, .afternoon), (16, .afternoon), (17, .evening), (18, .evening),
        (19, .night), (22, .night), (23, .midnight), (24, .lateNight), (-1, .midnight),
    ]
    for (hour, slot) in expected {
        expect(GreetingSlot.slot(hour: hour) == slot, "hour \(hour) → \(slot), got \(GreetingSlot.slot(hour: hour))")
    }
    for slot in GreetingSlot.allCases {
        expect(slot.lines.count >= 3, "\(slot) keeps some of the user's own lines (\(slot.lines.count))")
        expect(Set(slot.lines).count == slot.lines.count, "\(slot) lines unique")
    }
    expect(GreetingSlot.morning.lines.first == "早上好呀 ☀️", "first morning line")
    expect(GreetingSlot.midnight.lines.last == "晚安，做个好梦 🌟", "last midnight line (+ emoji, build 19)")
    expect(GreetingSlot.lateNight.lines.contains("夜猫子出没 🌙"), "emoji line kept (1.2 Beta (28): no 「你」)")
}

do {
    // Rules for every line (build 19 + 1.2 Beta (28)): ≤ 14 characters besides emoji, ≥ 1 emoji, no
    // study / exam wording, no 「你」 (lines need no pronoun).
    func isEmoji(_ c: Character) -> Bool {
        guard let first = c.unicodeScalars.first else { return false }
        return first.properties.isEmoji && first.value > 0x2000
    }
    func visibleCount(_ line: String) -> Int { line.filter { !isEmoji($0) && $0 != " " }.count }
    // Build 19: greetings are never about studying (the user finds it stressful).
    let banned = ["期末", "考试", "考研", "四六级", "DDL", "作业", "上课", "下课", "早八", "图书馆", "刷", "学习", "学",
                  "课", "进度", "复习", "挂", "放学", "自习", "笔记", "听讲", "考", "作弊", "脚本", "外挂", "代学",
                  "秒过", "论文", "老师", "成绩", "绩点", "专注", "效率", "study", "exam", "Study", "Exam", "你", "正式版"]
    var allLines = GreetingSlot.allCases.flatMap { $0.lines }
    allLines += GreetingExtras.all
    for line in allLines {
        expect(visibleCount(line) <= 14, "≤ 14 characters: \(line) (\(visibleCount(line)))")
        let t = GreetingPicker.twoLines(line, nickname: "")
        expect(visibleCount(t.first) <= 14 && visibleCount(t.second ?? "") <= 14, "each shown line fits: \(line)")
        // Build 19: at least one emoji, anywhere in the line (start, middle or end).
        expect(line.contains(where: isEmoji), "has an emoji: \(line)")
        expect(visibleCount(line) >= 3, "has text besides the emoji: \(line)")
        expect(!banned.contains { line.contains($0) }, "no study wording: \(line)")
    }
    // No line twice, across every pool (user's own + extras + weekend / weekday + quiet / busy).
    var counts: [String: Int] = [:]
    for line in allLines { counts[line, default: 0] += 1 }
    let repeated = counts.filter { $0.value > 1 }.map(\.key)
    expect(repeated.isEmpty, "no duplicate greeting lines across pools: \(repeated)")
    // At least double the build-18 pools: 18 per slot → ≥ 36; weekend / weekday 2 → ≥ 4; quiet / busy 1 → ≥ 2.
    for slot in GreetingSlot.allCases {
        let total = slot.lines.count + (GreetingExtras.slot[slot]?.count ?? 0)
        expect(total >= 36, "\(slot): ≥ 36 lines (\(total))")
        expect((GreetingExtras.weekend[slot]?.count ?? 0) >= 4 && (GreetingExtras.weekday[slot]?.count ?? 0) >= 4, "\(slot): ≥ 4 weekday + weekend lines")
        expect((GreetingExtras.progress[slot]?.count ?? 0) >= 2 && (GreetingExtras.noProgress[slot]?.count ?? 0) >= 2, "\(slot): ≥ 2 quiet / busy lines")
    }
    expect(allLines.count >= 380, "pools doubled (\(allLines.count))")

    // 1.2 Beta (28): ≥ 20 own lines per slot (user's + extra slot lines), a shared any-time pool of
    // ≥ 30, and every slot's pool ≥ 60 lines.
    for slot in GreetingSlot.allCases {
        let own = slot.lines.count + (GreetingExtras.slot[slot]?.count ?? 0)
        expect(own >= 44, "\(slot): ≥ 44 slot lines after the b28 expansion (\(own))")
        let pool = GreetingContext(date: date(2026, 12, 21, [2, 6, 10, 12, 15, 18, 21, 23][GreetingSlot.allCases.firstIndex(of: slot)!]),
                                   progress: .nothing, calendar: calendar).pool
        expect(pool.count >= 60, "\(slot): pool ≥ 60 (\(pool.count))")
        expect(Set(pool).count == pool.count, "\(slot): pool has no duplicates")
    }
    expect(GreetingExtras.anytime.count >= 30, "any-time pool (\(GreetingExtras.anytime.count))")
    expect(!GreetingPicker.fallback.contains("你"), "fallback wording")

    let sat = date(2026, 12, 19, 14, 10)   // Saturday afternoon, December
    let monJune = date(2026, 6, 15, 8, 0)  // Monday morning, June
    let c1 = GreetingContext(date: sat, progress: .studied, calendar: calendar)
    expect(c1.slot == .afternoon && c1.weekend && c1.dayKey == "2026-12-19", "context fields \(c1)")
    let c2 = GreetingContext(date: monJune, progress: .nothing, calendar: calendar)
    expect(c2.slot == .morning && !c2.weekend, "weekday")
    expect(c1.pool.contains(GreetingExtras.weekend[.afternoon]![0]) && !c1.pool.contains(GreetingExtras.weekday[.afternoon]![0]), "weekend pool")
    expect(c1.pool.contains(GreetingExtras.progress[.afternoon]![0]) && !c1.pool.contains(GreetingExtras.noProgress[.afternoon]![0]), "progress pool")
    expect(c2.pool.contains(GreetingExtras.noProgress[.morning]![0]) && !c2.pool.contains(GreetingExtras.progress[.morning]![0]), "quiet-day pool")
    expect(c2.pool.contains(GreetingExtras.weekday[.morning]![0]), "weekday pool")
    expect(c1.pool.contains(GreetingExtras.anytime[0]) && c2.pool.contains(GreetingExtras.anytime.last!), "any-time lines in every pool")
    for slot in GreetingSlot.allCases {
        expect(slot.lines.allSatisfy { c1.slot != slot || c1.pool.contains($0) }, "user's own lines stay in the pool")
    }

    // 1.2 Beta (28): random per launch, never the previous line, none of the last 5.
    var history = GreetingHistory()
    var rng = SeededRNG(state: 2026_12_21)
    var previous: String?
    var shown: [String] = []
    for launch in 0..<2000 {
        let context = launch % 2 == 0 ? c1 : GreetingContext(date: sat.addingTimeInterval(600), progress: .studied, calendar: calendar)
        let recent = history.recent
        let line = GreetingPicker.pick(for: context, history: history, using: &rng)
        expect(context.pool.contains(line), "line from its pool")
        expect(line != previous, "no immediate repeat (launch \(launch))")
        expect(!recent.contains(line), "none of the last \(GreetingHistory.keep) (launch \(launch))")
        history.record(line)
        previous = line
        shown.append(line)
    }
    expect(Set(shown).count >= 50, "relaunches in one slot cover many lines (\(Set(shown).count))")
    expect(history.recent.count == GreetingHistory.keep && history.recent.last == previous, "history keeps the newest \(GreetingHistory.keep)")
    // Same slot, relaunch right after: different line (the user's report).
    var h2 = GreetingHistory()
    for seed in 0..<300 {
        var r = SeededRNG(state: UInt64(seed))
        let first = GreetingPicker.pick(for: c2, history: h2, using: &r)
        h2.record(first)
        let second = GreetingPicker.pick(for: c2, history: h2, using: &r)
        expect(first != second, "relaunch in the same slot changes the line (seed \(seed))")
        h2.record(second)
    }
    // Tiny pools: never the last line while another exists; a one-line pool still answers.
    var small = GreetingHistory()
    for _ in 0..<200 {
        let line = GreetingPicker.pick(from: ["早安 ☀️", "午安 🍱", "晚安 🌙"], history: small, using: &rng)
        expect(line != small.recent.last, "3-line pool: no immediate repeat")
        small.record(line)
    }
    expect(GreetingPicker.pick(from: ["早安 ☀️"], history: GreetingHistory(recent: ["早安 ☀️"]), using: &rng) == "早安 ☀️", "one-line pool")
    expect(GreetingPicker.pick(from: [], history: GreetingHistory(), using: &rng) == GreetingPicker.fallback, "empty pool → fallback")
    // record: no duplicates, newest last, capped.
    var h3 = GreetingHistory()
    for line in ["a", "b", "a", "c", "d", "e", "f"] { h3.record(line) }
    expect(h3.recent == ["b", "a", "c", "d", "e", "f"].suffix(5).map { $0 }, "record order/cap \(h3.recent)")
    // Persistence round trip (own suite, not the app's defaults).
    if let defaults = UserDefaults(suiteName: "uxs-greeting-test-\(UInt32.random(in: 0...UInt32.max))") {
        expect(GreetingHistory.load(from: defaults).recent.isEmpty, "empty history at first launch")
        h3.save(to: defaults)
        expect(GreetingHistory.load(from: defaults) == h3, "history persists across launches")
        defaults.set(["1", "2", "3", "4", "5", "6", "7"], forKey: GreetingHistory.defaultsKey)
        expect(GreetingHistory.load(from: defaults).recent == ["3", "4", "5", "6", "7"], "load keeps the newest 5")
    }
    expect(GreetingPicker.compose("早上好呀 ☀️", nickname: "") == "早上好呀 ☀️", "blank nickname")
    expect(GreetingPicker.compose("早上好呀 ☀️", nickname: "  小明 ") == "小明，早上好呀 ☀️", "nickname prefix")
}

// MARK: Daily stats

do {
    let day1 = date(2026, 12, 19, 22, 0)
    var s = AccountDailyStats(day: AccountDailyStats.dayKey(day1, calendar: calendar))
    expect(s.day == "2026-12-19", "day key \(s.day)")
    s.addStudy(from: day1, to: day1.addingTimeInterval(15), calendar: calendar)
    expect(s.studySeconds == 15, "15 s study")
    s.addStudy(from: day1, to: day1.addingTimeInterval(600), calendar: calendar)
    expect(s.studySeconds == 15 + AccountDailyStats.maxSampleGap, "gap capped at 60 s: \(s.studySeconds)")
    s.addStudy(from: day1.addingTimeInterval(10), to: day1, calendar: calendar)
    expect(s.studySeconds == 75, "backwards interval ignored")
    s.addChapters(2, at: day1, calendar: calendar)
    s.addChapters(0, at: day1, calendar: calendar)
    s.addChapters(-3, at: day1, calendar: calendar)
    s.addQuestions(23, at: day1, calendar: calendar)
    expect(s.chapters == 2 && s.questions == 23, "counters")
    s.last = LastPosition(course: "机械制图", chapter: "1.4 投影基础", completed: 5, total: 12, updatedAt: day1)

    // Same day later: unchanged.
    let late = date(2026, 12, 19, 23, 59, 59)
    expect(s.current(at: late, calendar: calendar) == s, "same day keeps counters")

    // Midnight: counters reset, last position kept.
    let midnight = date(2026, 12, 20, 0, 0, 0)
    let next = s.current(at: midnight, calendar: calendar)
    expect(next.day == "2026-12-20", "rolled day")
    expect(next.studySeconds == 0 && next.chapters == 0 && next.questions == 0, "reset at midnight")
    expect(next.last == s.last, "last position survives midnight")

    // A sample across midnight counts only the part after midnight, on the new day.
    var t = s
    t.addStudy(from: date(2026, 12, 19, 23, 59, 40), to: date(2026, 12, 20, 0, 0, 10), calendar: calendar)
    expect(t.day == "2026-12-20" && t.studySeconds == 10, "across midnight: \(t.day) \(t.studySeconds)")

    // Counting on a later day rolls first.
    var u = s
    u.addQuestions(4, at: date(2026, 12, 21, 9), calendar: calendar)
    expect(u.day == "2026-12-21" && u.questions == 4 && u.chapters == 0, "roll before adding")
}

do {
    expect(AccountDailyStats.durationText(0) == "0分", "0分")
    expect(AccountDailyStats.durationText(59) == "0分", "59 s")
    expect(AccountDailyStats.durationText(42 * 60 + 5) == "42分", "42分")
    expect(AccountDailyStats.durationText(102 * 60) == "1时42分", "1时42分: \(AccountDailyStats.durationText(102 * 60))")
    expect(AccountDailyStats.durationText(185 * 60) == "3时05分", "3时05分")
    expect(AccountDailyStats.chapterDelta(oldCompleted: 3, oldTotal: 12, newCompleted: 4, newTotal: 12) == 1, "delta +1")
    expect(AccountDailyStats.chapterDelta(oldCompleted: 0, oldTotal: 0, newCompleted: 5, newTotal: 12) == 0, "first reading is a baseline")
    expect(AccountDailyStats.chapterDelta(oldCompleted: 3, oldTotal: 12, newCompleted: 7, newTotal: 20) == 0, "other course list")
    expect(AccountDailyStats.chapterDelta(oldCompleted: 5, oldTotal: 12, newCompleted: 4, newTotal: 12) == 0, "never negative")

    // Codable round trip (persisted file).
    var s = AccountDailyStats(day: "2026-12-19")
    s.studySeconds = 61
    s.last = LastPosition(course: "PLC应用技术", chapter: "2.3 定时器指令", completed: 7, total: 16, updatedAt: Date(timeIntervalSince1970: 1000))
    let data = try! JSONEncoder().encode(["x": s])
    let back = try! JSONDecoder().decode([String: AccountDailyStats].self, from: data)
    expect(back["x"] == s, "codable round trip")
}

// MARK: Layer switch

do {
    var l = LayerState()
    l.launch(running: false)
    expect(l.layer == .welcome && l.welcomeEntries == 1, "cold launch idle → welcome")
    var offWelcome = LayerState()
    offWelcome.launch(running: false, showWelcomePage: false)
    expect(offWelcome.layer == .workspace && offWelcome.welcomeEntries == 0 && offWelcome.introEntries == 0,
           "launch welcome page off → straight to workspace, no intro")
    var quietWelcome = LayerState()
    quietWelcome.launch(running: false, showWelcomePage: true, showWelcomeIntro: false)
    expect(quietWelcome.layer == .welcome && quietWelcome.welcomeEntries == 1 && quietWelcome.introEntries == 0,
           "welcome page on, intro off → welcome page directly")
    l.enterWorkspace()
    expect(l.layer == .workspace, "enter workspace")
    l.showWelcome()
    expect(l.layer == .welcome && l.welcomeEntries == 2, "back to welcome (new greeting)")
    l.showWelcome()
    expect(l.welcomeEntries == 2, "already on welcome: no new entry")

    var r = LayerState()
    r.launch(running: true)
    expect(r.layer == .workspace && r.welcomeEntries == 0, "launch with restored run → workspace")

    let t0 = Date(timeIntervalSince1970: 1_000_000)
    // Running: never forced to welcome.
    var a = LayerState()
    a.launch(running: false)
    a.enterWorkspace()
    a.didEnterBackground(at: t0)
    a.didBecomeActive(at: t0.addingTimeInterval(3600), running: true)
    expect(a.layer == .workspace, "running → stays in workspace")
    // Idle, short app switch → stays.
    a.didEnterBackground(at: t0)
    a.didBecomeActive(at: t0.addingTimeInterval(LayerState.welcomeAfterBackground - 1), running: false)
    expect(a.layer == .workspace, "short background → stays")
    // Idle, long away → welcome.
    a.didEnterBackground(at: t0)
    a.didBecomeActive(at: t0.addingTimeInterval(LayerState.welcomeAfterBackground), running: false)
    expect(a.layer == .welcome, "idle and away long → welcome")
    // Inactive → active without background (control centre) changes nothing.
    a.enterWorkspace()
    a.didBecomeActive(at: t0.addingTimeInterval(99999), running: false)
    expect(a.layer == .workspace, "no background → stays")
    // Welcome stays welcome.
    var w = LayerState()
    w.launch(running: false)
    w.didEnterBackground(at: t0)
    w.didBecomeActive(at: t0.addingTimeInterval(9999), running: false)
    expect(w.layer == .welcome && w.welcomeEntries == 1, "welcome unchanged, no extra entry")
}

// MARK: Intro (欢迎回来) and staggered reveal timing

do {
    var l = LayerState()
    l.launch(running: false)
    expect(l.introEntries == 1, "cold launch to welcome plays the intro")
    l.enterWorkspace()
    l.showWelcome()
    expect(l.introEntries == 1, "house button → welcome without intro")
    var r = LayerState()
    r.launch(running: true)
    expect(r.introEntries == 0, "launch straight to workspace: no intro")
    var noIntro = LayerState()
    noIntro.launch(running: false, showWelcomePage: true, showWelcomeIntro: false)
    expect(noIntro.layer == .welcome && noIntro.introEntries == 0, "welcome page without the intro switch")
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    var a = LayerState()
    a.launch(running: false)
    a.enterWorkspace()
    a.didEnterBackground(at: t0)
    a.didBecomeActive(at: t0.addingTimeInterval(LayerState.welcomeAfterBackground), running: false)
    expect(a.layer == .welcome && a.introEntries == 2, "back after the background rule → intro")
    a.enterWorkspace()
    a.didEnterBackground(at: t0)
    a.didBecomeActive(at: t0.addingTimeInterval(10), running: false)
    expect(a.introEntries == 2, "short background: no intro")
    a.didEnterBackground(at: t0)
    a.didBecomeActive(at: t0.addingTimeInterval(9999), running: true)
    expect(a.layer == .workspace && a.introEntries == 2, "running: never welcome, never intro")
    a.didEnterBackground(at: t0)
    a.didBecomeActive(at: t0.addingTimeInterval(9999), running: false, showIntro: false)
    expect(a.layer == .welcome && a.introEntries == 2, "return welcome page with intro off: no extra intro")
    var w = LayerState()
    w.launch(running: false)
    w.didEnterBackground(at: t0)
    w.didBecomeActive(at: t0.addingTimeInterval(9999), running: false)
    expect(w.introEntries == 1, "already on welcome: no second intro")

    expect(RevealTiming.delay(index: 0) == 0, "first row has no delay")
    expect(abs(RevealTiming.delay(index: 3) - 0.12) < 1e-9, "40 ms per row")
    expect(RevealTiming.delay(index: 500) == RevealTiming.maxDelay, "delay capped")
    expect(RevealTiming.delay(index: -1) == 0, "negative index clamps")
    expect(RevealTiming.staggers(elapsed: 0.05), "rows of the first layout stagger")
    expect(!RevealTiming.staggers(elapsed: 1.0), "rows scrolled in later show at once")
    let full = IntroTiming.total(reduceMotion: false)
    expect(full >= 1.2 && full <= 1.8, "intro total within 1.2–1.8 s (\(full))")
    expect(IntroTiming.total(reduceMotion: true) <= 1.8, "reduced intro not longer")
    expect(IntroTiming.text(nickname: "") == "欢迎回来", "intro without name")
    expect(IntroTiming.text(nickname: "  小明 ") == "欢迎回来，小明", "intro with name")
}

// MARK: Build 10 — intro placement, blank-page verdict

do {
    // Safe area 59…(59+760): band 33–38 %.
    let top = 59.0, height = 760.0
    let low = top + height * 0.33, high = top + height * 0.38
    let fallback = IntroPlacement.restY(clockMidY: nil, safeTop: top, safeHeight: height)
    expect(abs(fallback - (top + height * IntroPlacement.fallback)) < 1e-9, "unmeasured clock → fallback")
    expect(fallback >= top + height * 0.30 && fallback <= high, "fallback in the 30–38 % band")
    expect(abs(IntroPlacement.restY(clockMidY: 190, safeTop: top, safeHeight: height) - low) < 1e-9, "clock above band → band top")
    expect(IntroPlacement.restY(clockMidY: 330, safeTop: top, safeHeight: height) == 330, "clock inside band → clock")
    expect(abs(IntroPlacement.restY(clockMidY: 600, safeTop: top, safeHeight: height) - high) < 1e-9, "clock below band → band bottom")
    expect(IntroPlacement.dissolveY(clockMidY: 190, restY: low, reduceMotion: false) == 190, "dissolves into the clock")
    expect(IntroPlacement.dissolveY(clockMidY: 190, restY: low, reduceMotion: true) == low, "Reduce Motion: fades in place")
    expect(IntroPlacement.dissolveY(clockMidY: nil, restY: low, reduceMotion: false) == low, "no clock: stays")

    var m = PageMetrics(url: "https://i.chaoxing.com/base", text: 120, images: 4, frames: 1, media: 0, readyState: "complete")
    expect(m.verdict == .ok, "normal page")
    m.uniformShare = 0.6
    expect(m.verdict == .ok, "varied screen")
    m.uniformShare = 1.0
    expect(m.verdict == .notPainted, "content but flat screen → not painted")
    expect(PageMetrics(url: nil).verdict == .emptyDocument, "no url → empty")
    expect(PageMetrics(url: "about:blank", text: 50).verdict == .emptyDocument, "about:blank → empty")
    expect(PageMetrics(url: "https://i.chaoxing.com/").verdict == .emptyDocument, "empty DOM → empty")
    expect(PageMetrics(url: "https://i.chaoxing.com/", frames: 1).verdict == .ok, "frames only (frameset) → ok")
    expect(PageMetrics(url: "https://i.chaoxing.com/", text: 10, scriptFailed: true).verdict == .emptyDocument, "script failed → empty")
    expect(PageMetrics(url: "https://i.chaoxing.com/", text: 10, lastLoadFailed: true).verdict == .emptyDocument, "failed load → empty")
    expect(PageMetrics(url: "https://passport2.chaoxing.com/login", text: 80, images: 2, uniformShare: 0.99).verdict == .ok, "login page with a little content → ok")
}

// MARK: Build 11 — workspace entrance timing, 进去看看 opens 进度

do {
    expect(PageRevealTiming.cardDelay(section: 0) == 0, "first card starts at once")
    expect(abs(PageRevealTiming.cardDelay(section: 2) - 0.10) < 1e-9, "cards cascade 50 ms apart")
    expect(PageRevealTiming.rowDelay(section: 0, row: 0) > PageRevealTiming.cardDelay(section: 0), "rows follow their card")
    expect(abs(PageRevealTiming.rowDelay(section: 0, row: 3) - (0.03 + 0.075)) < 1e-9, "rows 25 ms apart")
    expect(PageRevealTiming.rowDelay(section: 1, row: 0) > PageRevealTiming.cardDelay(section: 1), "second card's rows follow it")
    expect(PageRevealTiming.rowDelay(section: 9, row: 99) == PageRevealTiming.maxDelay, "row delay capped")
    expect(PageRevealTiming.cardDelay(section: 99) == PageRevealTiming.maxDelay, "card delay capped")
    expect(PageRevealTiming.rowDelay(section: -1, row: -5) == PageRevealTiming.rowLead, "negative indices clamp")
    expect(PageRevealTiming.total <= 0.5, "whole entrance ≤ 0.5 s (build 12)")
    expect(PageRevealTiming.total + PageRevealTiming.afterWelcome <= 0.6, "entrance from the welcome ≤ 0.6 s")
    expect(PageRevealTiming.afterWelcome < LayerTiming.toWorkspace, "cards start while the welcome finishes fading")
    expect(LayerTiming.toWorkspace <= 0.3, "welcome fades out fast (no clock ghost over 进度)")
    expect(LayerTiming.hideUnderWelcome > LayerTiming.toWelcome, "page reset only once the welcome covers it")
    // 「动画速度」 scaling (build 12).
    expect(AnimationSpeed.standard.scale == 1, "标准 = baseline")
    expect(abs(AnimationSpeed.fast.scale - 0.6) < 1e-9, "快 ≈ 0.6×")
    expect(abs(AnimationSpeed.gentle.scale - 1.4) < 1e-9, "柔和 ≈ 1.4×")
    expect(PageRevealTiming.total(speed: .standard) == PageRevealTiming.total, "标准 total unchanged")
    expect(PageRevealTiming.total(speed: .standard) <= 0.5, "标准 ≤ 0.5 s")
    expect(abs(PageRevealTiming.total(speed: .fast) - PageRevealTiming.total * 0.6) < 1e-9, "快 total scaled")
    expect(abs(PageRevealTiming.total(speed: .gentle) - PageRevealTiming.total * 1.4) < 1e-9, "柔和 total scaled")
    expect(PageRevealTiming.total(speed: .fast) < PageRevealTiming.total(speed: .standard)
           && PageRevealTiming.total(speed: .standard) < PageRevealTiming.total(speed: .gentle), "fast < standard < gentle")
    expect(abs(PageRevealTiming.rowDelay(section: 1, row: 2, speed: .gentle) - PageRevealTiming.rowDelay(section: 1, row: 2) * 1.4) < 1e-9, "row stagger scaled")
    expect(abs(PageRevealTiming.cardDelay(section: 2, speed: .fast) - PageRevealTiming.cardDelay(section: 2) * 0.6) < 1e-9, "card stagger scaled")
    expect(abs(PageRevealTiming.duration(speed: .fast) - PageRevealTiming.duration * 0.6) < 1e-9, "duration scaled")
    expect(abs(RevealTiming.delay(index: 3, speed: .gentle) - RevealTiming.delay(index: 3) * 1.4) < 1e-9, "welcome stagger scaled")
    expect(abs(RevealTiming.response(speed: .fast) - 0.42 * 0.6) < 1e-9, "welcome spring scaled")
    expect(IntroTiming.total(reduceMotion: false) == 1.5, "欢迎回来 intro timing unchanged")
    for speed in AnimationSpeed.allCases {
        let data = try! JSONEncoder().encode([speed])
        expect((try? JSONDecoder().decode([AnimationSpeed].self, from: data)) == [speed], "\(speed.title) round-trips")
    }
    expect((try? JSONDecoder().decode([AnimationSpeed].self, from: Data("[\"turbo\"]".utf8))) == nil, "unknown raw value fails (config falls back to 标准)")
    expect(AnimationSpeed.allCases.map(\.title) == ["快", "标准", "柔和"], "menu order 快 / 标准 / 柔和")

    // 「背景配色」: build 19 themes are tested in their own block below.
    expect(BackgroundPreset.allCases.first == .timeOfDay && BackgroundPreset.allCases.last == .custom, "theme order")
    expect(DayPeriod.of(hour: 5) == .morning && DayPeriod.of(hour: 11) == .afternoon && DayPeriod.of(hour: 17) == .night && DayPeriod.of(hour: 0) == .night, "day periods")
    var ordered = true
    for row in 0..<12 where PageRevealTiming.rowDelay(section: 0, row: row + 1) < PageRevealTiming.rowDelay(section: 0, row: row) {
        ordered = false
    }
    expect(ordered, "rows never start before the row above")

    var l = LayerState()
    l.launch(running: false)
    expect(l.enterWorkspace(), "进去看看 from the welcome area → opens 进度")
    expect(!l.enterWorkspace(), "already in the workspace → keeps the tab")
    l.showWelcome()
    expect(l.enterWorkspace(), "house → welcome → 回去看看 → opens 进度 again")
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    l.didEnterBackground(at: t0)
    l.didBecomeActive(at: t0.addingTimeInterval(10), running: false)
    expect(l.layer == .workspace, "short background: still in the workspace (tab kept)")
    var r = LayerState()
    r.launch(running: true)
    expect(r.layer == .workspace && !r.enterWorkspace(), "launch straight into the workspace (运行中) is not an entry from the welcome area")

    // Build 14: launch order (model once, then the web stage once, only with a window).
    var g = LaunchGate()
    expect(!g.attachStage(windowReady: false), "no window yet → stage not attached")
    expect(g.bootstrap(), "first bootstrap creates the model")
    expect(!g.bootstrap(), "second bootstrap does nothing (model created exactly once)")
    expect(!g.stageAttached, "bootstrap never attaches the web stage (no view-hierarchy work)")
    expect(!g.attachStage(windowReady: false), "bootstrapped but no window → wait")
    expect(g.attachStage(windowReady: true), "window ready → attach once")
    expect(!g.attachStage(windowReady: true), "second attach does nothing")
    expect(g.bootstrapped && g.stageAttached, "final state")
}

// MARK: Build 15 — welcome clock / date line / greeting lines / entrance

do {
    expect(WelcomeClock.dateLine(date(2026, 12, 19, 21, 16), calendar: calendar) == "周六 · 12月19日",
           "date line 周六 · 12月19日, got \(WelcomeClock.dateLine(date(2026, 12, 19, 21, 16), calendar: calendar))")
    expect(WelcomeClock.dateLine(date(2027, 1, 3, 8), calendar: calendar) == "周日 · 1月3日", "周日 · 1月3日 (no leading zeros)")
    expect(WelcomeClock.dateLine(date(2026, 3, 2, 0, 0), calendar: calendar) == "周一 · 3月2日", "周一 · 3月2日 at midnight")
    expect(WelcomeClock.dateLine(date(2026, 12, 19, 23, 59, 59), calendar: calendar) == "周六 · 12月19日", "still Saturday at 23:59:59")
    expect(WelcomeClock.clockText(date(2026, 12, 19, 21, 6), calendar: calendar) == "21:06", "clock 21:06")
    expect(WelcomeClock.clockText(date(2026, 12, 20, 0, 0), calendar: calendar) == "00:00", "clock 00:00")
    expect(WelcomeClock.clockText(date(2026, 12, 19, 9, 5), calendar: calendar) == "09:05", "clock 09:05 (leading zero)")

    var positions = Set<String>()
    for minute in 0..<(24 * 60) {
        let d = WelcomeClock.drift(date(2026, 12, 19, minute / 60, minute % 60), calendar: calendar)
        expect(abs(d.x) <= WelcomeClock.maxDrift && abs(d.y) <= WelcomeClock.maxDrift, "drift within ±3 pt at minute \(minute)")
        positions.insert("\(d.x),\(d.y)")
    }
    expect(positions.count > 4, "drift actually moves (\(positions.count) positions)")
    let a = WelcomeClock.drift(date(2026, 12, 19, 21, 16), calendar: calendar)
    let b = WelcomeClock.drift(date(2026, 12, 19, 21, 17), calendar: calendar)
    expect(a.x != b.x || a.y != b.y, "drift changes every minute")
    expect(abs(a.x - b.x) <= 3 && abs(a.y - b.y) <= 3, "drift steps are small")

    // Greeting on two lines: text unchanged, broken after the first 「，」; 称呼 on its own line.
    let g1 = GreetingPicker.twoLines("晚上好，早点睡哦 🌙", nickname: "")
    expect(g1.first == "晚上好，" && g1.second == "早点睡哦 🌙", "split after the first comma")
    let g2 = GreetingPicker.twoLines("夜猫子你好 🌙", nickname: "")
    expect(g2.first == "夜猫子你好 🌙" && g2.second == nil, "no comma → one line")
    let g3 = GreetingPicker.twoLines("早上好，记得吃早餐", nickname: "  小明 ")
    expect(g3.first == "小明，" && g3.second == "早上好，记得吃早餐", "称呼 → 「小明，」 then the whole line")
    let g4 = GreetingPicker.twoLines("晚上好，", nickname: "")
    expect(g4.first == "晚上好，" && g4.second == nil, "trailing comma → one line")
    for slot in GreetingSlot.allCases {
        for line in slot.lines + (GreetingExtras.slot[slot] ?? []) {
            let t = GreetingPicker.twoLines(line, nickname: "")
            expect(t.first + (t.second ?? "") == line, "two lines keep the text verbatim: \(line)")
            let n = GreetingPicker.twoLines(line, nickname: "阿柔")
            expect(n.first + (n.second ?? "") == GreetingPicker.compose(line, nickname: "阿柔"), "with 称呼 = compose: \(line)")
            expect(GreetingPicker.twoLines(line, nickname: "  ").first == t.first, "blank 称呼 → no name")
        }
    }

    // Entrance: clock first, then date, greeting, chip, card; scaled by 动画速度.
    expect(WelcomeEntrance.delay(order: 0, speed: .standard) == 0, "clock floats in first")
    for order in 0..<6 {
        expect(WelcomeEntrance.delay(order: order + 1, speed: .standard) > WelcomeEntrance.delay(order: order, speed: .standard),
               "item \(order + 1) after item \(order)")
    }
    expect(WelcomeEntrance.delay(order: 3, speed: .fast) < WelcomeEntrance.delay(order: 3, speed: .standard)
           && WelcomeEntrance.delay(order: 3, speed: .gentle) > WelcomeEntrance.delay(order: 3, speed: .standard), "speed scales delays")
    expect(WelcomeEntrance.duration(speed: .gentle) > WelcomeEntrance.duration(speed: .fast), "speed scales durations")
    expect(WelcomeEntrance.clockBlur >= 20 && WelcomeEntrance.layerBlur >= 10, "clock blurs in noticeably (≈24 pt, build 16)")
    expect(WelcomeEntrance.clockBlur > WelcomeEntrance.itemBlur, "clock blur stronger than the small items")
    expect(WelcomeEntrance.delay(order: 6, speed: .gentle) + WelcomeEntrance.duration(speed: .gentle) < 1.6, "whole entrance < 1.6 s even 柔和")
}

// Build 16: 设置 → 课程 sliders.
do {
    expect(CourseOptionStops.speeds.count == 4, "倍速 has exactly 4 stops")
    expect(CourseOptionStops.speed(at: 0) == nil, "stop 0 = 不调整")
    expect(CourseOptionStops.speed(at: 1) == 1.0 && CourseOptionStops.speed(at: 2) == 1.5 && CourseOptionStops.speed(at: 3) == 2.0,
           "stops 1.0 / 1.5 / 2.0")
    expect(CourseOptionStops.speedLabel(0) == "不调整" && CourseOptionStops.speedLabel(1) == "1.0×"
           && CourseOptionStops.speedLabel(2) == "1.5×" && CourseOptionStops.speedLabel(3) == "2.0×", "speed labels")
    expect(CourseOptionStops.speedIndex(nil) == 0, "nil → 不调整")
    expect(CourseOptionStops.speedIndex(1) == 1 && CourseOptionStops.speedIndex(1.5) == 2 && CourseOptionStops.speedIndex(2) == 3, "exact stops")
    for old in [2.01, 2.5, 3, 4, 16, 1000] {
        expect(CourseOptionStops.clampedSpeed(old) == 2.0, "saved \(old) clamps to 2.0")
    }
    expect(CourseOptionStops.clampedSpeed(0.5) == 1.0, "below 1.0 → 1.0")
    expect(CourseOptionStops.clampedSpeed(1.2) == 1.0 && CourseOptionStops.clampedSpeed(1.4) == 1.5
           && CourseOptionStops.clampedSpeed(1.8) == 2.0, "snap to nearest stop")
    expect(CourseOptionStops.speed(at: -1) == nil && CourseOptionStops.speed(at: 9) == 2.0, "index clamped")
    for index in 0...3 {
        let v = CourseOptionStops.speed(at: index)
        expect(v == nil || [1.0, 1.5, 2.0].contains(v!), "only allowed speeds are ever stored")
        expect(CourseOptionStops.speedIndex(v) == index, "round trip index \(index)")
    }

    expect(CourseOptionStops.waitMax == 10 && CourseOptionStops.waitStep == 0.5 && CourseOptionStops.waitDefault == 1, "wait 0–10 s, step 0.5, default 1")
    expect(CourseOptionStops.waitPosition(nil) == 0 && CourseOptionStops.wait(at: 0) == nil, "0 = 不等待 (nil)")
    expect(CourseOptionStops.waitPosition(1) == 1 && CourseOptionStops.wait(at: 1) == 1, "default 1 s")
    expect(CourseOptionStops.waitPosition(12) == 10 && CourseOptionStops.waitPosition(60) == 10, "> 10 → 10")
    expect(CourseOptionStops.clampedWait(12) == 10 && CourseOptionStops.clampedWait(3.3) == 3.3
           && CourseOptionStops.clampedWait(nil) == nil, "clampedWait caps only above 10")
    expect(CourseOptionStops.waitPosition(1.3) == 1.5 && CourseOptionStops.waitPosition(0.1) == 0.5, "snap to 0.5, positive stays on")
    expect(CourseOptionStops.wait(at: 2.74) == 2.5 && CourseOptionStops.wait(at: 10) == 10, "slider positions stored in 0.5 steps")
    expect(CourseOptionStops.waitLabel(0) == "不等待" && CourseOptionStops.waitLabel(1) == "1 秒"
           && CourseOptionStops.waitLabel(2.5) == "2.5 秒" && CourseOptionStops.waitLabel(10) == "10 秒", "wait labels")
    var p = 0.0
    while p <= 10 {
        let v = CourseOptionStops.wait(at: p)
        expect(v == nil || (v! > 0 && v! <= 10 && (v! * 2).rounded() == v! * 2), "wait \(p) stored in range")
        p += 0.5
    }
}

// Build 17: wheel pickers (倍速 / 等待时间) and the welcome → workspace timing.
do {
    expect(CourseOptionStops.waitMaxIndex == 20, "wait wheel has 21 rows (0…10 s by 0.5)")
    expect(CourseOptionStops.waitIndex(nil) == 0 && CourseOptionStops.wait(atIndex: 0) == nil, "row 0 = 不等待 (nil)")
    expect(CourseOptionStops.waitIndex(CourseOptionStops.waitDefault) == 2 && CourseOptionStops.wait(atIndex: 2) == 1, "default 1 s = row 2")
    expect(CourseOptionStops.waitIndex(12) == 20 && CourseOptionStops.waitIndex(1000) == 20, "> 10 s → last row (10 s)")
    expect(CourseOptionStops.waitIndex(3.3) == 7 && CourseOptionStops.waitIndex(0.1) == 1, "snap to 0.5 rows")
    expect(CourseOptionStops.wait(atIndex: -3) == nil && CourseOptionStops.wait(atIndex: 99) == 10, "index clamped")
    expect(CourseOptionStops.waitLabel(atIndex: 0) == "不等待" && CourseOptionStops.waitLabel(atIndex: 2) == "1 秒"
           && CourseOptionStops.waitLabel(atIndex: 5) == "2.5 秒" && CourseOptionStops.waitLabel(atIndex: 20) == "10 秒", "wheel labels")
    var labels = Set<String>()
    for index in 0...CourseOptionStops.waitMaxIndex {
        let v = CourseOptionStops.wait(atIndex: index)
        expect(CourseOptionStops.waitIndex(v) == index, "wait row \(index) round trip")
        expect(v == nil ? index == 0 : (v! == Double(index) * 0.5 && v! <= 10), "wait row \(index) value")
        labels.insert(CourseOptionStops.waitLabel(atIndex: index))
    }
    expect(labels.count == 21, "every wait row has its own label")
    let speedLabels = (0...CourseOptionStops.speedMaxIndex).map { CourseOptionStops.speedLabel($0) }
    expect(speedLabels == ["不调整", "1.0×", "1.5×", "2.0×"], "speed wheel rows")
    for old in [2.5, 3.0, 4.0, 16.0] {
        expect(CourseOptionStops.speed(at: CourseOptionStops.speedIndex(old)) == 2.0, "speed wheel shows \(old) as 2.0×")
    }
    expect(LayerTiming.tabSwitchLead > 0 && LayerTiming.tabSwitchLead <= 0.05, "fade starts ≈2 frames after the tab switch")
    expect(LayerTiming.tabSwitchLead + LayerTiming.toWorkspace <= 0.35, "whole entry stays short")
}

// MARK: Build 18 — 课程 cover rules, palettes, segmented control, wait chips

do {
    // 「进入课程」 never touches the page and never asks; 倍速 only saves config.
    for running in [false, true] {
        expect(!CourseCoverRules.touchesWeb(.enter) && !CourseCoverRules.needsConfirm(.enter, running: running), "进入课程 never touches the web (running \(running))")
        expect(!CourseCoverRules.touchesWeb(.speed) && !CourseCoverRules.needsConfirm(.speed, running: running), "倍速 never asks (running \(running))")
    }
    for action in [CourseWebAction.home, .reload, .back, .forward] {
        expect(CourseCoverRules.touchesWeb(action), "\(action) touches the web")
        expect(CourseCoverRules.needsConfirm(action, running: true), "\(action) asks while running")
        expect(!CourseCoverRules.needsConfirm(action, running: false), "\(action) runs at once when idle")
        expect(!CourseCoverRules.confirmMessage(action).isEmpty && CourseCoverRules.confirmButton(action).hasPrefix("仍要"), "\(action) wording")
    }
    expect(CourseCoverRules.confirmTitle == "AI 正在运行" && CourseCoverRules.cancelTitle == "取消", "dialog title / cancel")
    expect(CourseCoverRules.confirmMessage(.reload) == "现在刷新网页会把当前任务打断，真要刷新吗？\n\n点「仍要刷新」会取消当前正在运行的任务；想停止任务时也可以这样做。", "reload message + cancel note")
    expect(CourseCoverRules.confirmMessage(.home).hasPrefix("现在回主页会把当前任务打断，真要回去吗？") && CourseCoverRules.confirmMessage(.home).contains("会取消当前正在运行的任务"), "home message + cancel note")
    expect(CourseCoverRules.confirmMessage(.enter).isEmpty && CourseCoverRules.confirmMessage(.speed).isEmpty, "no message for enter / speed")
    expect(CourseCoverRules.confirmButton(.reload) == "仍要刷新", "reload button")
    expect(CourseWebAction.allCases.filter { CourseCoverRules.touchesWeb($0) }.count == 4, "exactly 4 page-changing actions")

    // Status pill.
    expect(CourseCoverStatus.of(running: true, loading: true, hasRecord: false) == .running, "运行中 beats 加载中")
    expect(CourseCoverStatus.of(running: false, loading: true, hasRecord: true) == .loading, "加载中 beats record")
    expect(CourseCoverStatus.of(running: false, loading: false, hasRecord: true).title == "可以继续", "可以继续")
    expect(CourseCoverStatus.of(running: false, loading: false, hasRecord: false).title == "还没有记录", "empty state")

    // Position (same choice as 今日学习) and percent.
    let last = LastPosition(course: "机械制图", chapter: "4.1 任务一", completed: 11, total: 67, updatedAt: Date())
    let idle = CoverPosition.resolve(running: false, liveCourse: "别的课", liveChapter: "x", liveCompleted: 1, liveTotal: 2, last: last)
    expect(idle.course == "机械制图" && idle.chapter == "4.1 任务一" && idle.total == 67, "idle → last position")
    expect(idle.percent == 16 && idle.chapterLine == "章节 11 / 67", "11 / 67 → 16 %")
    let live = CoverPosition.resolve(running: true, liveCourse: "高数", liveChapter: "1.2", liveCompleted: 3, liveTotal: 10, last: last)
    expect(live.course == "高数" && live.chapter == "1.2" && live.completed == 3 && live.percent == 30, "running → live tracker")
    let liveEmpty = CoverPosition.resolve(running: true, liveCourse: nil, liveChapter: "", liveCompleted: 0, liveTotal: 0, last: last)
    expect(liveEmpty.course == "机械制图" && liveEmpty.total == 67, "running without tracker → last")
    let none = CoverPosition.resolve(running: false, liveCourse: nil, liveChapter: "", liveCompleted: 0, liveTotal: 0, last: nil)
    expect(!none.hasRecord && none.percent == 0 && none.fraction == 0, "no record")
    expect(CoverPosition(course: "a", chapter: "", completed: 67, total: 67).percent == 100, "100 % when done")
    expect(CoverPosition(course: "a", chapter: "", completed: 66, total: 67).percent == 98, "rounded down below 100")
    expect(CoverPosition(course: "a", chapter: "", completed: 90, total: 67).fraction == 1, "clamped")

    // Cover state: shown at launch, 进入课程 hides it, the toolbar button shows it.
    let cover = CourseCoverModel()
    expect(cover.shown, "cover shown at launch")
    cover.enter(); expect(!cover.shown, "进入课程 hides it")
    cover.enter(); expect(!cover.shown, "enter is idempotent")
    cover.show(); expect(cover.shown, "toolbar shows it again")
    expect(CourseCoverTiming.fadeOut <= 0.4 && CourseCoverTiming.fadeIn <= 0.4, "short fades")
}

do {
    // Build 19: 倍速 = native Slider over the four stops (build 21: continuous, settles on release).
    expect(SpeedSliderMath.range == 0...3, "slider range 0…3")
    for index in 0...3 { expect(SpeedSliderMath.index(Double(index)) == index, "slider \(index)") }
    expect(SpeedSliderMath.index(1.4) == 1 && SpeedSliderMath.index(1.6) == 2, "slider rounds to a stop")
    expect(SpeedSliderMath.index(-1) == 0 && SpeedSliderMath.index(9) == 3 && SpeedSliderMath.index(.nan) == 0, "slider clamps")
    expect((0...3).map(SpeedSliderMath.fraction(of:)) == [0, 1.0 / 3, 2.0 / 3, 1], "tick fractions")
    expect((0...3).map(CourseOptionStops.speedLabel) == ["不调整", "1.0×", "1.5×", "2.0×"], "stop labels")
    for index in 0...3 {
        expect(CourseOptionStops.speedIndex(CourseOptionStops.speed(at: SpeedSliderMath.index(Double(index)))) == index, "slider round trip \(index)")
    }

    // Build 21: continuous slider — nearest-stop rounding, settle on release, one tick per stop change.
    expect(SpeedSliderMath.index(0.49) == 0 && SpeedSliderMath.index(0.51) == 1 && SpeedSliderMath.index(2.6) == 3, "nearest stop rounding")
    expect(SpeedSliderMath.index(-0.3) == 0 && SpeedSliderMath.index(3.4) == 3 && SpeedSliderMath.index(.infinity) == 0, "rounding clamps")
    expect(SpeedSliderMath.snapped(1.62) == 2 && SpeedSliderMath.snapped(-5) == 0 && SpeedSliderMath.snapped(7) == 3, "snapped value")
    expect(SpeedSliderMath.isStop(2) && !SpeedSliderMath.isStop(2.01) && !SpeedSliderMath.isStop(.nan), "isStop")
    expect(SpeedSliderMath.nearest(0.55, current: 0) == 0 && SpeedSliderMath.nearest(0.61, current: 0) == 1, "hysteresis past half-way")
    expect(SpeedSliderMath.nearest(1.45, current: 1) == 1 && SpeedSliderMath.nearest(2.7, current: 1) == 3, "nearest jumps on a fast drag")
    expect(SpeedSliderMath.nearest(9, current: 3) == 3 && SpeedSliderMath.nearest(-4, current: 0) == 0 && SpeedSliderMath.nearest(.nan, current: 2) == 2, "nearest clamps at the ends")
    var drag = SpeedSliderDrag(start: 0)
    var haptics = 0
    for value in [0.1, 0.3, 0.5, 0.55, 0.5, 0.59, 0.62, 0.7, 1.0, 1.4, 1.5, 1.6, 1.62, 1.55, 1.45, 2.0, 2.9, 3.0, 3.0, 3.0] {
        if drag.move(to: value) { haptics += 1 }
    }
    expect(drag.nearest == 3 && haptics == 3 && drag.ticks == 3, "one tick per stop change while dragging (got \(haptics))")
    for _ in 0..<30 { if drag.move(to: 3.0) { haptics += 1 } }
    expect(haptics == 3, "no repeated ticks held at the end")
    if drag.move(to: 2.35) { haptics += 1 }
    expect(drag.nearest == 2 && haptics == 4, "back from the end ticks once")
    expect(drag.release(at: 2.35) == 2 && drag.release(at: 2.51) == 3 && drag.release(at: 0.49) == 0, "release settles on the nearest stop")
    expect(SpeedSliderDrag(start: 9).nearest == 3 && SpeedSliderDrag(start: -1).nearest == 0, "drag start clamps")
    expect(WaitWheelLines.offsets == [-16, 16] && WaitWheelLines.rowHeight == 32, "wheel hairlines at the band edges")

    let rows = CourseOptionStops.waitMaxIndex + 1
    expect(rows == 21, "wheel 21 rows")
    expect(CourseOptionStops.waitIndex(25) == 20 && CourseOptionStops.waitIndex(nil) == 0 && CourseOptionStops.waitIndex(1) == 2, "wait clamp / default")
    let labels = (0..<rows).map { CourseOptionStops.waitLabel(atIndex: $0) }
    expect(Set(labels).count == rows && labels.first == "不等待" && labels.last == "10 秒", "wheel labels")
}

do {
    // Build 19: 版本更新历史. Build 20: detailed record for every build. Build 25: every build is
    // 「1.0 (n)」 (no 正式版 / 2.5.12 titles), warm 「我们 / 用户」 wording without 「你」, 2–4 notes.
    let all = ReleaseHistory.all
    expect(all.map(\.build) == Array((1...67).reversed()), "every build 67 → 1, newest first")
    for build in 1...31 {
        expect(all.contains { $0.build == build }, "build \(build) has an entry")
    }
    expect(ReleaseHistory.current.build == 67 && ReleaseHistory.current.notes.count == 4, "本次更新 = 1.5.10 (67)")
    expect(Set(all.map(\.build)).count == all.count, "one entry per build")
    for release in all {
        expect(release.notes.count >= (release.build >= 36 ? 1 : 2) && release.notes.count <= (release.build >= 35 ? 7 : 4), "build \(release.build) has 2–4 summary lines (≤ 7 from 1.2 (35), ≥ 1 from 1.2 (36))")
        expect(Set(release.notes).count == release.notes.count, "build \(release.build) unique lines")
        expect(release.date.count == 10 && release.dateText.hasSuffix("日"), "build \(release.build) date")
        // 1.0 for builds 1–25, 1.1 for build 26, 1.2 Beta for 27–30, 1.2 for 31–36, 1.3 Beta for 37–45,
        // 1.3 for 46–47, 1.3.1 for 48, 1.3.2 for 49, 1.4 for 50, 1.4.1 for 51, 1.4.2 for 52, 1.4.3 for 53, 1.4.4 for 54, 1.4.5 for 55, 1.4.6 for 56, 1.5 for 57, 1.5.1 for 58, 1.5.2 for 59, 1.5.3 for 60, 1.5.4 for 61, 1.5.5 for 62, 1.5.6 for 63, 1.5.7 for 64, 1.5.8 for 65, 1.5.9 for 66, 1.5.10 from 67.
        let expectedVersion: String
        if release.build >= 67 {
            expectedVersion = "1.5.10"
        } else if release.build >= 66 {
            expectedVersion = "1.5.9"
        } else if release.build >= 65 {
            expectedVersion = "1.5.8"
        } else if release.build >= 64 {
            expectedVersion = "1.5.7"
        } else if release.build >= 63 {
            expectedVersion = "1.5.6"
        } else if release.build >= 62 {
            expectedVersion = "1.5.5"
        } else if release.build >= 61 {
            expectedVersion = "1.5.4"
        } else if release.build >= 60 {
            expectedVersion = "1.5.3"
        } else if release.build >= 59 {
            expectedVersion = "1.5.2"
        } else if release.build >= 58 {
            expectedVersion = "1.5.1"
        } else if release.build >= 57 {
            expectedVersion = "1.5"
        } else if release.build >= 56 {
            expectedVersion = "1.4.6"
        } else if release.build >= 55 {
            expectedVersion = "1.4.5"
        } else if release.build >= 54 {
            expectedVersion = "1.4.4"
        } else if release.build >= 53 {
            expectedVersion = "1.4.3"
        } else if release.build >= 52 {
            expectedVersion = "1.4.2"
        } else if release.build >= 51 {
            expectedVersion = "1.4.1"
        } else if release.build >= 50 {
            expectedVersion = "1.4"
        } else if release.build >= 49 {
            expectedVersion = "1.3.2"
        } else if release.build >= 48 {
            expectedVersion = "1.3.1"
        } else if release.build >= 46 {
            expectedVersion = "1.3"
        } else if release.build >= 37 {
            expectedVersion = "1.3 Beta"
        } else if release.build >= 31 {
            expectedVersion = "1.2"
        } else if release.build >= 27 {
            expectedVersion = "1.2 Beta"
        } else {
            expectedVersion = release.build == 26 ? "1.1" : "1.0"
        }
        expect(release.version == expectedVersion && release.title == "\(expectedVersion) (\(release.build))", "title \(release.title)")
        expect(release.commit.range(of: "^[0-9a-f]{7}$", options: .regularExpression) != nil, "build \(release.build) commit \(release.commit)")
        expect(!release.sections.isEmpty && release.sections.allSatisfy { !$0.items.isEmpty }, "build \(release.build) has detailed items")
        let kinds = release.sections.map(\.kind)
        expect(kinds == ReleaseSectionKind.allCases.filter { kinds.contains($0) }, "build \(release.build) sections in order 新增/改进/修复/已知问题")
        for note in release.notes + release.sections.flatMap(\.items) {
            expect(note.range(of: "[0-9a-f]{7}", options: .regularExpression) == nil, "no commit hash in text: \(note)")
            expect(!note.contains("crash") && !note.contains("suspect") && !note.contains("Gesture"), "plain Chinese: \(note)")
            expect(!note.contains("你") && !note.contains("正式版"), "用户 / 我们 wording, no 正式版: \(note)")
            expect(note.range(of: "2\\.5\\.12 \\(", options: .regularExpression) == nil, "build refs are 1.0 (n): \(note)")
        }
    }
    // Unusable builds say so, and where they were fixed.
    for (build, fixedIn) in [(11, "1.0 (14)"), (12, "1.0 (14)"), (13, "1.0 (14)"), (19, "1.0 (20)"), (21, "1.0 (22)")] {
        let known = all.first { $0.build == build }?.items(.known).joined() ?? ""
        expect(known.contains(fixedIn), "build \(build) names the build that fixed it")
    }
    expect(all.first { $0.build == 20 }?.items(.fixed).joined().contains("原因") == true, "b20 states the root cause")
    expect(all.first { $0.build == 22 }?.items(.fixed).joined().contains("原因") == true, "b22 states the b21 flow cause")
    // Build 25: its own entry explains every new option (what, default, when to use it).
    let b25Release = all.first { $0.build == 25 }!
    let b25 = (b25Release.notes + b25Release.sections.flatMap(\.items)).joined()
    // Build 26: b25 records the commit it was really built from (6fb4a8e, CI run 50735199354).
    expect(b25Release.commit == "6fb4a8e", "b25 commit is the built commit")
    // Build 26: the running build shows the commit CI stamped into Info.plist; others their stored one.
    let b26Release = all.first { $0.build == 26 }!
    expect(b26Release.title == "1.1 (26)" && b26Release.version == "1.1", "b26 is 1.1 (26)")
    // 1.2 Beta (27): b26 now records the commit it was built from (9810f1c, CI run 50744884220).
    expect(b26Release.commit == "9810f1c", "b26 commit is the built commit")
    let b27Release = all.first { $0.build == 27 }!
    // 1.2 Beta (28): b27 records the commit it was built from (8887b04, CI run 50753605657).
    expect(b27Release.commit == "8887b04", "b27 commit is the built commit")
    let b28Release = all.first { $0.build == 28 }!
    // 1.2 Beta (29): b28 records the commit it was built from (b63f390, CI run 50783854591).
    expect(b28Release.commit == "b63f390", "b28 commit is the built commit")
    // 1.2 Beta (30): b29 records the commit it was built from (9cdac2c, CI run 50794210452).
    let b29Release = all.first { $0.build == 29 }!
    expect(b29Release.commit == "9cdac2c", "b29 commit is the built commit")
    let b30Release = all.first { $0.build == 30 }!
    // 1.2 (31): b30 records the commit it was built from (144c359, CI run 50985000300).
    expect(b30Release.commit == "144c359", "b30 commit is the built commit")
    let b31Release = all.first { $0.build == 31 }!
    expect(b31Release.build == 31 && b31Release.title == "1.2 (31)" && b31Release.version == "1.2", "b31 is 1.2 (31)")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "31") == "1.2 (31)", "display 1.2 (31)")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "32") == "1.2 (32)", "later builds stay 1.2")
    let b31 = (b31Release.notes + b31Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.2 Beta (27)–(30)", "全部动画", "图标动效", "实时题号", "第 12 题 · 还差 28 题", "二级页", "掉帧", "进度」页",
                   "实验", "学习总览", "DeepSeek 网页版", "1.2 (31)", "滚动到屏幕上",
                   "提示框高度贴合文字", "弹出页高度贴合内容", "动画页滚动更顺"] {
        expect(b31.contains(phrase), "b31 describes \(phrase)")
    }
    expect(!b31.contains("1.3") && !b31.contains("Beta (31)"), "b31 is 1.2, not Beta / 1.3")
    expect(b31Release.commit == "11f00b7", "b31 records the commit it was built from (11f00b7)")
    // 1.2 (32): crash / tap / 实时题号 fixes.
    let b32Release = all.first { $0.build == 32 }!
    expect(b32Release.commit == "fd3eb0d", "b32 records the commit it was built from (fd3eb0d)")
    expect(b32Release.build == 32 && b32Release.title == "1.2 (32)" && b32Release.version == "1.2", "b32 is 1.2 (32)")
    let b32 = (b32Release.notes + b32Release.sections.flatMap(\.items)).joined()
    for phrase in ["闪退", "iOS 27", "静止的图", "不再使用系统符号动画", "不接收点按", "已答 n 题 · 还差 m−n 题", "从 0 开始", "1.2 (32)"] {
        expect(b32.contains(phrase), "b32 describes \(phrase)")
    }
    expect(!b32.contains("Beta") && !b32.contains("1.3"), "b32 is 1.2")
    // 1.2 (33): per-question 作业 count, bigger / slower icons, part icons, cover icons, visibility fix.
    let b33Release = all.first { $0.build == 33 }!
    expect(b33Release.commit == "a2976f6", "b33 records its own commit")
    // 1.2 (34): sub-page icon fix, icon audit, 后台中断提示.
    let b34Release = ReleaseHistory.all.first { $0.build == 34 }!
    expect(b34Release.build == 34 && b34Release.title == "1.2 (34)" && b34Release.version == "1.2", "b34 is 1.2 (34)")
    // 1.2 (35): part icons everywhere, Live Activity follows the run, pause hint fixed, page animations back,
    // calmer timing, 视频实时进度, 混音播放（实验）.
    let b35Release = ReleaseHistory.all.first { $0.build == 35 }!
    expect(b35Release.build == 35 && b35Release.title == "1.2 (35)" && b35Release.version == "1.2" && b35Release.commit == "d2af694", "b35 is 1.2 (35), built from d2af694")
    // 1.2 (36): the 免责声明 icon redrawn as a rounder raised hand.
    let b36Release = ReleaseHistory.all.first { $0.build == 36 }!
    expect(b36Release.build == 36 && b36Release.title == "1.2 (36)" && b36Release.version == "1.2" && b36Release.commit == "b123332", "b36 is 1.2 (36), built from b123332")
    // 1.3 Beta (37): 「Telegram 式底栏」 (custom Liquid Glass tab bar, tap icon choreography, switch).
    let b37Release = ReleaseHistory.all.first { $0.build == 37 }!
    expect(b37Release.build == 37 && b37Release.title == "1.3 Beta (37)" && b37Release.version == "1.3 Beta" && b37Release.commit == "b123332", "b37 is 1.3 Beta (37) (stores its parent)")
    let b37 = (b37Release.notes + b37Release.sections.flatMap(\.items)).joined()
    for phrase in ["新增 Telegram 式液态玻璃底栏，点图标有灵动动画，可在设置里关掉", "液态玻璃", "果冻", "镜片", "齿轮", "转一整圈",
                   "再次轻点「课程」回到课程封面", "滑动收纳底栏", "减弱动态效果", "舒缓动画节奏", "系统原生底栏", "1.3 Beta (37)"] {
        expect(b37.contains(phrase), "b37 describes \(phrase)")
    }
    expect(!b37.contains("你") && !b37.contains("1.2 (37)"), "b37 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.3", build: "37") == "1.3 Beta (37)", "display 1.3 Beta (37)")
    // 1.3 Beta (38): system bar + 「灵动底栏图标」, arrows, mini iPhone, gear, upstream v2.6.1 scripts.
    let b38Release = ReleaseHistory.all.first { $0.build == 38 }!
    expect(b38Release.build == 38 && b38Release.title == "1.3 Beta (38)" && b38Release.commit == "cc8c20c", "b38 is 1.3 Beta (38) (stores its parent)")
    let b38 = (b38Release.notes + b38Release.sections.flatMap(\.items)).joined()
    for phrase in ["系统原生", "灵动底栏图标", "箭头", "灵动岛", "小白条", "齿轮", "一圈又四分之一", "减弱动态效果", "回到课程封面", "1.3 Beta (38)",
                   "PR #78", "issue #77", "题号 1 重复", "错误域名", "注入脚本"] {
        expect(b38.contains(phrase), "b38 describes \(phrase)")
    }
    expect(b38Release.sections.first { $0.kind == .upstream }?.title == "同步上游 v2.6.1", "b38 upstream section heading")
    expect(!b38.contains("你") && !b38.contains("Telegram 式底栏」）") , "b38 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.3", build: "38") == "1.3 Beta (38)", "later builds stay 1.3 Beta")
    expect(b38Release.items(.known).joined().contains("已在真机实测"), "b38 known issue: device-tested")
    // 1.3 Beta (39): 5 items (other task points, ask before submit, frame rate, gear, sparkles) + AI drawers.
    let b39Release = ReleaseHistory.all.first { $0.build == 39 }!
    expect(b39Release.build == 39 && b39Release.title == "1.3 Beta (39)" && b39Release.commit == "98d88a2", "b39 is 1.3 Beta (39) (stores its parent)")
    let b39 = (b39Release.notes + b39Release.sections.flatMap(\.items)).joined()
    for phrase in ["其他任务点里的题也作答（实验）", "识别本页题目并作答", "是否询问我提交", "默认开启", "章节任务点", "从不自动交卷",
                   "120 Hz", "齿轮", "大星", "80 毫秒", "折叠分组", "减弱动态效果", "实验", "1.3 Beta (39)", "还没上真机试过"] {
        expect(b39.contains(phrase), "b39 describes \(phrase)")
    }
    expect(!b39.contains("你") && !b39.contains("我们"), "b39 wording")
    expect(b39Release.items(.known).joined().contains("已在真机实测"), "b39 known issue: device-tested (tab icons)")
    // 1.3 Beta (40): new 设置 gear + AI 设置 magic wand (icons and animations).
    let b40Release = all.first { $0.build == 40 }!
    expect(b40Release.build == 40 && b40Release.title == "1.3 Beta (40)" && b40Release.commit == "ffec4ab", "b40 is 1.3 Beta (40) (stores its parent)")
    let b40 = (b40Release.notes + b40Release.sections.flatMap(\.items)).joined()
    for phrase in ["齿轮", "齿尖", "内圈", "中心轴", "魔法棒", "星点", "1.3 Beta (40)", "已在真机实测", "1.3 Beta (43)"] {
        expect(b40.contains(phrase), "b40 describes \(phrase)")
    }
    expect(!b40.contains("你") && !b40.contains("我们"), "b40 wording")
    // 1.3 Beta (41): exam auto-submit / ask before submit, detection prompt, manual answer submits, overview motion, course web tab bar, wave icon.
    let b41Release = all.first { $0.build == 41 }!
    expect(b41Release.build == 41 && b41Release.title == "1.3 Beta (41)" && b41Release.commit == "a0cf858", "b41 is 1.3 Beta (41) (stores its parent)")
    let b41 = (b41Release.notes + b41Release.sections.flatMap(\.items)).joined()
    for phrase in ["考试自动交卷", "是否提交？", "整卷预览", "逐题模式", "检测到题目先提示", "是否开始作答？", "识别本页题目并作答", "是否询问我提交",
                   "只读取网页内容，不截图", "图片地址", "学习总览", "错开入场", "上滑课程网页时底栏自动收起", "系统原生", "不添加任何会抢点击的手势",
                   "挥手", "左右各摇两下", "每个新提示", "原生弹入动画", "1.3 Beta (41)", "已在真机实测", "1.3 Beta (42)", "1.3 Beta (43)", "1.3 Beta (45)"] {
        expect(b41.contains(phrase), "b41 describes \(phrase)")
    }
    expect(!b41.contains("你") && !b41.contains("我们") && !b41.contains("正式版"), "b41 wording")
    // 1.3 Beta (42): overview switch transition + Apple / Telegram-style wave silhouette & animation.
    let b42Release = all.first { $0.build == 42 }!
    expect(b42Release.build == 42 && b42Release.title == "1.3 Beta (42)" && b42Release.commit == "fae77e0", "b42 is 1.3 Beta (42) (stores its parent)")
    expect(b42Release.notes.count == 2, "b42 has two summary lines")
    let b42 = (b42Release.notes + b42Release.sections.flatMap(\.items)).joined()
    for phrase in ["学习总览", "切换过渡", "零帧", "分段指示器", "挥手", "Apple", "Telegram", "扁平剪影", "左右各摇两下", "回弹", "相同的动画管线", "1.3 Beta (42)", "已在真机复测", "1.3 Beta (45)"] {
        expect(b42.contains(phrase), "b42 describes \(phrase)")
    }
    expect(!b42.contains("你") && !b42.contains("我们") && !b42.contains("正式版"), "b42 wording")
    // 1.3 Beta (43): explicit frame-driven overview transition, Apple-style 3-spoke gear, iOS privacy hand wave, AI row icons.
    let b43Release = all.first { $0.build == 43 }!
    expect(b43Release.build == 43 && b43Release.title == "1.3 Beta (43)" && b43Release.commit == "3624e0b", "b43 is 1.3 Beta (43) (stores its parent)")
    expect(b43Release.notes.count == 3, "b43 has three summary lines")
    let b43 = (b43Release.notes + b43Release.sections.flatMap(\.items)).joined()
    for phrase in ["学习总览", "逐帧", "零帧", "120 Hz", "弹窗高度", "三辐内轮", "12 个圆润柔齿", "iOS「隐私与安全性」", "AI 设置", "五个分区", "动画管线", "1.3 Beta (43)", "已在真机实测", "1.3 Beta (44)", "1.3 Beta (45)"] {
        expect(b43.contains(phrase), "b43 describes \(phrase)")
    }
    expect(!b43.contains("你") && !b43.contains("我们") && !b43.contains("正式版"), "b43 wording")
    // 1.3 Beta (44): native segmented overview menu + explicit crossfade, distinct solver header icon,
    // drawer icon replay gated by visibility, author renamed to the GitHub handle.
    let b44Release = all.first { $0.build == 44 }!
    expect(b44Release.build == 44 && b44Release.title == "1.3 Beta (44)" && b44Release.commit == "0b3e3b4", "b44 is 1.3 Beta (44) (stores its parent)")
    expect(b44Release.notes.count == 4, "b44 has four summary lines")
    let b44 = (b44Release.notes + b44Release.sections.flatMap(\.items)).joined()
    for phrase in ["学习总览", "系统原生分段控件", "淡出", "淡入", "卡顿", "答题方式", "checklist", "play.circle.fill", "整页图标去重", "模型列表", "轮换颜色", "60%", "收起后再次展开", "wenrouyaya", "1.3 Beta (44)", "已在真机实测", "1.3 Beta (45)", "1.3 (46)"] {
        expect(b44.contains(phrase), "b44 describes \(phrase)")
    }
    expect(!b44.contains("你") && !b44.contains("我们") && !b44.contains("正式版"), "b44 wording")
    // 1.3 Beta (45): study overview native push + committed-layer crossfade, two launch welcome switches.
    let b45Release = all.first { $0.build == 45 }!
    expect(b45Release.build == 45 && b45Release.title == "1.3 Beta (45)" && b45Release.commit == "49d5d0d", "b45 is 1.3 Beta (45) (stores its parent)")
    expect(b45Release.notes.count == 4, "b45 has four summary lines")
    let b45 = (b45Release.notes + b45Release.sections.flatMap(\.items)).joined()
    for phrase in ["学习总览", "原生导航", "双图层", "淡出", "淡入", "进入应用时显示欢迎页", "显示「欢迎回来」提示", "依赖", "置灰", "iOS 26+ SDK", "1.3 Beta (45)", "已在真机实测", "1.3 (46)"] {
        expect(b45.contains(phrase), "b45 describes \(phrase)")
    }
    expect(!b45.contains("你") && !b45.contains("我们") && !b45.contains("正式版"), "b45 wording")
    // 1.3 (46): final 1.3 version, old known-issue backfill, drawer replay rewrite, sunrise icon, graded haptics.
    let b46Release = all.first { $0.build == 46 }!
    expect(b46Release.build == 46 && b46Release.title == "1.3 (46)" && b46Release.version == "1.3" && b46Release.commit == "1861253", "b46 is 1.3 (46) (stores its parent)")
    expect(!b46Release.title.contains("Beta") && b46Release.notes.allSatisfy { !$0.contains("Beta") }, "b46 title / summary carries no Beta")
    expect(b46Release.notes.count == 4, "b46 has four summary lines")
    let b46 = (b46Release.notes + b46Release.sections.flatMap(\.items)).joined()
    for phrase in ["分级触感反馈", "Telegram", "最轻的选择触感", "轻触", "更柔的轻触", "中等力度", "更硬的重触", "成功触感", "错误触感", "警告触感", "触感反馈", "AI 设置", "展开令牌", "日出", "晨光", "圆头", "60%", "已知问题", "1.3 (46)", "已在真机使用", "1.3 (47)"] {
        expect(b46.contains(phrase), "b46 describes \(phrase)")
    }
    expect(!b46.contains("你") && !b46.contains("我们") && !b46.contains("正式版"), "b46 wording")
    // 1.3 (47): copy de-AI pass, history humanising (all facts kept), settings icon entry token.
    let b47Release = ReleaseHistory.all.first { $0.build == 47 }!
    expect(b47Release.build == 47 && b47Release.title == "1.3 (47)" && b47Release.version == "1.3" && b47Release.commit == "2f1c9f5", "b47 is 1.3 (47) (stores its parent)")
    expect(b47Release.notes.count == 4, "b47 has four summary lines")
    let b47 = (b47Release.notes + b47Release.sections.flatMap(\.items)).joined()
    for phrase in ["文案", "更新历史", "进入令牌", "60%", "屏幕外", "1.3 (47)", "已知问题", "已在真机使用", "深色", "主屏应用图标", "1.3.1"] {
        expect(b47.contains(phrase), "b47 describes \(phrase)")
    }
    expect(!b47.contains("你") && !b47.contains("我们") && !b47.contains("正式版"), "b47 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.3", build: "46") == "1.3 (46)", "display 1.3 (46)")
    // 1.3.1 (48): dark-mode icon pass across the app + transparent dark/tinted app icons.
    let b48Release = ReleaseHistory.all.first { $0.build == 48 }!
    expect(b48Release.build == 48 && b48Release.title == "1.3.1 (48)" && b48Release.version == "1.3.1" && b48Release.commit == "4906b21", "b48 is 1.3.1 (48) (stores its parent)")
    expect(b48Release.notes.count == 3, "b48 has three summary lines")
    let b48 = (b48Release.notes + b48Release.sections.flatMap(\.items)).joined()
    for phrase in ["深色", "所有", "透明背景", "应用图标", "60%", "1.3.1 (48)", "已知问题", "已在真机使用", "签名配置", "1.3.2"] {
        expect(b48.contains(phrase), "b48 describes \(phrase)")
    }
    expect(!b48.contains("你") && !b48.contains("我们") && !b48.contains("正式版"), "b48 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.3.1", build: "48") == "1.3.1 (48)", "display 1.3.1 (48)")
    // 1.3.2 (49): mute the dark-mode badge fill and drop the extra plain-icon brightness.
    let b49Release = ReleaseHistory.all.first { $0.build == 49 }!
    expect(b49Release.build == 49 && b49Release.title == "1.3.2 (49)" && b49Release.version == "1.3.2" && b49Release.commit == "bebbeeb", "b49 is 1.3.2 (49) (stores its parent)")
    expect(b49Release.notes.count == 3, "b49 has three summary lines")
    let b49 = (b49Release.notes + b49Release.sections.flatMap(\.items)).joined()
    for phrase in ["深色", "0.75", "-3%", "荧光", "内描边", "白色图形", "60%", "1.3.2 (49)", "还没上真机试"] {
        expect(b49.contains(phrase), "b49 describes \(phrase)")
    }
    expect(!b49.contains("你") && !b49.contains("我们") && !b49.contains("正式版"), "b49 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.3.2", build: "49") == "1.3.2 (49)", "display 1.3.2 (49)")
    // 1.4.4 (54): pushed settings sub-pages and 学习总览 return to the native inline navigation
    // bar so iOS 26 content-area swipe-back and edge swipe-back work; root pages keep UXSTopBar.
    let b54Release = ReleaseHistory.all.first { $0.build == 54 }!
    expect(b54Release.build == 54 && b54Release.title == "1.4.4 (54)" && b54Release.version == "1.4.4" && b54Release.commit == "5389d93", "b54 is 1.4.4 (54) (stores its parent)")
    expect(b54Release.notes.count == 4, "b54 has four summary lines")
    let b54 = (b54Release.notes + b54Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.4.4 (54)", "系统导航栏", "右滑", "自绘顶栏", "学习总览", "待真机确认", "1.4.3 (53)"] {
        expect(b54.contains(phrase), "b54 describes \(phrase)")
    }
    expect(!b54.contains("你") && !b54.contains("我们") && !b54.contains("正式版"), "b54 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.4.4", build: "54") == "1.4.4 (54)", "display 1.4.4 (54)")
    // 1.4.5 (55): manual answer native overlay, streamed reasoning when returned, per-page docking
    // pills across tabs, and automatic return to the 课程 page before asking whether to submit.
    let b55Release = ReleaseHistory.all.first { $0.build == 55 }!
    expect(b55Release.build == 55 && b55Release.title == "1.4.5 (55)" && b55Release.version == "1.4.5" && b55Release.commit == "664618c", "b55 is 1.4.5 (55) (stores its parent)")
    expect(b55Release.notes.count == 4, "b55 has four summary lines")
    let b55 = (b55Release.notes + b55Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.4.5 (55)", "正在识别", "思考", "解析", "系统导航栏", "底部标签栏", "是否提交", "没有识别到可作答的题目", "待真机确认", "双层玻璃", "1.4.6 (56)"] {
        expect(b55.contains(phrase), "b55 describes \(phrase)")
    }
    expect(!b55.contains("你") && !b55.contains("我们") && !b55.contains("正式版"), "b55 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.4.5", build: "55") == "1.4.5 (55)", "display 1.4.5 (55)")
    // 1.4.6 (56): toolbar badge drops its own glass in system navigation bars; text-answer prompts
    // forbid meta lead-ins and the fill step strips them (including cached answers).
    let b56Release = ReleaseHistory.all.first { $0.build == 56 }!
    expect(b56Release.build == 56 && b56Release.title == "1.4.6 (56)" && b56Release.version == "1.4.6" && b56Release.commit == "17691a4", "b56 is 1.4.6 (56) (stores its parent)")
    expect(b56Release.notes.count == 4, "b56 has four summary lines")
    let b56 = (b56Release.notes + b56Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.4.6 (56)", "双层玻璃", "设置二级菜单", "学习总览", "此问题可以", "回答如下", "缓存", "待真机确认"] {
        expect(b56.contains(phrase), "b56 describes \(phrase)")
    }
    expect(!b56.contains("你") && !b56.contains("我们") && !b56.contains("正式版"), "b56 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.4.6", build: "56") == "1.4.6 (56)", "display 1.4.6 (56)")
    // 1.5 (57): auto-run thinking/answers/fill progress, detailed reasoning, five switches.
    let b57Release = ReleaseHistory.all.first { $0.build == 57 }!
    expect(b57Release.build == 57 && b57Release.title == "1.5 (57)" && b57Release.version == "1.5" && b57Release.commit == "6242a74", "b57 is 1.5 (57) (stores its parent)")
    expect(b57Release.notes.count == 4, "b57 has four summary lines")
    let b57 = (b57Release.notes + b57Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5 (57)", "自动答题过程提示", "思考过程", "填写进度", "批次答案", "详细思考流", "五个开关", "自动收起", "待真机确认", "1.5.1 (58) 已接入"] {
        expect(b57.contains(phrase), "b57 describes \(phrase)")
    }
    expect(!b57.contains("你") && !b57.contains("我们") && !b57.contains("正式版"), "b57 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.5", build: "57") == "1.5 (57)", "display 1.5 (57)")
    // 1.5.1 (58): manual 「识别本页题目并作答」 joins the Live Activity, keep-alive and SF Symbol stages.
    let b58Release = ReleaseHistory.all.first { $0.build == 58 }!
    expect(b58Release.build == 58 && b58Release.title == "1.5.1 (58)" && b58Release.version == "1.5.1" && b58Release.commit == "d872262", "b58 is 1.5.1 (58) (stores its parent)")
    expect(b58Release.notes.count == 4, "b58 has four summary lines")
    let b58 = (b58Release.notes + b58Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.1 (58)", "识别本页题目并作答", "实时活动", "后台保活", "识别中", "AI 思考中", "正在填写答案", "已完成", "需人工处理", "SF Symbols", "待真机确认", "1.5.2 (59) 已改成卡片信息风"] {
        expect(b58.contains(phrase), "b58 describes \(phrase)")
    }
    expect(!b58.contains("你") && !b58.contains("我们") && !b58.contains("正式版"), "b58 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.5.1", build: "58") == "1.5.1 (58)", "display 1.5.1 (58)")
    // 1.5.2 (59): Dynamic Island card-info layout; Lock Screen and icons unchanged.
    let b59Release = ReleaseHistory.all.first { $0.build == 59 }!
    expect(b59Release.build == 59 && b59Release.title == "1.5.2 (59)" && b59Release.version == "1.5.2" && b59Release.commit == "6f2f307", "b59 is 1.5.2 (59) (stores its parent)")
    expect(b59Release.notes.count == 4, "b59 has four summary lines")
    let b59 = (b59Release.notes + b59Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.2 (59)", "灵动岛", "卡片", "锁屏", "紧凑态", "最小态", "圆环", "图标", "SF Symbols", "待真机确认", "1.5.3 (60) 已把账号并入标题行"] {
        expect(b59.contains(phrase), "b59 describes \(phrase)")
    }
    expect(!b59.contains("你") && !b59.contains("我们") && !b59.contains("正式版"), "b59 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.5.2", build: "59") == "1.5.2 (59)", "display 1.5.2 (59)")
    // 1.5.3 (60): Dynamic Island footer row folded into the card header / chip to stop bottom clipping.
    let b60Release = ReleaseHistory.all.first { $0.build == 60 }!
    expect(b60Release.build == 60 && b60Release.title == "1.5.3 (60)" && b60Release.version == "1.5.3" && b60Release.commit == "5dbd56c", "b60 is 1.5.3 (60) (stores its parent)")
    expect(b60Release.notes.count == 4, "b60 has four summary lines")
    let b60 = (b60Release.notes + b60Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.3 (60)", "灵动岛", "账号", "任务类型", "今日统计", "裁切", "胶囊", "锁屏", "图标", "SF Symbols", "待真机确认", "1.5.4 (61) 已缩小灵动岛内容边距"] {
        expect(b60.contains(phrase), "b60 describes \(phrase)")
    }
    expect(!b60.contains("你") && !b60.contains("我们") && !b60.contains("正式版"), "b60 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.5.3", build: "60") == "1.5.3 (60)", "display 1.5.3 (60)")
    // 1.5.7 (64): AI 设置抽屉展开后，内容行图标从上方落下；保留原有图标和分部件动画，不重画。
    let b64Release = ReleaseHistory.all.first { $0.build == 64 }!
    expect(b64Release.title == "1.5.7 (64)" && b64Release.version == "1.5.7" && b64Release.commit == "558c8c2", "b64 is 1.5.7 (64) (stores its parent)")
    expect(b64Release.notes.count == 4, "b64 has four summary lines")
    let b64 = (b64Release.notes + b64Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.7 (64)", "AI 设置", "抽屉", "图标", "上方", "回弹", "分部件", "标题", "减弱动态效果", "布局"] {
        expect(b64.contains(phrase), "b64 describes \(phrase)")
    }
    expect(!b64.contains("你") && !b64.contains("我们") && !b64.contains("正式版"), "b64 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.5.7", build: "64") == "1.5.7 (64)", "display 1.5.7 (64)")
    // 1.5.8 (65): 抽屉图标改成图形本身下落，去掉徽标位移和抽动。
    let b65Release = ReleaseHistory.all.first { $0.build == 65 }!
    expect(b65Release.title == "1.5.8 (65)" && b65Release.version == "1.5.8" && b65Release.commit == "ae5d46e", "b65 is 1.5.8 (65) (stores its parent)")
    let b65 = (b65Release.notes + b65Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.8 (65)", "图形", "圆角", "回弹", "本地答案缓存", "抽动", "可见区域"] {
        expect(b65.contains(phrase), "b65 describes \(phrase)")
    }
    let b64Text = (b64Release.sections.flatMap(\.items)).joined()
    expect(b64Text.contains("1.5.8 (65)") && b64Text.contains("反复抽动") && !b64Text.contains("下落动效待真机确认"), "b64 known issue updated with real device result")
    let b65TextAll = (b65Release.notes + b65Release.sections.flatMap(\.items)).joined()
    expect(b65TextAll.contains("白点悬在徽标外") && b65TextAll.contains("1.5.9 (66)") && !b65TextAll.contains("下落效果待真机确认"), "b65 known issue updated with real device result")
    let b66Release = ReleaseHistory.all.first { $0.build == 66 }!
    expect(b66Release.title == "1.5.9 (66)" && b66Release.version == "1.5.9" && b66Release.commit == "9893b8a", "b66 is 1.5.9 (66) (stores its parent)")
    let b66 = (b66Release.notes + b66Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.9 (66)", "完整图形", "5 pt", "回弹", "徽标", "碎片", "可见性门控"] {
        expect(b66.contains(phrase), "b66 describes \(phrase)")
    }
    let b66TextAll = (b66Release.notes + b66Release.sections.flatMap(\.items)).joined()
    expect(b66TextAll.contains("动画感没了") && b66TextAll.contains("1.5.10 (67)") && !b66TextAll.contains("完整图形下落的效果待真机确认"), "b66 known issue updated with real device result")
    let b67Release = ReleaseHistory.current
    expect(b67Release.build == 67 && b67Release.title == "1.5.10 (67)" && b67Release.version == "1.5.10" && b67Release.commit == "5565b75", "b67 is 1.5.10 (67) (stores its parent)")
    let b67 = (b67Release.notes + b67Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.10 (67)", "分部件动画", "本地答案缓存", "原生下落", "回弹", "徽标"] {
        expect(b67.contains(phrase), "b67 describes \(phrase)")
    }
    expect(ReleaseHistory.displayVersion(marketing: "1.5.10", build: "67") == "1.5.10 (67)", "display 1.5.10 (67)")
    expect(!b67.contains("你") && !b67.contains("我们") && !b67.contains("正式版"), "b67 wording")
    // 1.5.6 (63): remove the bottom contentMargins and restore the 1.5.3 card height; keep only
    // the horizontal margins. Pause / waiting / stale notes stay inside the card.
    let b63Release = ReleaseHistory.all.first { $0.build == 63 }!
    expect(b63Release.build == 63 && b63Release.title == "1.5.6 (63)" && b63Release.version == "1.5.6" && b63Release.commit == "51e25c6", "b63 is 1.5.6 (63) (stores its parent)")
    expect(b63Release.notes.count == 4, "b63 has four summary lines")
    let b63 = (b63Release.notes + b63Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.6 (63)", "灵动岛", "默认边距", "安全区", "裁掉", "圆角", "进度条", "1.5.3", "锁屏", "图标", "SF Symbols", "待真机确认"] {
        expect(b63.contains(phrase), "b63 describes \(phrase)")
    }
    expect(!b63.contains("你") && !b63.contains("我们") && !b63.contains("正式版"), "b63 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.5.6", build: "63") == "1.5.6 (63)", "display 1.5.6 (63)")
    // 1.5.5 (62): Dynamic Island card height pulled back inside the bottom region cap; pause /
    // waiting / stale notes replace the detail row instead of adding a fifth row. Its known issue
    // now records that it still clipped and points at 1.5.6 (63).
    let b62Release = ReleaseHistory.all.first { $0.build == 62 }!
    expect(b62Release.build == 62 && b62Release.title == "1.5.5 (62)" && b62Release.version == "1.5.5" && b62Release.commit == "0c40f29", "b62 is 1.5.5 (62) (stores its parent)")
    expect(b62Release.items(.known).joined().contains("1.5.6 (63)"), "b62 known issue points at 1.5.6 (63)")
    expect(b62Release.notes.count == 4, "b62 has four summary lines")
    let b62 = (b62Release.notes + b62Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.5 (62)", "灵动岛", "卡片", "圆角", "裁掉", "暂停", "等待确认", "后台中断", "进度条", "锁屏", "图标", "SF Symbols", "待真机确认"] {
        expect(b62.contains(phrase), "b62 describes \(phrase)")
    }
    expect(!b62.contains("你") && !b62.contains("我们") && !b62.contains("正式版"), "b62 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.5.5", build: "62") == "1.5.5 (62)", "display 1.5.5 (62)")
    // 1.5.4 (61): Dynamic Island card enlarged with custom content margins; its known issue now
    // records the real-device bottom-corner clipping fixed in 1.5.5 (62).
    let b61Release = ReleaseHistory.all.first { $0.build == 61 }!
    expect(b61Release.title == "1.5.4 (61)" && b61Release.version == "1.5.4" && b61Release.commit == "3cb14c8", "b61 is 1.5.4 (61) (stores its parent)")
    expect(b61Release.items(.known).joined().contains("1.5.5 (62)"), "b61 known issue points at 1.5.5 (62)")
    expect(b61Release.notes.count == 4, "b61 has four summary lines")
    let b61 = (b61Release.notes + b61Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.5.4 (61)", "灵动岛", "卡片", "留白", "contentMargins", "圆角", "字体", "遮住", "锁屏", "图标", "SF Symbols", "待真机确认"] {
        expect(b61.contains(phrase), "b61 describes \(phrase)")
    }
    expect(!b61.contains("你") && !b61.contains("我们") && !b61.contains("正式版"), "b61 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.5.4", build: "61") == "1.5.4 (61)", "display 1.5.4 (61)")
    // 1.4.3 (53): settings badge icons redrawn from Apple SF Symbols (gauge, number, number.circle,
    // iphone.gen3, house.fill, speaker.slash.fill, hand.point.up.left.fill, hand.tap.fill), with
    // b52's known issue updated to the real-device 「双层玻璃已解决」 result, and b53's known
    // issue updated for the real-device swipe-back regression fixed in 1.4.4 (54).
    let b53Release = ReleaseHistory.all.first { $0.build == 53 }!
    expect(b53Release.build == 53 && b53Release.title == "1.4.3 (53)" && b53Release.version == "1.4.3" && b53Release.commit == "c7a1da1", "b53 is 1.4.3 (53) (stores its parent)")
    expect(b53Release.notes.count == 4, "b53 has four summary lines")
    let b53 = (b53Release.notes + b53Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.4.3 (53)", "苹果", "gauge.with.needle", "number.circle", "iphone.gen3", "speaker.slash.fill", "house.fill", "还没有收到真机反馈", "右滑返回失效", "1.4.4 (54)"] {
        expect(b53.contains(phrase), "b53 describes \(phrase)")
    }
    expect(!b53.contains("你") && !b53.contains("我们") && !b53.contains("正式版"), "b53 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.4.3", build: "53") == "1.4.3 (53)", "display 1.4.3 (53)")
    expect(PartIconLibrary.icon("iphone.gen3") != nil && PartIconLibrary.icon("gauge.with.needle") != nil && PartIconLibrary.icon("number.circle") != nil, "new Apple symbols are part-drawn")
    expect(PartIconLibrary.icon("house.fill")?.parts.count == 4 && PartIconLibrary.icon("speaker.slash.fill")?.parts.count == 3, "house and speaker keep parts")
    expect(PartIconLibrary.icon("hand.point.up.left.fill")?.parts.count == 2 && PartIconLibrary.icon("hand.tap.fill")?.parts.count == 2, "hand icons keep a transient ring / ripple")
    expect(PartIconLibrary.rootSymbols.contains("iphone.gen3"), "live activity root uses iphone.gen3")
    // 1.4.2 (52): top-bar rewrite — declarative items, one glass surface, fixed bar,
    // icon-only tap / entry motion; its known issue records the real-device finding.
    let b52Release = ReleaseHistory.all.first { $0.build == 52 }!
    expect(b52Release.build == 52 && b52Release.title == "1.4.2 (52)" && b52Release.version == "1.4.2" && b52Release.commit == "06fed72", "b52 is 1.4.2 (52) (stores its parent)")
    expect(b52Release.notes.count == 4, "b52 has four summary lines")
    let b52 = (b52Release.notes + b52Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.4.2 (52)", "重写", "一层玻璃", "固定不动", "只让图标动", "声明式", "系统分享面板", "双层玻璃已解决", "1.4.3 (53)"] {
        expect(b52.contains(phrase), "b52 describes \(phrase)")
    }
    expect(!b52.contains("你") && !b52.contains("我们") && !b52.contains("正式版"), "b52 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.4.2", build: "52") == "1.4.2 (52)", "display 1.4.2 (52)")
    // 1.4.1 (51): top-bar feedback fix — single glass pill, visible tap bounce, page entrance.
    let b51Release = ReleaseHistory.all.first { $0.build == 51 }!
    expect(b51Release.build == 51 && b51Release.title == "1.4.1 (51)" && b51Release.version == "1.4.1" && b51Release.commit == "c1ad9a3", "b51 is 1.4.1 (51) (stores its parent)")
    expect(b51Release.notes.count == 4, "b51 has four summary lines")
    let b51 = (b51Release.notes + b51Release.sections.flatMap(\.items)).joined()
    for phrase in ["1.4.1 (51)", "两层玻璃", "弹跳", "再执行", "入场", "系统分享面板", "真机实测", "弹出动画", "1.4.2 (52)"] {
        expect(b51.contains(phrase), "b51 describes \(phrase)")
    }
    expect(!b51.contains("你") && !b51.contains("我们") && !b51.contains("正式版"), "b51 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.4.1", build: "51") == "1.4.1 (51)", "display 1.4.1 (51)")
    // 1.4 (50): Telegram-style floating glass top bars on native pages; its known issue records
    // the real-device findings and the 1.4.1 (51) fix.
    let b50Release = ReleaseHistory.all.first { $0.build == 50 }!
    expect(b50Release.build == 50 && b50Release.title == "1.4 (50)" && b50Release.version == "1.4" && b50Release.commit == "415d637", "b50 is 1.4 (50) (stores its parent)")
    expect(b50Release.notes.count == 4, "b50 has four summary lines")
    let b50 = (b50Release.notes + b50Release.sections.flatMap(\.items)).joined()
    for phrase in ["Telegram", "顶栏", "日志", "搜索", "玻璃", "课程网页", "真机实测", "叠了一层圆形玻璃", "1.4.1 (51)", "1.4 (50)"] {
        expect(b50.contains(phrase), "b50 describes \(phrase)")
    }
    expect(!b50.contains("你") && !b50.contains("我们") && !b50.contains("正式版"), "b50 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.4", build: "50") == "1.4 (50)", "display 1.4 (50)")
    expect(ReleaseHistory.displayVersion(marketing: "1.3", build: "45") == "1.3 Beta (45)", "45 stays 1.3 Beta (45)")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "37") == "1.2 (37)", "a 1.2 marketing version never borrows the 1.3 Beta name")
    let b36 = (b36Release.notes + b36Release.sections.flatMap(\.items)).joined()
    for phrase in ["重绘免责声明图标（更圆润的举手手势）", "系统自带", "拇指", "绕手腕", "1.2 (36)"] {
        expect(b36.contains(phrase), "b36 describes \(phrase)")
    }
    expect(!b36.contains("Beta") && !b36.contains("1.3 (") && !b36.contains("你"), "b36 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "36") == "1.2 (36)", "display 1.2 (36)")
    expect(b35Release.notes == ["图标改成按部件动，不再整个晃一下", "实时活动会跟着任务结束", "修好后台中断提示不出现的问题", "恢复设置页的文字模糊等动画",
                                "把几段太快的动画放慢", "实时活动能显示视频实时进度", "新增「混音播放（实验）」开关"], "b35 notes are the requested lines")
    let b35 = (b35Release.notes + b35Release.sections.flatMap(\.items)).joined()
    expect(!b35.contains("Beta") && !b35.contains("1.3 (") && !b35.contains("你"), "b35 wording")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "35") == "1.2 (35)", "display 1.2 (35)")
    let b34 = (b34Release.notes + b34Release.sections.flatMap(\.items)).joined()
    for phrase in ["修好部分设置二级页图标不动", "后台被暂停时，实时活动会提示回到前台继续", "后台中断提示", "已暂停", "45 秒",
                   "不发通知", "六成", "1.2 (34)"] {
        expect(b34.contains(phrase), "b34 describes \(phrase)")
    }
    expect(!b34.contains("Beta") && !b34.contains("1.3"), "b34 is 1.2")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "34") == "1.2 (34)", "display 1.2 (34)")
    expect(b33Release.build == 33 && b33Release.title == "1.2 (33)" && b33Release.version == "1.2", "b33 is 1.2 (33)")
    let b33 = (b33Release.notes + b33Release.sections.flatMap(\.items)).joined()
    for phrase in ["作业时实时活动逐题显示已答题数", "图标动画幅度更大、节奏更舒缓", "课程封面图标也有动画", "1.6 倍", "1.5 倍",
                   "部件", "六成", "0.5 秒", "跳过、需要人工处理和没通过自查的题不算", "1.2 (33)"] {
        expect(b33.contains(phrase), "b33 describes \(phrase)")
    }
    expect(!b33.contains("Beta") && !b33.contains("1.3"), "b33 is 1.2")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "33") == "1.2 (33)", "display 1.2 (33)")
    expect(b30Release.build == 30 && b30Release.title == "1.2 Beta (30)" && b30Release.version == "1.2 Beta", "b30 is 1.2 Beta (30)")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "30") == "1.2 Beta (30)", "display 1.2 Beta (30)")
    let b30 = (b30Release.notes + b30Release.sections.flatMap(\.items)).joined()
    for phrase in ["应用不再发通知", "静默", "3 秒", "视频进度", "分阶段图标", "本地答案缓存", "学习总览", "回到前台时显示欢迎",
                   "不再卡在已取消", "动效与触感", "减弱动态效果", "1.2 Beta (30)"] {
        expect(b30.contains(phrase), "b30 describes \(phrase)")
    }
    expect(!b30.contains("1.3") && !b30.contains("正式版"), "b30 stays 1.2 Beta")
    expect(b29Release.build == 29 && b29Release.title == "1.2 Beta (29)" && b29Release.version == "1.2 Beta", "b29 is 1.2 Beta (29)")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "29") == "1.2 Beta (29)", "display 1.2 Beta (29)")
    let b29 = (b29Release.notes + b29Release.sections.flatMap(\.items)).joined()
    for phrase in ["公式图片", "只跳过", "空闲时再次点击「课程」回到课程封面", "滑动收纳底栏", "无任务点标记的测验也作答", "最后一秒",
                   "倍速锁定更稳", "不再写出答案", "1.2 Beta (29)"] {
        expect(b29.contains(phrase), "b29 describes \(phrase)")
    }
    expect(!b29.contains("1.3"), "b29 stays 1.2 Beta")
    expect(b28Release.build == 28 && b28Release.title == "1.2 Beta (28)" && b28Release.version == "1.2 Beta", "b28 is 1.2 Beta (28)")
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "28") == "1.2 Beta (28)", "display 1.2 Beta (28)")
    let b28 = (b28Release.notes + b28Release.sections.flatMap(\.items)).joined()
    for phrase in ["精简设置说明文字", "使用说明", "欢迎语更丰富，每次打开随机且不重复上一条", "默认设置都没有变"] {
        expect(b28.contains(phrase), "b28 describes \(phrase)")
    }
    expect(b27Release.build == 27 && b27Release.title == "1.2 Beta (27)" && b27Release.version == "1.2 Beta", "b27 is 1.2 Beta (27)")
    expect(ReleaseHistory.shownCommit(for: b29Release, runningBuild: 29, runningCommit: "abcdef1234") == "abcdef1", "running build → stamped commit")
    expect(ReleaseHistory.shownCommit(for: b28Release, runningBuild: 29, runningCommit: "abcdef1234") == "b63f390", "b28 → stored commit")
    expect(ReleaseHistory.shownCommit(for: b27Release, runningBuild: 28, runningCommit: "abcdef1234") == "8887b04", "older build → stored commit")
    expect(ReleaseHistory.shownCommit(for: b28Release, runningBuild: 28, runningCommit: "") == b28Release.commit, "no stamp → stored")
    expect(ReleaseHistory.shownCommit(for: b28Release, runningBuild: 28, runningCommit: "$(UXS_BUILD_COMMIT)") == b28Release.commit, "unexpanded stamp → stored")
    expect(ReleaseHistory.shownCommit(for: b25Release, runningBuild: 27, runningCommit: "abcdef1") == "6fb4a8e", "other builds → stored")
    expect(ReleaseHistory.version(ofBuild: 1) == "1.0" && ReleaseHistory.version(ofBuild: 25) == "1.0"
           && ReleaseHistory.version(ofBuild: 26) == "1.1" && ReleaseHistory.version(ofBuild: 27) == "1.2 Beta"
           && ReleaseHistory.version(ofBuild: 30) == "1.2 Beta" && ReleaseHistory.version(ofBuild: 31) == "1.2", "version by build")
    // The shown version: 「1.2 Beta (27)」 from the numeric Info.plist values; unknown pairs unchanged.
    expect(ReleaseHistory.displayVersion(marketing: "1.2", build: "27") == "1.2 Beta (27)", "display 1.2 Beta (27)")
    expect(ReleaseHistory.displayVersion(marketing: "1.1", build: "26") == "1.1 (26)", "display 1.1 (26)")
    expect(ReleaseHistory.displayVersion(marketing: "1.0", build: "25") == "1.0 (25)", "display 1.0 (25)")
    expect(ReleaseHistory.displayVersion(marketing: "1.3", build: "27") == "1.3 (27)", "display falls back on a mismatch")
    expect(ReleaseHistory.displayVersion(marketing: "0", build: "0") == "0 (0)", "display without bundle values")
    // 1.2 Beta (27): its entry explains the web mode (what, default, how to log in, limits, exams).
    let b27 = (b27Release.notes + b27Release.sections.flatMap(\.items)).joined()
    for phrase in ["DeepSeek 网页版", "默认", "AI 设置 › 答题方式", "登录", "切回 API", "纯文字", "90 秒", "验证码", "考试始终使用 API", "实验"] {
        expect(b27.contains(phrase), "b27 describes \(phrase)")
    }
    // 1.1 (26): its entry explains every new option (what, default, how to use) in 用户/我们 wording.
    let b26 = (b26Release.notes + b26Release.sections.flatMap(\.items)).joined()
    for option in ["讨论任务点自动回帖", "作业全部作答后自动提交", "提交前复核", "观看时长任务保留倍速", "自查", "page_1"] {
        expect(b26.contains(option), "b26 describes \(option)")
    }
    expect(b26.contains("默认关闭") && b26.contains("设置 › 任务点与提交"), "b26 defaults + where")
    // Build 26: 关于 › 配色 counts the real theme list: 24 gradients + 纯白 + 纯黑 = 26.
    expect(ThemeCatalog.gradientThemeCount == 24 && ThemeCatalog.solidThemeCount == 2 && ThemeCatalog.fixedThemeCount == 26, "theme count 26")
    for option in ["运行完成通知", "跳过读秒", "网页可滚动修复", "我已阅读并同意"] {
        expect(b25.contains(option), "b25 describes \(option)")
    }
    expect(b25.contains("默认开启") && b25.contains("默认关闭") && b25.contains("2.6.0") && b25.contains("自动提交"), "b25 defaults + sync")
    expect(zip(all, all.dropFirst()).allSatisfy { $0.date >= $1.date }, "dates newest first")
    expect(all.first(where: { $0.build == 1 })?.dateText == "2026年12月18日", "date text")
}

do {
    // Build 25: 《免责声明与隐私政策》 v5 (DISCLAIMER-draft-v5.txt, verbatim): 「用户」 wording,
    // forced read once on launch, always readable in 关于.
    let d = DisclaimerContent.self
    expect(d.title == "免责声明与隐私政策", "disclaimer title")
    expect(d.intro.hasPrefix("用户在使用本软件前，应当审慎阅读并充分理解本声明全部条款。") && d.intro.hasSuffix("应立即停止使用并卸载本软件。"), "disclaimer intro v5")
    expect(d.intro.contains("「我已阅读并同意」"), "intro names the agree button")
    expect(d.sections.map(\.title) == ["一、免责声明", "二、隐私与数据安全", "三、其他条款"], "disclaimer sections 一/二/三")
    expect(d.sections.map(\.items.count) == [7, 3, 3], "disclaimer items 7/3/3")
    expect(d.sections[0].items.map(\.title) == ["1. 非官方性质与知识产权", "2. 风险告知", "3. 用途限制与合规义务",
        "4. 「现状」提供与 AI 准确性", "5. 责任限制", "6. 开源许可与二次分发", "7. 未成年人"], "section 一 sub-titles")
    expect(d.sections[1].items.map(\.title) == ["1. 不收集、不上传", "2. 本地存储", "3. 第三方 AI 服务"], "section 二 sub-titles")
    expect(d.sections[2].items.map(\.title) == ["1. 条款更新", "2. 可分割性", "3. 解释"], "section 三 sub-titles")
    for section in d.sections {
        for (i, item) in section.items.enumerated() {
            expect(item.title.hasPrefix("\(i + 1). ") && !item.body.isEmpty && !item.body.contains("\n"), "\(section.title) \(item.title) numbered, one paragraph")
        }
    }
    expect(d.sections[0].items[5].body.contains("GPL-3.0") && d.sections[1].items[1].body.contains("API Key")
           && d.sections[2].items[1].body.hasSuffix("不影响其余条款的效力。"), "disclaimer key sentences")
    expect(d.sections[0].items[1].body.contains("自动提交"), "risk notice mentions automatic submission")
    expect(d.fullText.count == 1554, "disclaimer full text = draft v5 length (1554 characters, got \(d.fullText.count))")
    expect(!d.fullText.contains("你") && !d.fullText.contains("超星") && !d.fullText.contains("学习通"), "v5: 用户 wording, platform-neutral")
    expect(d.fullText.contains("本软件开发者及原开源项目作者"), "v5 formal terms")
}

do {
    // Build 19: 「背景配色」 themes — readable text on every mesh colour (under the veil), a readable
    // accent on the glass card, migration of the build-18 palette ids, 随时间 / 每日轮换 / 自定义.
    let fixed = BackgroundPreset.allCases.filter { $0.fixedSpec != nil }
    expect(fixed.count == 26, "26 built-in themes (\(fixed.count))")
    for preset in BackgroundPreset.allCases where preset != .custom {
        for hour in [3, 7, 14, 21] {
            for systemDark in [false, true] {
                let spec = preset.spec(on: date(2026, 12, 20, hour, 0), systemDark: systemDark, custom: CustomTheme(), calendar: calendar)
                let name = "\(preset.title) \(hour)h \(systemDark ? "dark" : "light")"
                let text = spec.veiledColours.map { ThemeMath.contrast(spec.textColour, $0) }.min() ?? 0
                expect(text >= 3, "\(name): text on mesh \(text)")
                expect(ThemeMath.contrast(spec.textColour, spec.card) >= 4.5, "\(name): text on card \(ThemeMath.contrast(spec.textColour, spec.card))")
                expect(ThemeMath.contrast(spec.accent, spec.card) >= 3, "\(name): accent on card \(ThemeMath.contrast(spec.accent, spec.card))")
                expect(spec.blobs.count == 4, "\(name): four blobs")
                expect(spec.veil >= 0 && spec.veil <= ThemeVariant.veilCap, "\(name): veil capped (no grey milk) \(spec.veil)")
                expect(spec.lightText == systemDark, "\(name): text follows the system")
                if !spec.solid {
                    expect(Set(spec.meshColours).count >= 3, "\(name): a real gradient")
                    // Build 21 soft variants: pastel in light mode, deep in dark mode.
                    if !systemDark {
                        // Build 22: enough internal contrast for the flow (blobs spread ≥ 0.07 L).
                        let ls = spec.blobs.map { OKLCH.of($0).l }
                        expect((ls.max() ?? 0) - (ls.min() ?? 0) >= 0.07, "\(name): light blobs spread \(ls)")
                    }
                    for colour in spec.meshColours {
                        let l = OKLCH.of(colour).l
                        if systemDark {
                            expect(l <= 0.6, "\(name): deep colour (L \(l))")
                        } else {
                            // Build 22: dimmed pastel (light mode 「闪眼睛」): L 0.77–0.88, no near-white.
                            expect(l >= 0.76 && l <= ThemeVariant.lightCap, "\(name): dimmed pastel colour (L \(l))")
                            expect(OKLCH.of(colour).c <= 0.075, "\(name): low chroma \(OKLCH.of(colour).c)")
                            expect(ThemeMath.luminance(colour) < 0.75, "\(name): no near-white spot")
                        }
                    }
                }
            }
        }
    }
    let white = BackgroundPreset.white.fixedSpec!, black = BackgroundPreset.black.fixedSpec!
    expect(white.solid && white.base == 0xFFFFFF && !white.lightText && white.veil == 0, "纯白")
    expect(black.solid && black.base == 0x000000 && black.lightText && black.veil == 0, "纯黑")
    expect(white.forSystem(dark: false).base == 0xFFFFFF && black.forSystem(dark: true).base == 0x000000, "纯白 light / 纯黑 dark as designed")
    expect(white.forSystem(dark: true).base == 0x1C1C1E && black.forSystem(dark: false).base == 0xF2F2F7, "纯白 dark / 纯黑 light → system grouped colour")
    expect(BackgroundPreset.white.title.contains("浅色模式") && BackgroundPreset.black.title.contains("深色模式"), "纯白 / 纯黑 say their mode")
    expect(!BackgroundPreset.cottonCandy.fixedSpec!.lightText && BackgroundPreset.aurora.fixedSpec!.lightText, "pastel designed light, deep designed dark")
    expect(ThemeGroup.pastel.presets.count == 15 && ThemeGroup.deep.presets.count == 5, "浅色柔和 / 深色 groups (+ 推荐)")
    // OKLCH round trip within a step.
    for hex: UInt32 in [0xFFFFFF, 0x000000, 0xFCC5DE, 0x3B4FB8, 0x12304A, 0x808080] {
        let back = OKLCH.hex(OKLCH.of(hex))
        var diff = 0
        for shift: UInt32 in [16, 8, 0] {
            let a = Int((back >> shift) & 0xFF)
            let b = Int((hex >> shift) & 0xFF)
            diff = max(diff, abs(a - b))
        }
        expect(diff <= 1, "OKLCH round trip \(String(hex, radix: 16)) → \(String(back, radix: 16))")
    }
    expect(abs(OKLCH.of(0xFFFFFF).l - 1) < 0.001 && OKLCH.of(0x000000).l < 0.001, "OKLCH lightness ends")
    expect(Set(BackgroundPreset.rotation.map { $0.fixedSpec!.accent }).count == BackgroundPreset.rotation.count, "each theme has its own accent")

    // Groups: every choice in exactly one group.
    expect(ThemeGroup.allCases.flatMap(\.presets).count == BackgroundPreset.allCases.count, "groups cover every choice once")
    expect(ThemeGroup.recommended.presets == [.timeOfDay, .daily, .cottonCandy, .seaGlass, .aurora, .deepSea], "推荐")
    expect(ThemeGroup.solid.presets == [.white, .black] && ThemeGroup.custom.presets == [.custom], "纯色 / 自定义")

    // 随时间 / 每日轮换.
    expect(BackgroundPreset.timeOfDay.resolved(on: date(2026, 12, 20, 7, 0), calendar: calendar) == .peachSorbet, "随时间 morning")
    expect(BackgroundPreset.timeOfDay.resolved(on: date(2026, 12, 20, 14, 0), calendar: calendar) == .seaGlass, "随时间 afternoon")
    expect(BackgroundPreset.timeOfDay.resolved(on: date(2026, 12, 20, 21, 0), calendar: calendar) == .aurora, "随时间 night")
    expect(BackgroundPreset.timeOfDay.resolved(on: date(2026, 12, 20, 3, 0), calendar: calendar) == .aurora, "随时间 small hours")
    let rotation = BackgroundPreset.rotation
    expect(rotation.count == 24 && !rotation.contains(where: { [.timeOfDay, .daily, .white, .black, .custom].contains($0) }), "24 gradients rotate")
    var daily: [BackgroundPreset] = []
    for day in 0..<rotation.count {
        let morning = date(2026, 12, 20, 0, 5).addingTimeInterval(Double(day) * 86_400)
        let r = BackgroundPreset.daily.resolved(on: morning, calendar: calendar)
        expect(r == BackgroundPreset.daily.resolved(on: morning.addingTimeInterval(23 * 3600), calendar: calendar), "daily theme stable all day")
        daily.append(r)
    }
    expect(Set(daily).count == rotation.count, "\(rotation.count) days → \(rotation.count) themes")
    expect(BackgroundPreset.prelude.resolved(on: Date(), calendar: calendar) == .prelude, "fixed theme resolves to itself")

    // Build-18 ids → nearest new theme; unknown → 随时间; round trip.
    let old = "[\"peach\",\"seaSalt\",\"mint\",\"lemonSoda\",\"sakura\",\"dusk\",\"lavender\",\"aurora\",\"sunset\",\"bogus\",\"time\",\"daily\",\"custom\",\"lagoon\",\"lime\",\"oceanBreeze\",\"peachSoda\",\"silk\",\"neon\",\"cobalt\",\"goldRose\",\"watermelon\",\"twilight\",\"violetSunset\"]"
    let decoded = try? JSONDecoder().decode([BackgroundPreset].self, from: Data(old.utf8))
    expect(decoded == [.peachSorbet, .seaGlass, .snowyMint, .lemonSky, .cottonCandy, .warmGrit, .lavender, .aurora, .sunset, .timeOfDay, .timeOfDay, .daily, .custom,
                       .deepSea, .lemonSky, .seaGlass, .peachSorbet, .sunset, .twilight, .navyNight, .blushButter, .blushButter, .twilight, .violetSunset],
           "old palette ids migrate: \(String(describing: decoded))")
    let all = BackgroundPreset.allCases
    let again = try? JSONDecoder().decode([BackgroundPreset].self, from: JSONEncoder().encode(all))
    expect(again == all, "every theme round-trips")

    // 自定义.
    expect(CustomTheme(colours: []).normalized == Array(CustomTheme.defaultColours.prefix(2)), "custom: at least two colours")
    expect(CustomTheme(colours: [1, 2, 3, 4, 5, 6]).normalized.count == 4, "custom: at most four colours")
    expect(!CustomTheme(colours: [0xFFFFFF, 0xFFF59D]).spec.lightText, "custom auto: dark text on light colours")
    expect(CustomTheme(colours: [0x000000, 0x101040]).spec.lightText, "custom auto: white text on dark colours")
    expect(CustomTheme(colours: [0xFFFFFF, 0xEEEEEE], text: .light).spec.lightText, "custom: forced 浅色字")
    expect(CustomTheme(colours: [0xFF0000, 0x00FF00], accent: 0x123456).spec.accent != 0, "custom accent kept (made readable)")
    expect((try? JSONDecoder().decode(CustomTheme.self, from: Data("{}".utf8))) == CustomTheme(), "custom decodes leniently")
    var seed: UInt32 = 0x2545F491
    func next() -> UInt32 { seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5; return seed & 0xFFFFFF }
    for _ in 0..<300 {
        let count = 2 + Int(next() % 3)
        let colours = (0..<count).map { _ in next() }
        for text in ThemeText.allCases {
            let spec = CustomTheme(colours: colours, accent: next() % 2 == 0 ? nil : next(), text: text).spec
            let min = spec.veiledColours.map { ThemeMath.contrast(spec.textColour, $0) }.min() ?? 0
            expect(min >= 3, "custom \(colours.map { String($0, radix: 16) }) \(text): text \(min)")
            expect(ThemeMath.contrast(spec.accent, spec.card) >= 3, "custom accent on card")
        }
    }
}

do {
    // Build 20: the 进去看看 freeze (b19). The theme is resolved once per change by ThemeResolver
    // (key → spec), text follows the SYSTEM appearance, every loop is bounded and the result is
    // stable (equal keys → equal specs, so ThemeStore never republishes the same theme).
    let start = Date()
    var resolutions = 0
    for preset in BackgroundPreset.allCases {
        for hour in [0, 3, 5, 7, 11, 14, 17, 21, 23] {
            for systemDark in [false, true] {
                let when = date(2026, 12, 20, hour, 30)
                let key = ThemeResolver.key(preset: preset, custom: CustomTheme(), systemDark: systemDark, date: when, calendar: calendar)
                let spec = ThemeResolver.spec(for: key)
                resolutions += 1
                let name = "\(preset.title) \(hour)h \(systemDark ? "dark" : "light")"
                expect(spec == ThemeResolver.spec(for: key), "\(name): same key → same spec")
                expect(key == ThemeResolver.key(preset: preset, custom: CustomTheme(), systemDark: systemDark,
                                                date: when.addingTimeInterval(25 * 60), calendar: calendar), "\(name): key stable within the hour")
                expect(spec.lightText == systemDark, "\(name): text follows the system appearance")
                let text = spec.veiledColours.map { ThemeMath.contrast(spec.textColour, $0) }.min() ?? 0
                expect(text >= 3, "\(name): system text on mesh \(text)")
                expect(ThemeMath.contrast(spec.textColour, spec.card) >= 4.5, "\(name): text on card")
                expect(ThemeMath.contrast(spec.accent, spec.card) >= 3, "\(name): accent on card")
                expect(spec.veil >= 0 && spec.veil <= 0.6, "\(name): veil bounded")
            }
        }
    }
    // A key ignores 自定义 colours unless 自定义 is shown (editing them never re-resolves other themes).
    let otherCustom = CustomTheme(colours: [0x112233, 0x445566])
    expect(ThemeResolver.key(preset: .aurora, custom: CustomTheme(), systemDark: false, date: start)
           == ThemeResolver.key(preset: .aurora, custom: otherCustom, systemDark: false, date: start), "custom colours only matter for 自定义")
    expect(ThemeResolver.key(preset: .custom, custom: CustomTheme(), systemDark: false, date: start)
           != ThemeResolver.key(preset: .custom, custom: otherCustom, systemDark: false, date: start), "自定义 follows its colours")
    // Next boundary: always in the future, at most one hour away, on a full hour.
    for minute in [0, 1, 29, 59] {
        let when = date(2026, 12, 20, 13, minute, 7)
        let next = ThemeResolver.nextBoundary(after: when, calendar: calendar)
        expect(next > when && next.timeIntervalSince(when) <= 3600, "next boundary after 13:\(minute)")
        expect(calendar.component(.minute, from: next) == 0 && calendar.component(.hour, from: next) == 14, "boundary on the full hour")
    }
    // 1000 random 自定义 themes × 3 text modes × light / dark × 4 hours: bounded colour maths (the veil
    // search is ≤ 61 steps, the accent search ≤ 101), readable results, stable specs, fast.
    var seed: UInt32 = 0x9E3779B9
    func next() -> UInt32 { seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5; return seed & 0xFFFFFF }
    for _ in 0..<1000 {
        let colours = (0..<(2 + Int(next() % 3))).map { _ in next() }
        let accent: UInt32? = next() % 2 == 0 ? nil : next()
        for text in ThemeText.allCases {
            let custom = CustomTheme(colours: colours, accent: accent, text: text)
            for systemDark in [false, true] {
                for hour in [3, 9, 15, 21] {
                    let key = ThemeResolver.key(preset: .custom, custom: custom, systemDark: systemDark,
                                                date: date(2026, 12, 20, hour, 0), calendar: calendar)
                    let spec = ThemeResolver.spec(for: key)
                    resolutions += 1
                    let min = spec.veiledColours.map { ThemeMath.contrast(spec.textColour, $0) }.min() ?? 0
                    if min < 3 || spec.veil > 0.6 || ThemeMath.contrast(spec.accent, spec.card) < 3 || spec.lightText != systemDark {
                        expect(false, "custom \(colours.map { String($0, radix: 16) }) \(text) dark=\(systemDark): text \(min) veil \(spec.veil)")
                    }
                    if hour == 3 { expect(spec == ThemeResolver.spec(for: key), "custom spec stable") }
                }
            }
        }
    }
    // Build 21: 「背景流动」 gate and drift.
    let gate = FlowGate()
    expect(gate.allows(onScreen: true, reduceMotion: false, sceneActive: true), "flows on the page in front")
    expect(!gate.allows(onScreen: false, reduceMotion: false, sceneActive: true), "pages not in front (incl. 课程) stay still")
    expect(!gate.allows(onScreen: true, reduceMotion: true, sceneActive: true), "Reduce Motion stops the flow")
    expect(!gate.allows(onScreen: true, reduceMotion: false, sceneActive: false), "inactive / background stops the flow")
    for (enabled, lowPower, transitioning) in [(false, false, false), (true, true, false), (true, false, true)] {
        let g = FlowGate(enabled: enabled, lowPower: lowPower, transitioning: transitioning)
        expect(!g.allows(onScreen: true, reduceMotion: false, sceneActive: true), "setting off / Low Power / cross-fade stop the flow")
    }
    // Build 22: the gate across a session (launch → welcome → 进去看看 → tab switches → back to the
    // welcome), driven like RootView / BackgroundFlow do it. `front(page)` = what each background is
    // given as `animated`; the welcome is front while the welcome layer is shown.
    do {
        var flowGate = FlowGate()
        // Existing configs without the key, and new configs, default to on.
        let legacy = try! JSONDecoder().decode(WelcomeConfigProbe.self, from: Data("{}".utf8))
        expect(legacy.backgroundFlow, "missing backgroundFlow decodes as on")
        flowGate.enabled = legacy.backgroundFlow
        var state = LayerState()
        state.launch(running: false)
        expect(state.layer == .welcome, "cold launch on the welcome")
        func flowing(_ welcomePage: Bool, _ gate: FlowGate, scene: Bool = true) -> Bool {
            gate.allows(onScreen: welcomePage, reduceMotion: false, sceneActive: scene)
        }
        expect(flowing(state.layer == .welcome, flowGate), "cold launch: the welcome flows (no hold at launch)")
        // 进去看看: layer changes → hold → the fade's end clears it.
        expect(state.enterWorkspace(), "entered from the welcome")
        let t1 = flowGate.beginHold()
        expect(!flowing(true, flowGate), "held during the fade")
        flowGate.endHold(t1)
        expect(flowing(state.layer == .workspace, flowGate), "front tab flows after the fade")
        // Tab switches change only which page is front, never the hold.
        for _ in 0..<5 {
            expect(flowing(true, flowGate) && !flowing(false, flowGate), "tab switch: new front flows, old one holds")
        }
        // Quick 回主页 → 进去看看: the first fade's end must not clear the second hold early, and
        // the last end always clears (never stuck).
        state.showWelcome()
        let t2 = flowGate.beginHold()
        _ = state.enterWorkspace()
        let t3 = flowGate.beginHold()
        flowGate.endHold(t2)
        expect(flowGate.transitioning, "stale fade end does not clear a newer hold")
        flowGate.endHold(t3)
        expect(!flowGate.transitioning && flowing(true, flowGate), "latest fade end clears the hold")
        // Back to the welcome.
        state.showWelcome()
        let t4 = flowGate.beginHold()
        flowGate.endHold(t4)
        expect(state.layer == .welcome && flowing(true, flowGate), "back on the welcome: flows again")
        // Background / foreground: inactive stops; coming back clears any leftover hold.
        expect(!flowing(true, flowGate, scene: false), "inactive scene holds")
        _ = flowGate.beginHold()
        flowGate.clearHold()
        expect(flowing(true, flowGate), "foreground clears a leftover hold")
        // Low Power and the setting.
        flowGate.lowPower = true
        expect(!flowing(true, flowGate), "Low Power holds")
        flowGate.lowPower = false
        flowGate.enabled = false
        expect(!flowing(true, flowGate), "setting off holds")
        flowGate.enabled = true
        expect(flowing(true, flowGate), "setting on flows")
        // Token wrap-around safe.
        var wrap = FlowGate()
        for _ in 0..<3 { let t = wrap.beginHold(); wrap.endHold(t) }
        expect(!wrap.transitioning && wrap.holdToken == 3, "tokens count up")
    }
    // Build 22: the flow clock — runs only while flowing; pause holds the pose, resume continues.
    do {
        var clock = FlowClock()
        expect(clock.time(now: 1000) == 0 && !clock.running, "clock starts at rest, paused")
        clock.set(running: true, now: 1000)
        expect(abs(clock.time(now: 1005) - 5) < 1e-9, "runs with the wall clock")
        clock.set(running: true, now: 1003)
        expect(abs(clock.time(now: 1005) - 5) < 1e-9, "repeated run keeps its start")
        clock.set(running: false, now: 1006)
        expect(abs(clock.time(now: 9000) - 6) < 1e-9, "paused holds its time however long")
        clock.set(running: false, now: 9001)
        expect(abs(clock.time(now: 9002) - 6) < 1e-9, "repeated pause keeps its time")
        clock.set(running: true, now: 9100)
        expect(abs(clock.time(now: 9100) - 6) < 1e-9, "resume continues from the held pose (no jump)")
        expect(abs(clock.time(now: 9102) - 8) < 1e-9, "and runs on")
        clock.set(running: false, now: 9050)
        expect(clock.time(now: 9200) >= 6, "clock never runs backwards")
        var bad = FlowClock()
        bad.set(running: true, now: .nan)
        expect(!bad.running && bad.time(now: 5) == 0, "non-finite time ignored")
    }
    // Build 22: visible drift (13–18 % of the screen, 14–22 s, all periods different) and colour
    // breathing (±15 %), smooth at 30 fps, rest pose at time 0.
    expect(FlowMotion.periods.allSatisfy { $0 >= 14 && $0 <= 22 } && Set(FlowMotion.periods).count == FlowMotion.periods.count
           && FlowMotion.periods.count == FlowMotion.amplitudes.count, "14–22 s, distinct periods")
    expect(FlowMotion.amplitudes.allSatisfy { $0 >= 0.12 && $0 <= 0.18 }, "12–18 % amplitudes")
    var maxShift = 0.0, maxStep = 0.0
    for index in 0..<6 {
        expect(FlowMotion.offset(index, time: 0) == 0, "rest pose at time 0 (\(index))")
        var last = FlowMotion.offset(index, time: 0)
        var peak = 0.0
        for frame in 1...(44 * 30) {
            let value = FlowMotion.offset(index, time: Double(frame) / 30)
            maxShift = max(maxShift, abs(value))
            peak = max(peak, abs(value))
            maxStep = max(maxStep, abs(value - last))
            last = value
        }
        expect(peak >= 0.12, "point \(index) visibly moves (\(peak))")
        // Mesh stays valid: every moving point stays well inside 0…1.
        expect(peak <= 0.2, "point \(index) stays inside")
    }
    expect(maxShift <= 0.18 + 1e-9, "drift ≤ 18 % (\(maxShift))")
    expect(maxStep < 0.003, "drift moves < 0.3 % per frame (\(maxStep))")
    expect(FlowMotion.offset(0, time: .nan) == 0 && FlowMotion.offset(-1, time: 3) == FlowMotion.offset(5, time: 3), "drift guards")
    expect(abs(FlowMotion.offset(2, time: 7) - FlowMotion.offset(2, time: 7 + FlowMotion.periods[2])) < 1e-9, "drift is periodic")
    // Colour breathing never exceeds ±15 % and never brightens a light theme above the cap.
    var breathMax = 0.0, breathStep = 0.0
    for preset in BackgroundPreset.allCases where preset != .custom {
        for systemDark in [false, true] {
            let spec = preset.spec(on: date(2026, 12, 20, 14, 0), systemDark: systemDark, custom: CustomTheme(), calendar: calendar)
            guard !spec.solid else { continue }
            let rest = FlowMotion.blobs(spec.blobs, time: 0)
            expect(zip(rest, spec.blobs).allSatisfy { rgbDistance($0.0, FlowMotion.rgb($0.1)) < 1e-9 }, "\(preset.title): designed colours at rest")
            var last = rest
            for frame in stride(from: 0, through: 24 * 30, by: 3) {
                let t = Double(frame) / 30
                let now = FlowMotion.blobs(spec.blobs, time: t)
                for (i, c) in now.enumerated() {
                    let hex = rgbHex(c)
                    breathMax = max(breathMax, abs(FlowMotion.mix(i, time: t)))
                    breathStep = max(breathStep, rgbDistance(c, last[i]))
                    if !systemDark {
                        let l = OKLCH.of(hex).l
                        if l > ThemeVariant.lightCap + 0.005 { expect(false, "\(preset.title) light: breathing brightened to L \(l)") }
                    }
                    let contrast = ThemeMath.contrast(spec.textColour, ThemeMath.blend(spec.veilColour, over: hex, spec.veil))
                    if contrast < 3 { expect(false, "\(preset.title): breathing keeps text readable (\(contrast))") }
                }
                last = now
            }
        }
    }
    expect(breathMax <= 0.15 + 1e-9 && breathMax >= 0.14, "breathing ±15 % (\(breathMax))")
    expect(breathStep < 0.02, "breathing is smooth (\(breathStep) per 0.1 s)")
    // Light mode cap also for random 自定义.
    var capSeed: UInt32 = 0x2545F491
    for _ in 0..<500 {
        capSeed ^= capSeed << 13; capSeed ^= capSeed >> 17; capSeed ^= capSeed << 5
        let a = capSeed & 0xFFFFFF
        capSeed ^= capSeed << 13; capSeed ^= capSeed >> 17; capSeed ^= capSeed << 5
        let spec = CustomTheme(colours: [a, capSeed & 0xFFFFFF, 0xFFFFFF]).spec.forSystem(dark: false)
        for colour in spec.meshColours where OKLCH.of(colour).l > ThemeVariant.lightCap + 0.002 {
            expect(false, "custom light colour \(String(colour, radix: 16)) above the cap")
        }
    }

    let elapsed = Date().timeIntervalSince(start)
    expect(elapsed < 60, "\(resolutions) theme resolutions finished in \(elapsed) s (bounded loops)")
    print("theme resolutions: \(resolutions) in \(String(format: "%.2f", elapsed)) s")
}

// MARK: Build 22 — 课程 cover run state, cover buttons

do {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    func ended(_ outcome: CoverRunOutcome, ago: TimeInterval) -> CoverRunRecord {
        CoverRunRecord(startedAt: now.addingTimeInterval(-ago - 600), endedAt: now.addingTimeInterval(-ago), outcome: outcome)
    }
    let live = CoverRunRecord(startedAt: now.addingTimeInterval(-300))
    // idle
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: nil, now: now) == .idle, "cover: idle without a run")
    expect(CoverRunState.idle.title == nil && !CoverRunState.idle.isLive, "cover: idle keeps the cover's own pill")
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: ended(.stopped, ago: 60), now: now) == .idle,
           "cover: a run the user stopped (toolbar) is idle")
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: ended(.completed, ago: 3 * 3600), now: now) == .idle,
           "cover: an old result goes back to idle")
    // running / paused
    expect(CoverRunState.of(running: true, waitingConfirm: false, courseFinished: false, record: live, now: now) == .running, "cover: running")
    expect(CoverRunState.of(running: true, waitingConfirm: false, courseFinished: false, record: nil, now: now) == .running, "cover: running before the record lands")
    expect(CoverRunState.of(running: true, waitingConfirm: true, courseFinished: false, record: live, now: now) == .paused, "cover: waiting for a confirm = paused")
    expect(CoverRunState.of(running: true, waitingConfirm: false, courseFinished: true, record: ended(.failed("x"), ago: 10), now: now) == .running,
           "cover: running beats an older result")
    expect(CoverRunState.running.title == "运行中" && CoverRunState.running.pulses && CoverRunState.running.isLive, "cover: 运行中 pulses")
    expect(CoverRunState.paused.title == "已暂停" && !CoverRunState.paused.pulses && CoverRunState.paused.isLive, "cover: 已暂停 still")
    // finished
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: ended(.completed, ago: 60), now: now) == .finished, "cover: finished run")
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: true, record: nil, now: now) == .finished, "cover: finished course")
    expect(CoverRunState.finished.title == "已完成" && !CoverRunState.finished.isLive, "cover: 已完成")
    // error
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: ended(.failed("考试处理失败：超时"), ago: 60), now: now)
           == .error("考试处理失败：超时"), "cover: failed run shows its message")
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: ended(.failed(""), ago: 60), now: now) == .error("任务失败"), "cover: empty failure message")
    // 1.2 Beta (30, user): an interrupted (cancelled) run shows ≤ 3 s, then the normal idle look.
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: ended(.interrupted("任务页面已结束"), ago: 1), now: now)
           == .error("任务已中断：任务页面已结束"), "cover: interrupted (just now)")
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: ended(.interrupted("任务页面已结束"), ago: 60), now: now)
           == .idle, "cover: interrupted never sticks (60 s later idle)")
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: ended(.interrupted("任务页面已结束"), ago: 3), now: now)
           == .idle, "cover: interrupted idle after 3 s")
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: true, record: ended(.interrupted(nil), ago: 2), now: now)
           == .error("任务已中断"), "cover: a fresh error beats a finished course")
    expect(CoverRunState.of(running: false, waitingConfirm: false, courseFinished: false, record: ended(.stopped, ago: 0), now: now)
           == .idle, "cover: a stopped (cancelled) run is idle at once")
    expect(CoverRunState.error("x").title == "出错了" && CoverRunState.error("x").detail == "x", "cover: 出错了 + message")
    // Run line.
    let video = CoverRunLine.of(kind: "课程", step: "第 2 个 · 视频", completed: 2, total: 12, finished: false)
    expect(video.section == "第 3/12 节" && video.taskType == "视频" && video.stepDetail == "第 2 个", "cover: 第 3/12 节 · 视频")
    expect(abs((video.fraction ?? 0) - 2.0 / 12) < 1e-9, "cover: progress = done / total")
    let last = CoverRunLine.of(kind: "课程", step: nil, completed: 12, total: 12, finished: false)
    expect(last.section == "第 12/12 节" && last.fraction == 1 && last.taskType == nil && last.stepDetail == nil, "cover: never past the total")
    let done = CoverRunLine.of(kind: "课程", step: nil, completed: 5, total: 12, finished: true)
    expect(done.section == "第 5/12 节", "cover: finished shows the done count")
    let exam = CoverRunLine.of(kind: "考试", step: "填写第 3/20 题", completed: 0, total: 0, finished: false)
    expect(exam.section == nil && exam.fraction == nil && exam.taskType == nil && exam.stepDetail == "填写第 3/20 题" && exam.kind == "考试",
           "cover: exam step without chapters")
    let blank = CoverRunLine.of(kind: "课程", step: "  ", completed: -3, total: 4, finished: false)
    expect(blank.step == nil && blank.section == "第 1/4 节" && blank.fraction == 0, "cover: blank step / negative count")
    // Board: start, end once, a new run replaces the record.
    let board = CoverRunBoard()
    let id = UUID()
    board.began(id, at: now)
    expect(board.records[id]?.outcome == nil && board.records[id]?.startedAt == now, "board: began")
    board.ended(id, outcome: .completed, at: now.addingTimeInterval(60))
    board.ended(id, outcome: .failed("late"), at: now.addingTimeInterval(90))
    expect(board.records[id]?.outcome == .completed && board.records[id]?.endedAt == now.addingTimeInterval(60), "board: first end wins")
    board.began(id, at: now.addingTimeInterval(120))
    expect(board.records[id]?.outcome == nil, "board: a new run clears the result")
    board.removeAll(except: [])
    expect(board.records.isEmpty, "board: closed accounts dropped")
    // Cover buttons: 进入课程 / 学习通首页 / 刷新网页 hide the cover (after the confirm); 倍速 and the
    // toolbar's ‹ › do not; the running confirm still applies to 首页 / 刷新.
    expect(CourseCoverRules.hidesCover(.enter) && CourseCoverRules.hidesCover(.home) && CourseCoverRules.hidesCover(.reload),
           "cover: 进入课程 / 首页 / 刷新 go to the web page")
    expect(!CourseCoverRules.hidesCover(.speed) && !CourseCoverRules.hidesCover(.back) && !CourseCoverRules.hidesCover(.forward),
           "cover: 倍速 / ‹ › keep the cover")
    expect(CourseCoverRules.needsConfirm(.home, running: true) && CourseCoverRules.needsConfirm(.reload, running: true)
           && !CourseCoverRules.needsConfirm(.enter, running: true), "cover: confirm while running before hiding")
}

do {
    // Build 25: forced disclaimer flag + countdown.
    expect(DisclaimerConsent.needsForcedRead(nil) && DisclaimerConsent.needsForcedRead(0) && DisclaimerConsent.needsForcedRead(7)
           && !DisclaimerConsent.needsForcedRead(1), "disclaimerSeen: missing / 0 / other → forced, 1 → never")
    expect(DisclaimerConsent.countdown == 3, "3 s countdown")
    expect(DisclaimerConsent.remaining(elapsed: 0) == 3 && DisclaimerConsent.remaining(elapsed: 0.9) == 3
           && DisclaimerConsent.remaining(elapsed: 1) == 2 && DisclaimerConsent.remaining(elapsed: 2.5) == 1
           && DisclaimerConsent.remaining(elapsed: 3) == 0 && DisclaimerConsent.remaining(elapsed: 99) == 0
           && DisclaimerConsent.remaining(elapsed: -5) == 3 && DisclaimerConsent.remaining(elapsed: .nan) == 3, "countdown is time-based and bounded")
    expect(!DisclaimerConsent.canAgree(remaining: 3) && !DisclaimerConsent.canAgree(remaining: 1) && DisclaimerConsent.canAgree(remaining: 0), "agree disabled until 0")
    expect(DisclaimerConsent.buttonTitle(remaining: 3) == "我已阅读并同意（3）" && DisclaimerConsent.buttonTitle(remaining: 0) == "我已阅读并同意", "agree title")
    let suite = "uxs.test.\(UUID().uuidString)"
    if let defaults = UserDefaults(suiteName: suite) {
        expect(DisclaimerConsent.read(defaults) == nil && DisclaimerConsent.needsForcedRead(DisclaimerConsent.read(defaults)), "fresh install / upgrade → forced")
        DisclaimerConsent.markSeen(defaults)
        expect(DisclaimerConsent.read(defaults) == 1 && !DisclaimerConsent.needsForcedRead(DisclaimerConsent.read(defaults)), "agree → 1")
        DisclaimerConsent.reset(defaults)
        expect(DisclaimerConsent.read(defaults) == 0 && DisclaimerConsent.needsForcedRead(DisclaimerConsent.read(defaults)), "factory reset → 0")
        defaults.removePersistentDomain(forName: suite)
    }
}

do {
    // Build 25: run summary (end-of-run notification + cover), confirm labels, 跳过读秒, texts.
    expect(RunTally.classify("章节处理失败，自动跳过该章节 Error: x") == .error, "chapter skip = error")
    expect(RunTally.classify("[第 2 个] 处理异常，自动跳过，任务点类别：Video Error: 等待视频时长超时") == .stuck, "timeout skip = stuck")
    expect(RunTally.classify("页签处理失败，自动跳过该页签 获取章节主框架超时") == .stuck, "tab timeout = stuck")
    expect(RunTally.classify("保存课程元数据失败") == nil && RunTally.classify("") == nil, "other errors not counted")
    var t = RunTally(); t.add("章节处理失败，自动跳过该章节"); t.add("x 自动跳过 超时"); t.add("x 自动跳过"); t.add("无关")
    expect(t == RunTally(errors: 2, stuck: 1), "tally adds")
    expect(t - RunTally(errors: 1, stuck: 0) == RunTally(errors: 1, stuck: 1) && RunTally() - t == RunTally(), "tally difference never negative")
    let course = RunSummary.Input(kind: "课程", ending: .completed, chaptersDone: 12, answered: 0, failedBatches: 0, tally: RunTally(errors: 2, stuck: 1))
    expect(RunSummary.line(course) == "完成 12 节，2 处出错已跳过，1 处卡住已跳过", "course summary (\(RunSummary.line(course)))")
    expect(RunSummary.title(course) == "课程运行完成", "course title")
    var clean = course; clean.tally = RunTally(); clean.answered = 6
    expect(RunSummary.line(clean) == "完成 12 节，AI 作答 6 题", "clean course summary")
    var negative = clean; negative.chaptersDone = -3; negative.answered = 0
    expect(RunSummary.line(negative) == "完成 0 节", "never negative")
    let work = RunSummary.Input(kind: "作业", ending: .completed, chaptersDone: 0, answered: 20, failedBatches: 1, tally: RunTally())
    expect(RunSummary.line(work) == "已作答 20 题，1 批题目 AI 未答出" && RunSummary.title(work) == "作业运行完成", "work summary")
    let failed = RunSummary.Input(kind: "考试", ending: .failed("考试处理失败：网络错误"), chaptersDone: 0, answered: 0, failedBatches: 0, tally: RunTally())
    expect(RunSummary.line(failed) == "考试处理失败：网络错误" && RunSummary.title(failed) == "考试运行出错", "failed summary")
    var stopped = course; stopped.ending = .stopped
    expect(RunSummary.title(stopped) == nil, "user-stopped run → no notification")
    var interrupted = course; interrupted.ending = .interrupted("应用已退出")
    expect(RunSummary.title(interrupted) == "课程运行已中断", "interrupted title")
    expect(RunSummary.body([("账号 1", "完成 3 节")]) == "完成 3 节"
           && RunSummary.body([("账号 1", "完成 3 节"), ("小号", "已作答 5 题")]) == "账号 1：完成 3 节\n小号：已作答 5 题", "multi-account body")
    expect(RunSummary.combinedTitle(["课程运行完成", "课程运行完成"]) == "课程运行完成" && RunSummary.combinedTitle(["课程运行完成", "作业运行出错"]) == "运行结束", "combined title")
    expect(RunSummary.short(String(repeating: "长", count: 60), 40).count == 40, "long failure shortened")

    expect(RunNotices.confirmLabel(nil, title: "课程开始", message: "…是否确认开始运行？") == "开始", "course start → 开始")
    expect(RunNotices.confirmLabel(nil, title: nil, message: "是否开始作业答题？答案…") == "开始", "work start → 开始")
    expect(RunNotices.confirmLabel(nil, title: "考试开始", message: "是否开始考试答题？") == "开始", "exam start → 开始")
    expect(RunNotices.confirmLabel(nil, title: "课程处理已完成", message: "课程处理流程已完成。") == "确定", "course end → 确定")
    expect(RunNotices.confirmLabel("Yes", title: nil, message: "未检测到后端，无法自动答题。") == "确定", "Yes default → 确定")
    expect(RunNotices.confirmLabel("确认删除", title: nil, message: "是否开始") == "确认删除", "script label kept")
    expect(RunNotices.cancelLabel(nil) == "取消" && RunNotices.cancelLabel("No") == "取消" && RunNotices.cancelLabel("放弃") == "放弃", "cancel labels")
    expect(RunNotices.readSeconds(5, skipCountdown: false) == 5 && RunNotices.readSeconds(5, skipCountdown: true) == 0
           && RunNotices.readSeconds(-2, skipCountdown: false) == 0, "跳过读秒")
    for text in [RunNotices.cancelHint, RunNotices.aiFooter, RunNotices.autoSubmitNote, RunNotices.deepseekWebNote] {
        expect(!text.contains("你"), "用户 wording: \(text)")
    }
    expect(RunNotices.aiFooter == "AI 回答只供参考，相关风险和费用由用户自己承担，与开发者及原开源项目作者无关。", "AI footer verbatim")
    // 1.2 Beta (27): one line for the third-party DeepSeek web page, same 用户 / 开发者 terms.
    expect(RunNotices.deepseekWebNote.contains("DeepSeek 网页版") && RunNotices.deepseekWebNote.contains("第三方")
           && RunNotices.deepseekWebNote.contains("由用户自行承担") && RunNotices.deepseekWebNote.contains("与开发者及原开源项目作者无关"), "DeepSeek note")
    expect(RunNotices.cancelHint.contains("刷新网页") && RunNotices.cancelHint.contains("学习通首页"), "cancel hint names both")
}

// MARK: 1.2 Beta (28) — short settings footers, 使用说明

do {
    func hanCount(_ text: String) -> Int {
        text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
    }
    for footer in SettingsFooters.all {
        expect(hanCount(footer) <= 40, "footer ≤ 40 汉字 (\(hanCount(footer))): \(footer)")
        expect(footer.count <= 50, "footer ≤ 50 characters (\(footer.count)): \(footer)")
        expect(!footer.contains("你") && !footer.contains("正式版") && !footer.contains("\n"), "footer wording: \(footer)")
    }
    expect(SettingsFooters.accounts(limit: 10).contains("最多 10 个"), "account limit filled in")
    expect(SettingsFooters.automation.hasPrefix("八项开关"), "automation footer counts eight switches")
    expect(SettingsFooters.automation.contains("默认关闭") && SettingsFooters.solverMode.contains("默认关闭")
           && SettingsFooters.solverMode.contains("考试始终使用 API") && SettingsFooters.solverMode.contains("由用户自行承担"), "key defaults / risks kept")
    expect(SettingsFooters.course.contains("重启后生效") && SettingsFooters.device.contains("不保证有效"), "restart / keep-alive risk kept")

    let text = UsageGuide.allText
    expect(!text.contains("你") && !text.contains("正式版"), "guide wording (用户 / 本软件)")
    let titles = UsageGuide.sections.map(\.title)
    expect(titles == ["开始使用", "课程页操作", "任务点与提交", "AI 设置与答题方式", "答题过程显示", "讨论自动回帖规则", "动画与触感", "实时活动", "运行与日志", "常见问题与恢复出厂"], "guide sections \(titles)")
    expect(Set(titles).count == titles.count, "unique section titles")
    for section in UsageGuide.sections {
        expect(!section.topics.isEmpty && Set(section.topics.map(\.title)).count == section.topics.count, "\(section.title): unique topics")
    }
    // The detail that left the footers is in the guide (nothing was dropped).
    for phrase in [
        // 课程
        "0–10 秒", "默认 1 秒", "上下浮动 25%", "「不调整」", "1% 音量", "下次点主页或重启后生效", "网页可滚动修复", "下次打开课程页面时生效",
        // 任务点与提交 (1.1)
        "讨论任务点自动回帖", "观看时长任务保留倍速", "不可倍速", "作业全部作答后自动提交", "只暂存、不提交", "是否询问我提交", "提交前复核", "是，提交", "否，我自己提交", "没人选择时会一直等待", "考试自动交卷", "检测到题目先提示", "是否提交？",
        // 账号 / 欢迎
        "最多 10 个", "左滑（或长按）",
        // AI / DeepSeek
        "至少要 12 个英文字符", "钥匙串", "受保护的文件", "默认 10", "默认 5", "逐个重试", "实验性", "默认关闭", "只保存在本机", "纯文字", "90 秒",
        "验证码", "风控", "切回 API", "考试始终使用 API", "比 API 慢", "不会自动反复重试", "退出登录", "第三方", "由用户自行承担",
        // 讨论
        "原样复制最新的一条", "不超过 120 字", "不走 DeepSeek 网页版", "不再回", "公开显示",
        // 运行 / 通知 / 日志
        "每 10 秒", "实时活动", "不发送任何通知", "不会申请通知权限", "不弹出、不响铃", "日志级别", "INFO / DEBUG / ERROR",
        // 常见问题
        "跳过读秒", "只留一个新账号", "确认两次", "撤不回", "重新看并同意",
        // 1.2 Beta (29)
        "无任务点标记的测验也作答", "共八个开关", "其他任务点里的题也作答（实验）", "识别本页题目并作答", "选「是，提交」", "选「否，我自己提交」", "滑动收纳底栏",
        "上滑课程网页时底栏自动收起", "左右各摇两下", "再点一次底栏的「课程」就能回到封面", "运行中再点不会切",
        "按文件内容辨格式", "只跳过它所在的那道题", "视频停在最后一秒", "只试一次", "改回用户设的倍速", "不再写出答案",
    ] {
        expect(text.contains(phrase), "guide explains \(phrase)")
    }
    // Defaults stated in the guide (Config.swift: keepScreenOn / backgroundAudio / pageKeepAlive /
    // pageScrollFix / muteWebview true; oldHome / skipCountdown false).
    expect(text.contains("「运行时保持屏幕常亮」默认开启") && text.contains("两项默认开启") && text.contains("「网页可滚动修复」默认开启")
           && text.contains("「使用旧版主页」默认关闭") && text.contains("跳过读秒」（默认关闭）"), "defaults")
}

// MARK: 1.2 Beta (29) — re-tapping 「课程」 brings the cover back while idle

do {
    for running in [false, true] {
        for shown in [false, true] {
            for front in [false, true] {
                for reselected in [false, true] {
                    let expected = reselected && !running && !shown && front
                    expect(CourseTabReselect.showsCover(reselectedCourse: reselected, running: running, coverShown: shown,
                                                        workspaceInFront: front) == expected,
                           "reselect rule r=\(reselected) run=\(running) shown=\(shown) front=\(front)")
                }
            }
        }
    }
    let model = CourseCoverModel()
    model.enter()
    expect(!model.shown, "进入课程 hides the cover")
    if CourseTabReselect.showsCover(reselectedCourse: true, running: false, coverShown: model.shown, workspaceInFront: true) { model.show() }
    expect(model.shown, "idle re-tap shows it")
    model.enter()
    if CourseTabReselect.showsCover(reselectedCourse: true, running: true, coverShown: model.shown, workspaceInFront: true) { model.show() }
    expect(!model.shown, "re-tap while running does nothing")
}


// MARK: 1.2 (35) — 舒缓动画节奏 (MotionTiming)
do {
    for base in [0.05, 0.1, 0.2, 0.25, 0.28, 0.3, 0.35, 0.4, 0.45, 0.55, 0.6, 0.8, 0.9, 1.2] {
        let calm = MotionTiming.calm(base)
        expect(calm >= MotionTiming.floor - 1e-9, "\(base) s → ≥ 0.35 s (\(calm))")
        expect(calm >= base, "\(base) s never faster")
        if base <= 0.6 && base >= 0.25 { expect(calm / base >= 1.3 - 1e-9 && calm / base <= 1.5 + 1e-9, "\(base) s slowed 1.3–1.5× (\(calm / base))") }
        expect(MotionTiming.duration(base, calm: false, speed: 1) == base, "\(base): off = 1.2 (34) timing")
        expect(abs(MotionTiming.duration(base, calm: true, speed: 0.6) - calm * 0.6) < 1e-9, "\(base): 快 multiplies on top")
        expect(abs(MotionTiming.duration(base, calm: true, speed: 1.4) - calm * 1.4) < 1e-9, "\(base): 柔和 multiplies on top")
    }
    expect(MotionTiming.calm(PageRevealTiming.duration) >= 0.35, "page entrance element ≥ 0.35 s")
    expect(MotionTiming.calm(WelcomeEntrance.duration) > WelcomeEntrance.duration, "welcome float slowed")
    // One stagger stretch for cards, rows and icons on every page (consistent rhythm).
    let card = MotionTiming.stagger(PageRevealTiming.cardStep, calm: true, speed: 1)
    let row = MotionTiming.stagger(PageRevealTiming.rowStep, calm: true, speed: 1)
    expect(abs(card / PageRevealTiming.cardStep - row / PageRevealTiming.rowStep) < 1e-9, "same stretch for cards and rows")
    expect(abs(card / PageRevealTiming.cardStep - MotionTiming.staggerScale) < 1e-9, "stretch = staggerScale")
    expect(MotionTiming.stagger(0.05, calm: false, speed: 1) == 0.05, "off: 1.2 (34) stagger")
    expect(MotionTiming.iconPace(calm: false) == 1 && MotionTiming.iconPace(calm: true) > 1, "icon clips slowed only when on")
    expect(FeaturesConfig().calmMotion && FeatureCatalog.entry(\.calmMotion)?.isMotion == true, "舒缓动画节奏: default on, a motion switch")
    // 1.4.1 (51): top-bar action lead scales with the motion clock and stays short.
    let topTap = UXSTopTiming.actionLead(isDestructive: false, calm: true, speed: 1)
    let topTrash = UXSTopTiming.actionLead(isDestructive: true, calm: true, speed: 1)
    expect(abs(topTap - UXSTopTiming.tapLead * MotionTiming.iconPace(calm: true)) < 1e-9, "top tap lead follows calm pace (\(topTap))")
    expect(abs(topTrash - UXSTopTiming.destructiveLead * MotionTiming.iconPace(calm: true)) < 1e-9, "top destructive lead follows calm pace (\(topTrash))")
    expect(UXSTopTiming.actionLead(isDestructive: false, calm: true, speed: 0.6) < topTap, "快 shortens the top-bar lead")
    expect(UXSTopTiming.actionLead(isDestructive: false, calm: true, speed: 1.4) > topTap, "柔和 lengthens the top-bar lead")
    expect(UXSTopTiming.actionLead(isDestructive: true, calm: true, speed: 1.4) <= UXSTopTiming.maxLead + 1e-9, "top-bar lead is capped")
    expect(UXSTopTiming.actionLead(isDestructive: false, calm: false, speed: 1) == UXSTopTiming.tapLead, "calm off uses base tap lead")
    expect(UXSTopTiming.actionLead(isDestructive: true, calm: false, speed: 1) == UXSTopTiming.destructiveLead, "calm off uses base destructive lead")
    expect(FeatureCatalog.entry(\.liveVideoRealtime)?.title == "视频实时进度" && FeaturesConfig().liveVideoRealtime, "视频实时进度 default on")
    expect(FeatureCatalog.entry(\.mixPlayback)?.title == "混音播放（实验）" && !FeaturesConfig().mixPlayback, "混音播放（实验） default off")
    let old = try! JSONDecoder().decode(FeaturesConfig.self, from: Data(#"{"liveBackgroundPause":true}"#.utf8))
    expect(old.calmMotion && old.liveVideoRealtime && !old.mixPlayback, "b34 config migrates with the 1.2 (35) defaults")
    let guide = UsageGuide.allText
    for phrase in ["视频实时进度", "混音播放（实验）", "舒缓动画节奏", "任务结束后", "已暂停 · 回到 uXueScript 继续"] {
        expect(guide.contains(phrase), "使用说明 mentions \(phrase)")
    }
}

// MARK: 1.2 Beta (30) — switches, 回到前台时显示欢迎, Live Activity stages / video, cover reset, 学习总览

do {
    // Every switch: catalog entry, default, wording.
    let defaults = FeaturesConfig()
    let entries = FeatureCatalog.entries
    expect(entries.count == 34, "34 switches (\(entries.count))")
    expect(Set(entries.map(\.id)).count == entries.count && Set(entries.map(\.title)).count == entries.count, "unique ids / titles")
    let offByDefault = entries.filter { !$0.defaultOn }.map(\.id).sorted()
    expect(offByDefault == ["coverParallax", "mixPlayback", "studyOverview"], "only 封面视差, 混音播放（实验） and 学习总览 default off: \(offByDefault)")
    expect(FeatureCatalog.entries(in: .motion).count == 20 && FeatureCatalog.entries(in: .liveActivity).count == 6
           && FeatureCatalog.entries(in: .ai).count == 1 && FeatureCatalog.entries(in: .answerFlow).count == 5
           && FeatureCatalog.entries(in: .course).count == 1
           && FeatureCatalog.entries(in: .run).count == 1, "groups")
    for entry in entries {
        let body = entry.guideBody
        expect(!body.contains("你") && !entry.title.contains("你"), "\(entry.title): 用户 / 本软件 wording")
        expect(body.contains(entry.defaultOn ? "默认开启" : "默认关闭"), "\(entry.title): states its default")
        expect(!entry.what.isEmpty && !entry.when.isEmpty && !entry.risk.isEmpty, "\(entry.title): 作用 / 何时开 / 风险")
        expect(FeatureCatalog.entry(entry.key)?.id == entry.id, "\(entry.title): key lookup")
        expect(entry.isMotion == (entry.group == .motion && entry.id != "haptics"), "\(entry.title): motion flag")
        expect(UsageGuide.allText.contains(entry.title), "\(entry.title) in 使用说明")
    }
    expect(defaults.motion(\.livelyText, reduceMotion: false) && !defaults.motion(\.livelyText, reduceMotion: true), "Reduce Motion turns motion off")
    expect(defaults.motion(\.haptics, reduceMotion: true), "haptics are not motion")
    expect(!defaults.motion(\.coverParallax, reduceMotion: false), "parallax off by default")
    var off = defaults
    off.livelyText = false
    expect(!off.motion(\.livelyText, reduceMotion: false), "switch off")
    // Decoding: missing keys → defaults; a present value is kept.
    let partial = try! JSONDecoder().decode(FeaturesConfig.self, from: Data(#"{"answerCache":false,"unknown":1}"#.utf8))
    expect(!partial.answerCache && partial.livelyText && !partial.studyOverview && partial.liveQuickEnd, "decode keeps defaults")
    let empty = try! JSONDecoder().decode(FeaturesConfig.self, from: Data("{}".utf8))
    expect(empty == FeaturesConfig(), "empty object = defaults")
    let round = try! JSONDecoder().decode(FeaturesConfig.self, from: try! JSONEncoder().encode(off))
    expect(round == off, "round trip")
    // Haptics are never described as a notification; the app sends none.
    expect(FeatureCatalog.entry(\.haptics)!.what.contains("不是通知"), "触感反馈 is not a notification")
    expect(FeatureCatalog.entry(\.liveQuickEnd)!.what.contains("不弹出、不响铃") && FeatureCatalog.entry(\.liveQuickEnd)!.what.contains("3 秒"), "完成后自动收起 silent, 3 s")
    expect(FeatureCatalog.entry(\.studyOverview)!.what.contains("不读姓名、学号和手机号") && FeatureCatalog.entry(\.studyOverview)!.what.contains("只存在本机"), "学习总览 privacy")
    expect(FeatureCatalog.entry(\.answerCache)!.risk.contains("日志只记题数"), "答案缓存 logs counts only")

    // 回到前台时显示欢迎.
    expect(WelcomeReturn.standard == .threeMinutes && WelcomeReturn.threeMinutes.seconds == LayerState.welcomeAfterBackground, "default = the earlier 3 min rule")
    expect(WelcomeReturn.allCases.map(\.title) == ["不显示", "立即", "1 分钟", "3 分钟", "5 分钟", "10 分钟"], "picker titles")
    expect(WelcomeReturn.never.seconds == nil && WelcomeReturn.immediately.seconds == 0 && WelcomeReturn.tenMinutes.seconds == 600, "seconds")
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    for option in WelcomeReturn.allCases {
        for away in [0.0, 30, 59, 60, 179, 180, 299, 300, 599, 600, 7200] {
            for running in [false, true] {
                var layer = LayerState()
                layer.launch(running: false)
                layer.enterWorkspace()
                layer.didEnterBackground(at: t0)
                layer.didBecomeActive(at: t0.addingTimeInterval(away), running: running, threshold: option.seconds)
                let expected = !running && option.seconds.map { away >= $0 } == true
                expect((layer.layer == .welcome) == expected, "return \(option.title) after \(away) s running=\(running)")
            }
        }
    }
    var defaultRule = LayerState()
    defaultRule.launch(running: false)
    defaultRule.enterWorkspace()
    defaultRule.didEnterBackground(at: t0)
    defaultRule.didBecomeActive(at: t0.addingTimeInterval(180), running: false)
    expect(defaultRule.layer == .welcome, "no threshold argument = 3 min as before")

    // Live Activity stages.
    expect(LiveStage.allCases.map(\.symbol) == ["book.fill", "play.rectangle.fill", "waveform", "pencil.and.list.clipboard",
                                                "text.viewfinder", "sparkles",
                                                "arrow.triangle.2.circlepath", "checkmark.seal.fill", "exclamationmark.triangle.fill"], "stage symbols")
    expect(LiveStage.allCases.map(\.colorName) == ["orange", "blue", "purple", "green", "blue", "purple", "gray", "green", "red"], "stage colours")
    expect(LiveStage.running(kind: "识别题目", step: "识别中", aiActive: false) == .recognizing, "manual → 识别中")
    expect(LiveStage.running(kind: "识别题目", step: "AI 思考中", aiActive: true) == .thinking, "manual → AI 思考中")
    expect(LiveStage.running(kind: "识别题目", step: "正在填写答案", aiActive: false) == .answering, "manual → 正在填写答案")
    expect(LiveStage.running(kind: "课程", step: "第 2 个 · 视频", aiActive: false) == .video, "video stage")
    expect(LiveStage.running(kind: "课程", step: "第 1 个 · 音频", aiActive: false) == .audio, "audio stage")
    expect(LiveStage.running(kind: "课程", step: "第 3 个 · 文档", aiActive: false) == .document, "document stage")
    expect(LiveStage.running(kind: "课程", step: "第 3 个 · 章节测验", aiActive: false) == .answering, "quiz stage")
    expect(LiveStage.running(kind: "课程", step: "第 2 个 · 视频", aiActive: true) == .answering, "AI → 作答")
    expect(LiveStage.running(kind: "作业", step: nil, aiActive: false) == .answering && LiveStage.running(kind: "考试", step: "填写第 3/20 题", aiActive: false) == .answering, "作业 / 考试 → 作答")
    expect(LiveStage.running(kind: "课程", step: nil, aiActive: false) == .loading, "no step → 加载")
    // Heartbeat line → video.
    let at = Date(timeIntervalSince1970: 1_900_000_000)
    let beat = LiveVideo.parseBeat("[账号 1] 心跳 #12 · 间隔 10s · 保活音频 运行(running) · 网页 可见 · 应用 前台 · 原生保活 开 · 视频 播放 192/940s ×1.5 静音（共 2 个）", at: at)
    expect(beat?.account == "账号 1" && beat?.video == LiveVideo(position: 192, duration: 940, rate: 1.5, paused: false, at: at), "parse playing video")
    expect(beat?.video?.clockLine == "03:12 / 15:40" && beat?.video?.rateText == "1.5×", "clock line + rate")
    expect(beat?.video?.remainingText == "约 9 分钟看完", "remaining at 1.5×: \(beat?.video?.remainingText ?? "")")
    let paused = LiveVideo.parseBeat("[我的号] 心跳 #3 · 视频 暂停 10/100s", at: at)?.video
    expect(paused?.paused == true && paused?.rate == 1 && paused?.rateText == nil && abs((paused?.fraction ?? 0) - 0.1) < 1e-9, "paused 1×")
    expect(LiveVideo.parseBeat("[账号 2] 心跳 #4 · 无视频", at: at)?.video == nil, "no video")
    expect(LiveVideo.parseBeat("[账号 2] 心跳 #4 · 视频 播放 5/0s", at: at)?.video == nil, "unknown duration → nothing")
    expect(LiveVideo.parseBeat("[账号 2] 页面可见性 → visible", at: at) == nil, "other keep-alive lines ignored")
    if let video = beat?.video {
        let range = video.playRange
        expect(abs(range.lowerBound.timeIntervalSince(at) + 128) < 1e-6 && abs(range.upperBound.timeIntervalSince(at) - 498.666666) < 0.01, "bar runs at 1.5×")
        expect(video.isFresh(now: at.addingTimeInterval(20)) && !video.isFresh(now: at.addingTimeInterval(60)), "stale after 45 s")
    }
    expect(LiveVideo.clock(3725) == "1:02:05" && LiveVideo.clock(59) == "00:59", "clock")
    expect(LiveEnding.quickEndDelay == 3 && LiveEnding.quickEnds(succeeded: true, enabled: true)
           && !LiveEnding.quickEnds(succeeded: false, enabled: true) && !LiveEnding.quickEnds(succeeded: true, enabled: false), "quick end only on completion")

    // Cover never stays on a cancelled run.
    expect(!CoverRunRules.effectiveRunning(running: true, navigationStopped: true, freshStart: false), "nav stop: leftovers are not 运行中")
    expect(CoverRunRules.effectiveRunning(running: true, navigationStopped: true, freshStart: true), "nav stop then a fresh start")
    expect(CoverRunRules.effectiveRunning(running: true, navigationStopped: false, freshStart: false), "normal run")
    expect(!CoverRunRules.effectiveRunning(running: false, navigationStopped: false, freshStart: true), "not running")
    let ended = Date(timeIntervalSince1970: 1_900_000_000)
    var record = CoverRunRecord(startedAt: ended.addingTimeInterval(-60))
    record.endedAt = ended
    record.outcome = .interrupted("已离开任务页面")
    let wait = CoverRunRules.nextRefresh(record: record, now: ended.addingTimeInterval(1))
    expect(wait != nil && abs(wait! - 2.1) < 1e-6, "refresh when the banner expires")
    expect(CoverRunRules.nextRefresh(record: record, now: ended.addingTimeInterval(5)) == nil, "nothing pending later")
    record.outcome = .failed("x")
    expect(CoverRunRules.nextRefresh(record: record, now: ended) == nil, "failures keep their window")
    let board = CoverRunBoard()
    let id = UUID()
    board.began(id, at: ended)
    board.ended(id, outcome: .interrupted("任务页面已结束"), at: ended)
    board.navigationStopped(id, at: ended)
    expect(board.records[id] == nil && board.navigationStops[id] != nil, "navigation clears an ended run's banner")
    board.began(id, at: ended)
    expect(board.navigationStops[id] == nil, "a new run clears the stop")
    board.navigationStopped(id, at: ended)
    expect(board.records[id] != nil, "a live run's record stays (it ends by itself)")
    board.ended(id, outcome: .stopped, at: ended)
    expect(board.navigationStops[id] == nil, "the end clears the stop")

    // 学习总览 parsing (read-only, no personal fields).
    let json = #"{"result":1,"channelList":[{"cpi":111,"content":{"id":222,"cpi":111,"isretire":0,"course":{"data":[{"id":333,"name":" 机械制图 ","teacherfactor":"老师"}]}}},{"content":{"id":444,"isretire":1,"course":{"data":[{"id":555,"name":"旧课"}]}}},{"content":{"id":"x","course":{"data":[{"id":666,"name":"坏数据"}]}}}]}"#
    let courses = StudyOverviewParse.courses(json: json)
    expect(courses == [StudyOverviewCourseRef(courseId: "333", classId: "222", cpi: "111", name: "机械制图")], "courses: retired / bad ids dropped")
    expect(StudyOverviewParse.courses(json: "<html>请登录</html>").isEmpty, "login page → nothing")
    expect(StudyOverviewParse.progress("已完成任务点: 12/40 ") == 0.3 && StudyOverviewParse.progress("已完成任务点：40/40") == 1 && StudyOverviewParse.progress("无") == nil, "progress")
    let work = #"{"ok":true,"rows":[{"title":"作业一","status":"未交","time":" 剩余 2 天 "},{"title":"作业二","status":"已完成","time":""},{"title":"","status":"未交"}]}"#
    let homework = StudyOverviewParse.rows(json: work, kind: .homework, course: "机械制图")
    expect(homework?.count == 1 && homework?.first?.name == "作业一" && homework?.first?.deadline == "剩余 2 天" && homework?.first?.course == "机械制图", "open homework only")
    let exams = StudyOverviewParse.rows(json: #"{"ok":true,"rows":[{"title":"期中","status":"未开始","time":"2026-12-30"},{"title":"小测","status":"已完成"},{"title":"旧考","status":"已结束"}]}"#, kind: .exam, course: "c")
    expect(exams?.map(\.name) == ["期中"], "open exams only")
    expect(StudyOverviewParse.rows(json: #"{"ok":false}"#, kind: .exam, course: "c") == nil, "failed script → nil (give up)")
    expect(StudyOverviewText.updated(ended, now: ended.addingTimeInterval(30)) == "刚刚更新" && StudyOverviewText.updated(ended, now: ended.addingTimeInterval(7200)) == "2 小时前更新", "updated text")
    let snapshot = StudyOverviewSnapshot(items: (homework ?? []) + (exams ?? []), updatedAt: ended)
    expect(snapshot.items(.homework).count == 1 && snapshot.items(.exam).count == 1 && snapshot.items(.course).isEmpty, "segments")
    for text in [StudyOverviewText.footer, StudyOverviewText.empty, StudyOverviewText.failed, StudyOverviewText.nothingOpen] {
        expect(!text.contains("你"), "学习总览 wording")
    }

    // Footers of this build are short; the guide covers the new rules.
    for footer in [SettingsFooters.motion, SettingsFooters.liveActivity, SettingsFooters.answerCache, SettingsFooters.answerFlow, StudyOverviewText.footer] {
        expect(footer.count <= 50, "b30 footer short: \(footer)")
    }
    let guide = UsageGuide.allText
    for phrase in ["回到前台时显示欢迎", "默认 3 分钟", "最多提示 3 秒", "不会一直停在已取消", "课程网页永远不加动画", "减弱动态效果", "不发送任何通知"] {
        expect(guide.contains(phrase), "guide explains \(phrase)")
    }
}


// MARK: 1.2 (31) — 全部动画 master, settings sub-pages, icon choreography, 实时题号

do {
    // 「全部动画」: off → every motion switch effectively off, stored values untouched; on → restored.
    var f = FeaturesConfig()
    f.coverParallax = true
    f.livelyText = false
    let stored = f
    let motionKeys = FeatureCatalog.entries.filter(\.isMotion).map(\.key)
    let before = motionKeys.map { f.motion($0, reduceMotion: false) }
    expect(f.allMotion && FeaturesConfig().allMotion && FeaturesConfig().settingsIconMotion && FeaturesConfig().liveQuestion, "new switches default on")
    f.allMotion = false
    for key in motionKeys {
        expect(!f.motion(key, reduceMotion: false), "master off → \(FeatureCatalog.entry(key)!.title) off")
    }
    expect(f.motion(\.haptics, reduceMotion: false), "haptics are not an animation (master off keeps them)")
    expect(f.motion(\.liveVideo, reduceMotion: false) && f.motion(\.answerCache, reduceMotion: false), "data switches unaffected")
    expect(!f.animates(reduceMotion: false) && !f.animationSetting(true, reduceMotion: false), "页面入场动画 / 背景流动 off with the master")
    var restoredCheck = f
    restoredCheck.allMotion = true
    expect(restoredCheck == stored, "sub-switch values kept while the master is off")
    expect(motionKeys.map { restoredCheck.motion($0, reduceMotion: false) } == before, "master on → the stored choices apply again")
    expect(!restoredCheck.motion(\.livelyText, reduceMotion: false) && restoredCheck.motion(\.coverParallax, reduceMotion: false), "restored values are the user's")
    // Round trip through the stored JSON with the master off keeps every sub-value.
    let encoded = try! JSONDecoder().decode(FeaturesConfig.self, from: try! JSONEncoder().encode(f))
    expect(encoded == f && !encoded.allMotion && encoded.coverParallax && !encoded.livelyText, "master off persists with sub-values")
    // Reduce Motion still overrides with the master on.
    expect(!stored.motion(\.numberRoll, reduceMotion: true) && !stored.animates(reduceMotion: true), "Reduce Motion overrides")
    // Greyed-out rows: motion sub-switches only; the master itself and non-motion switches stay editable.
    expect(!f.subSwitchEnabled(\.livelyText) && f.subSwitchEnabled(\.allMotion) && f.subSwitchEnabled(\.haptics) && f.subSwitchEnabled(\.liveQuestion), "sub-switch enabled state")
    expect(stored.subSwitchEnabled(\.livelyText), "enabled while master on")
    // b30 configs (no new keys) decode with the new switches on.
    let b30Config = try! JSONDecoder().decode(FeaturesConfig.self, from: Data(#"{"livelyText":false,"coverParallax":true}"#.utf8))
    expect(b30Config.allMotion && b30Config.settingsIconMotion && b30Config.liveQuestion && !b30Config.livelyText && b30Config.coverParallax, "b30 config migrates")
    expect(FeatureCatalog.motionSubEntries.count == 19 && !FeatureCatalog.motionSubEntries.contains { $0.id == "allMotion" }, "动画 sub-switches")
    expect(FeatureCatalog.entry(\.symbolMotion)!.title == "封面图标动效" && FeatureCatalog.entry(\.settingsIconMotion)!.title == "图标动效", "two icon switches, distinct titles")

    // Settings layout: every stored setting on exactly one page, ids / titles unique per page.
    let items = SettingsLayout.items
    expect(Set(items.map(\.id)).count == items.count, "each row once (\(items.count) rows)")
    for key in SettingsLayout.storedSettings {
        let count = items.filter { $0.id == key }.count
        expect(count == 1, "\(key) reachable exactly once (\(count))")
    }
    for entry in FeatureCatalog.entries where entry.id != "answerCache" {
        expect(items.filter { $0.id == entry.id && $0.isFeature }.count == 1, "switch \(entry.title) on one page")
    }
    expect(!items.contains { $0.id == "answerCache" }, "本地答案缓存 stays on the AI 设置 tab")
    for page in SettingsPage.allCases {
        expect(!SettingsLayout.items(on: page).isEmpty, "\(page.title) has rows")
        let titles = SettingsLayout.items(on: page).map(\.title)
        expect(Set(titles).count == titles.count, "\(page.title) unique titles")
    }
    expect(SettingsPage.rootGroups.flatMap { $0 } == SettingsPage.allCases && SettingsPage.rootTitles.count == SettingsPage.rootGroups.count, "root lists every page once")
    expect(SettingsPage.allCases.map(\.title) == ["账号", "运行", "AI", "动画", "实时活动", "欢迎区与外观", "隐私与数据", "关于"], "page titles")
    expect(SettingsLayout.sections(on: .motion).first == SettingsLayout.masterSection
           && SettingsLayout.featureIDs(on: .motion, section: SettingsLayout.masterSection) == ["allMotion"], "全部动画 at the top of 动画")
    expect(SettingsLayout.featureIDs(on: .motion, section: SettingsLayout.iconMotionSection).first == "settingsIconMotion", "图标动效 on 动画")
    expect(SettingsLayout.featureIDs(on: .liveActivity, section: SettingsLayout.liveSection).contains("liveQuestion"), "实时题号 on 实时活动")
    expect(SettingsLayout.featureIDs(on: .run, section: SettingsLayout.courseSection) == ["studyOverview"], "学习总览 switch on 运行")
    for id in ["guide", "releaseHistory", "disclaimer", "version", "aboutApp"] {
        expect(SettingsLayout.items(on: .about).contains { $0.id == id }, "关于 keeps \(id) reachable")
    }
    // Motion rows of the page cover exactly the motion switches + the three older animation settings.
    let motionIDs = Set(SettingsLayout.items(on: .motion).map(\.id))
    expect(motionIDs == Set(FeatureCatalog.entries(in: .motion).map(\.id)).union(["pageAnimations", "animationSpeed", "backgroundFlow"]), "动画 page rows")
    for footer in [SettingsPageFooters.root, SettingsPageFooters.run, SettingsPageFooters.ai, SettingsPageFooters.master,
                   SettingsPageFooters.privacy, SettingsPageFooters.readCountdown, SettingsPageFooters.iconMotion, SettingsFooters.welcome] {
        expect(footer.count <= 50 && !footer.contains("你"), "short footer: \(footer)")
    }

    // Icon choreography: every animated icon has its own, multi-part, short, settling choreography.
    let used = IconChoreography.usedSymbols
    expect(used.count >= 60, "animated icons (\(used.count))")
    for symbol in used {
        guard let c = IconChoreography.choreo(symbol) else { expect(false, "\(symbol) has a choreography"); continue }
        expect(c.parts >= 2, "\(symbol): more than one move (\(c.parts))")
        expect(!(c.parts == 1 && c.steps.first?.fx == .bounceUp), "\(symbol): not a generic bounce")
        expect(c.duration > 0.3 && c.duration <= 1.5, "\(symbol): \(c.duration) s")
        for track in [c.rotation, c.x, c.y] where !track.isEmpty {
            expect(track.last!.value == 0, "\(symbol): transform ends at rest")
        }
        if !c.scale.isEmpty { expect(c.scale.last!.value == 1, "\(symbol): scale ends at 100 %") }
        if let swap = c.swap { expect(swap.back > swap.at && swap.symbol != symbol, "\(symbol): morph returns") }
        expect(!c.summary.isEmpty && !c.summary.contains("你"), "\(symbol): described")
    }
    let summaries = used.compactMap { IconChoreography.choreo($0)?.summary }
    expect(Set(summaries).count == summaries.count, "every icon's animation is its own")
    for id in SettingsLayout.items.filter({ !$0.isFeature && $0.id != "accounts" && $0.id != "clearWebData" && $0.id != "factoryReset" }).map(\.id) {
        expect(SettingsSymbols.fixedRows[id] != nil, "row \(id) has an icon")
    }
    expect(IconChoreography.choreo("info.circle.fill")!.steps.map(\.fx) == [.draw, .bounceDown], "关于: stem draws, dot drops and bounces")
    expect(IconChoreography.choreo("gauge.with.needle")!.rotation.contains { $0.value > 0 } && IconChoreography.choreo("gauge.with.needle")!.rotation.contains { $0.value < 0 }, "needle overshoots")

    // 实时题号 — 1.2 (32): questions actually FILLED so far, 「已答 n 题 · 还差 m−n 题」, compact n/m.
    let exam = LiveQuestion.make(step: "填写第 12/40 题", pageFilled: 0, pageTotal: 0)
    expect(exam == LiveQuestion(current: 12, answered: 11, total: 40), "exam filling question 12 → 11 filled")
    expect(exam?.compact == "11/40" && exam?.line == "已答 11 题 · 还差 29 题" && abs((exam?.fraction ?? 0) - 11.0 / 40) < 1e-9, "exam texts")
    expect(LiveQuestion.make(step: "填写第 1/40 题", pageFilled: 0, pageTotal: 0)?.compact == "0/40", "exam starts at 0, never at the total")
    expect(LiveQuestion.make(step: "采集第 3/20 题", pageFilled: 0, pageTotal: 0) == nil, "collect phase is not answering")
    expect(LiveQuestion.make(step: "第 2 个 · 视频", pageFilled: 0, pageTotal: 0) == nil, "no question while not answering")
    expect(LiveQuestion.make(step: "填写第 0/40 题", pageFilled: 0, pageTotal: 0) == nil && LiveQuestion.make(step: "填写第 41/40 题", pageFilled: 0, pageTotal: 0) == nil
           && LiveQuestion.make(step: "填写第 x/40 题", pageFilled: 0, pageTotal: 0) == nil, "only real numbers")
    expect(LiveQuestion.make(step: "填写第 3/20 题", pageFilled: 20, pageTotal: 20)?.answered == 2, "考试 own fill state wins")
    expect(LiveQuestion.make(step: nil, pageFilled: 50, pageTotal: 40)?.answered == 40, "filled clamped")
    expect(LiveQuestion(current: nil, answered: 40, total: 40).line == "已答 40 题 · 还差 0 题", "all filled")
    // 作业 (user IMG_0353 / 17:33 / 17:34): the exact stages 「AI 答题」 → 「填写答案」 → page confirm.
    var counter = PageFillCounter(total: 40)
    func workState(_ step: String) -> LiveQuestion? { LiveQuestion.make(step: step, pageFilled: counter.filled, pageTotal: counter.total) }
    expect(workState("AI 答题")?.compact == "0/40" && workState("AI 答题")?.line == "已答 0 题 · 还差 40 题", "作业 starts at 0 / 40")
    counter.answersReturned(38)    // model answered 38; 2 unsupported / failed the self-check → not given
    expect(workState("填写答案")?.compact == "0/40", "answers handed over are not filled yet (no jump to the total)")
    counter.pageConfirmed()        // page's confirm after filling
    let filled = workState("填写答案")
    expect(filled?.compact == "38/40" && filled?.line == "已答 38 题 · 还差 2 题" && abs((filled?.fraction ?? 0) - 0.95) < 1e-9, "filled = answers given; skipped ones not counted")
    counter.pageConfirmed()
    expect(counter.filled == 38, "a second confirm does not count again")
    var over = PageFillCounter(total: 10)
    over.answersReturned(99)
    over.pageConfirmed()
    expect(over.filled == 10, "never more than the page's questions")
    expect(LiveQuestion.make(step: "填写答案", pageFilled: 0, pageTotal: 0) == nil, "nothing known → nothing shown")

    // 学习总览 lives in 进度 now; the guide says so.
    expect(FeatureCatalog.entry(\.studyOverview)!.what.contains("「进度」页") && !FeatureCatalog.entry(\.studyOverview)!.what.contains("工具栏"), "学习总览 in 进度")
    let guide31 = UsageGuide.allText
    for phrase in ["全部动画", "图标动效", "实时题号", "设置 › 动画", "设置 › AI", "设置页的分组", "设置 › 运行 › 跳过读秒", "设置 › 隐私与数据 › 日志级别"] {
        expect(guide31.contains(phrase), "guide explains \(phrase)")
    }
    expect(!guide31.contains("课程页工具栏多一个"), "guide no longer points to the toolbar")

    // 1.2 (32): every choreography plays as a clip of whole-glyph keyframes (no SF Symbols effects):
    // each channel starts at rest (restart = frame 0) and ends at rest (finished = normal icon).
    for (symbol, c) in IconChoreography.table {
        let clip = IconClip.make(c)
        for channel in IconClip.Channel.allCases {
            let keys = clip.keys(channel)
            expect(keys.first.map { $0.value == channel.rest && $0.duration == IconClip.restKey } ?? false, "\(symbol): \(channel) starts at rest")
            expect(keys.last.map { abs($0.value - channel.rest) < 0.0001 || (channel == .fxRotation && abs($0.value) < 0.0001) } ?? false, "\(symbol): \(channel) ends at rest")
        }
        expect(clip.duration > 0.3 && clip.duration < 3, "\(symbol): clip length \(clip.duration)")
        let draws = c.steps.contains { $0.fx == .draw }
        expect(draws == (clip.reveal.count > 1), "\(symbol): draw-on → reveal mask")
        expect(clip.swapSymbol == c.swap?.symbol, "\(symbol): morph → cross-fade")
        if !c.steps.isEmpty {
            let moving = [clip.fxRotation, clip.fxScale, clip.fxX, clip.fxY, clip.opacity, clip.reveal].contains { $0.count > 1 }
            expect(moving, "\(symbol): its effects become clip keys")
        }
    }
    // Two effects on one channel never overlap: the second starts when the first ends.
    let seq = IconClip.timeline(0, [(0, [IconKey(value: 5, duration: 0.3, spring: false), IconKey(value: 0, duration: 0.3, spring: false)]),
                                    (0.2, [IconKey(value: 3, duration: 0.2, spring: false), IconKey(value: 0, duration: 0.2, spring: false)])])
    expect(seq.map(\.value) == [0, 5, 0, 3, 0] && abs(seq.reduce(0) { $0 + $1.duration } - (0.001 + 1.0)) < 0.0001, "clip channel serialises effects")

    // Dialog sizes (user IMG_0351): confirm card box ≤ 75 % of the layer; sheets = content + bar.
    expect(ConfirmCardLayout.box(container: 874) == 655 && ConfirmCardLayout.box(container: 0) == nil, "confirm card cap 75 %")
    expect(SheetFit.height(content: 180.2, chrome: 64, fallback: 280) == 245 && SheetFit.height(content: 0, chrome: 64, fallback: 280) == 280, "sheet = content + chrome")
}

do {
    // 1.2 (33) — IconMotion: two knobs, applied to every glyph clip.
    let amplitude: Double = IconMotion.amplitude
    let pace: Double = IconMotion.pace
    expect(amplitude == 1.6, "icon amplitude 1.6×")
    expect(pace == 1.5, "icon pace 1.5×")
    expect(abs(IconMotion.springResponse - 0.75) < 1e-9, "springs slowed with the pace")
    let angle: Double = IconMotion.amplify(20, channel: .rotation, amplitude: 1.6)
    let turn: Double = IconMotion.amplify(360, channel: .fxRotation, amplitude: 1.6)
    expect(abs(angle - 32) < 1e-9, "angles grow")
    expect(turn == 360, "whole turns stay whole")
    let grown: Double = IconMotion.amplify(1.1, channel: .scale, amplitude: 1.6)
    let floor: Double = IconMotion.amplify(0.3, channel: .scale, amplitude: 1.6)
    expect(abs(grown - 1.16) < 1e-9, "scale deviation grows")
    expect(floor == 0.02, "scale never below 0.02")
    let shift: Double = IconMotion.amplify(-4, channel: .fxY, amplitude: 1.6)
    let fade: Double = IconMotion.amplify(0.45, channel: .opacity, amplitude: 1.6)
    expect(abs(shift + 6.4) < 1e-9, "offsets grow")
    expect(fade == 0.45, "fades do not")
    for (symbol, c) in IconChoreography.table {
        let base = IconClip.base(c)
        let played = IconClip.make(c)
        expect(abs(played.duration - base.duration * IconMotion.pace) < 0.01, "\(symbol): 1.5× slower")
        func peak(_ clip: IconClip) -> Double {
            var best = 0.0
            for key in clip.rotation + clip.fxRotation where abs(key.value) < 180 { best = max(best, abs(key.value)) }
            return best
        }
        expect(abs(peak(played) - peak(base) * IconMotion.amplitude) < 0.0001, "\(symbol): 1.6× bigger")
    }
    // Redesigned glyph clips: anticipation → action → settle, several beats.
    for symbol in ["questionmark.circle", "waveform.path.ecg", "chart.bar", "hand.raised", "list.bullet.indent", "timer", "book.pages"] {
        let c = IconChoreography.choreo(symbol)!
        let beats = [c.rotation, c.scale, c.x, c.y].map(\.count).max() ?? 0
        expect(beats >= 4 && c.parts >= 2, "\(symbol): multi-beat clip (\(beats))")
    }

    // 1.2 (36) — the 免责声明 hand traced from SF Symbols hand.raised(.fill) (设置 › 关于 badge hand.raised.fill, 关于 uXueScript
    // hand.raised outline), waving like Telegram's hand: springy rise, thumb then index → pinky pop out, anticipation, 2½ swings.
    expect(SettingsSymbols.symbol("disclaimer") == "hand.raised.fill" && SettingsSymbols.aboutFeatures.contains("hand.raised"), "免责声明 rows use the hand")
    func firstMove(_ part: IconPart, _ channel: PartChannel) -> Double {
        guard let track = part.tracks[channel] else { return .infinity }
        var t = 0.0
        for seg in track.segs { if seg.to != nil { return t }; t += seg.duration }
        return .infinity
    }
    guard let handFill = PartIconLibrary.icon("hand.raised.fill"), let handLine = PartIconLibrary.icon("hand.raised") else {
        fatalError("hand icons missing")
    }
    for hand in [handFill, handLine] {
        expect(hand.parts.map(\.name) == ["手掌", "拇指", "食指", "中指", "无名指", "小指"], "\(hand.symbol): palm, thumb, four fingers")
    }
    // Filled: one style, SF proportions — slim round-tipped fingers (capsules), middle tallest, thumb on the right.
    expect(handFill.parts.allSatisfy { $0.style == .fill }, "hand.raised.fill: all filled")
    var tops: [String: Double] = [:]
    for part in handFill.parts.dropFirst(2) {
        guard case .rrect(let x, let y, let w, let h, let r) = part.path[0] else { expect(false, "\(part.name): capsule"); continue }
        expect(abs(r - w / 2) < 0.01 && w > 1.5 && w < 2.1 && h > 4 * w, "\(part.name): slim, long, round tip (\(w) × \(h))")
        tops[part.name] = y
        _ = x
    }
    let middleTop = tops["中指"] ?? 0, ringTop = tops["无名指"] ?? 0, indexTop = tops["食指"] ?? 0, pinkyTop = tops["小指"] ?? 0
    expect(middleTop < ringTop && middleTop < indexTop, "middle finger tallest")
    expect(ringTop < pinkyTop && indexTop < pinkyTop, "pinky shortest")
    func maxX(_ cmds: [PartPathCmd]) -> Double {
        cmds.reduce(0.0) { best, cmd in
            switch cmd {
            case .move(let x, _), .line(let x, _), .quad(_, _, let x, _): return max(best, x)
            default: return best
            }
        }
    }
    expect(maxX(handFill.parts[1].path) > maxX(handFill.parts[0].path) && maxX(handFill.parts[1].path) > 18, "thumb on the right, angled out")
    // Outline: thin strokes like the system's regular weight.
    expect(handLine.parts.allSatisfy { $0.style == .stroke(1) }, "hand.raised: one thin outline stroke")
    for symbol in ["hand.raised.fill", "hand.raised"] {
        guard let played = PartIconLibrary.played[symbol] else { continue }
        let parts = played.parts
        let palm = parts[0]
        // The same motion for both drawings.
        expect(parts.map(\.tracks) == PartIconLibrary.played[symbol == "hand.raised" ? "hand.raised.fill" : "hand.raised"]!.parts.map(\.tracks),
               "\(symbol): same motion as the other 免责声明 icon")
        // Springy rise of the whole hand.
        expect((palm.tracks[.y]?.start ?? 0) > 3 && palm.tracks[.y]?.segs.first?.curve == .spring, "\(symbol): springy rise")
        // Thumb first, then index → pinky pop out with a spring (scale overshoot), staggered.
        let pops = parts.dropFirst().map { firstMove($0, .scale) }
        expect(pops == pops.sorted() && Set(pops).count == 5, "\(symbol): thumb, then index → pinky (\(pops))")
        expect(parts.dropFirst().allSatisfy { part in part.tracks[.scale]!.segs.contains { $0.curve == .spring && $0.to == 1 } }, "\(symbol): each pops with a bounce")
        // Wave around the wrist: anticipation the other way, then 2½ swings with decreasing amplitude, after the cascade.
        let keys = palm.tracks[.rotation]!.segs.compactMap(\.to)
        expect(keys.count >= 5 && keys[0] > 0 && keys[1] < 0, "\(symbol): anticipation before the first swing (\(keys))")
        let swings = Array(keys.dropFirst().dropLast())
        expect(swings.count >= 3 && zip(swings, swings.dropFirst()).allSatisfy { $0 * $1 < 0 && abs($1) < abs($0) }, "\(symbol): alternating, damped swings")
        expect(abs(swings[0]) > 14 && abs(swings[0]) < 22, "\(symbol): big but friendly first swing (\(swings[0])°)")
        let waveStart = firstMove(palm, .rotation)
        let cascadeEnd = parts.dropFirst().map { $0.tracks[.scale]!.duration }.max() ?? 0
        expect(waveStart >= cascadeEnd - 0.0001, "\(symbol): waves once the fingers are out")
        // Fingers flex with each swing (their own angle differs from the palm's), and stay attached: at every frame each
        // finger's base pivot lands where the palm's wave carries it.
        for part in parts.dropFirst(2) {
            let flexes = stride(from: waveStart, through: played.duration, by: 0.02).contains { abs(part.value(.rotation, at: $0) - palm.value(.rotation, at: $0)) > 0.8 }
            expect(flexes, "\(symbol) \(part.name): flexes with the swing")
        }
        for t in stride(from: waveStart, through: played.duration, by: 0.05) {
            let a = palm.value(.rotation, at: t) * Double.pi / 180
            for part in parts.dropFirst() {
                let vx = part.ax - palm.ax, vy = part.ay - palm.ay
                let ex = palm.ax + vx * cos(a) - vy * sin(a) + palm.value(.x, at: t)
                let ey = palm.ay + vx * sin(a) + vy * cos(a) + palm.value(.y, at: t)
                let gx = part.ax + part.value(.x, at: t), gy = part.ay + part.value(.y, at: t)
                expect(abs(ex - gx) < 0.45 && abs(ey - gy) < 0.45, "\(symbol) \(part.name): stays on the palm at \(t)")
            }
        }
        expect(played.duration >= 1.8 && played.duration <= 2.1, "\(symbol): lively but unhurried (\(played.duration) s)")
    }
    expect(handFill.parts.map { [$0.ax, $0.ay] } == handLine.parts.map { [$0.ax, $0.ay] }, "same pivots in both drawings")

    // 1.2 (33) — part-drawn icons (Telegram-like: separate parts, staggered, overshoot, soft settle).
    // 1.2 (35): every icon is part-drawn (20 of 1.2 (33) + 65 more).
    let partSymbols = PartIconLibrary.icons.map(\.symbol)
    expect(Set(partSymbols).count == 87 && PartIconLibrary.icons.count == 87, "87 part icons (\(PartIconLibrary.icons.count))")
    expect(PartIconLibrary.b37Symbols == ["dock.rectangle"], "1.3 Beta (37): 「Telegram 式底栏」 row icon")
    expect(PartIconLibrary.extraSymbols.count == 66, "66 new part icons (65 in 1.2 (35) + sunrise.fill in 1.3 (46))")
    for symbol in IconChoreography.usedSymbols {
        expect(PartIconLibrary.icon(symbol) != nil, "\(symbol): drawn as a part icon (no whole-glyph shake left)")
    }
    for row in IconRowCatalog.rows where !row.symbol.hasPrefix("(") {
        expect(PartIconLibrary.icon(row.symbol) != nil, "\(row.page) 「\(row.title)」: part icon")
    }
    // 1.3 Beta (44): AI 设置 fixed icons are unique; only the dynamic model list keeps one glyph (and changes colour per row).
    let aiRows = IconRowCatalog.rows.filter { $0.page == "AI 设置（标签页）" }
    let aiFixed = aiRows.filter { $0.title != "模型（每个条目）" }
    expect(aiFixed.count >= 17, "AI settings has all fixed rows (\(aiFixed.count))")
    expect(Set(aiFixed.map(\.symbol)).count == aiFixed.count, "AI settings fixed icons are unique")
    expect(!aiFixed.contains { $0.symbol == "square.stack.3d.up.fill" }, "model glyph is reserved for the dynamic model list")
    expect(Set(PartIconLibrary.rootSymbols) == Set(SettingsPage.allCases.map(\.symbol)), "every 设置 root row is part-drawn")
    var motionRowSymbols = Set<String>(SettingsSymbols.fixedRows.values)
    for entry in FeatureCatalog.entries where entry.group == .motion { motionRowSymbols.insert(entry.symbol) }
    expect(PartIconLibrary.motionSymbols.allSatisfy { motionRowSymbols.contains($0) }, "动画 page rows")
    for symbol in partSymbols {
        guard let icon = PartIconLibrary.icon(symbol), let played = PartIconLibrary.played[symbol] else { expect(false, "\(symbol) has a drawing"); continue }
        expect(icon.parts.count >= 2 && icon.parts.count <= 6 && icon.movingParts >= 2, "\(symbol): 2–6 parts that move (\(icon.parts.count))")
        expect(Set(icon.parts.map(\.name)).count == icon.parts.count, "\(symbol): named parts")
        expect(played.duration >= 0.75 && played.duration <= (symbol.hasPrefix("hand.raised") ? 2.1 : 1.6), "\(symbol): ~0.8–1.5 s, the waving 免责声明 hand ≤ 2.1 s (\(played.duration))")
        expect(abs(played.duration - icon.duration * IconMotion.pace) < 0.0001, "\(symbol): played at IconMotion.pace")
        expect(!icon.summary.isEmpty && !icon.summary.contains("你"), "\(symbol): described")
        for part in played.parts {
            for (channel, track) in part.tracks {
                let rest = channel == .opacity ? part.restOpacity : channel.rest
                expect(abs(track.end - rest) < 0.0001, "\(symbol) \(part.name): \(channel) ends at rest")
                expect(abs(track.value(at: played.duration + 1) - rest) < 0.0001, "\(symbol) \(part.name): \(channel) rests after the clip")
                if channel == .trim { expect(part.style != .fill, "\(symbol) \(part.name): draws in only as a stroke") }
            }
            expect(part.pose(at: played.duration + 0.01) == part.rest, "\(symbol) \(part.name): end frame = the static icon")
            expect(!part.path.isEmpty, "\(symbol) \(part.name): has a drawing")
        }
        // Frame 0 is not the static icon (the clip visibly starts from its first frame) …
        expect(played.parts.contains { $0.pose(at: 0) != $0.rest }, "\(symbol): starts away from rest")
        // … and parts are staggered: not every moving part starts at t = 0.
        var starts: [Double] = []
        for part in played.parts {
            var first = Double.infinity
            for track in part.tracks.values {
                var t = 0.0
                for seg in track.segs {
                    if seg.to != nil { first = min(first, t); break }
                    t += seg.duration
                }
            }
            if first.isFinite { starts.append(first) }
        }
        expect(Set(starts.map { ($0 * 100).rounded() }).count >= 2, "\(symbol): staggered parts")
    }
    // 1.3 Beta (43): 「回到前台时显示欢迎」 — iOS 隐私 gesture hand (SF Symbols hand.raised.fill) + four side arcs.
    if let wave = PartIconLibrary.icon("hand.wave.fill"), let playedWave = PartIconLibrary.played["hand.wave.fill"] {
        expect(wave.parts.count == 5 && wave.parts[0].name == "手掌", "b42 wave: one hand + four arcs")
        expect(wave.parts.filter { $0.style == .fill }.count == 1, "b42 wave: hand is a single filled silhouette")
        expect(wave.parts[0].tracks[.rotation]?.start == 0 && abs(wave.parts[0].value(.rotation, at: 0.12) - 18) < 0.01
               && abs(wave.parts[0].value(.rotation, at: 0.26) + 16) < 0.01, "b42 wave: rocks right then left")
        expect(wave.parts.dropFirst().allSatisfy { $0.restOpacity == 0 && $0.tracks[.opacity] != nil && $0.tracks.count == 1 },
               "b42 wave: arcs only flash (opacity) and rest hidden")
        expect(wave.parts[1].value(.opacity, at: 0.11) > 0.9 && wave.parts[3].value(.opacity, at: 0.11) < 0.05,
               "b42 wave: right arcs flash on the right swing")
        expect(wave.parts[3].value(.opacity, at: 0.25) > 0.9 && wave.parts[1].value(.opacity, at: 0.25) < 0.5,
               "b42 wave: left arcs flash on the left swing")
        expect(wave.parts[0].path.count >= 45, "b43 wave: palm + thumb + four round-tipped fingers in one filled path")
        expect(wave.parts[0].tracks[.scale] != nil && (wave.parts[0].value(.scale, at: 20) - 1) < 0.001, "b43 wave: settles at 1× scale")
        expect(abs(playedWave.duration - wave.duration * IconMotion.pace) < 0.0001, "b43 wave: same pipeline pace as every icon")
    } else {
        expect(false, "b42 wave icon exists")
    }
    expect(Set(PartIconLibrary.icons.map(\.summary)).count == PartIconLibrary.icons.count, "every drawing moves its own way")
    // Curves and tracks.
    for curve in [PartCurve.linear, .easeOut, .easeInOut, .spring, .bounce] {
        expect(curve.ease(0) == 0 && abs(curve.ease(1) - 1) < 1e-12, "\(curve) 0 → 1")
    }
    let overshoot = stride(from: 0.0, through: 1.0, by: 0.01).map { PartCurve.spring.ease($0) }.max() ?? 0
    expect(overshoot > 1.05 && overshoot < 1.2, "spring overshoots softly (\(overshoot))")
    // 1.3 Beta (40): bounce overshoots more and swings back below 1 once (visible), continuous at 1.
    let bounceCurve = stride(from: 0.0, through: 1.0, by: 0.005).map { PartCurve.bounce.ease($0) }
    expect((bounceCurve.max() ?? 0) > 1.15 && (bounceCurve.max() ?? 0) < 1.3, "bounce overshoots ~24 %")
    expect(bounceCurve.dropFirst(100).contains { $0 < 0.97 }, "bounce swings back once")
    expect(abs(PartCurve.bounce.ease(0.9999) - 1) < 0.01, "bounce lands continuously")
    let segs: [PartSeg] = [PartSeg(to: nil, duration: 0.2, curve: .linear), PartSeg(to: 10, duration: 0.2, curve: .linear),
                           PartSeg(to: 0, duration: 0.2, curve: .spring)]
    let track = PartTrack(start: 0, segs: segs)
    expect(track.value(at: 0.1) == 0, "hold")
    expect(abs(track.value(at: 0.3) - 5) < 1e-9, "move")
    expect(abs(track.value(at: 0.4) - 10) < 1e-9, "reach")
    expect(track.value(at: 1) == 0, "settle")
    expect(abs(track.duration - 0.6) < 1e-9, "track length")
    let bigger = track.scaled(.rotation, amplitude: 1.6, pace: 1.5)
    expect(abs(bigger.value(at: 0.6) - 16) < 1e-9, "track 1.6× bigger")
    expect(abs(bigger.duration - 0.9) < 1e-9, "track 1.5× slower")
    let spin = PartTrack(start: 0, segs: [PartSeg(to: 360, duration: 0.5, curve: .easeInOut), PartSeg(to: 0, duration: 0.001, curve: .linear)])
        .scaled(.rotation, amplitude: 1.6, pace: 1.5)
    expect(spin.segs[0].to == 360, "a whole turn stays a whole turn")
    expect(PartTrack(start: 0, segs: [PartSeg(to: 1, duration: 0.2, curve: .spring)]).scaled(.scale, amplitude: 1.6, pace: 1).start == 0, "pop from nothing stays nothing")

    // 1.2 (33) — visibility gate: only rows really on screen play, once per visit, never while scrolling.
    expect(IconVisibilityGate.fraction(minY: 100, maxY: 120, top: 0, bottom: 800) == 1, "fully visible")
    expect(IconVisibilityGate.fraction(minY: 790, maxY: 810, top: 0, bottom: 800) == 0.5, "half below the fold")
    expect(IconVisibilityGate.fraction(minY: 900, maxY: 920, top: 0, bottom: 800) == 0, "below the fold")
    expect(abs(IconVisibilityGate.fraction(minY: 80, maxY: 100, top: 91, bottom: 800) - 0.45) < 1e-9, "under the navigation bar")
    expect(IconVisibilityGate.fraction(minY: 10, maxY: 30, top: 0, bottom: 0) == 0, "no viewport yet → not visible")
    expect(IconVisibilityGate.measured(minY: 10, maxY: 30, top: 0, bottom: 0) == nil, "no viewport yet → no decision (1.2 (34))")
    var gate = IconVisibilityGate()
    expect(gate.update(fraction: 0, scrolling: false) == .stay && !gate.visible, "off-screen row: nothing")
    expect(gate.update(fraction: 0.5, scrolling: false) == .stay, "50 % visible is not enough")
    expect(gate.update(fraction: 0.6, scrolling: false) == .schedule, "60 % visible → schedule")
    expect(gate.update(fraction: 0.9, scrolling: false) == .stay, "no second schedule while visible")
    expect(gate.update(fraction: 0.2, scrolling: false) == .cancel && !gate.played, "left before its start → cancelled, not played")
    expect(gate.update(fraction: 1, scrolling: false) == .schedule, "back on screen → schedule again")
    gate.fired()
    expect(gate.update(fraction: 0, scrolling: false) == .stay && gate.update(fraction: 1, scrolling: false) == .stay, "played once per visit")
    expect(gate.newVisit(scrolling: false) == .schedule, "new visit with the row on screen → plays again")
    var scroll = IconVisibilityGate()
    expect(scroll.update(fraction: 1, scrolling: true) == .stay && scroll.pending, "visible while scrolling → waits")
    expect(scroll.scrollChanged(scrolling: true) == .stay, "still scrolling")
    expect(scroll.scrollChanged(scrolling: false) == .schedule && !scroll.pending, "scroll settled → schedule")
    expect(scroll.scrollChanged(scrolling: true) == .cancel, "a scroll before the start cancels it (never during a scroll)")
    expect(scroll.scrollChanged(scrolling: false) == .schedule, "… and it starts once the scroll settles")
    var passBy = IconVisibilityGate()
    _ = passBy.update(fraction: 1, scrolling: true)
    _ = passBy.update(fraction: 0, scrolling: true)
    expect(passBy.scrollChanged(scrolling: false) == .stay && !passBy.played, "scrolled past during a fling → never plays")
    var hidden = IconVisibilityGate()
    expect(hidden.newVisit(scrolling: false) == .stay, "new visit, row off-screen → nothing")
    var visitScrolling = IconVisibilityGate()
    _ = visitScrolling.update(fraction: 1, scrolling: false)
    visitScrolling.fired()
    expect(visitScrolling.newVisit(scrolling: true) == .stay && visitScrolling.pending && visitScrolling.scrollChanged(scrolling: false) == .schedule,
           "new visit while scrolling → after it settles")

    // 1.2 (34) — pushed page, no scroll: MUST fire (b33: sub-page icons never started).
    // The first measurements arrive before the page's viewport is known (nil → no decision), then the
    // band is known and the row is inside it; the page's push may make the row disappear / appear once;
    // the page's visit begins (onAppear) — the start is scheduled exactly once and nothing cancels it.
    var pushed = IconVisibilityGate()
    expect(pushed.update(fraction: IconVisibilityGate.measured(minY: 162, maxY: 190, top: 0, bottom: 0), scrolling: false) == .stay,
           "pushed: viewport not known yet → waits")
    let band = (top: 0.0, bottom: 874.0)
    let first = IconVisibilityGate.measured(minY: 162, maxY: 190, top: band.top, bottom: band.bottom)
    expect(first == 1, "pushed: the first row (162–190 pt, right under the inline bar) is fully inside the window band")
    expect(pushed.update(fraction: first, scrolling: false) == .schedule, "pushed: first row → schedule")
    expect(pushed.newVisit(scrolling: false) == .stay && pushed.scheduled, "pushed: visit begins → the pending start is kept, not doubled")
    expect(pushed.disappeared() == .cancel && pushed.appeared() == .schedule, "pushed: a disappear / appear during the push re-schedules")
    expect(pushed.update(fraction: nil, scrolling: false) == .stay && pushed.visible, "pushed: viewport briefly unknown → keeps the row visible")
    pushed.fired()
    expect(pushed.played && !pushed.scheduled, "pushed, no scroll: fired")
    // Back from a sub-page: the row kept its measurement → plays again on the new visit (b33 never did).
    expect(pushed.disappeared() == .stay, "pushed over by a sub-page")
    expect(pushed.appeared() == .stay && pushed.newVisit(scrolling: false) == .schedule, "back on the page → plays again")
    // b33 regression: the inset counted twice put the band's top below the first rows.
    let b33Band = IconVisibilityGate.measured(minY: 162 - 106, maxY: 190 - 106, top: 106, bottom: 874 - 106)
    expect(b33Band == 0, "b33 maths: the first row never reached 60 % (documents the bug)")
    // Every page's rows go through this same gate: simulate it for every catalogued row (push, no scroll).
    var pageRows: [String: Int] = [:]
    for (index, row) in IconRowCatalog.rows.enumerated() {
        pageRows[row.page, default: 0] += 1
        let top = 120.0 + Double(index % 8) * 56
        var rowGate = IconVisibilityGate()
        _ = rowGate.update(fraction: nil, scrolling: false)
        let action = rowGate.update(fraction: IconVisibilityGate.measured(minY: top, maxY: top + 28, top: 0, bottom: 874), scrolling: false)
        expect(action == .schedule, "\(row.page) · \(row.title): on screen after the push → starts")
        // Every row has its own animation: a part drawing (badges) or a glyph choreography.
        if row.badge, let part = PartIconLibrary.played[row.symbol] {
            expect(part.duration > 0.3, "\(row.page) · \(row.title): part icon \(row.symbol) plays")
        } else if let choreo = IconChoreography.choreo(row.symbol) {
            let clip = IconClip.make(choreo)
            expect(clip.duration > 0.3, "\(row.page) · \(row.title): clip \(row.symbol) plays (\(clip.duration) s)")
        } else {
            expect(false, "\(row.page) · \(row.title): \(row.symbol) has no choreography")
        }
    }
    for page in ["设置（首页）", "账号", "运行", "AI", "动画", "实时活动", "欢迎区与外观", "隐私与数据", "关于", "关于 uXueScript", "使用说明",
                 "进度（学习总览卡片）", "AI 设置（标签页）"] {
        expect((pageRows[page] ?? 0) > 0, "icon rows found on \(page)")
    }
    // The catalogue matches the settings layout: every switch row of a sub-page is in it.
    let pageNames: [SettingsPage: String] = [.account: "账号", .run: "运行", .ai: "AI", .motion: "动画", .liveActivity: "实时活动",
                                             .welcome: "欢迎区与外观", .privacy: "隐私与数据", .about: "关于"]
    for (page, name) in pageNames {
        let catalogued = Set(IconRowCatalog.rows.filter { $0.page == name }.map(\.title))
        let iconRows = SettingsLayout.items(on: page).filter { !["accounts", "clearWebData", "factoryReset"].contains($0.id) } // rows without an icon (account list, two red buttons)
        for item in iconRows {
            let title = item.isFeature ? (FeatureCatalog.entries.first { $0.id == item.id }?.title ?? item.title) : item.title
            expect(catalogued.contains(title), "\(name): row 「\(title)」 is catalogued with an animated icon")
        }
    }
    expect(IconRowCatalog.rows.contains { $0.page == "实时活动" && $0.title == "后台中断提示" && $0.symbol == "pause.circle.fill" },
           "后台中断提示 row has its icon")

    // 1.2 (34) — 后台中断提示 (Live Activity paused state; no notification).
    let now = Date(timeIntervalSince1970: 5_000)
    expect(LivePause.staleDate(now: now, enabled: true, finished: false) == now.addingTimeInterval(45), "running + on → stale after 45 s")
    expect(LivePause.staleDate(now: now, enabled: false, finished: false) == now.addingTimeInterval(30 * 60), "off → the earlier 30 min")
    expect(LivePause.staleDate(now: now, enabled: true, finished: true) == nil, "a final state never goes stale")
    expect(LivePause.heartbeatInterval(enabled: true) == 20 && LivePause.heartbeatInterval(enabled: false) == 600, "re-send 20 s (on) / 10 min (off)")
    expect(LivePause.heartbeat < LivePause.staleAfter, "a living app refreshes before the stale date")
    expect(LivePause.shows(enabled: true, finished: false, isStale: true, reported: false), "stale running task → 已暂停")
    expect(LivePause.shows(enabled: true, finished: false, isStale: false, reported: true), "app-reported stall → 已暂停")
    expect(!LivePause.shows(enabled: true, finished: false, isStale: false, reported: false), "fresh running task → normal")
    expect(!LivePause.shows(enabled: false, finished: false, isStale: true, reported: true), "switch off → never")
    expect(!LivePause.shows(enabled: true, finished: true, isStale: true, reported: true), "finished task → never")
    expect(LivePause.stalled(inBackground: true, lastProgress: now, now: now.addingTimeInterval(45), requestInFlight: false), "background, 45 s no progress → stalled")
    expect(!LivePause.stalled(inBackground: true, lastProgress: now, now: now.addingTimeInterval(44), requestInFlight: false), "< 45 s → not yet")
    expect(!LivePause.stalled(inBackground: false, lastProgress: now, now: now.addingTimeInterval(600), requestInFlight: false), "foreground → never")
    expect(!LivePause.stalled(inBackground: true, lastProgress: now, now: now.addingTimeInterval(600), requestInFlight: true), "model request in flight → waiting, not stalled")
    expect(LivePause.compactText(paused: true, normal: "12/40") == "已暂停" && LivePause.compactText(paused: false, normal: "12/40") == "12/40", "compact text")
    expect(LivePause.line == "已暂停 · 回到 uXueScript 继续" && LivePause.symbol == "pause.circle.fill" && LivePause.colorName == "orange", "paused wording / icon / colour")
    let pausedQuestion = LiveQuestion.make(step: "填写答案", pageFilled: 12, pageTotal: 40)
    expect(LivePause.progressText(question: pausedQuestion, chapterDone: 3, chapterTotal: 9, isCourse: false) == "12/40", "paused keeps n/m (questions)")
    expect(LivePause.progressText(question: nil, chapterDone: 3, chapterTotal: 9, isCourse: true) == "3/9", "paused keeps n/m (chapters)")
    for text in [LivePause.compact, LivePause.line] {
        expect(!text.contains("你") && !text.contains("通知"), "paused wording: \(text)")
    }
    let pauseEntry = FeatureCatalog.entry(\.liveBackgroundPause)
    expect(FeaturesConfig().liveBackgroundPause && pauseEntry?.group == .liveActivity && pauseEntry?.title == "后台中断提示"
           && pauseEntry?.isMotion == false, "后台中断提示: 实时活动, default on, not motion")
    expect((pauseEntry?.what.contains("不发通知") ?? false) && (pauseEntry?.what.contains("不响铃") ?? false), "后台中断提示 says no notification / sound")
    expect(SettingsLayout.featureIDs(on: .liveActivity, section: SettingsLayout.liveSection).contains("liveBackgroundPause"), "后台中断提示 on 实时活动")
    expect(UsageGuide.allText.contains("后台中断提示") && UsageGuide.allText.contains("已暂停"), "使用说明 explains 后台中断提示")
    expect(SettingsFooters.liveActivity.contains("后台被暂停"), "实时活动 footer mentions it")
    let oldConfig = try! JSONDecoder().decode(FeaturesConfig.self, from: Data(#"{"liveQuestion":true}"#.utf8))
    expect(oldConfig.liveBackgroundPause, "b33 config → 后台中断提示 on")

    // 1.2 (33) — 作业 per-question fill messages (work.js → log bridge → 实时题号).
    let account = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    let line = #"[uxs:fillProgress] {"type":"fillProgress","filled":3,"total":40,"webview":"third-party-00000000-0000-4000-8000-000000000001"}"#
    expect(FillProgressMessage.parse(line) == FillProgressMessage.Parsed(account: account, filled: 3, total: 40), "parse fill message")
    let badLines: [String] = [
        "[webview:x] \(line)",
        "[uxs:fillProgress] {",
        #"[uxs:fillProgress] {"type":"other","filled":1,"total":2,"webview":"third-party-00000000-0000-4000-8000-000000000001"}"#,
        #"[uxs:fillProgress] {"type":"fillProgress","filled":1,"total":2,"webview":"main"}"#,
        #"[uxs:fillProgress] {"type":"fillProgress","filled":-1,"total":2,"webview":"third-party-00000000-0000-4000-8000-000000000001"}"#,
    ]
    for bad in badLines {
        expect(FillProgressMessage.parse(bad) == nil, "only well-formed messages of a known page: \(bad)")
    }
    var fills = PageFillCounter(total: 40)
    fills.answersReturned(38)
    expect(LiveQuestion.make(step: "填写答案", pageFilled: fills.filled, pageTotal: fills.total)?.compact == "0/40", "n starts at 0")
    for n in 1...3 { fills.progress(filled: n) }
    let three = LiveQuestion.make(step: "填写答案", pageFilled: fills.filled, pageTotal: fills.total)
    expect(fills.filled == 3, "+1 per filled question")
    expect(three?.line == "已答 3 题 · 还差 37 题", "line after 3 filled")
    fills.progress(filled: 2)
    expect(fills.filled == 3, "never counts down")
    fills.pageConfirmed()
    expect(fills.filled == 3, "with messages the confirm does not jump to the answers handed over")
    fills.progress(filled: 99)
    expect(fills.filled == 40 && fills.isComplete, "clamped to the page")
    var silent = PageFillCounter(total: 10)
    silent.answersReturned(8)
    silent.pageConfirmed()
    expect(silent.filled == 8 && !silent.progressive, "no messages → end-of-page fallback (b32)")
    // Throttle: ≥ 0.5 s apart, merged trailing update, final always at once.
    var throttle = FillProgressThrottle()
    let t0 = Date(timeIntervalSince1970: 1_000)
    expect(throttle.schedule(at: t0, final: false) == 0, "first update at once")
    let wait = throttle.schedule(at: t0.addingTimeInterval(0.1), final: false)
    expect(wait.map { abs($0 - 0.4) < 1e-5 } ?? false, "next one waits for the rest of 0.5 s")
    expect(throttle.schedule(at: t0.addingTimeInterval(0.2), final: false) == nil, "merged into the pending trailing update")
    throttle.fired(at: t0.addingTimeInterval(0.5))
    expect(throttle.schedule(at: t0.addingTimeInterval(0.6), final: true) == 0 && !throttle.pending, "final count always sent at once")
    expect(throttle.schedule(at: t0.addingTimeInterval(1.2), final: false) == 0, "after 0.5 s quiet → at once")
    var burst = FillProgressThrottle()
    var sent = 0
    var trailing = 0
    for i in 0..<40 {
        switch burst.schedule(at: t0.addingTimeInterval(Double(i) * 0.05), final: i == 39) {
        case .some(0): sent += 1
        case .some: trailing += 1
        case .none: break
        }
    }
    expect(sent <= 6 && trailing <= 5 && sent >= 2, "40 questions in 2 s → a handful of Live Activity updates (\(sent) + \(trailing))")
}

do {
    // 1.3 Beta (38): 「灵动底栏图标」 — system tab bar, animated tab images (TabBarModel + TabBarIcons).
    let items = TabBarLayout.items
    expect(items.map(\.title) == ["课程", "进度", "AI 设置", "设置", "日志"], "same tabs, same order as 1.2 (36)")
    expect(items.map(\.id) == ["course", "progress", "ai", "settings", "logs"], "tab ids")
    expect(Set(items.map(\.icon)).count == items.count, "one icon per tab")
    expect(items.allSatisfy { TabBarLayout.systemImages[$0.id] != nil }, "every tab has its 1.2 (36) SF Symbol for the switch off")
    expect(TabIconMetrics.margin > 0 && TabIconMetrics.imageSize <= 40, "image leaves room around the 24 grid")
    expect(TabIconPlayback.clipTime(elapsed: 0, duration: 1, timeScale: 1) == 0, "clip starts at frame 0")
    expect(TabIconPlayback.clipTime(elapsed: 1.2, duration: 1, timeScale: 1) == nil, "clip over → rest image")
    expect(TabIconPlayback.clipTime(elapsed: 1.2, duration: 1, timeScale: 1.5) != nil, "slower pace stretches the clip")
    expect(TabIconPlayback.frameIndex(TabIconPlayback.frameTime(17)) == 17, "frame grid round trip")
    expect(TabBarIcons.icons.count == items.count, "five tab icons")
    let lo = -TabIconMetrics.margin, hi = TabIconMetrics.iconSize + TabIconMetrics.margin
    for item in items {
        guard let icon = TabBarIcons.icon(item.icon), let played = TabBarIcons.played[item.icon] else {
            expect(false, "\(item.title): has a tab icon"); continue
        }
        expect(PartIconLibrary.icon(item.icon) == nil, "\(item.title): kept apart from the settings rows")
        expect(icon.parts.count >= 2 && icon.parts.count <= 7 && icon.movingParts >= 2, "\(item.title): 2–7 parts (\(icon.parts.count))")
        expect(Set(icon.parts.map(\.name)).count == icon.parts.count, "\(item.title): named parts")
        // 1.3 Beta (40): every tab clip ~0.8–1.4 s again (设置 ≈ 0.93 s, AI 设置 ≈ 0.83 s).
        expect(played.duration >= 0.8 && played.duration <= 1.4, "\(item.title): ~1 s (\(played.duration))")
        expect(!icon.summary.isEmpty && !icon.summary.contains("你"), "\(item.title): described")
        for part in played.parts {
            // Frame 0 = the resting glyph (no jump on tap); parts hidden at rest may start anywhere.
            let p0 = part.pose(at: 0)
            expect(p0 == part.rest || (part.restOpacity == 0 && p0.opacity <= 0.001), "\(item.title) \(part.name): frame 0 = rest")
            expect(part.pose(at: played.duration + 0.01) == part.rest, "\(item.title) \(part.name): end frame = rest")
            if part.restOpacity > 0 {
                for step in 0...Int(played.duration * 30) {
                    let p = part.pose(at: Double(step) / 30)
                    expect(p.x + part.ax >= lo && p.x + part.ax <= hi && p.y + part.ay >= lo && p.y + part.ay <= hi,
                           "\(item.title) \(part.name): pivot stays inside the image")
                }
            }
        }
    }
    // 1.3 Beta (43): Apple-style gear — 12 soft teeth outer ring turns clockwise past six teeth, the
    // three-spoke inner wheel starts 40 ms later, turns counter-clockwise faster past one spoke pitch,
    // and both settle on whole pitches; the hub pops; outer ring squashes / stretches like jelly.
    let gearIcon = TabBarIcons.played["tab.gear"]!
    func gearPart(_ name: String) -> IconPart { gearIcon.parts.first { $0.name == name }! }
    func samples(_ track: PartTrack) -> [Double] { stride(from: 0.0, through: track.duration, by: 0.002).map { track.value(at: $0) } }
    func settled(_ track: PartTrack) -> Double { track.segs.dropLast().compactMap(\.to).last ?? 0 }
    expect(gearIcon.parts.count == 7 && gearIcon.movingParts >= 2, "Apple gear: outer ring + inner 3-spoke wheel + hub")
    expect(Set(gearIcon.parts.map(\.name)) == ["外齿圈", "外圈镂空", "内轮轮缘", "内轮镂空", "三根辐条", "轴承间隙", "中心轴"], "Apple gear: named layers")
    let outerTurn = gearPart("外齿圈").tracks[.rotation]!, innerTurn = gearPart("内轮轮缘").tracks[.rotation]!
    let outerPeak = samples(outerTurn).max() ?? 0, innerPeak = samples(innerTurn).min() ?? 0
    expect(outerPeak >= 198 && outerPeak <= 210, "outer ring overshoots ~+204° (\(outerPeak)°)")
    expect(settled(outerTurn) == 180 && settled(outerTurn).truncatingRemainder(dividingBy: 30) == 0, "outer ring settles on six teeth")
    expect(settled(innerTurn) == -120 && settled(innerTurn).truncatingRemainder(dividingBy: 120) == 0, "three-spoke wheel settles on one spoke pitch")
    expect(innerPeak <= -138, "inner wheel overshoots past −120° (\(innerPeak)°)")
    expect(outerTurn.segs.last?.to == 0 && innerTurn.segs.last?.to == 0 && (outerTurn.segs.last?.duration ?? 1) <= 0.002, "1 ms snap to the rest angle")
    let outerStart = outerTurn.segs.first!.duration, innerStart = innerTurn.segs.first!.duration
    expect(innerStart - outerStart >= 0.03 && innerStart - outerStart <= 0.06, "three-spoke wheel follows 40 ms later")
    func extremeTime(_ track: PartTrack, min smallest: Bool) -> Double {
        var best = smallest ? Double.greatestFiniteMagnitude : -Double.greatestFiniteMagnitude
        var at = 0.0
        for t in stride(from: 0.0, through: track.duration, by: 0.002) {
            let v = track.value(at: t)
            if smallest ? v < best : v > best { best = v; at = t }
        }
        return at
    }
    let outerSpeed = outerPeak / (extremeTime(outerTurn, min: false) - outerStart)
    let innerSpeed = abs(innerPeak) / (extremeTime(innerTurn, min: true) - innerStart)
    expect(innerSpeed > outerSpeed, "inner wheel turns faster in degrees per second (\(innerSpeed) vs \(outerSpeed))")
    expect(samples(outerTurn).dropFirst(80).contains { $0 < 172 }, "outer ring rebounds below its 180° rest")
    expect(samples(innerTurn).dropFirst(80).contains { $0 > -114 }, "inner wheel rebounds past its −120° rest")
    let outerSX = gearPart("外齿圈").tracks[.sx]!, outerSY = gearPart("外齿圈").tracks[.sy]!
    expect((samples(outerSX).max() ?? 1) >= 1.1 && (samples(outerSY).min() ?? 1) <= 0.84, "outer ring stretches and squashes like jelly")
    expect(gearPart("外圈镂空").tracks[.sx] == outerSX && gearPart("外圈镂空").tracks[.rotation] == outerTurn, "outer bore follows the ring")
    for name in ["内轮轮缘", "内轮镂空", "三根辐条", "轴承间隙"] {
        expect(gearPart(name).tracks[.rotation] == innerTurn, "\(name) shares the counter-rotation")
    }
    expect((samples(gearPart("中心轴").tracks[.scale]!).max() ?? 1) >= 1.4, "hub pops ≥ 1.4×")
    // 1.3 Beta (40): magic wand — wind-up then flick, the tip star rides the stick and spins a whole 90° (same
    // look), the two small stars burst out, fade and come home.
    let wand = TabBarIcons.played["tab.wand"]!
    func wandPart(_ name: String) -> IconPart { wand.parts.first { $0.name == name }! }
    let swing = wandPart("棒身").tracks[.rotation]!
    expect((samples(swing).min() ?? 0) <= -8 && (samples(swing).max() ?? 0) >= 14, "wand winds back, then flicks")
    let tipStar = wandPart("尖端星")
    expect(tipStar.tracks[.x] != nil && tipStar.tracks[.y] != nil, "tip star rides the stick")
    expect(settled(tipStar.tracks[.rotation]!) == 90 && (samples(tipStar.tracks[.scale]!).max() ?? 1) > 1.2, "tip star flashes, spins 90°")
    for name in ["星点甲", "星点乙"] {
        let dot = wandPart(name)
        expect(dot.restOpacity == 1 && (samples(dot.tracks[.opacity]!).min() ?? 1) < 0.05, "\(name) fades out in flight")
        expect(abs(samples(dot.tracks[.x]!).map(abs).max() ?? 0) > 4, "\(name) flies out")
    }
    // Settings switch (default on: CI guard on Config.swift): row, part icon, guide topic.
    expect(SettingsLayout.items.contains { $0.id == "telegramTabBar" && $0.page == .welcome && $0.title == "灵动底栏图标" }, "row on 欢迎区与外观")
    expect(SettingsSymbols.fixedRows["telegramTabBar"] == "dock.rectangle" && PartIconLibrary.icon("dock.rectangle") != nil, "row icon is a part icon")
    let guide = UsageGuide.sections.flatMap(\.topics).first { $0.title == "灵动底栏图标" }?.body ?? ""
    for phrase in ["默认开启", "系统原生", "回到封面", "减弱动态效果", "舒缓动画节奏"] {
        expect(guide.contains(phrase), "使用说明 「灵动底栏图标」 mentions \(phrase)")
    }
    expect(!guide.contains("你") && !guide.contains("Telegram"), "guide wording")
    expect(SettingsFooters.welcome.contains("底栏") && SettingsFooters.welcome.count <= 50, "欢迎区与外观 footer mentions the bar")
}

do {
    // 1.5 (57): auto-fill log parsing and the five answer-flow switches default on.
    let line = #"[uxs:autoFill] {"type":"autoFill","filled":3,"total":12,"skipped":1,"done":false,"webview":"third-party-11111111-1111-1111-1111-111111111111"}"#
    let parsed = AutoFillMessage.parse(line)
    expect(parsed?.filled == 3 && parsed?.total == 12 && parsed?.skipped == 1 && parsed?.done == false
           && parsed?.account.uuidString == "11111111-1111-1111-1111-111111111111", "auto fill progress parses")
    expect(AutoFillMessage.parse("[uxs:autoFill] {bad") == nil && AutoFillMessage.parse("no") == nil, "bad auto fill lines ignored")
    expect(AutoFillMessage.parse(#"[uxs:autoFill] {"type":"autoFill","filled":3,"total":12,"webview":"other"}"#) == nil, "only third-party webviews")
    let f = FeaturesConfig()
    expect(f.autoSolveStatus && f.autoSolveReasoning && f.liveBatchAnswers && f.fillProgressDisplay && f.detailedReasoning, "five answer-flow switches default on")
    let old = try! JSONDecoder().decode(FeaturesConfig.self, from: Data(#"{"answerCache":false}"#.utf8))
    expect(old.autoSolveStatus && old.autoSolveReasoning && old.liveBatchAnswers && old.fillProgressDisplay && old.detailedReasoning, "old config migrates with 1.5 switches on")
}

if failures == 0 {
    print("Welcome logic tests: \(checks)/\(checks) passed")
} else {
    print("Welcome logic tests: \(failures) of \(checks) FAILED")
    exit(1)
}

