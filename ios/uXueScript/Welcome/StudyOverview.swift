import Foundation

// 1.2 Beta (30): 「学习总览」 (default off, 设置 › 课程). Pure model + parsing (unit-tested). The data is
// read only when the user taps 「刷新」, by a SEPARATE hidden web view (StudyOverviewReader) that shares
// the account's website data store; the course web view is never touched. Only course / homework /
// exam names, progress, deadlines and statuses are read — never the user's name, 学号 or phone —
// and kept on this device only.
//
// UNVERIFIED on a device: the list addresses and selectors below come from public read-only tools
// (mycourse/backclazzdata JSON, visit/stucoursemiddle hidden inputs workEnc / examEnc, mooc2/work/list
// rows `li[onclick*="goTask"]` with aria-label 「标题 ; 状态」, exam-ans/mooc2/exam/exam-list rows).

enum StudyOverviewKind: String, Codable, CaseIterable, Identifiable {
    case course, homework, exam

    var id: String { rawValue }

    var title: String {
        switch self {
        case .course: return "课程"
        case .homework: return "作业"
        case .exam: return "考试"
        }
    }
}

struct StudyOverviewItem: Codable, Equatable, Identifiable {
    var kind: StudyOverviewKind
    var name: String
    /// Course the homework / exam belongs to.
    var course: String?
    /// 0…1 (courses), nil when not readable.
    var progress: Double?
    /// As the page shows it (「2026-12-25 23:59」 / 「剩余 2 天」), nil when not shown.
    var deadline: String?
    var status: String

    var id: String { "\(kind.rawValue)|\(course ?? "")|\(name)|\(deadline ?? "")" }
}

struct StudyOverviewSnapshot: Codable, Equatable {
    var items: [StudyOverviewItem]
    var updatedAt: Date
    /// Courses whose lists could not be read (count only).
    var skippedCourses: Int = 0

    func items(_ kind: StudyOverviewKind) -> [StudyOverviewItem] { items.filter { $0.kind == kind } }
}

/// One course from mycourse/backclazzdata (ids only + its name).
struct StudyOverviewCourseRef: Equatable {
    var courseId: String
    var classId: String
    var cpi: String
    var name: String
}

enum StudyOverviewParse {
    static let maxCourses = 15

    /// mycourse/backclazzdata?view=json&rss=1 → courses (finished / retired classes left out).
    static func courses(json text: String) -> [StudyOverviewCourseRef] {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let channels = root["channelList"] as? [[String: Any]] else { return [] }
        var result: [StudyOverviewCourseRef] = []
        for channel in channels {
            guard let content = channel["content"] as? [String: Any] else { continue }
            if let retired = content["isretire"] as? Int, retired == 1 { continue }
            let classId = string(content["id"])
            let cpi = string(content["cpi"] ?? channel["cpi"])
            guard let course = content["course"] as? [String: Any], let list = course["data"] as? [[String: Any]] else { continue }
            for entry in list {
                let id = string(entry["id"])
                let name = (entry["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard isID(id), isID(classId), !name.isEmpty else { continue }
                result.append(StudyOverviewCourseRef(courseId: id, classId: classId, cpi: isID(cpi) ? cpi : "", name: name))
            }
        }
        return Array(result.prefix(maxCourses))
    }

    static func string(_ value: Any?) -> String {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return ""
    }

    static func isID(_ text: String) -> Bool { !text.isEmpty && text.allSatisfy { $0.isNumber } }

    /// 「已完成任务点: 12/40」 → 0.3.
    static func progress(_ text: String) -> Double? {
        guard let range = text.range(of: #"已完成任务点[:：]?\s*(\d+)\s*/\s*(\d+)"#, options: .regularExpression) else { return nil }
        let numbers = text[range].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard numbers.count >= 2, numbers[1] > 0 else { return nil }
        return min(1, Double(numbers[0]) / Double(numbers[1]))
    }

    /// Homework statuses that still need the user.
    static func homeworkOpen(_ status: String) -> Bool {
        status.contains("未交") || status.contains("未完成") || status.contains("待重做")
    }

    /// Exams that are still to take (not finished / not ended / not graded).
    static func examOpen(_ status: String) -> Bool {
        let done = ["已完成", "待批阅", "已结束", "已过期", "已批阅", "已交"]
        return !status.isEmpty && !done.contains { status.contains($0) }
    }

    /// Rows `[{title, status, time}]` (JSON string from the read script) → open items of `kind`.
    static func rows(json text: String, kind: StudyOverviewKind, course: String) -> [StudyOverviewItem]? {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["ok"] as? Bool == true, let rows = root["rows"] as? [[String: Any]] else { return nil }
        var items: [StudyOverviewItem] = []
        for row in rows {
            let title = clean(row["title"] as? String)
            let status = clean(row["status"] as? String)
            guard !title.isEmpty else { continue }
            let open = kind == .homework ? homeworkOpen(status) : examOpen(status)
            guard open else { continue }
            let time = clean(row["time"] as? String)
            items.append(StudyOverviewItem(kind: kind, name: String(title.prefix(80)), course: course, progress: nil,
                                           deadline: time.isEmpty ? nil : String(time.prefix(40)), status: String(status.prefix(20))))
        }
        return items
    }

    static func clean(_ text: String?) -> String {
        (text ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

/// Texts of the page (用户 / 本软件 wording).
enum StudyOverviewText {
    static let title = "学习总览"
    /// 1.2 (31): the 进度 card.
    static let entryFooter = "学习总览 · 未完成项目一览；实验性能力，集中查看待办。"
    static let entryValue = "未完成项目"
    static let unfinished = "未完成项目"
    static let footer = "实验性能力 · 默认关闭；仅点「刷新」读取，数据只保留在本机。"
    static let empty = "还没读过。点右上角「刷新」读一次（会开一个单独的隐藏网页，不会动课程页）。"
    static let nothingOpen = "这一类没有没做完的项目。"
    static let failed = "这次没读成功，先放弃了；上次的结果还留着。学习通改版或登录过期时可能读不到。"

    static func updated(_ date: Date, now: Date = Date()) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return "刚刚更新" }
        if minutes < 60 { return "\(minutes) 分钟前更新" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) 小时前更新" }
        return "\(hours / 24) 天前更新"
    }
}
