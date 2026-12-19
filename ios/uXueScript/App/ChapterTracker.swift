import Foundation

/// Chapter shown by the 进度 tab and the Live Activity.
struct ChapterProgress: Equatable {
    var title = ""
    /// Index the page reported with its `chapter` event (index in the script's to-do list).
    var index = 0
    /// 0-based position of the chapter in the course catalog, when the catalog was read.
    var position: Int?
    var completed = 0
    var total = 0
    /// A catalog read raised `completed` after the latest `chapter` event: the finished count
    /// already includes the chapter that was handled last (no "+1" at the end of the run).
    var catalogAdvanced = false
}

/// What last changed the chapter (shown in the 保活 log so the user can verify).
enum ChapterSource: String {
    case event = "页面章节事件"
    case catalog = "课程目录"
    case quiz = "章节测验上下文"
}

/// One reading of the course catalog (`ChapterTracker.catalogProbeScript`).
struct ChapterCatalog: Equatable {
    /// Title of the catalog node marked `posCatalog_active` (the chapter the page shows).
    var title: String?
    var position: Int?
    var completed: Int
    var total: Int

    /// Parses the probe's JSON string; nil when the page has no catalog.
    static func parse(_ value: Any?) -> ChapterCatalog? {
        guard let text = value as? String, let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let total = (object["total"] as? NSNumber)?.intValue ?? 0
        guard total > 0 else { return nil }
        let completed = (object["completed"] as? NSNumber)?.intValue ?? 0
        let title = (object["title"] as? String).map(ChapterTracker.normalize)
        let position = (object["position"] as? NSNumber)?.intValue
        return ChapterCatalog(title: title?.isEmpty == true ? nil : title,
                              position: position.flatMap { $0 >= 0 ? $0 : nil },
                              completed: max(0, min(completed, total)), total: total)
    }
}

/// The current chapter of one account's course run, kept across the page loads of that run.
///
/// Build 6 and earlier only took the chapter from the page's `chapter` status event, which the
/// course script sends ONCE per chapter (before entering it), into `progress.chapter`, which every
/// page load reset. The finished count was read from the catalog at that moment only. So the
/// chapter never moved between two `chapter` events, a page load in the middle of a run left only
/// the Live Activity's fallback copy (`merge` kept the old chapter whole while the page's total was
/// 0), and a catalog that updated its finished marks later was never re-read.
///
/// Now three sources feed one tracker that lives for the whole run:
/// * the `chapter` event (always wins: it is the chapter the script is about to enter),
/// * the course catalog, read again after every tab / task point event and every heartbeat
///   (`posCatalog_active` = the chapter the page shows; finished marks = completed count),
/// * the chapter name in a chapter quiz's `solve_questions` context.
/// A catalog title only replaces the event's title when the page's active chapter moved since the
/// previous read and the event is older than `eventPrecedence` (the click into the new chapter
/// may not have switched the catalog yet).
struct ChapterTracker: Equatable {
    static let eventPrecedence: TimeInterval = 15

    private(set) var chapter = ChapterProgress()
    private(set) var source: ChapterSource?
    private(set) var lastEventAt: Date?
    /// Active title of the previous catalog read: the catalog only overrides the event's chapter
    /// when the page itself MOVED to another chapter, never because it keeps disagreeing (a
    /// layout whose active mark does not follow the script must not pin an old chapter).
    private(set) var lastCatalogTitle: String?

    mutating func reset() {
        self = ChapterTracker()
    }

