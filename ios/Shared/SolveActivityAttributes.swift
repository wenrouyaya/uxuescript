import ActivityKit
import Foundation

/// Live Activity (Dynamic Island / Lock Screen) of a running task: a course run (chapters, task
/// points, chapter quizzes), a homework (作业) or an exam (考试). Compiled into both the app and the
/// LiveActivity widget extension, so the two always agree on the encoded content state.
///
/// One activity aggregates every account whose task is 运行中; it starts when the first one starts
/// and ends when the last one ends. The type keeps its build-4 name so activities left over from
/// build 4 are still found (and ended) on launch; every field decodes with a default for the same
/// reason.
struct SolveActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable, Hashable {
            /// The task is 运行中.
            case running
            /// The task waits for the user to answer a confirmation in the app.
            case waiting
            /// Finished.
            case succeeded
            /// Finished, but some answering failed (batches or a whole request).
            case partial
            /// The task reported a failure.
            case failed
            /// Stopped by the user (cancelled, navigated away, account closed).
            case stopped
            /// Ended without finishing (page lost, web process ended, app quit).
            case interrupted
        }

        var phase: Phase = .running
        /// Account name of the shown account.
        var title: String = ""
        /// Other accounts in this activity ("等 N 个账号" counts them together with `title`).
        var otherAccounts: Int = 0
        /// 课程 / 作业 / 考试.
        var kind: String = "课程"
        /// Course name (already shortened by the app).
        var course: String?
        var chapterDone: Int = 0
        var chapterTotal: Int = 0
        /// Current chapter title (already shortened by the app).
        var chapterTitle: String?
        /// Current step: 第 N 个 · 视频 / 采集第 3/20 题 / 填写答案 …
        var step: String?
        /// A model request (answering) is in progress right now.
        var aiActive: Bool = false
        /// Answering in progress: questions / batches of the running request(s).
        var solvedQuestions: Int = 0
        var totalQuestions: Int = 0
        var doneBatches: Int = 0
        var totalBatches: Int = 0
        /// Questions answered successfully by finished requests of this run.
        var runSolved: Int = 0
        /// Failed batches of this run (finished and running requests).
        var failedBatches: Int = 0
        /// Requests of this run that failed as a whole.
        var failedSolves: Int = 0
        var startedAt: Date = Date()
        var endedAt: Date?
        /// Short reason for a final state.
        var detail: String?
        /// 1.2 Beta (30): what the run is doing (分阶段图标); nil = the earlier icons.
        var stage: LiveStage?
        /// 1.2 Beta (30): the playing video from the keep-alive heartbeat (视频进度); nil = not shown.
        var video: LiveVideo?
        /// 1.2 Beta (30): 「任务点 N」 — 1-based index of the task point on the chapter page (no total
        /// is known, so none is shown).
        var taskPoint: Int?
        /// 1.2 Beta (30): today's recorded numbers of the shown account (DailyStatsStore); nil = omitted.
        var todayChapters: Int?
        var todayQuestions: Int?
        /// 1.2 (31): 「实时题号」 while answering (nil = not shown).
        var question: LiveQuestion?
        /// 1.2 (34): 「后台中断提示」 is on (the widget cannot read the app's settings).
        var pauseHint: Bool = false
        /// 1.2 (34): the app itself saw the page stall in the background (`LivePause.stalled`).
        var backgroundPaused: Bool = false
        /// 1.2 (35): 「视频实时进度」 is on — the island's compact view counts the video down live.
        var videoLive: Bool = false
        /// 1.5.1 (58): 「识别本页题目并作答」 — 识别中 / AI 思考中 / 正在填写答案.
        var manualStatus: String?
        var manualFilled: Int = 0
        var manualTotal: Int = 0
        var manualSkipped: Int = 0
        /// 1.5.2 (59): native page title for 作业 / 考试 / 识别题目 cards.
        var pageTitle: String?
        /// 1.7.6 (82): current tool stage during an AI request (联网搜索中 / 正在解码动态字体 / 结果提示); nil = normal.
        var toolStatus: String?
        /// 1.7.7 (83): real background keep-alive audio status (nil = normal). Written from audited audio
        /// session / player transitions, not from a guessed timer.
        var audioAlert: String?
        var audioCompact: String?
        var audioNeedsForeground: Bool = false

        enum CodingKeys: String, CodingKey {
            case phase, title, otherAccounts, kind, course, chapterDone, chapterTotal, chapterTitle, step
            case aiActive, solvedQuestions, totalQuestions, doneBatches, totalBatches, runSolved
            case failedBatches, failedSolves, startedAt, endedAt, detail
            case stage, video, taskPoint, todayChapters, todayQuestions, question
            case pauseHint, backgroundPaused, videoLive
            case manualStatus, manualFilled, manualTotal, manualSkipped, pageTitle, toolStatus
            case audioAlert, audioCompact, audioNeedsForeground
        }

        init(phase: Phase, title: String, otherAccounts: Int, kind: String, course: String?,
             chapterDone: Int, chapterTotal: Int, chapterTitle: String?, step: String?,
             aiActive: Bool, solvedQuestions: Int, totalQuestions: Int, doneBatches: Int, totalBatches: Int,
             runSolved: Int, failedBatches: Int, failedSolves: Int,
             startedAt: Date, endedAt: Date?, detail: String?,
             stage: LiveStage? = nil, video: LiveVideo? = nil, taskPoint: Int? = nil,
             todayChapters: Int? = nil, todayQuestions: Int? = nil, question: LiveQuestion? = nil,
             pauseHint: Bool = false, backgroundPaused: Bool = false, videoLive: Bool = false,
             manualStatus: String? = nil, manualFilled: Int = 0, manualTotal: Int = 0,
             manualSkipped: Int = 0, pageTitle: String? = nil, toolStatus: String? = nil,
             audioAlert: String? = nil, audioCompact: String? = nil, audioNeedsForeground: Bool = false) {
            self.phase = phase
            self.title = title
            self.otherAccounts = otherAccounts
            self.kind = kind
            self.course = course
            self.chapterDone = chapterDone
            self.chapterTotal = chapterTotal
            self.chapterTitle = chapterTitle
            self.step = step
            self.aiActive = aiActive
            self.solvedQuestions = solvedQuestions
            self.totalQuestions = totalQuestions
            self.doneBatches = doneBatches
            self.totalBatches = totalBatches
            self.runSolved = runSolved
            self.failedBatches = failedBatches
            self.failedSolves = failedSolves
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.detail = detail
            self.stage = stage
            self.video = video
            self.taskPoint = taskPoint
            self.todayChapters = todayChapters
            self.todayQuestions = todayQuestions
            self.question = question
            self.pauseHint = pauseHint
            self.backgroundPaused = backgroundPaused
            self.videoLive = videoLive
            self.manualStatus = manualStatus
            self.manualFilled = manualFilled
            self.manualTotal = manualTotal
            self.manualSkipped = manualSkipped
            self.pageTitle = pageTitle
            self.toolStatus = toolStatus
            self.audioAlert = audioAlert
            self.audioCompact = audioCompact
            self.audioNeedsForeground = audioNeedsForeground
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            phase = (try? c.decodeIfPresent(Phase.self, forKey: .phase)) ?? .interrupted
            title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
            otherAccounts = (try? c.decodeIfPresent(Int.self, forKey: .otherAccounts)) ?? 0
            kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "课程"
            course = try? c.decodeIfPresent(String.self, forKey: .course)
            chapterDone = (try? c.decodeIfPresent(Int.self, forKey: .chapterDone)) ?? 0
            chapterTotal = (try? c.decodeIfPresent(Int.self, forKey: .chapterTotal)) ?? 0
            chapterTitle = try? c.decodeIfPresent(String.self, forKey: .chapterTitle)
            step = try? c.decodeIfPresent(String.self, forKey: .step)
            aiActive = (try? c.decodeIfPresent(Bool.self, forKey: .aiActive)) ?? false
            solvedQuestions = (try? c.decodeIfPresent(Int.self, forKey: .solvedQuestions)) ?? 0
            totalQuestions = (try? c.decodeIfPresent(Int.self, forKey: .totalQuestions)) ?? 0
            doneBatches = (try? c.decodeIfPresent(Int.self, forKey: .doneBatches)) ?? 0
            totalBatches = (try? c.decodeIfPresent(Int.self, forKey: .totalBatches)) ?? 0
            runSolved = (try? c.decodeIfPresent(Int.self, forKey: .runSolved)) ?? 0
            failedBatches = (try? c.decodeIfPresent(Int.self, forKey: .failedBatches)) ?? 0
            failedSolves = (try? c.decodeIfPresent(Int.self, forKey: .failedSolves)) ?? 0
            startedAt = (try? c.decodeIfPresent(Date.self, forKey: .startedAt)) ?? Date()
            endedAt = try? c.decodeIfPresent(Date.self, forKey: .endedAt)
            detail = try? c.decodeIfPresent(String.self, forKey: .detail)
            stage = try? c.decodeIfPresent(LiveStage.self, forKey: .stage)
            video = try? c.decodeIfPresent(LiveVideo.self, forKey: .video)
            taskPoint = try? c.decodeIfPresent(Int.self, forKey: .taskPoint)
            todayChapters = try? c.decodeIfPresent(Int.self, forKey: .todayChapters)
            todayQuestions = try? c.decodeIfPresent(Int.self, forKey: .todayQuestions)
            question = try? c.decodeIfPresent(LiveQuestion.self, forKey: .question)
            pauseHint = (try? c.decodeIfPresent(Bool.self, forKey: .pauseHint)) ?? false
            backgroundPaused = (try? c.decodeIfPresent(Bool.self, forKey: .backgroundPaused)) ?? false
            videoLive = (try? c.decodeIfPresent(Bool.self, forKey: .videoLive)) ?? false
            manualStatus = try? c.decodeIfPresent(String.self, forKey: .manualStatus)
            manualFilled = (try? c.decodeIfPresent(Int.self, forKey: .manualFilled)) ?? 0
            manualTotal = (try? c.decodeIfPresent(Int.self, forKey: .manualTotal)) ?? 0
            manualSkipped = (try? c.decodeIfPresent(Int.self, forKey: .manualSkipped)) ?? 0
            pageTitle = try? c.decodeIfPresent(String.self, forKey: .pageTitle)
            toolStatus = try? c.decodeIfPresent(String.self, forKey: .toolStatus)
            audioAlert = try? c.decodeIfPresent(String.self, forKey: .audioAlert)
            audioCompact = try? c.decodeIfPresent(String.self, forKey: .audioCompact)
            audioNeedsForeground = (try? c.decodeIfPresent(Bool.self, forKey: .audioNeedsForeground)) ?? false
        }

        /// 1.2 (34): the paused state shows (switch on, still running, stale or reported by the app).
        func showsPause(isStale: Bool) -> Bool {
            LivePause.shows(enabled: pauseHint, finished: isFinished, isStale: isStale, reported: backgroundPaused)
        }

        /// 1.2 (34): the state the widget draws — `backgroundPaused` folded together with the system's
        /// staleness, so every view only reads `pausedShown`.
        func displayed(isStale: Bool) -> Self {
            var copy = self
            copy.backgroundPaused = showsPause(isStale: isStale)
            return copy
        }

        /// 1.7.7 (83): a real audio problem is also shown through the same pause/notice surface.
        var audioAlertShown: Bool { !isFinished && pauseHint && LiveAudioNotice.isAlert(audioAlert) }

        /// 1.2 (34): draw 「已暂停」 (only meaningful on a `displayed(isStale:)` copy).
        var pausedShown: Bool {
            LivePause.shows(enabled: pauseHint, finished: isFinished, isStale: false, reported: backgroundPaused)
                || audioAlertShown
        }

        /// 1.7.7 (83): notice line / compact text / icon / colour. Audio-failure text wins over the generic
        /// paused line so the user sees whether the app is recovering or must return to the foreground.
        var alertLine: String {
            if audioAlertShown, let audioAlert { return audioAlert }
            return LivePause.line
        }

        var alertCompact: String {
            if audioAlertShown, let audioCompact, !audioCompact.isEmpty { return audioCompact }
            if audioAlertShown, audioNeedsForeground { return LiveAudioNotice.failedCompact }
            return LivePause.compact
        }

        var alertSymbol: String {
            audioAlertShown && audioNeedsForeground ? "exclamationmark.triangle.fill" : LivePause.symbol
        }

        var alertColorName: String {
            audioAlertShown && audioNeedsForeground ? "red" : LivePause.colorName
        }

        var isFinished: Bool { phase != .running && phase != .waiting }

        var isCourse: Bool { kind == "课程" }

        /// Account line: "账号 1" or "账号 1 等 3 个账号".
        var accountLine: String {
            otherAccounts > 0 ? "\(title) 等 \(otherAccounts + 1) 个账号" : title
        }

        var aiFraction: Double {
            guard totalBatches > 0 else { return 0 }
            return min(1, max(0, Double(doneBatches) / Double(totalBatches)))
        }

        var chapterFraction: Double {
            guard chapterTotal > 0 else { return 0 }
            return min(1, max(0, Double(chapterDone) / Double(chapterTotal)))
        }

        /// The progress the compact views show: answering while it runs, else chapters.
        var fraction: Double {
            if let question { return question.fraction }
            return aiActive ? aiFraction : chapterFraction
        }

        var phaseTitle: String {
            switch phase {
            case .running:
                if let toolStatus, !toolStatus.isEmpty { return toolStatus }
                if kind == "识别题目", let manualStatus { return manualStatus }
                return aiActive ? "AI 答题中" : "运行中"
            case .waiting: return "等待确认"
            case .succeeded: return "已完成"
            case .partial: return kind == "识别题目" ? "已完成" : "已完成（部分失败）"
            case .failed: return "失败"
            case .stopped: return "已停止"
            case .interrupted: return "已中断"
            }
        }

        /// "题目 3/10 · 批次 1/3" while answering.
        var aiLine: String {
            "AI 答题 \(solvedQuestions)/\(totalQuestions) 题 · 批次 \(doneBatches)/\(totalBatches)"
        }

        var chapterLine: String? {
            chapterTotal > 0 ? "章节 \(chapterDone)/\(chapterTotal)" : nil
        }

        /// One line for a final state: 章节 12/12 · 答题成功 N 题 · 失败 M 批.
        var summary: String {
            if kind == "识别题目" {
                var parts = ["已答 \(manualFilled) 题"]
                if manualSkipped > 0 { parts.append("还有 \(manualSkipped) 题需人工处理") }
                return parts.joined(separator: " · ")
            }
            var parts: [String] = []
            if isCourse, let chapterLine { parts.append(chapterLine) }
            let solved = runSolved
            if solved > 0 || !isCourse { parts.append("答题成功 \(solved) 题") }
            if failedBatches > 0 { parts.append("失败 \(failedBatches) 批") }
            if failedSolves > 0 && failedBatches == 0 { parts.append("答题失败 \(failedSolves) 次") }
            if parts.isEmpty { parts.append(kind) }
            return parts.joined(separator: " · ")
        }
    }

    /// Nothing is fixed for the whole activity; everything lives in the content state.
    var appName: String = "uXueScript"
}
