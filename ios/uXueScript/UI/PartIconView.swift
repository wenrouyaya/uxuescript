import SwiftUI

/// 1.2 (33): draws a part icon (Welcome/PartIcons.swift) — our own vector drawing whose parts move
/// separately. One keyframe clock `t` (0 → duration) drives every part; each frame is drawn with Canvas
/// from the pure evaluator (paths, transforms, opacity, trim only — no SF Symbols, no symbol effects).
/// The canvas is larger than the icon's layout box and centred on it, so bigger moves overshoot the
/// badge visually without changing layout or hit testing; it never takes touches.
struct PartIconView: View {
    /// Already scaled by IconMotion (amplitude / pace).
    let icon: PartIcon
    let size: CGFloat
    /// Each change plays the clip once from frame 0.
    let plays: Int
    /// false (switch off / 全部动画 off / 减弱动态效果) → the still icon (its end frame).
    let animated: Bool
    /// 1.2 (35): wall-clock stretch of the clip (「舒缓动画节奏」 × 「动画速度」); the drawing is the same.
    var timeScale: Double = 1

    var body: some View {
        Color.clear
            .frame(width: size, height: size)
            .overlay {
                if animated {
                    Color.clear
                        .keyframeAnimator(initialValue: PartClock(t: icon.duration), trigger: plays) { _, clock in
                            PartIconCanvas(icon: icon, t: clock.t, size: size)
                        } keyframes: { _ in
                            KeyframeTrack(\PartClock.t) {
                                // Restart = frame 0, then real time to the end (the rest pose).
                                LinearKeyframe(0, duration: 0.001)
                                LinearKeyframe(icon.duration, duration: icon.duration * max(0.3, timeScale))
                            }
                        }
                } else {
                    PartIconCanvas(icon: icon, t: icon.duration, size: size)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct PartClock {
    var t: Double
}

enum PartIconMetrics {
    /// The canvas is this many times the icon box (room for overshoot).
    static let canvasScale: CGFloat = 1.9
}

struct PartIconCanvas: View {
    let icon: PartIcon
    let t: Double
    let size: CGFloat

    var body: some View {
        let box = size * PartIconMetrics.canvasScale
        let canvas = Canvas { context, _ in
            let unit = size / 24
            context.translateBy(x: (box - size) / 2, y: (box - size) / 2)
            context.scaleBy(x: unit, y: unit)
            for part in icon.parts {
                guard let pose = PartIconPose.visible(part, at: t) else { continue }
                var ctx = context
                ctx.opacity = min(1, max(0, pose.opacity)) * part.alpha
                ctx.translateBy(x: pose.x + part.ax, y: pose.y + part.ay)
                ctx.rotate(by: .degrees(pose.rotation))
                ctx.scaleBy(x: pose.scale * pose.sx, y: pose.scale * pose.sy)
                ctx.translateBy(x: -part.ax, y: -part.ay)
                var path = PartIconPath.make(part.path)
                if pose.trim < 0.999 { path = path.trimmedPath(from: 0, to: min(1, pose.trim)) }
                switch part.style {
                case .fill:
                    ctx.fill(path, with: .foreground)
                case .stroke(let width):
                    ctx.stroke(path, with: .foreground,
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                case .dashed(let width, let dash):
                    ctx.stroke(path, with: .foreground,
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash.map { CGFloat($0) }))
                case .erase:
                    // 1.3 Beta (38): knock-out inside the icon's own layer (compositingGroup below).
                    ctx.blendMode = .destinationOut
                    ctx.fill(path, with: .color(.black))
                case .eraseStroke(let width):
                    ctx.blendMode = .destinationOut
                    ctx.stroke(path, with: .color(.black),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .frame(width: box, height: box)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        if icon.parts.contains(where: { $0.style.erases }) {
            canvas.compositingGroup()
        } else {
            canvas
        }
    }
}

/// 1.3 Beta (38): shared pose rules of the two part-icon renderers (SwiftUI Canvas above, CoreGraphics in
/// UI/AnimatedTabIcons.swift): nil when the part is invisible at t (fully transparent, untrimmed, or
/// scaled to nothing).
enum PartIconPose {
    static func visible(_ part: IconPart, at t: Double) -> PartPose? {
        let pose = part.pose(at: t)
        let opacity = min(1, max(0, pose.opacity)) * part.alpha
        guard opacity > 0.001, pose.trim > 0.001, pose.scale > 0.001, pose.sx > 0.001, pose.sy > 0.001 else { return nil }
        return pose
    }
}

enum PartIconPath {
    static func make(_ cmds: [PartPathCmd]) -> Path {
        var path = Path()
        for cmd in cmds {
            switch cmd {
            case .move(let x, let y):
                path.move(to: CGPoint(x: x, y: y))
            case .line(let x, let y):
                path.addLine(to: CGPoint(x: x, y: y))
            case .quad(let cx, let cy, let x, let y):
                path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
            case .curve(let c1x, let c1y, let c2x, let c2y, let x, let y):
                path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
            case .arc(let cx, let cy, let r, let from, let to):
                sampledArc(&path, cx: cx, cy: cy, r: r, from: from, to: to)
            case .circle(let cx, let cy, let r):
                sampledArc(&path, cx: cx, cy: cy, r: r, from: -90, to: 270)
            case .rrect(let x, let y, let w, let h, let r):
                path.move(to: CGPoint(x: x + w / 2, y: y))
                path.addArc(tangent1End: CGPoint(x: x + w, y: y), tangent2End: CGPoint(x: x + w, y: y + h), radius: r)
                path.addArc(tangent1End: CGPoint(x: x + w, y: y + h), tangent2End: CGPoint(x: x, y: y + h), radius: r)
                path.addArc(tangent1End: CGPoint(x: x, y: y + h), tangent2End: CGPoint(x: x, y: y), radius: r)
                path.addArc(tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + w, y: y), radius: r)
                path.closeSubpath()
            case .close:
                path.closeSubpath()
            }
        }
        return path
    }

    /// Sampled arc (screen angles, increasing = clockwise), joined to the current point if there is one.
    private static func sampledArc(_ path: inout Path, cx: Double, cy: Double, r: Double, from: Double, to: Double) {
        let steps = max(8, Int(abs(to - from) / 6))
        for i in 0...steps {
            let a = (from + (to - from) * Double(i) / Double(steps)) * Double.pi / 180
            let point = CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
            if i == 0 && path.isEmpty {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
    }
}
