#if DEBUG
import SwiftUI
import UIKit
import WebKit

/// SIMULATOR SMOKE ONLY (branch ios-smoke-b31, Debug build, env UXS_SMOKE=ui; never shipped).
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

    /// 1.2 (31): UXS_SMOKE=confirm — shows the course confirm card (the IMG_0351 text), then a very
    /// long one, so the XCUITest can measure that the card hugs its content / caps at 75 %.
    static func startConfirm(app: AppModel) {
        guard !started, ProcessInfo.processInfo.environment["UXS_SMOKE"] == "confirm" else { return }
        started = true
        if let url = docs?.appendingPathComponent("smoke.txt") { try? FileManager.default.removeItem(at: url) }
        say("confirm smoke launch build=\(AppInfo.build)")
        after(6) { DisclaimerGate.shared.agree() }
        after(8) { LayerModel.shared.enterWorkspace() }
        after(10) {
            app.selectedTab = .course
        }
        // Run 51013642775: at 13 s the course page was still loading and its first navigation
        // answered the short card before the test could measure it → show it once the page settled.
        after(35) {
            let short = "是否开始作业答题？每道题都填好后会自动提交（设置里可以关闭）；有题目需要人工处理时只暂存、不提交。\n\n含图片的题目需要当前模型支持视觉输入；否则图片可能被忽略，答案可能不准确。"
            app.activeSession?.prompt = PromptRequest(message: short, title: nil, readSeconds: 0, confirmLabel: "开始", cancelLabel: "取消") { value in
                say("confirm short answered \(value)")
                after(3) {
                    let long = (1...60).map { "第 \($0) 行：这是一段很长的说明文字，用来检查确认框在内容超出时只让说明部分滚动。" }.joined(separator: "\n")
                    app.activeSession?.prompt = PromptRequest(message: long, title: "长说明", readSeconds: 0, confirmLabel: "开始", cancelLabel: "取消") { value in
                        say("confirm long answered \(value)")
                    }
                    say("confirm long shown")
                }
            }
            say("confirm short shown")
        }
    }

    static func start(app: AppModel) {
        startConfirm(app: app)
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
