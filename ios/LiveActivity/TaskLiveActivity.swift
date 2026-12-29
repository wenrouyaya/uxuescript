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
                        Text(verbatim: islandTitle(state))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                // 1.5.6 (63): 不再用 contentMargins 往灵动岛边缘贴。1.5.4 / 1.5.5 都因为贴边
                // 被系统裁掉卡片底部；全部恢复 1.5.3 真机验证过不裁切的默认边距。
                DynamicIslandExpandedRegion(.trailing) {
                    ElapsedText(state: state)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(state.isFinished ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandCard(state: state, isStale: context.isStale)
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
            if let tool = state.toolStatus {
                if tool.contains("回退") || tool.contains("失败") || tool.contains("不可用") || tool.contains("未命中") { return "已回退" }
                if tool.contains("完成") { return "完成" }
                if tool.contains("字体") { return "解码中" }
                return "搜索中"
            }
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
        // 1.5.2 (59): no circular progress ring; the existing stage icon alone (same SF Symbol / tint).
        StateIcon(state: state)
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

/// 1.5.2 (59): Dynamic Island expanded card (card-info layout). The Lock Screen views above stay
/// unchanged; only these island views are re-laid out. Every stage still uses `StateIcon` with the
/// same SF Symbols and colours (no new / redrawn icons).
private struct IslandCard: View {
    let state: SolveActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        // 1.5.5 (62): never add a fifth row below the card (the bottom island region caps around
        // 80 pt and silently clips extra height). Pause / waiting / stale notes replace the
        // normal detail row inside IslandNoteBody, so every state keeps the same row count.
        if state.isFinished {
            IslandFinishedCard(state: state)
        } else {
            IslandRunningCard(state: state, isStale: isStale)
        }
    }
}

private extension View {
    func islandCardSurface() -> some View {
        self
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.075)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5))
    }
}

private struct IslandChip: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(0.10)))
    }
}

private struct IslandRunningCard: View {
    let state: SolveActivityAttributes.ContentState
    let isStale: Bool

    private var hasNote: Bool { state.pausedShown || state.phase == .waiting || isStale }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 6) {
                Text(verbatim: islandKicker(state))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Spacer(minLength: 2)
                if let chip = islandChipText(state) {
                    IslandChip(text: chip)
                        .layoutPriority(1)
                }
            }
            if hasNote {
                IslandNoteBody(state: state, isStale: isStale)
            } else if let question = state.question {
                IslandQuestionBody(state: state, question: question)
            } else if state.aiActive {
                IslandAIBody(state: state)
            } else if state.isCourse {
                IslandCourseBody(state: state)
            } else {
                IslandPlainBody(state: state)
            }
        }
        .islandCardSurface()
    }
}

private struct IslandQuestionBody: View {
    let state: SolveActivityAttributes.ContentState
    let question: LiveQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: islandQuestionLine(question))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Text(verbatim: islandPercent(question.fraction))
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(state.tint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(state.tint.opacity(0.16)))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: question.line)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                if let right = islandQuestionDetail(state, question) {
                    Text(verbatim: right)
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(state.failedBatches > 0 ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            ProgressView(value: question.fraction)
                .tint(state.tint)
        }
    }
}

private struct IslandAIBody: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: state.toolStatus ?? "AI 正在答题")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Text(verbatim: islandPercent(state.aiFraction))
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(state.tint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(state.tint.opacity(0.16)))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: state.aiLine)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                if state.failedBatches > 0 {
                    Text(verbatim: "失败 \(state.failedBatches) 批")
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            ProgressView(value: state.aiFraction)
                .tint(state.tint)
        }
    }
}

private struct IslandCourseBody: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: islandCourseTitle(state))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                if let point = state.taskPoint {
                    Text(verbatim: "任务点 \(point)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if let video = state.video {
                VideoRow(video: video)
            } else {
                if let detail = islandCourseDetail(state) {
                    Text(verbatim: detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if state.chapterTotal > 0 {
                    ProgressView(value: state.chapterFraction)
                        .tint(state.tint)
                }
            }
        }
    }
}

/// 1.5.5 (62): paused / waiting / stale state inside the same row budget as a normal card:
/// main line + NoteLine + progress bar. Never appended below the card, so the island bottom
/// region does not grow past its ~80 pt cap.
private struct IslandNoteBody: View {
    let state: SolveActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: islandNoteTitle(state))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                if let percent = islandNotePercent(state) {
                    Text(verbatim: percent)
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(state.tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(state.tint.opacity(0.16)))
                }
            }
            NoteLine(state: state, isStale: isStale)
            if let fraction = islandNoteFraction(state) {
                ProgressView(value: fraction)
                    .tint(state.tint)
            }
        }
    }
}

