import Foundation

// 1.2 Beta (30): pure pieces of the Live Activity shared by the app and the widget extension
// (Foundation only; unit-tested in WelcomeLogicTests).

/// What the run is doing — one icon + colour, the same on the Dynamic Island (compact, minimal,
/// expanded) and the Lock Screen (「分阶段图标」, default on).
enum LiveStage: String, Codable, Hashable, CaseIterable {
    case document, video, audio, answering, recognizing, thinking, loading, done, error

    var symbol: String {
        switch self {
        case .document: return "book.fill"
        case .video: return "play.rectangle.fill"
        case .audio: return "waveform"
        case .answering: return "pencil.and.list.clipboard"
        case .recognizing: return "text.viewfinder"
        case .thinking: return "sparkles"
        case .loading: return "arrow.triangle.2.circlepath"
        case .done: return "checkmark.seal.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    /// Colour name (the widget maps it to a system colour).
    var colorName: String {
        switch self {
        case .document: return "orange"
        case .video: return "blue"
        case .audio: return "purple"
        case .answering: return "green"
        case .recognizing: return "blue"
        case .thinking: return "purple"
        case .loading: return "gray"
        case .done: return "green"
        case .error: return "red"
        }
    }

    var title: String {
        switch self {
        case .document: return "文档"
        case .video: return "视频"
        case .audio: return "音频"
        case .answering: return "作答"
        case .recognizing: return "识别中"
        case .thinking: return "AI 思考中"
        case .loading: return "加载"
        case .done: return "完成"
        case .error: return "出错"
        }
    }

    /// Running stage from what the app knows: answering (AI request, 作业 / 考试) → 作答; else the
    /// task point type of the step 「第 N 个 · 视频」; no type (between tasks, page loading) → 加载.
    static func running(kind: String, step: String?, aiActive: Bool) -> LiveStage {
        if kind == "识别题目" {
            if let step {
                if step.contains("思考") { return .thinking }
                if step.contains("填写") { return .answering }
            }
            return .recognizing
        }
        if aiActive || kind == "作业" || kind == "考试" { return .answering }
        guard let step, let range = step.range(of: " · ") else { return .loading }
        switch String(step[range.upperBound...]) {
        case "视频", "课堂回看": return .video
        case "音频": return .audio
        case "文档", "阅读": return .document
        case "章节测验", "测验": return .answering
        default: return .loading
        }
    }
}


/// 1.7.6 (82): real-time tool stage during an AI request (DeepSeek web search / dynamic font OCR).
/// Shown in the in-app status strip and the Live Activity; every outcome is transient and clears
/// back to the normal thinking/answering status automatically.
enum AIToolStatus: Equatable {
    case webSearching
    case webSearchDone(Int)
    case webSearchEmpty
    case webSearchSkipped
    case webSearchFailed(String)
    case webSearchUnsupported
    case fontDecoding
    case fontDone(Int)
    case fontFallback

    /// Compact status shown by the Live Activity / Dynamic Island.
    var short: String {
        switch self {
        case .webSearching: return "联网搜索中"
        case .webSearchDone(let n): return "搜索完成 · \(n) 条结果"
        case .webSearchEmpty: return "搜索无结果 · 按已有知识"
        case .webSearchSkipped: return "无需联网 · 直接作答"
        case .webSearchFailed: return "联网搜索失败 · 已回退"
        case .webSearchUnsupported: return "联网工具不可用 · 已回退"
        case .fontDecoding: return "正在解码动态字体"
        case .fontDone: return "动态字体识别完成"
        case .fontFallback: return "字体识别未命中 · 已回退"
        }
    }

    /// Headline for the in-app status strip.
    var headline: String {
        switch self {
        case .webSearching: return "AI 正在联网搜索"
        case .webSearchDone: return "联网搜索完成"
        case .webSearchEmpty: return "联网搜索无结果"
        case .webSearchSkipped: return "无需联网，直接作答"
        case .webSearchFailed: return "联网搜索失败"
        case .webSearchUnsupported: return "联网工具不可用"
        case .fontDecoding: return "AI 正在解码动态字体"
        case .fontDone: return "动态字体识别完成"
        case .fontFallback: return "动态字体识别未命中"
        }
    }

    /// One-line detail under the headline.
    var detail: String {
        switch self {
        case .webSearching: return "正在根据题目查找网页资料，完成后自动继续"
        case .webSearchDone(let n): return "收到 \(n) 条搜索结果，正在整理答案"
        case .webSearchEmpty: return "没有找到可用资料，按已有知识继续作答"
        case .webSearchSkipped: return "模型判断本题无需搜索"
        case .webSearchFailed(let reason): return reason.isEmpty ? "已自动回退普通模式" : "\(reason)，已自动回退普通模式"
        case .webSearchUnsupported: return "当前模型或接口不支持联网工具，已自动回退普通模式"
        case .fontDecoding: return "正在本机识别混淆字形，失败会回退静态解密"
        case .fontDone(let n): return "已补全 \(n) 个混淆字形，继续解析题目"
        case .fontFallback: return "未能可靠识别，已自动回退原静态解密结果"
        }
    }

    /// While in progress the status stays visible until an outcome or a safety timeout.
    var isInProgress: Bool {
        switch self {
        case .webSearching, .fontDecoding: return true
        default: return false
        }
    }

    /// Short badge for the compact Dynamic Island trailing slot.
    var compact: String {
        switch self {
        case .webSearching: return "搜索中"
        case .webSearchDone, .webSearchEmpty, .webSearchSkipped: return "搜索完成"
        case .webSearchFailed, .webSearchUnsupported: return "已回退"
        case .fontDecoding: return "解码中"
        case .fontDone, .fontFallback: return "识别完成"
        }
    }
}

/// The video the course page plays, from the keep-alive heartbeat (Bridge/Shim.swift `mediaSummary`
/// → `beat.video`, logged by PageKeepAlive as 「视频 播放 192/940s ×1.5」). Seconds, as read at `at`.
struct LiveVideo: Codable, Hashable {
    var position: Double
    var duration: Double
    var rate: Double
    var paused: Bool
    var at: Date

    /// Parses the 保活 heartbeat log line: `[账号 1] 心跳 #12 · … · 视频 播放 192/940s ×1.5 静音（共 2 个）`.
    /// Returns the account label and the video (nil video = the beat had none / an unusable one).
    static func parseBeat(_ line: String, at date: Date) -> (account: String, video: LiveVideo?)? {
        guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return nil }
        let account = String(line[line.index(after: line.startIndex)..<close])
        let rest = line[line.index(after: close)...]
        guard rest.contains(" 心跳 #") else { return nil }
        guard let marker = rest.range(of: "视频 ") else { return (account, nil) }
        let tail = rest[marker.upperBound...]
        let paused: Bool
        if tail.hasPrefix("播放 ") { paused = false } else if tail.hasPrefix("暂停 ") { paused = true } else { return (account, nil) }
        let numbers = tail.dropFirst(3)
        guard let slash = numbers.firstIndex(of: "/"), let s = numbers.firstIndex(of: "s"), slash < s,
              let t = Double(numbers[numbers.startIndex..<slash]),
              let d = Double(numbers[numbers.index(after: slash)..<s]) else { return (account, nil) }
        var rate = 1.0
        let after = numbers[numbers.index(after: s)...]
        if after.hasPrefix(" ×") {
            let digits = after.dropFirst(2).prefix { $0.isNumber || $0 == "." }
            if let value = Double(digits), value > 0 { rate = value }
        }
        guard d > 0, t >= 0 else { return (account, nil) }
        return (account, LiveVideo(position: min(t, d), duration: d, rate: rate, paused: paused, at: date))
    }

    var fraction: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }

