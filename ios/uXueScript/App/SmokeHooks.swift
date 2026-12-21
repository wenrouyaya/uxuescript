#if DEBUG
import SwiftUI
import UIKit

/// SIMULATOR SMOKE ONLY (branch ios-smoke-b26, Debug build, env UXS_SMOKE=1; never shipped).
/// b26: launch → forced disclaimer → agree → 设置 tab (screenshot) → 关于 (modal) → 版本更新历史
/// (modal) → 课程 web page → glass confirm with the alert-style entrance (answered exactly once)
/// → 「提交前复核」 sheet (answered exactly once) → done. `SMOKE …` lines in Documents/smoke.txt.
@MainActor
enum SmokeHooks {
    static var started = false
    nonisolated(unsafe) static var lastBeat = CFAbsoluteTimeGetCurrent()
    static let file: URL? = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
        .appendingPathComponent("smoke.txt")

    nonisolated static func say(_ s: String) {
        let line = "SMOKE \(s)\n"
        FileHandle.standardError.write(Data(line.utf8))
        guard let url = file else { return }
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: url) }
    }

    static func after(_ t: Double, _ f: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { f() } }
    }

    static var root: UIViewController? {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first { $0.isKeyWindow }?.rootViewController
            ?? (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.rootViewController
    }

    static func present<V: View>(_ view: V, app: AppModel, name: String) {
        let host = UIHostingController(rootView: NavigationStack { view }.environmentObject(app))
        host.modalPresentationStyle = .fullScreen
        root?.present(host, animated: false)
        say("presented \(name) ok=\(root?.presentedViewController != nil)")
    }

    static func dismiss() {
        root?.dismiss(animated: false)
    }

    static func start(app: AppModel) {
        guard !started, ProcessInfo.processInfo.environment["UXS_SMOKE"] != nil else { return }
        started = true
        if let url = file { try? FileManager.default.removeItem(at: url) }
        say("launch ok build=\(AppInfo.build) version=\(AppInfo.version) commit=\(AppInfo.buildCommit) script=\(AppInfo.coreVersion)")
        Thread.detachNewThread {
            var stalled = false
            while true {
                Thread.sleep(forTimeInterval: 0.5)
                DispatchQueue.main.async { lastBeat = CFAbsoluteTimeGetCurrent() }
                let gap = CFAbsoluteTimeGetCurrent() - lastBeat
                if gap > 2, !stalled { stalled = true; say("MAIN STALLED gap=\(gap)") }
                if gap < 1, stalled { stalled = false; say("main recovered") }
            }
        }
        after(4) { say("gate showing=\(DisclaimerGate.shared.showing)") }
        after(9) {
            RunNotifier.shared.enabled = false
            DisclaimerGate.shared.agree()
            say("agreed")
        }
        after(11) {
            LayerModel.shared.enterWorkspace()
            app.selectedTab = .settings
            say("entered workspace, tab=settings options=\(app.config.options.autoDiscuss)/\(app.config.options.keepSpeedOnWatchDuration)/\(app.config.options.autoSubmitWork)/\(app.config.options.reviewBeforeSubmit)")
        }
        after(16) { present(AboutView(), app: app, name: "about") }
        after(23) {
            dismiss()
            after(0.5) { present(ReleaseHistoryView(), app: app, name: "history") }
        }
        after(30) {
            dismiss()
            app.selectedTab = .course
            after(1) {
                CourseCoverModel.shared.enter()
                say("cover → web page")
            }
        }
        after(36) {
            guard let session = app.activeSession else { say("FAIL no session"); return }
            var calls = 0
            session.requestConfirm(message: "SMOKE：AI 将作答本页题目，是否开始？", options: .object(["title": .string("AI 答题"), "readSeconds": .int(2)])) { value in
                calls += 1
                say("confirm#1 completion value=\(value) calls=\(calls)")
            }
            say("confirm#1 shown open=\(session.prompt?.isOpen ?? false)")
            after(6) {
                if let p = session.prompt { session.prompt = nil; p.finish(true); p.finish(false) }
                session.cancelPrompt()
                after(0.5) { say(calls == 1 ? "confirm#1 resolved once OK" : "FAIL confirm#1 calls=\(calls)") }
                var calls2 = 0
                let message = "本软件已填好 3 道题，下一步会自动提交这份章节测验。\n请先核对下面的答案（也可以先点「暂不提交」，回到网页逐题检查后自己提交）：\n\n1. 单选题：A\n2. 多选题：AC\n3. 填空题：光合作用"
                session.requestConfirm(message: message, options: .object(["title": .string("提交前复核"), "confirmLabel": .string("确认提交"), "cancelLabel": .string("暂不提交"), "readSeconds": .int(0)])) { value in
                    calls2 += 1
                    say("review completion value=\(value) calls=\(calls2)")
                }
                say("review shown open=\(session.prompt?.isOpen ?? false)")
                after(7) {
                    if let p = session.prompt { session.prompt = nil; p.finish(false); p.finish(true) }
                    session.cancelPrompt()
                    after(1) {
                        say(calls2 == 1 ? "review resolved once OK" : "FAIL review calls=\(calls2)")
                        say("done")
                    }
                }
            }
        }
    }
}
#endif
