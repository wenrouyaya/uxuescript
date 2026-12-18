import ActivityKit
import Foundation

/// Live Activity (Dynamic Island / Lock Screen) of AI answering. Compiled into both the app and
/// the LiveActivity widget extension, so the two always agree on the encoded content state.
///
/// One activity aggregates every solve that overlaps in time (all accounts); it starts when the
/// first one begins calling the model and ends when the last one finishes.
struct SolveActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable, Hashable {
            /// At least one solve is still waiting for the model.
            case running
            /// Everything answered.
            case succeeded
            /// Finished, but some batches (or a whole solve) failed.
            case partial
            /// Nothing could be answered.
            case failed
            /// The app quit while solving.
            case interrupted
        }

        var phase: Phase
        /// Account name, or "N 个账号" when several accounts overlap.
        var title: String
        /// 章节测验 / 作业 / 考试 (or 多项任务).
        var kind: String
        var solvedQuestions: Int
        var totalQuestions: Int
        var doneBatches: Int
        var totalBatches: Int
        var failedBatches: Int
        /// Solves of this activity still running.
        var activeJobs: Int
        var startedAt: Date
        var endedAt: Date?
        /// Short failure reason for the final state.
        var detail: String?
        /// Account the deep link selects (`uxs://account/<uuid>`).
        var accountID: String?

        var isFinished: Bool { phase != .running }

        var fraction: Double {
            guard totalBatches > 0 else { return 0 }
            return min(1, max(0, Double(doneBatches) / Double(totalBatches)))
        }

        var deepLink: URL? {
            if let accountID { return URL(string: "uxs://account/\(accountID)") }
            return URL(string: "uxs://course")
        }

        var phaseTitle: String {
            switch phase {
            case .running: return "AI 答题中"
            case .succeeded: return "已完成"
            case .partial: return "已完成（部分失败）"
            case .failed: return "答题失败"
            case .interrupted: return "已中断"
            }
        }

        var summary: String {
            switch phase {
            case .running:
                return "题目 \(solvedQuestions)/\(totalQuestions) · 批次 \(doneBatches)/\(totalBatches)"
            case .succeeded:
                return "成功 \(solvedQuestions) 题"
            case .partial, .failed:
                return "成功 \(solvedQuestions) 题 · 失败 \(failedBatches) 批"
            case .interrupted:
                return "应用已退出，已答 \(solvedQuestions)/\(totalQuestions) 题"
            }
        }
    }

    /// Nothing is fixed for the whole activity; everything lives in the content state.
    var appName: String = "uXueScript"
}
