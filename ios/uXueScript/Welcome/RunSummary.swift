import Foundation

/// Build 25: what one run did, for the single end-of-run notification and the 课程 cover / 日志.
/// Built only from state the app already has: the chapter tracker's counts at start and end, the
/// AI batch results, and the page's own error log lines (`console.error` → 日志, which the course
/// script writes when it skips a chapter / tab / task point). No new page requests, no injection.
/// Pure, unit-tested.
struct RunTally: Equatable {
    /// 「章节处理失败，自动跳过该章节」 etc. without a timeout.
    var errors = 0
    /// The same skips whose reason is a timeout (「…超时」): the page got stuck and was skipped.
    var stuck = 0

    enum Kind: Equatable { case error, stuck }

    /// A `webview` log line at ERROR level → what it counts as (nil = not a skip of the run).
    static func classify(_ message: String) -> Kind? {
        guard message.contains("自动跳过") else { return nil }
        return message.contains("超时") ? .stuck : .error
    }

    mutating func add(_ message: String) {
        switch Self.classify(message) {
        case .error?: errors += 1
        case .stuck?: stuck += 1
        case nil: break
        }
    }

    static func - (lhs: RunTally, rhs: RunTally) -> RunTally {
        RunTally(errors: max(0, lhs.errors - rhs.errors), stuck: max(0, lhs.stuck - rhs.stuck))
    }
}

/// Thread-safe running total of `RunTally`, fed by AppLog for every webview ERROR line.
final class RunTallyCounter {
    static let shared = RunTallyCounter()
    private let lock = NSLock()
    private var tally = RunTally()

    func note(_ message: String) {
        guard RunTally.classify(message) != nil else { return }
        lock.lock()
        tally.add(message)
        lock.unlock()
    }

    var current: RunTally {
        lock.lock()
        defer { lock.unlock() }
        return tally
    }
}

enum RunSummary {
    enum Ending: Equatable {
        case completed
        case failed(String)
        case interrupted(String?)
        case stopped
    }

    /// One account's run. `kind` = 课程 / 作业 / 考试.
    struct Input: Equatable {
        var kind: String
        var ending: Ending
        /// Chapters finished during this run (end − start of the tracker's completed count).
        var chaptersDone: Int
        /// Questions the AI answered (作业 / 考试 / 章节测验).
        var answered: Int
        /// AI batches that failed after their retries.
        var failedBatches: Int
        var tally: RunTally
    }

    /// The summary line, e.g. 「完成 12 节，2 处出错已跳过，1 处卡住已跳过」.
    static func line(_ input: Input) -> String {
        var parts: [String] = []
        switch input.ending {
        case .completed, .interrupted, .stopped:
            if input.kind == "课程" {
                parts.append("完成 \(max(0, input.chaptersDone)) 节")
                if input.answered > 0 { parts.append("AI 作答 \(input.answered) 题") }
            } else {
                parts.append("已作答 \(max(0, input.answered)) 题")
            }
        case .failed(let message):
            let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
            parts.append(text.isEmpty ? "\(input.kind)处理失败" : short(text, 40))
        }
        if input.tally.errors > 0 { parts.append("\(input.tally.errors) 处出错已跳过") }
        if input.tally.stuck > 0 { parts.append("\(input.tally.stuck) 处卡住已跳过") }
        if input.failedBatches > 0 { parts.append("\(input.failedBatches) 批题目 AI 未答出") }
        return parts.joined(separator: "，")
    }

    /// Notification title for the run's end (nil = no notification: the user stopped it).
    static func title(_ input: Input) -> String? {
        switch input.ending {
        case .completed: return input.kind == "识别题目" ? "识别题目完成" : "\(input.kind)运行完成"
        case .failed: return input.kind == "识别题目" ? "识别题目出错" : "\(input.kind)运行出错"
        case .interrupted: return input.kind == "识别题目" ? "识别题目已中断" : "\(input.kind)运行已中断"
        case .stopped: return nil
        }
    }

    /// Body for several accounts: one line each, prefixed with the account's label (账号 N / 备注).
    static func body(_ lines: [(label: String, line: String)]) -> String {
        if lines.count == 1 { return lines[0].line }
        return lines.map { "\($0.label)：\($0.line)" }.joined(separator: "\n")
    }

    /// Combined title for several accounts.
    static func combinedTitle(_ titles: [String]) -> String {
        let unique = Array(Set(titles))
        if unique.count == 1 { return unique[0] }
        return "运行结束"
    }

    static func short(_ text: String, _ limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit - 1)) + "…" : text
    }
}

/// Build 25: native texts around running tasks (pure, unit-tested).
enum RunNotices {
    /// Caption on the 课程 cover's run card while a task runs.
    static let cancelHint = "想停下的话，点「刷新网页」或「学习通首页」就会取消当前任务。"
    /// AI 设置 footer one-liner (user wording, 2026-12-20 19:09, 用户 form).
    static let aiFooter = "AI 回答只供参考，相关风险和费用由用户自己承担，与开发者及原开源项目作者无关。"
    /// 1.2 Beta (27): one line under the AI text (AI 设置, 免责声明 page) for the experimental web page.
    static let deepseekWebNote = "DeepSeek 网页版答题是实验性功能，DeepSeek 网页属于第三方服务，由用户自行登录和使用，相关风险由用户自行承担，与开发者及原开源项目作者无关。"
    /// Caption next to the disclaimer (upstream v2.6.0: chapter quizzes are submitted automatically).
    static let autoSubmitNote = "章节测验填完会自动提交，不再询问；作业和考试仍要用户自己提交。模型答案可能有误，开始前先核对设置。"

    /// Default button labels of a course confirm when the script passes none (desktop: Yes / No).
    static func confirmLabel(_ given: String?, title: String?, message: String) -> String {
        if let given, !given.isEmpty, given != "Yes" { return given }
        // Start questions: 「课程开始」 / 「考试开始」 titles, 「是否开始…」 / 「是否确认开始运行？」.
        let startTitle = (title ?? "").hasSuffix("开始")
        if startTitle || message.contains("是否开始") || message.contains("是否确认开始") { return "开始" }
        return "确定"
    }

    static func cancelLabel(_ given: String?) -> String {
        if let given, !given.isEmpty, given != "No" { return given }
        return "取消"
    }

    /// Reading countdown actually used: 0 with 「跳过读秒」 on (upstream `skip_countdown`).
    static func readSeconds(_ requested: Int, skipCountdown: Bool) -> Int {
        skipCountdown ? 0 : max(0, requested)
    }
}

/// 1.2 (31, user IMG_0351): size rule of the course confirm card (ConfirmCard in PromptLayer) — the
/// card hugs its content and is centred; it may grow to at most 75 % of the layer's height, beyond
/// which only the message scrolls. Pure (unit-tested).
enum ConfirmCardLayout {
    static let maxFraction: Double = 0.75

    /// Height of the box the card is centred in (nil before the layer has been measured).
    static func box(container: Double) -> Double? {
        container > 0 ? (container * maxFraction).rounded(.down) : nil
    }
}

/// 1.2 (31): content-sized sheets — the sheet is as tall as what it shows plus its bar / buttons
/// (`chrome`), never a fixed guess with an empty gap. Before the content is measured: `fallback`.
enum SheetFit {
    static func height(content: Double, chrome: Double, fallback: Double) -> Double {
        content > 0 ? (content + chrome).rounded(.up) : fallback
    }
}
