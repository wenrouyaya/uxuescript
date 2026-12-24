import SwiftUI
import WebKit

/// 1.3 Beta (39) 「识别本页题目并作答」: a 课程 toolbar button, shown while 「其他任务点里的题也作答（实验）」 is on.
/// A tap runs the bundled `manual-answer.js` once in the account's page (main frame, page world): it finds
/// 超星 question structures in the page and its same-origin frames, answers them through the usual solver /
/// fill path and only FILLS them — the user checks and submits. Image / canvas questions the DOM cannot read
/// are not handled (no screenshot). Nothing about the web view, its configuration or navigation changes;
/// disabled while this account is 运行中 (the run has the page).
struct ManualAnswerButton: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var session: AccountSession

    var body: some View {
        if app.config.options.answerOtherTasks {
            Button(action: run) { Image(systemName: "text.viewfinder") }
                .accessibilityLabel("识别本页题目并作答")
                .disabled(session.liveSnapshot.running)
        }
    }

    private func run() {
        guard let source = ScriptLibrary.source("manual-answer") else {
            logError("缺少内置脚本 manual-answer.js")
            return
        }
        logInfo("[识别本页题目] 用户点按「识别本页题目并作答」")
        session.webView.evaluateJavaScript(source + "\n;undefined;") { _, error in
            if let error { logError("「识别本页题目并作答」脚本执行失败：\(error.localizedDescription)") }
        }
    }
}
