import Foundation
import UserNotifications

/// Build 25: ONE local notification when a run ends (课程 / 作业 / 考试), with its summary
/// (RunSummary). Nothing during the run (errors and stalls are only counted), nothing when the user
/// stopped the run. Tapping it just opens the app: no payload, no category, no link, no delegate that
/// redirects anywhere. Permission is asked after the disclaimer is agreed and when 「运行完成通知」
/// is switched on; without permission nothing is posted. Focus / notification settings are the
/// system's. Every UNUserNotificationCenter call is asynchronous and can fail without effect.
final class RunNotifier {
    static let shared = RunNotifier()
    private init() {}

    /// Set by AppModel (config `device.runNotification`, default on).
    var enabled = true

    func requestAuthorizationIfNeeded() {
        guard enabled else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                if let error {
                    logWarn("[通知] 申请通知权限失败: \(error.localizedDescription)")
                } else {
                    logInfo("[通知] 通知权限\(granted ? "已允许" : "未允许")")
                }
            }
        }
    }

    /// Posts the run's end notification (no-op when off or not allowed).
    func post(title: String, body: String) {
        guard enabled, !title.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            let status = settings.authorizationStatus
            guard status == .authorized || status == .provisional || status == .ephemeral else {
                logDebug("[通知] 没有通知权限，本次运行结束不提醒")
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(identifier: "run-end-\(UUID().uuidString)", content: content, trigger: nil)
            center.add(request) { error in
                if let error { logWarn("[通知] 发送运行结束通知失败: \(error.localizedDescription)") }
            }
        }
    }
}
