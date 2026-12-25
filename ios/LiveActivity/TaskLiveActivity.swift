import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen banner + Dynamic Island for `SolveActivityAttributes` (a running course / 作业 /
/// 考试 task). Only semantic colours and system tints are used, so both the light and the dark
/// system appearance read well.
struct TaskLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SolveActivityAttributes.self) { context in
            // 1.2 (34): 「后台中断提示」 — a stale running task (the app was suspended) shows 「已暂停」.
            LockScreenView(state: context.state.displayed(isStale: context.isStale), isStale: context.isStale)
                .activityBackgroundTint(nil)
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let state = context.state.displayed(isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        StateIcon(state: state)
                            .font(.title3)
                        Text(verbatim: state.pausedShown ? LivePause.compact : (state.manualStatus ?? state.stage?.title ?? state.kind))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ElapsedText(state: state)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(state.isFinished ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(verbatim: state.accountLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandDetail(state: state, isStale: context.isStale)
                        .padding(.horizontal, 4)
                }
            } compactLeading: {
                StateIcon(state: state)
            } compactTrailing: {
                CompactTrailing(state: state)
            } minimal: {
                MinimalView(state: state)
            }
            // No widgetURL / Link: a tap just brings the app to the front as it is (no tab switch,
            // no account selection).
            .keylineTint(state.tint)
        }
    }
}

extension SolveActivityAttributes.ContentState {
    /// 1.2 Beta (30): the stage icon (分阶段图标) when the app sent one, else the earlier icon.
    var symbol: String {
        if pausedShown { return LivePause.symbol }
        if let stage { return stage.symbol }
        return legacySymbol
    }

    var tint: Color {
        if pausedShown { return LiveColors.color(LivePause.colorName) }
        if let stage { return LiveColors.color(stage.colorName) }
        return legacyTint
    }

    private var legacySymbol: String {
        switch phase {
        case .running:
            if aiActive { return "sparkles" }
            switch kind {
            case "作业": return "square.and.pencil"
            case "考试": return "doc.text.fill"
            case "识别题目": return "text.viewfinder"
            default: return "book.fill"
            }
        case .waiting: return "hand.raised.fill"
        case .succeeded: return "checkmark.circle.fill"
        case .partial: return "exclamationmark.triangle.fill"
        case .failed: return "xmark.octagon.fill"
        case .stopped: return "stop.circle.fill"
        case .interrupted: return "pause.circle.fill"
        }
    }

    private var legacyTint: Color {
        switch phase {
        case .running: return aiActive ? .purple : .blue
        case .waiting: return .orange
        case .succeeded: return .green
        case .partial: return .orange
        case .failed: return .red
        case .stopped, .interrupted: return .gray
        }
    }

    /// Course line under the header: 章节 3/12 · 第 1 个 · 视频 (course) or the step (作业/考试).
    var progressLine: String? {
        let parts = [isCourse ? chapterLine : nil, step].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

enum LiveColors {
    static func color(_ name: String) -> Color {
        switch name {
        case "orange": return .orange
        case "blue": return .blue
        case "purple": return .purple
        case "green": return .green
        case "red": return .red
        default: return .gray
        }
    }
}

/// 1.2 Beta (30): the icon switches with `.symbolEffect(.replace)` when the stage changes (same set on
/// the island compact / minimal / expanded and the Lock Screen).
private struct StateIcon: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        Image(systemName: state.symbol)
            .foregroundStyle(state.tint)
            .contentTransition(.symbolEffect(.replace))
    }
}

/// Lock Screen: the icon on a rounded tile in the stage colour (la_lock3.png).
private struct StageTile: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        Image(systemName: state.symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 34, height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(state.tint.gradient))
    }
}

/// 1.2 Beta (30): 视频进度 — the bar moves at the 倍速 between two heartbeats
/// (`ProgressView(timerInterval:)`), stops while paused; 「03:12 / 15:40」 (live at 1×, as of the last
/// heartbeat otherwise) · 「1.5× · 约 8 分钟看完」.
private struct VideoRow: View {
    let video: LiveVideo
    var trailingExtra: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Group {
                if video.paused {
                    ProgressView(value: video.fraction)
                } else {
                    ProgressView(timerInterval: video.playRange, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                }
            }
            .tint(.blue)
            HStack(spacing: 6) {
                if !video.paused, video.rateText == nil {
                    // 1×: the position runs live.
                    HStack(spacing: 0) {
                        Text(verbatim: "视频 ")
                        Text(timerInterval: video.playRange, countsDown: false)
                            .frame(maxWidth: 48, alignment: .leading)
                        Text(verbatim: " / \(LiveVideo.clock(video.duration))")
                    }
                } else {
                    // 1.2 (35): 「视频 03:12 / 15:40」 (the app re-sends it every few seconds at a 倍速).
                    Text(verbatim: video.progressText(at: video.at))
                }
                Spacer(minLength: 4)
                Text(verbatim: [video.rateText, video.paused ? "已暂停" : video.remainingText, trailingExtra]
                    .compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.caption.monospacedDigit().weight(.medium))
        }
    }
}

