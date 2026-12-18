import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen banner + Dynamic Island for `SolveActivityAttributes`. Only semantic colours and
/// tints are used, so both the light and the dark system appearance read well.
struct SolveLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SolveActivityAttributes.self) { context in
            LockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(nil)
                .activitySystemActionForegroundColor(.primary)
                .widgetURL(context.state.deepLink)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        PhaseIcon(phase: state.phase)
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
                    Text(verbatim: state.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DetailView(state: state, isStale: context.isStale, compact: true)
                        .padding(.horizontal, 4)
                }
            } compactLeading: {
                PhaseIcon(phase: state.phase)
            } compactTrailing: {
                CompactTrailing(state: state)
            } minimal: {
                MinimalView(state: state)
            }
            .widgetURL(state.deepLink)
            .keylineTint(state.phase.tint)
        }
    }
}

extension SolveActivityAttributes.ContentState.Phase {
    var symbol: String {
        switch self {
        case .running: return "sparkles"
        case .succeeded: return "checkmark.circle.fill"
        case .partial: return "exclamationmark.triangle.fill"
        case .failed: return "xmark.octagon.fill"
        case .interrupted: return "pause.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .running: return .blue
        case .succeeded: return .green
        case .partial: return .orange
        case .failed: return .red
        case .interrupted: return .gray
        }
    }
}

private struct PhaseIcon: View {
    let phase: SolveActivityAttributes.ContentState.Phase

    var body: some View {
        Image(systemName: phase.symbol)
            .foregroundStyle(phase.tint)
    }
}

/// Elapsed time: a self-updating timer while running (no activity updates needed), the final
/// duration once finished.
private struct ElapsedText: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        if state.phase == .running {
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

    var body: some View {
        switch state.phase {
        case .running:
            Text(verbatim: "\(state.solvedQuestions)/\(state.totalQuestions)")
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(state.phase.tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: 52)
        case .succeeded:
            Text(verbatim: "已完成").font(.caption2.weight(.semibold)).foregroundStyle(.green)
        case .partial:
            Text(verbatim: "\(state.failedBatches) 批失败").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                .lineLimit(1).minimumScaleFactor(0.7)
        case .failed:
            Text(verbatim: "失败").font(.caption2.weight(.semibold)).foregroundStyle(.red)
        case .interrupted:
            Text(verbatim: "中断").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
    }
}

private struct MinimalView: View {
    let state: SolveActivityAttributes.ContentState

    var body: some View {
        if state.phase == .running {
            ProgressView(value: state.fraction) {
                Image(systemName: "sparkles").font(.system(size: 9, weight: .bold))
            }
            .progressViewStyle(.circular)
            .tint(state.phase.tint)
        } else {
            PhaseIcon(phase: state.phase)
        }
    }
}

/// Progress bar + counters (running) or the summary (finished).
private struct DetailView: View {
    let state: SolveActivityAttributes.ContentState
    let isStale: Bool
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if state.phase == .running {
                ProgressView(value: state.fraction)
                    .tint(state.phase.tint)
                HStack(spacing: 8) {
                    Label {
                        Text(verbatim: "\(state.solvedQuestions)/\(state.totalQuestions) 题")
                    } icon: {
                        Image(systemName: "checklist")
                    }
                    Label {
                        Text(verbatim: "\(state.doneBatches)/\(state.totalBatches) 批")
                    } icon: {
                        Image(systemName: "square.stack.3d.up")
                    }
                    Spacer(minLength: 0)
                    if state.failedBatches > 0 {
                        Text(verbatim: "失败 \(state.failedBatches) 批").foregroundStyle(.orange)
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                if state.activeJobs > 1 || isStale {
                    Text(verbatim: isStale ? "长时间未更新，任务可能已中断" : "\(state.activeJobs) 个答题任务进行中")
                        .font(.caption2)
                        .foregroundStyle(isStale ? Color.orange : Color.secondary)
                        .lineLimit(1)
                }
            } else {
                HStack(spacing: 6) {
                    Text(verbatim: state.phaseTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(state.phase.tint)
                    Text(verbatim: state.summary)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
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
}

private struct LockScreenView: View {
    let state: SolveActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PhaseIcon(phase: state.phase)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "uXueScript · \(state.kind)")
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(verbatim: "\(state.title) · \(state.phase == .running ? state.phaseTitle : "用时")")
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
            DetailView(state: state, isStale: isStale, compact: false)
        }
        .padding(16)
    }
}
