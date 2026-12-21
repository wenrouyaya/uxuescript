#if DEBUG
import SwiftUI
import UIKit

/// SIMULATOR SMOKE ONLY (branch ios-smoke-b25, Debug build, env UXS_SMOKE=1; never shipped).
/// Drives: launch → forced disclaimer (countdown) → agree → workspace → 课程 tab + web page →
/// a course confirm (Liquid Glass) whose completion must run exactly once (double finish, cancel,
/// and navigation cancel) → done. Writes `SMOKE …` lines to Documents/smoke.txt and stderr.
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

    static func start(app: AppModel) {
        guard !started, ProcessInfo.processInfo.environment["UXS_SMOKE"] != nil else { return }
        started = true
        if let url = file { try? FileManager.default.removeItem(at: url) }
        say("launch ok build=\(AppInfo.build) script=\(AppInfo.coreVersion) disclaimerSeen=\(DisclaimerConsent.read().map(String.init) ?? "nil")")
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
        // t≈4 s: the gate should be up (intro is ~1.5 s); screenshots by the workflow at 5 s / 9 s.
        after(4) { say("gate showing=\(DisclaimerGate.shared.showing)") }
        after(11) {
            say("agree (countdown over) showing=\(DisclaimerGate.shared.showing)")
            RunNotifier.shared.enabled = false   // no permission alert over the screenshots
            DisclaimerGate.shared.agree()
            after(1) { say("after agree showing=\(DisclaimerGate.shared.showing) disclaimerSeen=\(DisclaimerConsent.read().map(String.init) ?? "nil")") }
        }
        after(14) {
            LayerModel.shared.enterWorkspace()
            app.selectedTab = .course
            say("entered workspace, tab=course")
        }
        after(18) {
            CourseCoverModel.shared.enter()
            say("cover → web page")
        }
        after(30) {
            let s = app.activeSession
            say("course web url=\(s?.webView.url?.host ?? "nil") loading=\(s?.isLoading ?? false) inWindow=\(s?.webView.window != nil)")
            guard let session = s else { say("FAIL no session"); return }
            var calls = 0
            session.requestConfirm(message: "SMOKE 测试：是否确认开始运行？", options: .object(["title": .string("课程开始"), "readSeconds": .int(3)])) { value in
                calls += 1
                say("confirm#1 completion value=\(value) calls=\(calls)")
            }
            say("confirm#1 shown open=\(session.prompt?.isOpen ?? false)")
            after(8) {
                // Answer twice + cancel: exactly one completion.
                if let p = session.prompt { session.prompt = nil; p.finish(true); p.finish(false) }
                session.cancelPrompt()
                after(0.5) { say(calls == 1 ? "confirm#1 resolved once OK" : "FAIL confirm#1 calls=\(calls)") }
                var calls2 = 0
                session.requestConfirm(message: "SMOKE 测试 2", options: nil) { value in
                    calls2 += 1
                    say("confirm#2 completion value=\(value) calls=\(calls2)")
                }
                after(3) {
                    session.reload()   // navigation cancels the prompt
                    after(4) {
                        session.cancelPrompt()
                        say(calls2 == 1 ? "confirm#2 resolved once OK" : "FAIL confirm#2 calls=\(calls2)")
                        say("done")
                    }
                }
            }
        }
    }
}
#endif