/// Elapsed time: a self-updating timer while the task runs (no activity updates needed), the final
/// duration once it ended.
private struct ElapsedText: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        if !state.isFinished {
            // A bounded range: the timer text is sized for the longest value in its range.
            Text(timerInterval: state.startedAt...state.startedAt.addingTimeInterval(10 * 3600), countsDown: false)
                .multilineTextAlignment(.trailing)
        } else {
            Text(verbatim: Self.duration((state.endedAt ?? state.startedAt).timeIntervalSince(state.startedAt)))
        }
    }

    static func duration(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded()))
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct CompactTrailing: View {
    let state: SolveActivityAttributes.ContentState

    private var text: String {
        switch state.phase {
        case .running:
            // 1.2 (31): 「实时题号」 「12/40」.
            if let question = state.question { return question.compact }
            if let status = state.manualStatus {
                if status.contains("填写") { return "填写中" }
                if status.contains("思考") { return "思考中" }
                return "识别中"
            }
            if state.aiActive { return "\(state.solvedQuestions)/\(state.totalQuestions)" }
            if state.isCourse && state.chapterTotal > 0 { return "\(state.chapterDone)/\(state.chapterTotal)" }
            return "运行中"
        case .waiting: return "待确认"
        case .succeeded: return "已完成"
        case .partial: return "已完成"
        case .failed: return "失败"
        case .stopped: return "已停止"
        case .interrupted: return "中断"
        }
    }

    var body: some View {
        // 1.2 (35) 「视频实时进度」: while a video plays, the time left counts down by itself (at the 倍速).
        if !state.pausedShown, state.videoLive, state.phase == .running, state.question == nil, !state.aiActive,
           let video = state.video, !video.paused, let end = video.endsAt, end > Date() {
            Text(timerInterval: Date()...end, countsDown: true)
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(state.tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: 52)
        } else {
            plain
        }
    }

    private var plain: some View {
        Text(verbatim: LivePause.compactText(paused: state.pausedShown, normal: text))
            .font(.caption2.monospacedDigit().weight(.semibold))
            .foregroundStyle(state.tint)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: 52)
    }
}

private struct MinimalView: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        if !state.pausedShown && state.phase == .running && (state.question != nil || state.aiActive || state.chapterTotal > 0) {
            ProgressView(value: state.fraction) {
                Image(systemName: state.symbol).font(.system(size: 9, weight: .bold))
            }
            .progressViewStyle(.circular)
            .tint(state.tint)
        } else {
            StateIcon(state: state)
        }
    }
}

