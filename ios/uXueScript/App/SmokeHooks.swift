#if DEBUG
import SwiftUI
import UIKit

/// SIMULATOR SMOKE ONLY (branch ios-smoke-b28, Debug build, env UXS_SMOKE; never shipped).
/// UXS_SMOKE=1: launch → greeting logged → forced disclaimer → agree → 设置 (top) → scrolled to the
/// 关于 section (使用说明 row) → 使用说明 page collapsed → with groups open → done.
/// UXS_SMOKE=greet: only logs the greeting of this launch (relaunch check). Lines go to
/// Documents/smoke.txt and Documents/greetings.txt.
@MainActor
enum SmokeHooks {
    static var started = false
    static let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first

    nonisolated static func append(_ name: String, _ s: String) {
        let line = "\(s)\n"
        FileHandle.standardError.write(Data(line.utf8))
        guard let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent(name) else { return }
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: url) }
    }

    nonisolated static func say(_ s: String) { append("smoke.txt", "SMOKE \(s)") }

    static func after(_ t: Double, _ f: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { f() } }
    }

    static var window: UIWindow? {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        return scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
    }

    static var top: UIViewController? {
        var vc = window?.rootViewController
        while let next = vc?.presentedViewController { vc = next }
        return vc
    }

    static func scrollViews(in view: UIView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        if let s = view as? UIScrollView, s.isScrollEnabled, s.contentSize.height > s.bounds.height + 1, !(s is UITextView) {
            found.append(s)
        }
        for sub in view.subviews { found += scrollViews(in: sub) }
        return found
    }

    /// Scrolls the tallest visible vertical scroll view (not a web view's) to `fraction` of its range.
    static func scroll(_ root: UIView?, fraction: CGFloat, tag: String) {
        guard let root else { say("\(tag) no view"); return }
        let candidates = scrollViews(in: root).filter { $0.window != nil && !$0.isHidden && $0.alpha > 0.01
            && String(describing: type(of: $0.superview as Any)).contains("WK") == false }
        guard let s = candidates.max(by: { $0.contentSize.height < $1.contentSize.height }) else { say("\(tag) no scroll view"); return }
        let maxY = s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height
        let y = -s.adjustedContentInset.top + (maxY + s.adjustedContentInset.top) * fraction
        s.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        say("\(tag) scrolled to \(Int(y)) of \(Int(maxY)) (content \(Int(s.contentSize.height)))")
    }

    static func present(_ view: some View, tag: String) {
        let host = UIHostingController(rootView: NavigationStack { view })
        host.modalPresentationStyle = .fullScreen
        top?.present(host, animated: false)
        say("\(tag) presented ok=\(window?.rootViewController?.presentedViewController != nil)")
    }

    static func start(app: AppModel) {
        guard !started, let mode = ProcessInfo.processInfo.environment["UXS_SMOKE"] else { return }
        started = true
        // The greeting of this launch (picked in LayerModel.launch just before this call).
        after(0.5) {
            append("greetings.txt", "launch greeting=\(LayerModel.shared.greetingLine) recent=\(GreetingHistory.load().recent)")
        }
        guard mode == "1" else { return }
        if let url = docs?.appendingPathComponent("smoke.txt") { try? FileManager.default.removeItem(at: url) }
        say("launch ok build=\(AppInfo.build) version=\(AppInfo.version) display=\(AppInfo.displayVersion) commit=\(AppInfo.buildCommit) history=\(ReleaseHistory.current.title)")
        after(1) { say("greeting=\(LayerModel.shared.greetingLine)") }
        after(4) { say("gate showing=\(DisclaimerGate.shared.showing)") }
        after(9) {
            RunNotifier.shared.enabled = false
            DisclaimerGate.shared.agree()
            say("agreed")
        }
        after(11) {
            LayerModel.shared.enterWorkspace()
            app.selectedTab = .settings
            say("entered workspace, tab=settings")
        }
        after(18) { scroll(window?.rootViewController?.view, fraction: 1, tag: "settings bottom") }
        after(24) { present(UsageGuideView(), tag: "guide collapsed") }
        after(30) {
            top?.dismiss(animated: false)
            after(0.5) { present(UsageGuideView(open: ["开始使用", "任务点与提交"]), tag: "guide open 开始使用+任务点与提交") }
        }
        after(36) { scroll(top?.view, fraction: 0.55, tag: "guide middle") }
        after(41) {
            top?.dismiss(animated: false)
            after(0.5) { present(UsageGuideView(open: ["AI 设置与答题方式"]), tag: "guide open AI") }
        }
        after(48) {
            top?.dismiss(animated: false)
            say("done")
        }
    }
}
#endif
