import Foundation

/// 1.5.1 (58): bridges a manual 「识别本页题目并作答」 run to the task Live Activity.
extension AccountSession {
    /// Running manual state read by `liveSnapshot` (nil outside 识别中 / AI 思考中 / 正在填写答案,
    /// or while the controller is projecting an automatic task).
    var manualLiveState: ManualLiveSnapshot? {
        guard !manualAnswer.isAuto else { return nil }
        let phase: ManualLiveSnapshot.Phase
        switch manualAnswer.phase {
        case .detecting: phase = .detecting
        case .thinking: phase = .thinking
        case .filling: phase = .filling
        default: return nil
        }
        return ManualLiveSnapshot(phase: phase, filled: manualAnswer.filled,
                                  total: manualAnswer.total, skipped: manualAnswer.skippedCount)
    }

    /// Called by the controller when a manual run ends (completed, partial, failed, stopped or
    /// discarded after finding no questions).
    func finishManualAnswer(_ finish: ManualAnswerFinish) {
        switch finish {
        case .completed(let filled, let total, let skipped):
            RunActivityController.shared.manualFinished(accountID: id, outcome: .completed,
                                                        filled: filled, total: total, skipped: skipped)
        case .partial(let filled, let total, let skipped, let message):
            RunActivityController.shared.manualFinished(accountID: id, outcome: .completed,
                                                        filled: filled, total: total, skipped: skipped,
                                                        detail: message)
        case .failed(let message, let filled, let total, let skipped):
            RunActivityController.shared.manualFinished(accountID: id, outcome: .failed(message),
                                                        filled: filled, total: total, skipped: skipped)
        case .stopped(let reason, let filled, let total, let skipped):
            RunActivityController.shared.manualFinished(accountID: id, outcome: .stopped(reason),
                                                        filled: filled, total: total, skipped: skipped)
        case .discarded:
            RunActivityController.shared.manualDiscarded(accountID: id)
        }
    }
}
