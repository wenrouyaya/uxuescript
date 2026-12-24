import Foundation
import WebKit

/// 1.3 Beta (39) 「其他任务点里的题也作答（实验）」 (设置 › AI › 任务点与提交, default off).
/// The switch reaches the course script without touching the web layer (Web/ and the `options` bridge reply
/// stay as they are): tasks.js logs `[uxs:flags?]` when it meets an "Other" task point, AppLog hands the line
/// to `answer`, and the app writes `window.__uxsFlags` into every account's page (main frame, page world —
/// where the course script runs). No reply within 3 s counts as off on the page side.
@MainActor
enum PageFlags {
    /// 1.3 Beta (41): also carries 「考试自动交卷」 and 「检测到题目先提示」. The page asks through the same
    /// `[uxs:flags?]` log line, so the web layer (Web/, `options` reply) stays untouched.
    static func script(answerOtherTasks: Bool,
                       autoSubmitExam: Bool = false,
                       promptOnDetectedQuestions: Bool = true) -> String {
        "window.__uxsFlags = { answerOtherTasks: \(answerOtherTasks ? "true" : "false"), autoSubmitExam: \(autoSubmitExam ? "true" : "false"), promptOnDetectedQuestions: \(promptOnDetectedQuestions ? "true" : "false") };undefined;"
    }

    static func answer(_ app: AppModel) {
        let options = app.config.options
        let source = script(answerOtherTasks: options.answerOtherTasks,
                            autoSubmitExam: options.autoSubmitExam,
                            promptOnDetectedQuestions: options.promptOnDetectedQuestions)
        for session in app.sessions.values {
            session.webView.evaluateJavaScript(source, completionHandler: nil)
        }
    }
}
