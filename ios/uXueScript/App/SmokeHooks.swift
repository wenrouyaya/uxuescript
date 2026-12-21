#if DEBUG
import SwiftUI
import UIKit
import WebKit

/// SIMULATOR SMOKE ONLY (branch ios-smoke-b27, Debug build, env UXS_SMOKE=1; never shipped).
/// b27: launch → forced disclaimer → agree → AI 设置 (答题方式 section) → choose DeepSeek 网页版 →
/// the DeepSeek sheet (page loads, status, no crash) → close (web view parked) → one web request
/// without a login (must fail once with a hint, no retry) → hint banner → 切回 API → 课程 page →
/// glass confirm answered exactly once → done. `SMOKE …` lines in Documents/smoke.txt.
final class Counter { var n = 0 }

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

    static func describeWeb() -> String {
        let web = DeepSeekWeb.shared
        let view = web.webView
        let snap = web.snapshot.map { "\($0.phase)/\($0.sessionState)/bindable=\($0.pathBindable)/err=\($0.errorCode ?? "-")" } ?? "nil"
        let parent = view?.superview.map { String(describing: type(of: $0)) } ?? "nil"
        return "url=\(view?.url?.absoluteString ?? "nil") loading=\(view?.isLoading ?? false) loaded=\(web.loaded) auth=\(web.auth?.rawValue ?? "nil") snapshot=\(snap) parent=\(parent) status=\(web.statusLine)"
    }

    static func probePage(_ tag: String) {
        guard let view = DeepSeekWeb.shared.webView else { say("\(tag) no web view"); return }
        view.evaluateJavaScript("document.title + ' | ' + location.pathname + ' | text=' + (document.body ? document.body.innerText.length : -1) + ' | textarea=' + !!document.querySelector('textarea') + ' | adapter=' + (typeof window.DeepSeekWebAdapter)", in: nil, in: .page) { result in
            switch result {
            case .success(let value): say("\(tag) page: \(value)")
            case .failure(let error): say("\(tag) page eval failed: \(error.localizedDescription)")
            }
        }
        view.evaluateJavaScript("JSON.stringify({adapter: typeof globalThis.DeepSeekWebAdapter, controller: typeof globalThis.__UXS_DEEPSEEK_B1__})", in: nil, in: .defaultClient) { result in
            switch result {
            case .success(let value): say("\(tag) isolated world: \(value)")
            case .failure(let error): say("\(tag) isolated eval failed: \(error.localizedDescription)")
            }
        }
    }

    static func start(app: AppModel) {
        guard !started, ProcessInfo.processInfo.environment["UXS_SMOKE"] != nil else { return }
        started = true
        if let url = file { try? FileManager.default.removeItem(at: url) }
        say("launch ok build=\(AppInfo.build) version=\(AppInfo.version) display=\(AppInfo.displayVersion) commit=\(AppInfo.buildCommit) script=\(AppInfo.coreVersion) mode=\(DeepSeekWeb.shared.mode.rawValue) web=\(DeepSeekWeb.shared.webView != nil)")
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
            app.selectedTab = .ai
            say("entered workspace, tab=ai, history title=\(ReleaseHistory.current.title)")
        }
        after(15) {
            DeepSeekWeb.shared.setMode(.deepseekWeb)
            let host = UIHostingController(rootView: DeepSeekWebSheet().environmentObject(app))
            host.modalPresentationStyle = .fullScreen
            root?.present(host, animated: false)
            say("mode=\(DeepSeekWeb.shared.mode.rawValue) presented deepseek sheet ok=\(root?.presentedViewController != nil)")
        }
        for t in stride(from: 20.0, through: 40.0, by: 5.0) {
            after(t) {
                say("sheet t=\(Int(t)) \(describeWeb())")
                probePage("sheet t=\(Int(t))")
            }
        }
        after(42) {
            root?.dismiss(animated: false)
            say("sheet dismissed")
        }
        after(44) {
            say("after dismiss \(describeWeb()) inWindow=\(DeepSeekWeb.shared.webView?.window != nil) hidden=\(DeepSeekWeb.shared.webView?.accessibilityElementsHidden ?? false)")
            app.selectedTab = .course
            CourseCoverModel.shared.enter()
            let calls = Counter()
            let began = Date()
            Task { @MainActor in
                let result = await DeepSeekWeb.shared.generate("SMOKE：这是一条测试，不应发送。")
                calls.n += 1
                let seconds = Int(Date().timeIntervalSince(began))
                switch result {
                case .success(let content): say("generate#1 completed?! (\(content.count) chars) after \(seconds)s calls=\(calls.n)")
                case .failure(let failure):
                    say("generate#1 failed once: \(failure.logText) after \(seconds)s calls=\(calls.n) paused=\(DeepSeekWeb.shared.paused)")
                    DeepSeekWeb.shared.post(failure)
                    say("hint banner notice=\(DeepSeekWeb.shared.notice != nil) hint=\(failure.hint)")
                }
                after(1) { say(calls.n == 1 ? "generate#1 resolved once OK" : "FAIL generate#1 calls=\(calls.n)") }
                after(6) {
                    DeepSeekWeb.shared.setMode(.api)
                    say("切回 API: mode=\(DeepSeekWeb.shared.mode.rawValue) web=\(DeepSeekWeb.shared.webView != nil) notice=\(DeepSeekWeb.shared.notice != nil)")
                    confirmCheck(app: app)
                }
            }
        }
    }

    static func confirmCheck(app: AppModel) {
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
            after(0.5) {
                say(calls == 1 ? "confirm#1 resolved once OK" : "FAIL confirm#1 calls=\(calls)")
                say("done")
            }
        }
    }
}
#endif
