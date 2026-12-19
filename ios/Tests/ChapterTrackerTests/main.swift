import Foundation

// Plain executable test (CI: swiftc ChapterTracker.swift main.swift && run). No XCTest target so the
// app project stays unchanged.

var failures = 0
var checks = 0
func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("FAIL (line \(line)): \(message)")
    }
}

let t0 = Date(timeIntervalSince1970: 1_000_000)
func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }
func catalog(_ title: String?, _ position: Int?, _ completed: Int, _ total: Int) -> ChapterCatalog {
    ChapterCatalog(title: title, position: position, completed: completed, total: total)
}

// 1. Events always move the chapter; whitespace normalised.
do {
    var t = ChapterTracker()
    expect(t.applyEvent(title: "1.1\n   绪论", index: 0, completed: 3, total: 12, now: at(0)), "first event changes")
    expect(t.chapter.title == "1.1 绪论", "normalised title: \(t.chapter.title)")
    expect(t.chapter.completed == 3 && t.chapter.total == 12, "counts")
    expect(t.source == .event, "source event")
    expect(t.applyEvent(title: "1.2 发展", index: 1, completed: 3, total: 12, now: at(100)), "second event changes")
    expect(t.chapter.title == "1.2 发展", "second title")
    expect(!t.applyEvent(title: "1.2 发展", index: 1, completed: 3, total: 12, now: at(101)), "same event: no change")
}

// 2. An event with total 0 still changes the title (build 6 kept the whole old chapter).
do {
    var t = ChapterTracker()
    t.applyEvent(title: "1.1 绪论", index: 0, completed: 3, total: 12, now: at(0))
    expect(t.applyEvent(title: "1.2 发展", index: 1, completed: 0, total: 0, now: at(50)), "title-only event changes")
    expect(t.chapter.title == "1.2 发展" && t.chapter.total == 12 && t.chapter.completed == 3, "keeps counts, new title")
}

// 3. Catalog: finished count re-read between events, never lowered by a stale read.
do {
    var t = ChapterTracker()
    t.applyEvent(title: "1.1 绪论", index: 0, completed: 3, total: 12, now: at(0))
    expect(!t.applyCatalog(catalog("1.1 绪论", 0, 3, 12), now: at(5)) || t.chapter.position == 0, "same chapter only sets position")
    expect(t.chapter.position == 0, "position from catalog")
    expect(t.applyCatalog(catalog("1.1 绪论", 0, 4, 12), now: at(60)), "count raised by catalog")
    expect(t.chapter.completed == 4 && t.chapter.catalogAdvanced, "completed 4, catalogAdvanced")
    expect(t.source == .catalog, "source catalog")
    expect(!t.applyCatalog(catalog("1.1 绪论", 0, 2, 12), now: at(70)), "stale lower count ignored")
    expect(t.chapter.completed == 4, "still 4")
    expect(t.applyCatalog(catalog("1.1 绪论", 0, 2, 20), now: at(80)), "different total = new list")
    expect(t.chapter.completed == 2 && t.chapter.total == 20, "new list numbers")
}

// 4. Catalog title vs a fresh event: the event wins for eventPrecedence; a page that moved on later wins.
do {
    var t = ChapterTracker()
    t.applyEvent(title: "1.2 发展", index: 1, completed: 3, total: 12, now: at(0))
    // Read right after the event: page still shows the previous chapter.
    expect(!t.applyCatalog(catalog("1.1 绪论", 0, 3, 12), now: at(1)) || t.chapter.title == "1.2 发展", "no flip back")
    expect(t.chapter.title == "1.2 发展", "event title kept: \(t.chapter.title)")
    // The page keeps showing 1.1 (active mark does not follow): never pins the old chapter.
    t.applyCatalog(catalog("1.1 绪论", 0, 3, 12), now: at(30))
    expect(t.chapter.title == "1.2 发展", "persistent disagreement does not override")
    // Page switches to 1.2 → same title, position.
    t.applyCatalog(catalog("1.2 发展", 1, 3, 12), now: at(40))
    expect(t.chapter.title == "1.2 发展" && t.chapter.position == 1, "position 1")
    // Page moves on to 1.3 by itself, no event for a while → catalog wins.
    expect(t.applyCatalog(catalog("1.3 历史", 2, 4, 12), now: at(200)), "page moved: change")
    expect(t.chapter.title == "1.3 历史" && t.chapter.position == 2 && t.chapter.completed == 4, "catalog chapter")
    expect(t.source == .catalog, "catalog source")
}