    /// Wall-clock range the bar runs over while playing (start = when position would have been 0 at
    /// this rate, end = when the video ends), so `ProgressView(timerInterval:)` moves at the 倍速.
    var playRange: ClosedRange<Date> {
        let r = max(rate, 0.1)
        let start = at.addingTimeInterval(-position / r)
        let end = at.addingTimeInterval((duration - position) / r)
        return start...max(end, start.addingTimeInterval(1))
    }

    /// Wall-clock seconds left at the current rate.
    var remaining: TimeInterval { max(0, (duration - position) / max(rate, 0.1)) }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// 「03:12 / 15:40」 as at the last beat.
    var clockLine: String { "\(Self.clock(position)) / \(Self.clock(duration))" }

    /// 「1.5×」 (nothing at 1×).
    var rateText: String? {
        abs(rate - 1) < 0.01 ? nil : "\(String(format: "%g", rate))×"
    }

    /// 「约 8 分钟看完」 / 「不到 1 分钟看完」.
    var remainingText: String {
        let minutes = Int((remaining / 60).rounded(.up))
        return remaining < 60 ? "不到 1 分钟看完" : "约 \(minutes) 分钟看完"
    }

    /// A beat older than this is not shown (the page stopped beating).
    static let staleAfter: TimeInterval = 45