private struct IslandPlainBody: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        Text(verbatim: state.toolStatus ?? state.step ?? state.phaseTitle)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

private struct IslandFinishedCard: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 6) {
                Text(verbatim: islandFinishedKicker(state))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Spacer(minLength: 2)
                if let chip = islandChipText(state) {
                    IslandChip(text: chip)
                        .layoutPriority(1)
                }
            }
            if state.kind == "识别题目" {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "已答 \(state.manualFilled) 题")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if state.manualTotal > 0 {
                        Text(verbatim: islandPercent(Double(state.manualFilled) / Double(max(state.manualTotal, 1))))
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(state.tint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(state.tint.opacity(0.16)))
                    }
                }
                if let line = islandManualFinishedDetail(state) {
                    Text(verbatim: line)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(state.manualSkipped > 0 ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if state.manualTotal > 0 {
                    ProgressView(value: min(1, max(0, Double(state.manualFilled) / Double(state.manualTotal))))
                        .tint(state.tint)
                }
            } else {
                Text(verbatim: state.summary)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let detail = state.detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if state.isCourse && state.chapterTotal > 0 {
                    ProgressView(value: state.chapterFraction)
                        .tint(state.tint)
                }
            }
        }
        .islandCardSurface()
    }
}

// MARK: 1.5.2 (59) Dynamic Island text helpers

private func islandNoteTitle(_ state: SolveActivityAttributes.ContentState) -> String {
    if let tool = state.toolStatus, !tool.isEmpty { return tool }
    if let question = state.question { return islandQuestionLine(question) }
    if state.isCourse { return islandCourseTitle(state) }
    if let step = state.step, !step.isEmpty { return step }
    return state.phaseTitle
}

private func islandNotePercent(_ state: SolveActivityAttributes.ContentState) -> String? {
    guard let fraction = islandNoteFraction(state) else { return nil }
    return islandPercent(fraction)
}

private func islandNoteFraction(_ state: SolveActivityAttributes.ContentState) -> Double? {
    if let question = state.question { return question.fraction }
    if state.aiActive, state.totalBatches > 0 { return state.aiFraction }
    if state.isCourse, state.chapterTotal > 0 { return state.chapterFraction }
    return nil
}

private func islandTitle(_ state: SolveActivityAttributes.ContentState) -> String {
    if state.pausedShown { return LivePause.compact }
    if let tool = state.toolStatus, !tool.isEmpty { return tool }
    if let manual = state.manualStatus { return manual }
    if state.isFinished || state.phase == .waiting { return state.phaseTitle }
    if state.aiActive { return "AI 答题中" }
    if state.isCourse, let video = state.video { return video.paused ? "视频已暂停" : "视频播放中" }
    if let stage = state.stage {
        switch stage {
        case .video: return "视频播放中"
        case .document: return "文档学习"
        case .audio: return "音频学习"
        case .loading: return "加载中"
        default: return stage.title
        }
    }
    return state.isCourse ? "课程学习中" : state.kind
}

private func islandAccountPrefix(_ state: SolveActivityAttributes.ContentState) -> [String] {
    let account = state.accountLine.trimmingCharacters(in: .whitespacesAndNewlines)
    return account.isEmpty ? [] : [account]
}

private func islandKicker(_ state: SolveActivityAttributes.ContentState) -> String {
    var parts = islandAccountPrefix(state)
    if state.isCourse {
        parts.append("课程")
        if let course = state.course, !course.isEmpty {
            parts.append(course)
        } else if let page = state.pageTitle, !page.isEmpty {
            parts.append(page)
        }
        return parts.joined(separator: " · ")
    }
    parts.append(state.kind)
    if let page = state.pageTitle, !page.isEmpty { parts.append(page) }
    return parts.joined(separator: " · ")
}

private func islandManualFinishedDetail(_ state: SolveActivityAttributes.ContentState) -> String? {
    let detail = state.detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let parts = [state.manualSkipped > 0 ? "还有 \(state.manualSkipped) 题需人工处理" : nil,
                 detail.isEmpty ? nil : detail].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
}