    /// Collapses whitespace (catalog names contain line breaks between number and title).
    static func normalize(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Same chapter, allowing for the `title` attribute vs text content ("1.1 绪论" vs "绪论").
    static func sameTitle(_ a: String, _ b: String) -> Bool {
        let x = normalize(a), y = normalize(b)
        if x.isEmpty || y.isEmpty { return x == y }
        // Only a whole leading part may differ: "1.1 绪论" ~ "绪论", but "11.1 绪论" ≁ "1.1 绪论".
        return x == y || x.hasSuffix(" " + y) || y.hasSuffix(" " + x)
    }

    /// The page's `chapter` status event. Returns whether the shown chapter changed.
    @discardableResult
    mutating func applyEvent(title rawTitle: String, index: Int, completed: Int, total: Int, now: Date = Date()) -> Bool {
        let before = chapter
        let title = Self.normalize(rawTitle)
        if !title.isEmpty {
            if !Self.sameTitle(title, chapter.title) { chapter.position = nil }
            chapter.title = title
        }
        chapter.index = max(0, index)
        mergeCounts(completed: completed, total: total)
        chapter.catalogAdvanced = false
        lastEventAt = now
        source = .event
        return Self.visibleChange(before, chapter)
    }

    /// A catalog read. Returns whether the shown chapter changed.
    @discardableResult
    mutating func applyCatalog(_ catalog: ChapterCatalog, now: Date = Date()) -> Bool {
        let before = chapter
        let oldCompleted = chapter.completed
        mergeCounts(completed: catalog.completed, total: catalog.total)
        if chapter.completed > oldCompleted && lastEventAt != nil { chapter.catalogAdvanced = true }
        var titleChanged = false
        if let title = catalog.title {
            let moved = lastCatalogTitle.map { !Self.sameTitle($0, title) } ?? true
            if Self.sameTitle(title, chapter.title) {
                chapter.position = catalog.position
            } else if chapter.title.isEmpty || (moved && eventIsOld(now)) {
                chapter.title = title
                chapter.position = catalog.position
                titleChanged = true
            }
            lastCatalogTitle = title
        }
        let changed = Self.visibleChange(before, chapter)
        if changed && (titleChanged || before.completed != chapter.completed || before.total != chapter.total) {
            source = .catalog
        }
        return changed
    }

    /// The chapter name a chapter quiz sends with `solve_questions` (set when the script entered it).
    @discardableResult
    mutating func applyQuizContext(_ rawTitle: String?, now: Date = Date()) -> Bool {
        guard let rawTitle else { return false }
        let title = Self.normalize(rawTitle)
        guard !title.isEmpty, !Self.sameTitle(title, chapter.title) else { return false }
        let before = chapter
        chapter.title = title
        chapter.position = nil
        lastEventAt = now
        source = .quiz
        return Self.visibleChange(before, chapter)
    }

    /// At the natural end of a course run: the last `chapter` event was sent before its chapter was
    /// handled, so count it unless a catalog read already did.
    func finalChapter() -> ChapterProgress {
        Self.finalChapter(chapter)
    }

    static func finalChapter(_ chapter: ChapterProgress) -> ChapterProgress {
        var result = chapter
        if result.total > 0 && result.completed < result.total && !result.catalogAdvanced {
            result.completed += 1
        }
        return result
    }

    /// One line for logs: "3/12 · 第三章 绪论".
    var logText: String {
        let count = chapter.total > 0 ? "\(chapter.completed)/\(chapter.total)" : "-/-"
        let position = chapter.position.map { "第 \($0 + 1) 节 · " } ?? ""
        return "\(count) · \(position)\(chapter.title.isEmpty ? "（无标题）" : chapter.title)"
    }

    private func eventIsOld(_ now: Date) -> Bool {
        guard let lastEventAt else { return true }
        return now.timeIntervalSince(lastEventAt) >= Self.eventPrecedence
    }

    /// Same list (same total): the finished count only grows within a run (a stale catalog read
    /// never lowers it). A different total = the catalog changed: take the new numbers.
    private mutating func mergeCounts(completed: Int, total: Int) {
        guard total > 0 else { return }
        let completed = max(0, min(completed, total))
        if total == chapter.total {
            chapter.completed = max(chapter.completed, completed)
        } else {
            chapter.total = total
            chapter.completed = completed
        }
    }

    private static func visibleChange(_ a: ChapterProgress, _ b: ChapterProgress) -> Bool {
        a.title != b.title || a.completed != b.completed || a.total != b.total || a.position != b.position
    }

    /// Reads the course catalog of the main document (same rules as course/chapters.js:
    /// `div.posCatalog_select` with a `span.posCatalog_name`; no onclick = locked; `.orangeNew` =
    /// unfinished). Returns a JSON string or null when the page has no catalog.
    static let catalogProbeScript = """
    (function () {
      try {
        var norm = function (s) { return String(s || "").replace(/\\s+/g, " ").trim(); };
        var nodes = Array.prototype.slice.call(document.querySelectorAll("div.posCatalog_select"));
        var total = 0, completed = 0, position = -1, title = null;
        for (var i = 0; i < nodes.length; i++) {
          var node = nodes[i];
          var name = node.querySelector("span.posCatalog_name");
          if (!name) continue;
          var locked = name.onclick == null;
          if (!locked && !node.querySelector(".orangeNew")) completed++;
          if (position < 0 && node.classList.contains("posCatalog_active")) {
            position = total;
            title = norm(name.textContent) || norm(node.textContent) || null;
          }
          total++;
        }
        if (!total) return null;
        return JSON.stringify({ total: total, completed: completed, position: position, title: title });
      } catch (e) {
        return null;
      }
    })();
    """
}