// 5. Moved catalog within precedence window is not adopted.
do {
    var t = ChapterTracker()
    t.applyEvent(title: "2.1 A", index: 0, completed: 0, total: 5, now: at(0))
    t.applyCatalog(catalog("2.1 A", 0, 0, 5), now: at(2))
    t.applyCatalog(catalog("2.2 B", 1, 0, 5), now: at(5))
    expect(t.chapter.title == "2.1 A", "fresh event wins over a moving catalog")
}

// 6. Empty tracker adopts the catalog at once (e.g. resumed page before its first event).
do {
    var t = ChapterTracker()
    expect(t.applyCatalog(catalog("3.1 C", 4, 7, 9), now: at(0)), "empty adopts")
    expect(t.chapter.title == "3.1 C" && t.chapter.total == 9, "adopted")
}

// 7. Quiz context: number-less title of the same chapter is not a change; another chapter is.
do {
    var t = ChapterTracker()
    t.applyEvent(title: "1.1 绪论", index: 0, completed: 3, total: 12, now: at(0))
    expect(!t.applyQuizContext("绪论", now: at(10)), "same chapter by title attr")
    expect(!t.applyQuizContext(nil, now: at(10)), "nil ignored")
    expect(!t.applyQuizContext("  ", now: at(10)), "blank ignored")
    expect(t.applyQuizContext("第二章 测验", now: at(20)), "different chapter")
    expect(t.chapter.title == "第二章 测验" && t.source == .quiz, "quiz title")
}

// 8. sameTitle edge cases.
expect(ChapterTracker.sameTitle("1.1 绪论", "绪论"), "suffix after space")
expect(!ChapterTracker.sameTitle("11.1 绪论", "1.1 绪论"), "11.1 vs 1.1")
expect(!ChapterTracker.sameTitle("1.1 习题", "2.1 习题"), "different numbers")
expect(ChapterTracker.sameTitle("", ""), "both empty")
expect(!ChapterTracker.sameTitle("a", ""), "one empty")

// 9. Final count (+1 for the last handled chapter unless the catalog already counted it).
do {
    var t = ChapterTracker()
    t.applyEvent(title: "x", index: 0, completed: 11, total: 12, now: at(0))
    expect(t.finalChapter().completed == 12, "+1 at the end")
    t.applyCatalog(catalog("x", 11, 12, 12), now: at(30))
    expect(t.finalChapter().completed == 12, "already 12")
    var u = ChapterTracker()
    u.applyEvent(title: "y", index: 0, completed: 9, total: 12, now: at(0))
    u.applyCatalog(catalog("y", 10, 10, 12), now: at(30))
    expect(u.finalChapter().completed == 10, "catalog advanced → no +1")
    u.applyEvent(title: "z", index: 1, completed: 10, total: 12, now: at(60))
    expect(u.finalChapter().completed == 11, "new event resets catalogAdvanced")
}

// 10. Probe JSON parsing.
do {
    let c = ChapterCatalog.parse(#"{"total":12,"completed":5,"position":4,"title":"1.5\n  标题"}"#)
    expect(c == ChapterCatalog(title: "1.5 标题", position: 4, completed: 5, total: 12), "parse: \(String(describing: c))")
    expect(ChapterCatalog.parse(#"{"total":3,"completed":1,"position":-1,"title":null}"#) == ChapterCatalog(title: nil, position: nil, completed: 1, total: 3), "no active")
    expect(ChapterCatalog.parse(nil) == nil, "nil")
    expect(ChapterCatalog.parse(#"{"total":0}"#) == nil, "no catalog")
    expect(ChapterCatalog.parse(NSNull()) == nil, "NSNull")
    expect(ChapterCatalog.parse(#"{"total":2,"completed":9}"#)?.completed == 2, "clamped")
}

// 11. Reset.
do {
    var t = ChapterTracker()
    t.applyEvent(title: "x", index: 0, completed: 1, total: 2, now: at(0))
    t.reset()
    expect(t == ChapterTracker(), "reset")
}

print("ChapterTracker tests: \(checks - failures)/\(checks) passed")
exit(failures == 0 ? 0 : 1)