private func islandFinishedKicker(_ state: SolveActivityAttributes.ContentState) -> String {
    var parts = islandAccountPrefix(state)
    if state.kind == "识别题目" {
        parts.append(state.phase == .failed ? "识别题目 · 失败" : "识别题目 · 全部完成")
    } else {
        parts.append("\(state.kind) · \(state.phaseTitle)")
    }
    return parts.joined(separator: " · ")
}

private func islandChip(_ state: SolveActivityAttributes.ContentState) -> String? {
    if state.isFinished {
        if state.kind == "识别题目" {
            let total = state.manualTotal > 0 ? state.manualTotal : (state.question?.total ?? 0)
            return total > 0 ? "共 \(total) 题" : nil
        }
        if state.isCourse, let chip = islandChapterChip(state) { return chip }
        if let question = state.question, question.total > 0 { return "共 \(question.total) 题" }
        return nil
    }
    if state.isCourse {
        if let chip = islandChapterChip(state) { return chip }
        if let chip = islandBatchChip(state) { return chip }
        return nil
    }
    if state.kind == "识别题目" {
        let total = state.manualTotal > 0 ? state.manualTotal : (state.question?.total ?? 0)
        return total > 0 ? "共 \(total) 题" : nil
    }
    if let chip = islandBatchChip(state) { return chip }
    if let question = state.question, question.total > 0 { return "共 \(question.total) 题" }
    if state.totalQuestions > 0 { return "共 \(state.totalQuestions) 题" }
    return nil
}

private func islandChipText(_ state: SolveActivityAttributes.ContentState) -> String? {
    var parts: [String] = []
    if let chip = islandChip(state) { parts.append(chip) }
    if let today = islandTodayChip(state) { parts.append(today) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
}

private func islandChapterChip(_ state: SolveActivityAttributes.ContentState) -> String? {
    guard state.chapterTotal > 0 else { return nil }
    if state.isFinished {
        return "章节 \(min(max(state.chapterDone, 0), state.chapterTotal))/\(state.chapterTotal)"
    }
    let current = min(max(state.chapterDone + 1, 1), state.chapterTotal)
    return "第 \(current) 章 / \(state.chapterTotal) 章"
}

private func islandBatchChip(_ state: SolveActivityAttributes.ContentState) -> String? {
    guard state.totalBatches > 0 else { return nil }
    let current = min(max(state.doneBatches + 1, 1), state.totalBatches)
    return "批次 \(current) / \(state.totalBatches)"
}

private func islandQuestionLine(_ question: LiveQuestion) -> String {
    guard question.total > 0 else { return "已答 \(question.answered) 题" }
    let current = question.current ?? min(max(question.answered + 1, 1), question.total)
    return "第 \(min(max(current, 1), question.total)) / \(question.total) 题"
}

private func islandQuestionDetail(_ state: SolveActivityAttributes.ContentState, _ question: LiveQuestion) -> String? {
    if state.kind == "识别题目" {
        let seen = max(state.manualTotal, question.total)
        return seen > 0 ? "已识别 \(seen) 题" : nil
    }
    if state.aiActive {
        if state.failedBatches > 0 { return "失败 \(state.failedBatches) 批" }
        return "AI 正在作答"
    }
    if state.isCourse {
        if let step = state.step, !step.isEmpty { return step }
        return state.chapterLine
    }
    if let step = state.step, !step.isEmpty { return step }
    return nil
}

private func islandCourseTitle(_ state: SolveActivityAttributes.ContentState) -> String {
    if let title = state.chapterTitle, !title.isEmpty { return title }
    if let step = state.step, !step.isEmpty { return step }
    if let course = state.course, !course.isEmpty { return course }
    return "课程学习"
}

private func islandCourseDetail(_ state: SolveActivityAttributes.ContentState) -> String? {
    if let step = state.step, !step.isEmpty { return step }
    if let line = state.progressLine, !line.isEmpty { return line }
    return nil
}

private func islandPercent(_ fraction: Double) -> String {
    let value = Int((min(1, max(0, fraction)) * 100).rounded())
    return "\(value)%"
}

private func islandTodayChip(_ state: SolveActivityAttributes.ContentState) -> String? {
    let chapters = state.todayChapters ?? 0
    let questions = state.todayQuestions ?? 0
    guard chapters > 0 || questions > 0 else { return nil }
    if chapters > 0 && questions > 0 { return "今日 \(chapters) 章 · \(questions) 题" }
    if questions > 0 { return "今日答题 \(questions)" }
    return "今日 \(chapters) 章"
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