/// AI answering progress inside a run.
private struct AIProgressView: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: state.aiFraction)
                .tint(.purple)
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text(verbatim: state.aiLine)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if state.failedBatches > 0 {
                    Text(verbatim: "失败 \(state.failedBatches) 批").foregroundStyle(.orange)
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

/// 1.2 (31): 「实时题号」. 1.2 (32): 「已答 12 题 · 还差 28 题」 (questions actually filled) + bar.
private struct QuestionRow: View {
    let state: SolveActivityAttributes.ContentState
    let question: LiveQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: question.fraction)
                .tint(.green)
            HStack(spacing: 6) {
                Image(systemName: "list.number")
                Text(verbatim: question.line)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if state.failedBatches > 0 {
                    Text(verbatim: "失败 \(state.failedBatches) 批").foregroundStyle(.orange)
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

/// Final state: 已完成 · 章节 12/12 · 答题成功 N 题 (+ reason).
private struct FinalView: View {
    let state: SolveActivityAttributes.ContentState
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: state.phaseTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(state.tint)
                    .lineLimit(1)
                Text(verbatim: state.summary)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let detail = state.detail, !detail.isEmpty {
                Text(verbatim: detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(compact ? 1 : 2)
            }
        }
    }
}

/// Small notes under a running task: waiting for a confirmation / possibly stale.
private struct NoteLine: View {
    let state: SolveActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if state.pausedShown {
            // 1.2 (34): 「后台中断提示」 — the progress rows above stay (n/m kept).
            Label {
                Text(verbatim: LivePause.line)
            } icon: {
                Image(systemName: LivePause.symbol)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(LiveColors.color(LivePause.colorName))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        } else if state.phase == .waiting {
            Text(verbatim: "等待确认：请打开 uXueScript 处理弹窗")
                .font(.caption2)
                .foregroundStyle(.orange)
                .lineLimit(1)
        } else if isStale {
            Text(verbatim: "长时间未更新，任务可能已中断")
                .font(.caption2)
                .foregroundStyle(.orange)
                .lineLimit(1)
        }
    }
}

/// Expanded Dynamic Island bottom region: kept to about three short lines.
private struct IslandDetail: View {
    let state: SolveActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if state.isFinished {
                FinalView(state: state, compact: true)
            } else {
                if let course = state.course, state.isCourse {
                    Text(verbatim: [course, state.chapterTitle].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                if let question = state.question {
                    QuestionRow(state: state, question: question)
                } else if state.aiActive {
                    AIProgressView(state: state)
                } else if let video = state.video {
                    VideoRow(video: video, trailingExtra: state.chapterLine)
                } else {
                    if state.isCourse && state.chapterTotal > 0 {
                        ProgressView(value: state.chapterFraction)
                            .tint(state.tint)
                    }
                    if let line = state.progressLine {
                        Text(verbatim: line)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                NoteLine(state: state, isStale: isStale)
            }
        }
    }
}

/// 1.2 Beta (30): compact Lock Screen card after la_lock3.png (user 13:00), within the system's
/// ~160 pt: tile + course + 「账号 · 第 N 章 · 任务点 N」 / elapsed + status · chapter title · video bar
/// (when the page plays one) · course bar + 「课程 n / m 章」 + 「今日 n 章 · 答题 n」 (only what is
/// recorded). AI answering replaces the video row; a final state shows its summary.
private struct LockScreenView: View {
    let state: SolveActivityAttributes.ContentState
    let isStale: Bool

    private var subline: String {
        var parts = [state.accountLine]
        if state.isCourse, !state.isFinished, state.chapterTotal > 0 {
            parts.append("第 \(min(state.chapterDone + 1, state.chapterTotal)) 章")
        }
        if let point = state.taskPoint, !state.isFinished { parts.append("任务点 \(point)") }
        if !state.isCourse { parts.append(state.kind) }
        return parts.joined(separator: " · ")
    }

    private var statusText: (String, Color) {
        if state.pausedShown { return (LivePause.compact, LiveColors.color(LivePause.colorName)) }
        if state.phase == .running, let video = state.video, !state.aiActive {
            return video.paused ? ("⏸ 已暂停", .secondary) : ("▶ 播放中", .green)
        }
        return (state.phaseTitle, state.tint)
    }

    private var todayLine: String? {
        guard let chapters = state.todayChapters, let questions = state.todayQuestions else { return nil }
        return "今日 \(chapters) 章 · 答题 \(questions)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                StageTile(state: state)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: state.isCourse ? (state.course ?? "uXueScript · 课程") : "uXueScript · \(state.kind)")
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(verbatim: subline)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    ElapsedText(state: state)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(state.isFinished ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.orange))
                        .frame(maxWidth: 90, alignment: .trailing)
                    Text(verbatim: state.isFinished ? "用时" : statusText.0)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(state.isFinished ? Color.secondary : statusText.1)
                        .lineLimit(1)
                }
            }
            if state.isFinished {
                FinalView(state: state, compact: false)
            } else {
                if let title = state.chapterTitle, state.isCourse, state.phase != .waiting, !isStale {
                    Text(verbatim: title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                } else if !state.isCourse, state.question?.current == nil, let step = state.step {
                    Text(verbatim: step)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                if let question = state.question {
                    QuestionRow(state: state, question: question)
                } else if state.aiActive {
                    AIProgressView(state: state)
                } else if let video = state.video {
                    VideoRow(video: video)
                }
                if state.isCourse && state.chapterTotal > 0 {
                    VStack(alignment: .leading, spacing: 3) {
                        ProgressView(value: state.chapterFraction)
                            .tint(.green)
                        HStack {
                            Text(verbatim: "课程 \(state.chapterDone) / \(state.chapterTotal) 章")
                            Spacer(minLength: 4)
                            if let todayLine {
                                Text(verbatim: todayLine)
                            }
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                } else if let todayLine {
                    Text(verbatim: todayLine)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                NoteLine(state: state, isStale: isStale)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