    func isFresh(now: Date) -> Bool { now.timeIntervalSince(at) < Self.staleAfter }

    // MARK: 1.2 (35) 「视频实时进度」

    /// Read-only probe the app evaluates in the course page (main frame, recursing into same-origin
    /// frames like the keep-alive heartbeat's media summary): the playing video, else the first one with
    /// a duration. Returns a JSON string or null. Changes nothing on the page.
    static let probeScript = """
    (function(){var best=null;function c(w,d){if(d>6)return;try{var n=w.document.querySelectorAll("video,audio");\
    for(var i=0;i<n.length;i++){var e=n[i];var it={p:!!e.paused,t:+e.currentTime||0,d:isFinite(e.duration)?+e.duration:0,r:+e.playbackRate||1};\
    if(!best||(best.p&&!it.p)||(best.d<=0&&it.d>0&&best.p===it.p))best=it;}}catch(x){}\
    try{for(var j=0;j<w.frames.length;j++)c(w.frames[j],d+1);}catch(x){}}c(window,0);return best?JSON.stringify(best):null;})()
    """

    /// The probe's answer → a video (nil: no video, no duration, unreadable).
    static func parseProbe(_ json: String?, at date: Date) -> LiveVideo? {
        guard let json, let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func number(_ key: String) -> Double? { (object[key] as? NSNumber)?.doubleValue }
        guard let duration = number("d"), duration.isFinite, duration > 0,
              let position = number("t"), position.isFinite, position >= 0 else { return nil }
        let paused = (object["p"] as? Bool) ?? ((object["p"] as? NSNumber)?.boolValue ?? true)
        var rate = number("r") ?? 1
        if !rate.isFinite || rate <= 0 { rate = 1 }
        return LiveVideo(position: min(position, duration), duration: duration, rate: rate, paused: paused, at: date)
    }

    /// Estimated position at `now`: advances at the rate between two readings while playing (clamped to
    /// the duration), frozen while paused.
    func estimatedPosition(at now: Date) -> Double {
        guard !paused else { return position }
        return min(duration, max(0, position + max(0, now.timeIntervalSince(at)) * rate))
    }

    /// 「视频 03:12 / 15:40」 at `now` (estimated between readings).
    func progressText(at now: Date) -> String {
        "视频 \(Self.clock(estimatedPosition(at: now))) / \(Self.clock(duration))"
    }

    /// Fraction at `now` (estimated).
    func fraction(at now: Date) -> Double {
        duration > 0 ? min(1, max(0, estimatedPosition(at: now) / duration)) : 0
    }

    /// When the video will end at this rate (wall clock), nil while paused.
    var endsAt: Date? {
        paused ? nil : at.addingTimeInterval(remaining)
    }

    /// Whether a new reading must be pushed to the Live Activity: play state / rate / length changed, the
    /// estimate drifted ≥ 2 s from the reading, or — at a rate other than 1× (the position text cannot run
    /// by itself) — every `refreshAtRate` seconds.
    static let refreshAtRate: TimeInterval = 5

    static func needsPush(shown: LiveVideo?, new: LiveVideo?) -> Bool {
        guard let new else { return shown != nil }
        guard let shown else { return true }
        if shown.paused != new.paused || abs(shown.rate - new.rate) > 0.01 || abs(shown.duration - new.duration) >= 1 { return true }
        if abs(shown.estimatedPosition(at: new.at) - new.position) >= 2 { return true }
        if !new.paused, abs(new.rate - 1) > 0.01, new.at.timeIntervalSince(shown.at) >= refreshAtRate { return true }
        return false
    }

    /// The newer of two readings (heartbeat and probe both feed the same account).
    static func newer(_ a: LiveVideo?, _ b: LiveVideo?) -> LiveVideo? {
        guard let a else { return b }
        guard let b else { return a }
        return b.at >= a.at ? b : a
    }
}

/// 1.2 Beta (30): how long the final state stays (Live Activity): a completed run updates silently
/// to 已完成 and ends 3 s later with `.immediate` (「完成后自动收起」); every other ending keeps the
/// earlier rule.
enum LiveEnding {
    static let quickEndDelay: TimeInterval = 3

