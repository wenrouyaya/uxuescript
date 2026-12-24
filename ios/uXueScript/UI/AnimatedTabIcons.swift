import SwiftUI
import UIKit

// 1.3 Beta (38): 「灵动底栏图标」 (设置 › 欢迎区与外观, default on). The workspace keeps the SYSTEM iOS 26 tab
// bar (TabView): Liquid Glass, the selection lens you can press and drag across the tabs, position, sizes,
// the pages' bottom insets, 「滑动收纳底栏」 and the keyboard are all Apple's. Only the tab images are ours:
// each tab shows its part icon (TabBarIcons, PartIcons.swift) rendered into a template UIImage, so the system
// tints it (selected blue / primary) exactly like an SF Symbol. A tap on a tab (also a re-tap, and a drag that
// ends on it — every call of the TabView selection setter) plays that tab's clip: the image is swapped frame
// by frame for ~1 s, then the resting frame (= the SF glyph the native bar shows) returns.
//
// - No symbol effects (build 31 crashed RenderBox with them), no gesture recognizer, no overlay, no web view:
//   the 课程 web page is never touched; the system bar sits where it always sat.
// - 减弱动态效果 / 「全部动画」 off → never plays (resting image only). 「舒缓动画节奏」 / 「动画速度」 stretch it.
// - Switch off → `Label(title, systemImage:)` exactly as 1.2 (36).
//
// 1.3 Beta (39) frame rate (user's iPhone is ProMotion; 38 looked right but played at a low rate):
// - every frame of every clip is pre-rendered once (120 fps grid, background thread) into `TabIconFrameStore`;
//   playback only picks cached images (a frame that is not ready yet is drawn once and cached);
// - one `CADisplayLink` asking for up to 120 Hz drives all playing clips and stops when none plays;
// - each tab label observes only its own small `TabIconChannel`, so a frame change re-evaluates that label —
//   WorkspaceView itself no longer observes the animator and is not recomputed per frame.

/// Draws one frame of a part icon into a template image for the system tab bar (CoreGraphics; same pose
/// rules and styles as PartIconCanvas). Pure drawing, safe off the main thread.
enum TabIconRenderer {
    static func render(_ icon: PartIcon, t: Double) -> UIImage {
        let side = CGFloat(TabIconMetrics.imageSize)
        let margin = CGFloat(TabIconMetrics.margin)
        // Fixed 3× (every ProMotion iPhone is 3×) so frames can be drawn off the main thread without reading
        // the screen's traits.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { rendererContext in
            let ctx = rendererContext.cgContext
            ctx.translateBy(x: margin, y: margin)
            for part in icon.parts {
                guard let pose = PartIconPose.visible(part, at: t) else { continue }
                ctx.saveGState()
                ctx.setAlpha(CGFloat(min(1, max(0, pose.opacity)) * part.alpha))
                ctx.translateBy(x: pose.x + part.ax, y: pose.y + part.ay)
                ctx.rotate(by: pose.rotation * .pi / 180)
                ctx.scaleBy(x: pose.scale * pose.sx, y: pose.scale * pose.sy)
                ctx.translateBy(x: -part.ax, y: -part.ay)
                var path = PartIconPath.make(part.path)
                if pose.trim < 0.999 { path = path.trimmedPath(from: 0, to: min(1, pose.trim)) }
                ctx.addPath(path.cgPath)
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.setStrokeColor(UIColor.black.cgColor)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                switch part.style {
                case .fill:
                    ctx.fillPath()
                case .stroke(let width):
                    ctx.setLineWidth(width)
                    ctx.strokePath()
                case .dashed(let width, let dash):
                    ctx.setLineWidth(width)
                    ctx.setLineDash(phase: 0, lengths: dash.map { CGFloat($0) })
                    ctx.strokePath()
                case .erase:
                    ctx.setBlendMode(.destinationOut)
                    ctx.fillPath()
                case .eraseStroke(let width):
                    ctx.setBlendMode(.destinationOut)
                    ctx.setLineWidth(width)
                    ctx.strokePath()
                }
                ctx.restoreGState()
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}

/// Pre-rendered frames of every tab clip (index = `TabIconPlayback.frameIndex`) plus each resting image.
final class TabIconFrameStore: @unchecked Sendable {
    static let shared = TabIconFrameStore()

    private let lock = NSLock()
    private var frames: [String: [Int: UIImage]] = [:]
    private var rest: [String: UIImage] = [:]
    private var warming = false

    private init() {}

    /// Renders every frame of every clip once, on a background thread (first call only).
    func prewarm() {
        lock.lock()
        let start = !warming
        warming = true
        lock.unlock()
        guard start else { return }
        Task.detached(priority: .utility) {
            for (key, icon) in TabBarIcons.played {
                _ = self.restImage(key)
                for index in 0..<TabIconPlayback.frameCount(duration: icon.duration) {
                    _ = self.image(key, frame: index)
                }
            }
        }
    }

    func restImage(_ key: String) -> UIImage {
        lock.lock()
        if let cached = rest[key] { lock.unlock(); return cached }
        lock.unlock()
        guard let icon = TabBarIcons.played[key] else { return UIImage() }
        let image = TabIconRenderer.render(icon, t: icon.duration + 1)
        lock.lock()
        rest[key] = image
        lock.unlock()
        return image
    }

    /// The cached frame, or drawn now and cached (only before the pre-render reached it).
    func image(_ key: String, frame: Int) -> UIImage {
        lock.lock()
        if let cached = frames[key]?[frame] { lock.unlock(); return cached }
        lock.unlock()
        guard let icon = TabBarIcons.played[key] else { return UIImage() }
        let image = TabIconRenderer.render(icon, t: TabIconPlayback.frameTime(frame))
        lock.lock()
        frames[key, default: [:]][frame] = image
        lock.unlock()
        return image
    }
}

/// The current image of one tab (what its label shows). Only that label observes it.
@MainActor
final class TabIconChannel: ObservableObject {
    let key: String
    @Published private(set) var image: UIImage

    init(key: String) {
        self.key = key
        image = TabIconFrameStore.shared.restImage(key)
    }

    func show(_ next: UIImage) {
        if next !== image { image = next }
    }
}

/// A tab's label while 「灵动底栏图标」 is on: title + the channel's current template image.
struct AnimatedTabLabel: View {
    let title: String
    @ObservedObject var channel: TabIconChannel

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(uiImage: channel.image)
                .renderingMode(.template)
        }
    }
}

