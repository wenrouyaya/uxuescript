#if DEBUG
import SwiftUI
import UIKit
import QuartzCore

/// SIMULATOR PROBE ONLY (smoke / probe branches, Debug build, never shipped).
/// Measures main-thread frame pacing with a CADisplayLink (interval between callbacks) and a
/// watchdog thread (how late a main-queue block runs), and drives a scripted scroll of the first
/// vertical UIScrollView found on screen (setContentOffset per frame, so SwiftUI sees a real scroll).
@MainActor
final class FrameProbe: NSObject {
    static let shared = FrameProbe()

    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var intervals: [Double] = []
    private var lateness: [Double] = []
    private var watchdog: Thread?
    private var scrollTarget: UIScrollView?
    private var scrollStep: CGFloat = 0
    private var scrollFrames = 0

    func begin() {
        intervals.removeAll()
        lateness.removeAll()
        last = 0
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        }
        if watchdog == nil {
            let t = Thread { [weak self] in
                while true {
                    let sent = CACurrentMediaTime()
                    let sem = DispatchSemaphore(value: 0)
                    DispatchQueue.main.async {
                        let delay = CACurrentMediaTime() - sent
                        MainActor.assumeIsolated { self?.lateness.append(delay) }
                        sem.signal()
                    }
                    _ = sem.wait(timeout: .now() + 5)
                    Thread.sleep(forTimeInterval: 0.05)
                }
            }
            t.start()
            watchdog = t
        }
    }

    @objc private func tick(_ l: CADisplayLink) {
        let t = l.timestamp
        if last > 0 { intervals.append(t - last) }
        last = t
        if let scroll = scrollTarget, scrollFrames > 0 {
            scrollFrames -= 1
            var offset = scroll.contentOffset
            let maxY = max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            let minY = -scroll.adjustedContentInset.top
            offset.y = min(maxY, max(minY, offset.y + scrollStep))
            if offset.y >= maxY || offset.y <= minY { scrollStep = -scrollStep }
            scroll.setContentOffset(offset, animated: false)
            if scrollFrames == 0 { scrollTarget = nil }
        }
    }

    /// Scrolls the largest visible vertical scroll view for `frames` display frames.
    func scroll(frames: Int, step: CGFloat = 14) {
        guard let window = SmokeHooksWindow.window else { return }
        var found: [UIScrollView] = []
        func walk(_ v: UIView) {
            if let s = v as? UIScrollView, !(v.superview is UITextView), s.window != nil, !s.isHidden, s.alpha > 0.01,
               s.contentSize.height > s.bounds.height + 40, s.bounds.width > 200 {
                found.append(s)
            }
            for sub in v.subviews { walk(sub) }
        }
        walk(window)
        // The front page's scroll view: on screen and the tallest content.
        scrollTarget = found.filter { $0.convert($0.bounds, to: nil).intersects(window.bounds) && !$0.isKind(of: NSClassFromString("WKScrollView") ?? UITextView.self) }
            .max { $0.contentSize.height < $1.contentSize.height }
        scrollStep = step
        scrollFrames = frames
    }

    /// One line: frames, mean, p95, max interval (ms), long frames, main-queue lateness.
    func report(_ label: String) -> String {
        let n = intervals.count
        guard n > 0 else { return "PROBE \(label) frames=0" }
        let sorted = intervals.sorted()
        func ms(_ v: Double) -> String { String(format: "%.1f", v * 1000) }
        let mean = intervals.reduce(0, +) / Double(n)
        let p95 = sorted[min(n - 1, Int(Double(n) * 0.95))]
        let long25 = intervals.filter { $0 > 0.025 }.count
        let long50 = intervals.filter { $0 > 0.050 }.count
        let dropped = intervals.reduce(0.0) { $0 + max(0, ($1 / (1.0 / 60)).rounded() - 1) }
        let late = lateness.max() ?? 0
        let lateMean = lateness.isEmpty ? 0 : lateness.reduce(0, +) / Double(lateness.count)
        return "PROBE \(label) frames=\(n) mean=\(ms(mean))ms p95=\(ms(p95))ms max=\(ms(sorted[n - 1]))ms long>25=\(long25) long>50=\(long50) dropped≈\(Int(dropped)) mainLateMean=\(ms(lateMean))ms mainLateMax=\(ms(late))ms"
    }
}

@MainActor
enum SmokeHooksWindow {
    static var window: UIWindow? {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        return scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
    }

    /// Text nodes (UILabel / SwiftUI text drawing views are not UILabels; counts accessibility
    /// elements instead) — a rough "how much is rendered" number for the front page.
    static func viewCount() -> (views: Int, layers: Int) {
        guard let window else { return (0, 0) }
        var views = 0
        func walk(_ v: UIView) { views += 1; for s in v.subviews { walk(s) } }
        walk(window)
        var layers = 0
        func walkLayer(_ l: CALayer) { layers += 1; for s in l.sublayers ?? [] { walkLayer(s) } }
        walkLayer(window.layer)
        return (views, layers)
    }
}
#endif