    static func quickEnds(succeeded: Bool, enabled: Bool) -> Bool { succeeded && enabled }
}

/// 1.2 (31): 「实时题号」 for the Live Activity. 1.2 (32, user 17:33 / 17:34): it counts what has
/// ACTUALLY been filled in — 「已答 n 题 · 还差 m−n 题」, compact 「n/m」, bar n/m. n starts at 0 and
/// never jumps to the total at the start (build 31 showed the AI request's answer count, which reached
/// the total as soon as the model replied, and nothing at all in the 作业 「填写答案」 stage).
/// Sources (native only): 考试 fills one question per page and the native exam state behind the step
/// 「填写第 k/m 题」 says k−1 are filled; a 作业 page reports its fill as a whole — the count becomes the
/// answers it was given (questions skipped as unsupported / failing the self-check were never given
/// one) when the page's own confirm shows (filling done). Nothing known → nil.
struct LiveQuestion: Codable, Hashable {
    /// 1-based number of the question being filled when the page reports it (考试), else nil.
    var current: Int?
    /// Questions filled so far.
    var answered: Int
    var total: Int

    var compact: String { "\(answered)/\(total)" }

    var line: String { "已答 \(answered) 题 · 还差 \(max(0, total - answered)) 题" }

    var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(answered) / Double(total)))
    }

    /// `step` is the account's step text: 考试 fill phase 「填写第 k/m 题」 (the collect phase
    /// 「采集第 …」 is not answering → not used). `pageFilled` / `pageTotal`: the 作业 / 考试 page's
    /// question list as received natively and how many of them it has filled (0 total = none).
    static func make(step: String?, pageFilled: Int, pageTotal: Int) -> LiveQuestion? {
        if let step, step.hasPrefix("填写第 "), let slash = step.firstIndex(of: "/"), let end = step.range(of: " 题") {
            let start = step.index(step.startIndex, offsetBy: 4)
            if start < slash, slash < end.lowerBound,
               let current = Int(step[start..<slash]), let total = Int(step[step.index(after: slash)..<end.lowerBound]),
               total > 0, current >= 1, current <= total {
                return LiveQuestion(current: current, answered: current - 1, total: total)
            }
        }
        if pageTotal > 0 {
            return LiveQuestion(current: nil, answered: min(max(0, pageFilled), pageTotal), total: pageTotal)
        }
        return nil
    }
}

/// 1.2 (32): the 作业 / 考试 page's fill counter (pure; RunActivityController keeps one per account).
/// `received` → n = 0 of m; `returned` (answers handed to the page) is NOT yet filled; `pageConfirmed`
/// (the page's own confirm after filling) → n = the answers it was given.
struct PageFillCounter: Equatable {
    var total: Int
    var returned = 0
    var filled = 0

    init(total: Int) { self.total = max(0, total) }

    /// 1.2 (33): the page reported its fill question by question (`fillProgress`) — then its confirm
    /// no longer jumps to the answers handed over (the reported count is the real one).
    var progressive = false

    mutating func answersReturned(_ count: Int) { returned = min(max(0, count), total) }

    /// Fallback when the page sent no per-question message: its confirm after filling → the answers
    /// it was given count as filled.
    mutating func pageConfirmed() {
        guard !progressive else { return }
        filled = max(filled, returned)
    }

    /// 1.2 (33): one `fillProgress` message — `filled` questions of the page are filled now (never
    /// counts down, never above the page's questions).
    mutating func progress(filled count: Int) {
        progressive = true
        filled = max(filled, min(max(0, count), total))
    }

    /// Every question of the page is filled.
    var isComplete: Bool { total > 0 && filled >= total }
}

/// 1.2 (33): the 作业 page's per-question message. The injected homework script (work.js) logs
/// `[uxs:fillProgress] {"type":"fillProgress","filled":n,"total":m,"webview":"third-party-<id>"}` through
/// the existing log bridge after each question it really filled (skipped / manual / self-check failures
/// send nothing); the app reads it from its log (no change to the web layer).
enum FillProgressMessage {
    static let prefix = "[uxs:fillProgress] "
    static let labelPrefix = "third-party-"

    struct Parsed: Equatable {
        var account: UUID
        var filled: Int
        var total: Int
    }