/// Plays the tab clips: one display link (up to 120 Hz) advances every playing clip and pushes the cached
/// frame into that tab's channel; the resting image returns when the clip ends.
@MainActor
final class TabIconAnimator {
    static let shared = TabIconAnimator()

    private var channels: [String: TabIconChannel] = [:]
    /// Icon key → (start, duration, timeScale) while its clip plays.
    private var playing: [String: (start: CFTimeInterval, duration: Double, timeScale: Double)] = [:]
    private var link: CADisplayLink?
    private let proxy = TabIconLinkProxy()

    private init() {
        proxy.tick = { [weak self] in self?.tick() }
        TabIconFrameStore.shared.prewarm()
    }

    func channel(_ key: String) -> TabIconChannel {
        if let existing = channels[key] { return existing }
        let made = TabIconChannel(key: key)
        channels[key] = made
        return made
    }

    /// Plays (or restarts) the clip of `key`. `timeScale` = 「舒缓动画节奏」 × 「动画速度」.
    func play(_ key: String, timeScale: Double) {
        guard let icon = TabBarIcons.played[key] else { return }
        _ = channel(key)
        playing[key] = (CACurrentMediaTime(), icon.duration, timeScale)
        startLink()
        tick()
    }

    /// Switch off / motion off: back to the resting images.
    func stopAll() {
        let keys = Array(playing.keys)
        playing.removeAll()
        stopLink()
        for key in keys { channels[key]?.show(TabIconFrameStore.shared.restImage(key)) }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        for (key, clip) in playing {
            guard let channel = channels[key] else { continue }
            if let t = TabIconPlayback.clipTime(elapsed: now - clip.start, duration: clip.duration, timeScale: clip.timeScale) {
                channel.show(TabIconFrameStore.shared.image(key, frame: TabIconPlayback.frameIndex(t)))
            } else {
                playing[key] = nil
                channel.show(TabIconFrameStore.shared.restImage(key))
            }
        }
        if playing.isEmpty { stopLink() }
    }

    private func startLink() {
        guard link == nil else { return }
        let made = CADisplayLink(target: proxy, selector: #selector(TabIconLinkProxy.fire))
        made.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        made.add(to: .main, forMode: .common)
        link = made
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }
}

/// CADisplayLink target (the link retains its target; the animator owns the proxy, not the other way round).
final class TabIconLinkProxy: NSObject {
    var tick: (@MainActor () -> Void)?

    @objc func fire() {
        MainActor.assumeIsolated { tick?() }
    }
}
