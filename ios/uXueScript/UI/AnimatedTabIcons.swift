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

/// Draws one frame of a part icon into a template image for the system tab bar (CoreGraphics; same pose
/// rules and styles as PartIconCanvas).
enum TabIconRenderer {
    @MainActor private static var rest: [String: UIImage] = [:]
    @MainActor private static var last: [String: (index: Int, image: UIImage)] = [:]

    /// `frame` nil = the resting icon.
    @MainActor
    static func image(_ key: String, frame: Int?) -> UIImage {
        guard let icon = TabBarIcons.played[key] else { return UIImage() }
        guard let frame else {
            if let cached = rest[key] { return cached }
            let image = render(icon, t: icon.duration + 1)
            rest[key] = image
            return image
        }
        if let cached = last[key], cached.index == frame { return cached.image }
        let image = render(icon, t: TabIconPlayback.frameTime(frame))
        last[key] = (frame, image)
        return image
    }

    @MainActor
    static func render(_ icon: PartIcon, t: Double) -> UIImage {
        let side = CGFloat(TabIconMetrics.imageSize)
        let margin = CGFloat(TabIconMetrics.margin)
        let format = UIGraphicsImageRendererFormat.preferred()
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

/// Plays the tab clips: publishes the current frame of each playing tab (WorkspaceView reads it for the
/// tab images). One main-actor task per playing tab, ~60 frames a second, ends on the resting image.
@MainActor
final class TabIconAnimator: ObservableObject {
    static let shared = TabIconAnimator()

    /// Icon key → frame index while its clip plays (absent = resting image).
    @Published private(set) var frames: [String: Int] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]

    func image(_ key: String) -> UIImage { TabIconRenderer.image(key, frame: frames[key]) }

    /// Plays (or restarts) the clip of `key`. `timeScale` = 「舒缓动画节奏」 × 「动画速度」.
    func play(_ key: String, timeScale: Double) {
        guard let icon = TabBarIcons.played[key] else { return }
        tasks[key]?.cancel()
        let start = ContinuousClock.now
        let duration = icon.duration
        tasks[key] = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let elapsed = (ContinuousClock.now - start) / .seconds(1)
                guard let t = TabIconPlayback.clipTime(elapsed: elapsed, duration: duration, timeScale: timeScale) else { break }
                let index = TabIconPlayback.frameIndex(t)
                if self?.frames[key] != index { self?.frames[key] = index }
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard !Task.isCancelled, let self else { return }
            self.frames[key] = nil
            self.tasks[key] = nil
        }
    }

    /// Switch off / motion off: back to the resting images.
    func stopAll() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        if !frames.isEmpty { frames.removeAll() }
    }
}