    static func parse(_ line: String) -> Parsed? {
        guard line.hasPrefix(prefix) else { return nil }
        let body = line.dropFirst(prefix.count)
        guard let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["type"] as? String == "fillProgress",
              let label = object["webview"] as? String, label.hasPrefix(labelPrefix),
              let account = UUID(uuidString: String(label.dropFirst(labelPrefix.count))),
              let filled = (object["filled"] as? NSNumber)?.intValue,
              let total = (object["total"] as? NSNumber)?.intValue,
              filled >= 0, total >= 0 else { return nil }
        return Parsed(account: account, filled: filled, total: total)
    }
}

/// 1.2 (33): coalesces the per-question Live Activity updates — at most one every `interval` (0.5 s);
/// what arrives in between is merged into ONE trailing update; the final count (page complete) is
/// always sent at once.
struct FillProgressThrottle: Equatable {
    static let interval: TimeInterval = 0.5
    var lastSent = Date.distantPast
    var pending = false

    /// nil = a trailing update is already scheduled (it will carry this change); 0 = send now; > 0 =
    /// schedule the trailing update after that many seconds.
    mutating func schedule(at now: Date, final: Bool) -> TimeInterval? {
        let wait = Self.interval - now.timeIntervalSince(lastSent)
        if final || wait <= 0 {
            lastSent = now
            pending = false
            return 0
        }
        if pending { return nil }
        pending = true
        return wait
    }

    /// The trailing update went out.
    mutating func fired(at now: Date) {
        pending = false
        lastSent = now
    }
}

// MARK: 1.2 (34) — 后台中断提示

/// 1.2 (34, user): iOS suspends the app (and its web view) in the background after a few questions, so
/// answering silently stops. A suspended app runs no code, so the Live Activity tells the user itself:
/// every update of a running task carries `staleDate = now + 45 s` and is re-sent every 20 s while the
/// app is alive; once the app is suspended no update arrives, the system marks the activity stale and
/// the widget shows 「已暂停」 / 「后台被系统暂停 · 回到 uXueScript 继续」 (pause icon, orange) with the
/// n/m progress kept. If the app still gets CPU in the background but the page makes no progress for
/// 45 s, it pushes the same state itself (`backgroundPaused`). Back in front, the next update clears
/// it. No notification, alert or sound — only the activity's own content changes. Pure logic.
enum LivePause {
    /// staleDate of a running task's update while the switch is on.
    static let staleAfter: TimeInterval = 45
    /// Re-send interval while the app is alive (well under `staleAfter`).
    static let heartbeat: TimeInterval = 20
    /// No progress for this long while in the background → the app reports the pause itself.
    static let stallAfter: TimeInterval = 45

    static let compact = "已暂停"
    /// 1.2 (35): the user-facing line (was 「后台被系统暂停 · 回到 uXueScript 继续」).
    static let line = "已暂停 · 回到 uXueScript 继续"
    static let symbol = "pause.circle.fill"
    static let colorName = "orange"

    /// 1.7.1: a Live Activity that reached `stale` must still receive updates, or returning to the
    /// foreground can never clear 「已暂停」. Only ended / dismissed activities are final.
    static func canUpdate(ended: Bool, dismissed: Bool) -> Bool { !ended && !dismissed }

    /// Whether the widget shows the paused state: the switch is on (carried in the state), the task is
    /// still running / waiting, and the activity went stale or the app reported the pause.
    static func shows(enabled: Bool, finished: Bool, isStale: Bool, reported: Bool) -> Bool {
        enabled && !finished && (isStale || reported)
    }

    /// staleDate of an update: 45 s for a running task with the switch on, else the earlier 30 min;
    /// nil for a final state (never stale).
    static func staleDate(now: Date, enabled: Bool, finished: Bool, legacy: TimeInterval = 30 * 60) -> Date? {
        if finished { return nil }
        return now.addingTimeInterval(enabled ? staleAfter : legacy)
    }

    /// Re-send interval of the running state.
    static func heartbeatInterval(enabled: Bool, legacy: TimeInterval = 10 * 60) -> TimeInterval {
        enabled ? heartbeat : legacy
    }

    /// The app is in the background and the page has made no progress for `stallAfter` (a model
    /// request in flight is progress being waited for, not a stall).
    static func stalled(inBackground: Bool, lastProgress: Date, now: Date, requestInFlight: Bool) -> Bool {
        inBackground && !requestInFlight && now.timeIntervalSince(lastProgress) >= stallAfter
    }

