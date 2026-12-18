import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen banner + Dynamic Island for `SolveActivityAttributes` (a running course / 作业 /
/// 考试 task). Only semantic colours and system tints are used, so both the light and the dark
/// system appearance read well.
struct TaskLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SolveActivityAttributes.self) { context in
            LockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(nil)
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        StateIcon(state: state)
                            .font(.title3)
                        Text(verbatim: state.kind)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ElapsedText(state: state)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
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
    var symbol: String {
        switch phase {
        case .running:
            if aiActive { return "sparkles" }
            switch kind {
            case "作业": return "square.and.pencil"
            case "考试": return "doc.text.fill"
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

    var tint: Color {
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

private struct StateIcon: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        Image(systemName: state.symbol)
            .foregroundStyle(state.tint)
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
        Text(verbatim: text)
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
        if state.phase == .running && (state.aiActive || state.chapterTotal > 0) {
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
        if state.phase == .waiting {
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
                    Text(verbatim: course)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                if state.aiActive {
                    AIProgressView(state: state)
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

private struct LockScreenView: View {
    let state: SolveActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                StateIcon(state: state)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "uXueScript · \(state.kind)")
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(verbatim: "\(state.accountLine) · \(state.isFinished ? "用时" : state.phaseTitle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                ElapsedText(state: state)
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: 96, alignment: .trailing)
            }
            if state.isFinished {
                if let course = state.course, state.isCourse {
                    Text(verbatim: course)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                FinalView(state: state, compact: false)
            } else {
                if let course = state.course, state.isCourse {
                    Text(verbatim: course)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                // The Lock Screen banner is at most 160 pt high: while answering, the AI bar
                // replaces the chapter bar and the chapter title.
                if state.isCourse && state.chapterTotal > 0 && !state.aiActive {
                    ProgressView(value: state.chapterFraction)
                        .tint(.blue)
                }
                if let line = state.progressLine {
                    Text(verbatim: line)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let title = state.chapterTitle, state.isCourse, !state.aiActive, state.phase != .waiting, !isStale {
                    Text(verbatim: "当前章节：\(title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if state.aiActive {
                    AIProgressView(state: state)
                } else if state.runSolved > 0 {
                    Label {
                        Text(verbatim: "已答题成功 \(state.runSolved) 题")
                    } icon: {
                        Image(systemName: "sparkles")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                NoteLine(state: state, isStale: isStale)
            }
        }
        .padding(14)
    }
}
