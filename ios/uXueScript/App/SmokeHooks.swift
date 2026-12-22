#if DEBUG
import SwiftUI
import UIKit
import WebKit

/// SIMULATOR SMOKE ONLY (branch ios-smoke-b30, Debug build, env UXS_SMOKE=ui; never shipped).
/// Agrees to the forced disclaimer, enters the workspace on 课程 (cover in front), loads a long page
/// into the course web view (so a real scroll can be tried for 「滑动收纳底栏」), and logs the state
/// (layer, tab, cover, running, the UITabBar frame) every 0.5 s to Documents/smoke.txt. The taps
/// themselves come from the XCUITest (real touches through the system).
@MainActor
enum SmokeHooks {
    static var started = false
    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first

    nonisolated static func say(_ s: String) {
        let line = "SMOKE \(String(format: "%.1f", ProcessInfo.processInfo.systemUptime)) \(s)\n"
        FileHandle.standardError.write(Data(line.utf8))
        guard let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("smoke.txt") else { return }
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: url) }
    }

    static func after(_ t: Double, _ f: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { f() } }
    }

    static var window: UIWindow? {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        return scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
    }

    static func tabBars(in view: UIView) -> [UITabBar] {
        var found: [UITabBar] = []
        if let bar = view as? UITabBar { found.append(bar) }
        for sub in view.subviews { found += tabBars(in: sub) }
        return found
    }

    static var lastState = ""

    static func logState(_ app: AppModel) {
        let bars = window.map { tabBars(in: $0) } ?? []
        let barText = bars.map { bar -> String in
            let f = bar.convert(bar.bounds, to: nil)
            return "bar(\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) hidden=\(bar.isHidden) a=\(String(format: "%.2f", bar.alpha)))"
        }.joined(separator: " ")
        let state = "layer=\(LayerModel.shared.layer) tab=\(app.selectedTab) cover=\(CourseCoverModel.shared.shown) anyRunning=\(app.anyRunning) isRunning=\(app.isRunning) minimizeSetting=\(app.config.welcome.tabBarMinimize) welcomeReturn=\(app.config.welcome.welcomeReturn.rawValue) features=\(app.config.features == FeaturesConfig() ? "defaults" : "changed") overview=\(app.config.features.studyOverview) url=\(app.activeSession?.webView.url?.host ?? "-") offsetY=\(Int(app.activeSession?.webView.scrollView.contentOffset.y ?? -1)) \(barText)"
        if state != lastState {
            say("STATE \(state)")
            lastState = state
        }
    }

    static func start(app: AppModel) {
        guard !started, let mode = ProcessInfo.processInfo.environment["UXS_SMOKE"], mode == "ui" else { return }
        started = true
        if let url = docs?.appendingPathComponent("smoke.txt") { try? FileManager.default.removeItem(at: url) }
        say("launch ok build=\(AppInfo.build) version=\(AppInfo.version) display=\(AppInfo.displayVersion) commit=\(AppInfo.buildCommit) history=\(ReleaseHistory.current.title)")
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { logState(app) }
        }
        after(4) { say("gate showing=\(DisclaimerGate.shared.showing)") }
        after(6) {
            DisclaimerGate.shared.agree()
            say("agreed")
        }
        after(8) {
            LayerModel.shared.enterWorkspace()
            after(1.5) {
                app.selectedTab = .course
                say("entered workspace, tab=course cover=\(CourseCoverModel.shared.shown)")
            }
        }
        // A long public page in the course web view, only so a real swipe can scroll it.
        after(10) {
            if let session = app.activeSession, let url = URL(string: "https://www.chaoxing.com/") {
                session.webView.load(URLRequest(url: url))
                say("smoke: loaded long page \(url.absoluteString)")
            }
        }
    }
}
#endif