    /// 1.2 (35): the app is in the background without a keep-alive (the system grants only a short,
    /// finite background time) — it will be suspended soon and cannot report the pause later, so it shows
    /// 「已暂停」 at once. With background audio the remaining time is unlimited.
    static func willSuspend(backgroundTimeRemaining: TimeInterval) -> Bool {
        backgroundTimeRemaining.isFinite && backgroundTimeRemaining < 10 * 60
    }

    /// How often the app re-checks for a stall while in the background (well under `stallAfter`).
    static let backgroundCheck: TimeInterval = 10

    /// 1.2 (35): whether a keep-alive beat is real progress. A beat only proves the page's timer runs —
    /// in the background the page can stay alive while the task itself stands still (video paused by
    /// the system, a stuck step). 1.2 (34) counted every beat as progress, so the pause never showed. Now
    /// only a video position that moved (≥ 1 s) counts.
    static func beatIsProgress(old: LiveVideo?, new: LiveVideo?) -> Bool {
        guard let new else { return false }
        guard let old else { return !new.paused }
        return abs(new.position - old.position) >= 1
    }

    /// 1.2 (35): what counts as progress in two consecutive states: everything except the beat's own
    /// timestamp and the pause flag (the video counts by whole seconds of position and its play state).
    static func videoMark(_ video: LiveVideo?) -> String {
        guard let video else { return "-" }
        return "\(Int(video.position))|\(video.paused ? 1 : 0)|\(video.rate)"
    }

    /// Compact trailing text: 「已暂停」 while paused, else the normal text.
    static func compactText(paused: Bool, normal: String) -> String {
        paused ? compact : normal
    }

    /// n/m kept on the paused state (questions filled while answering, else chapters).
    static func progressText(question: LiveQuestion?, chapterDone: Int, chapterTotal: Int, isCourse: Bool) -> String? {
        if let question { return question.compact }
        if isCourse && chapterTotal > 0 { return "\(chapterDone)/\(chapterTotal)" }
        return nil
    }
}

/// 1.7.7 (83): background keep-alive audio states shown in the Live Activity.
/// Real state only: written by KeepAlive when the audio session really changes, never a fixed placeholder.
enum LiveAudioNotice {
    static let interrupted = "音频被系统中断 · 结束后自动恢复"
    static let interruptedCompact = "音频中断"
    static let recovering = "后台音频已中断 · 正在恢复"
    static let recoveringCompact = "恢复中"
    static let recovered = "后台音频已恢复"
    static let recoveredCompact = "已恢复"
    static let paused = "音频已暂停 · 点按播放继续"
    static let pausedCompact = "已暂停"
    static let failed = "后台音频已断开 · 回到 uXueScript 继续"
    static let failedCompact = "音频断开"
    static let failedActive = "后台保活音频未启动 · 请重新开始任务"
    static let failedActiveCompact = "音频异常"

    static func isAlert(_ text: String?) -> Bool {
        guard let text else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// 1.5 (57): the page's answer-fill progress. questions/page.js logs
/// `[uxs:autoFill] {"type":"autoFill","filled":3,"total":12,"skipped":1,"done":false,"webview":"third-party-<id>"}`
/// after each real fill and once with `"done":true` at the end; the app only displays it, never changes filling.
enum AutoFillMessage {
    static let prefix = "[uxs:autoFill] "
    static let labelPrefix = "third-party-"

    struct Parsed: Equatable {
        var account: UUID
        var filled: Int
        var total: Int
        var skipped: Int
        var done: Bool
    }

    static func parse(_ line: String) -> Parsed? {
        guard line.hasPrefix(prefix) else { return nil }
        let body = line.dropFirst(prefix.count)
        guard let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["type"] as? String == "autoFill",
              let label = object["webview"] as? String, label.hasPrefix(labelPrefix),
              let account = UUID(uuidString: String(label.dropFirst(labelPrefix.count))),
              let filled = (object["filled"] as? NSNumber)?.intValue,
              let total = (object["total"] as? NSNumber)?.intValue,
              filled >= 0, total >= 0 else { return nil }
        return Parsed(account: account,
                      filled: filled,
                      total: total,
                      skipped: (object["skipped"] as? NSNumber)?.intValue ?? 0,
                      done: object["done"] as? Bool ?? false)
    }
}
