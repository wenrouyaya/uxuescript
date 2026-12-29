import Foundation

// 1.2 (33, user 17:59): Telegram-like settings icons — each icon is OUR OWN vector drawing made of 2–5
// named parts (white strokes / fills on the existing colour badge, tint on the 课程 cover) that move
// separately: strokes draw in along their path (trim), parts rotate around their own pivot, hop, slide,
// pop, stretch and fade, staggered, with overshoot and a soft settle (~0.8–1.3 s at IconMotion.pace).
// Original drawings on a 24 × 24 grid — no copied assets, no Lottie. Pure data + a pure evaluator
// (Foundation only, unit-tested); UI/PartIconView.swift draws a frame with Canvas. Crash-safe like the
// 1.2 (32) clips: no SF Symbols at all, only paths + transforms + opacity + trim, one keyframe clock.
// The finished clip (t = duration) is every part at its rest pose = the clean static icon.

/// One drawing command on the 24 × 24 grid (y grows downwards; angles in degrees, increasing = clockwise
/// on screen).
enum PartPathCmd: Equatable {
    case move(Double, Double)
    case line(Double, Double)
    case quad(Double, Double, Double, Double)
    case curve(Double, Double, Double, Double, Double, Double)
    /// Arc around (cx, cy) with radius r from `from`° to `to`° (sampled into short lines).
    case arc(cx: Double, cy: Double, r: Double, from: Double, to: Double)
    /// Whole circle starting at the top, clockwise (so a trim draws it like a clock hand).
    case circle(cx: Double, cy: Double, r: Double)
    /// Rounded rectangle starting at the middle of its top edge, clockwise.
    case rrect(x: Double, y: Double, w: Double, h: Double, r: Double)
    case close
}

enum PartStyle: Equatable {
    case stroke(Double)
    case fill
    case dashed(Double, [Double])
    /// 1.3 Beta (38): knocks the shape out of the parts drawn before it (a filled SF glyph's hole or text
    /// line that moves on its own, e.g. the gear's hole, the 日志 page's lines). Drawn with destination-out
    /// inside the icon's own layer, so it never cuts through the badge or the page behind the icon.
    case erase
    case eraseStroke(Double)

    var erases: Bool {
        switch self {
        case .erase, .eraseStroke: return true
        default: return false
        }
    }
}

/// What a part's pose is made of.
enum PartChannel: String, CaseIterable {
    case trim, rotation, x, y, scale, sx, opacity
    /// 1.3 Beta (38): vertical stretch (bars growing from their base, squash on landing).
    case sy

    var rest: Double {
        switch self {
        case .trim, .scale, .sx, .sy, .opacity: return 1
        case .rotation, .x, .y: return 0
        }
    }
}

enum PartCurve: Equatable {
    case linear, easeOut, easeInOut, spring
    /// 1.3 Beta (40): a livelier spring for the 设置 / AI 设置 tab icons — ~24 % overshoot, a visible back-swing
    /// (~6 %), a last ~1 % wobble; continuous at 1 (cos(3.5π) = 0).
    case bounce

    /// Progress 0…1 → eased 0…1 (exactly 0 at 0 and 1 at 1). `spring` overshoots ~16 % and settles softly.
    func ease(_ p: Double) -> Double {
        let p = min(1, max(0, p))
        switch self {
        case .linear: return p
        case .easeOut: return 1 - pow(1 - p, 3)
        case .easeInOut: return p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2
        case .spring:
            if p >= 1 { return 1 }
            return 1 - exp(-5 * p) * cos(2.5 * Double.pi * p)
        case .bounce:
            if p >= 1 { return 1 }
            return 1 - exp(-5 * p) * cos(3.5 * Double.pi * p)
        }
    }
}

/// One segment of a track: move to `to` (nil = hold the current value) over `duration` seconds.
struct PartSeg: Equatable {
    var to: Double?
    var duration: Double
    var curve: PartCurve
}

/// A channel's motion: its value at t = 0 and the segments that follow, back to back.
struct PartTrack: Equatable {
    var start: Double
    var segs: [PartSeg]

    var duration: Double { segs.reduce(0) { $0 + $1.duration } }

    var end: Double {
        var value = start
        for seg in segs { if let to = seg.to { value = to } }
        return value
    }

    func value(at t: Double) -> Double {
        var value = start
        var cursor = 0.0
        for seg in segs {
            let target = seg.to ?? value
            if t < cursor + seg.duration {
                guard seg.duration > 0 else { return target }
                let p = (t - cursor) / seg.duration
                return value + (target - value) * seg.curve.ease(p)
            }
            value = target
            cursor += seg.duration
        }
        return value
    }

    func scaled(_ channel: PartChannel, amplitude: Double, pace: Double) -> PartTrack {
        func amp(_ v: Double) -> Double {
            switch channel {
            case .rotation: return abs(v) < 180 ? v * amplitude : v
            case .x, .y: return v * amplitude
            case .scale, .sx, .sy: return v == 0 ? 0 : max(0, 1 + (v - 1) * amplitude)
            case .trim, .opacity: return v
            }
        }
        return PartTrack(start: amp(start), segs: segs.map { PartSeg(to: $0.to.map(amp), duration: $0.duration * pace, curve: $0.curve) })
    }
}

struct PartPose: Equatable {
    var trim = 1.0
    var rotation = 0.0
    var x = 0.0
    var y = 0.0
    var scale = 1.0
    var sx = 1.0
    var opacity = 1.0
    var sy = 1.0
}

struct IconPart: Equatable {
    var name: String
    var path: [PartPathCmd]
    var style: PartStyle
    /// Secondary parts are drawn lighter (e.g. the second person).
    var alpha: Double = 1
    /// Pivot of rotation / scale on the grid.
    var ax: Double = 12
    var ay: Double = 12
    var tracks: [PartChannel: PartTrack] = [:]
    /// 0 for a part that only shows during the clip (a morph's other shape).
    var restOpacity: Double = 1

    func value(_ channel: PartChannel, at t: Double) -> Double {
        tracks[channel]?.value(at: t) ?? (channel == .opacity ? restOpacity : channel.rest)
    }

    func pose(at t: Double) -> PartPose {
        PartPose(trim: value(.trim, at: t), rotation: value(.rotation, at: t), x: value(.x, at: t), y: value(.y, at: t),
                 scale: value(.scale, at: t), sx: value(.sx, at: t), opacity: value(.opacity, at: t), sy: value(.sy, at: t))
    }

    /// The pose the clip ends on (the static icon).
    var rest: PartPose {
        PartPose(trim: 1, rotation: 0, x: 0, y: 0, scale: 1, sx: 1, opacity: restOpacity, sy: 1)
    }

    var duration: Double { tracks.values.map(\.duration).max() ?? 0 }
}

struct PartIcon: Equatable {
    var symbol: String
    var parts: [IconPart]
    /// What it does, in words (report / tests / b31-icons.md).
    var summary: String

    var duration: Double { parts.map(\.duration).max() ?? 0 }

    /// Played size and speed (IconMotion's two knobs).
    func scaled(amplitude: Double = IconMotion.amplitude, pace: Double = IconMotion.pace) -> PartIcon {
        var out = self
        out.parts = parts.map { part in
            var p = part
            p.tracks = Dictionary(uniqueKeysWithValues: part.tracks.map { ($0.key, $0.value.scaled($0.key, amplitude: amplitude, pace: pace)) })
            return p
        }
        return out
    }

    /// How many parts actually move.
    var movingParts: Int { parts.filter { !$0.tracks.isEmpty }.count }
}

// MARK: Building blocks

private func T(_ start: Double, _ segs: PartSeg...) -> PartTrack { PartTrack(start: start, segs: segs) }
/// Hold.
private func w(_ d: Double) -> PartSeg { PartSeg(to: nil, duration: d, curve: .linear) }
/// Linear.
private func l(_ v: Double, _ d: Double) -> PartSeg { PartSeg(to: v, duration: d, curve: .linear) }
/// Ease out (fast start — the "action" beat).
private func o(_ v: Double, _ d: Double) -> PartSeg { PartSeg(to: v, duration: d, curve: .easeOut) }
/// Ease in-out.
private func e(_ v: Double, _ d: Double) -> PartSeg { PartSeg(to: v, duration: d, curve: .easeInOut) }
/// Spring (overshoot and soft settle).
private func sp(_ v: Double, _ d: Double) -> PartSeg { PartSeg(to: v, duration: d, curve: .spring) }
/// 1.3 Beta (40): livelier spring (two visible swings).
private func bo(_ v: Double, _ d: Double) -> PartSeg { PartSeg(to: v, duration: d, curve: .bounce) }
/// 1.3 Beta (40): `f` sampled into linear steps (120 a second, the tab icons' frame grid); exact f(0) start and
/// exact f(duration) end.
private func sampled(_ duration: Double, _ f: (Double) -> Double) -> PartTrack {
    let steps = max(1, Int((duration * 120 - 1e-9).rounded(.up)))
    return PartTrack(start: f(0), segs: (1...steps).map { i in
        PartSeg(to: f(i == steps ? duration : duration * Double(i) / Double(steps)), duration: duration / Double(steps), curve: .linear)
    })
}
/// 1.3 Beta (40): x / y offsets that keep `point` riding on a part turned by `rotation` around `pivot`
/// (0 exactly whenever the angle is 0, so frame 0 and the end frame stay the rest pose).
private func orbit(_ rotation: PartTrack, point: (Double, Double), pivot: (Double, Double)) -> (x: PartTrack, y: PartTrack) {
    let dx = point.0 - pivot.0, dy = point.1 - pivot.1
    func offset(_ t: Double) -> (Double, Double) {
        let a = rotation.value(at: t)
        guard a != 0 else { return (0, 0) }
        let r = a * Double.pi / 180
        return (dx * cos(r) - dy * sin(r) - dx, dx * sin(r) + dy * cos(r) - dy)
    }
    let d = rotation.duration
    return (sampled(d) { offset($0).0 }, sampled(d) { offset($0).1 })
}

/// Draw the stroke in along its path after `delay`.
private func drawIn(_ d: Double, delay: Double = 0) -> PartTrack {
    delay > 0 ? T(0, w(delay), e(1, d)) : T(0, e(1, d))
}
/// Pop in from nothing after `delay` (scale).
private func popIn(_ d: Double = 0.3, delay: Double = 0) -> PartTrack {
    delay > 0 ? T(0, w(delay), sp(1, d)) : T(0, sp(1, d))
}
/// Appear after `delay` (opacity).
private func show(after delay: Double) -> PartTrack { T(0, w(delay), l(1, 0.06)) }

/// Four-pointed sparkle centred on (cx, cy).
private func star(_ cx: Double, _ cy: Double, _ r: Double) -> [PartPathCmd] {
    let i = r * 0.16
    return [.move(cx, cy - r), .quad(cx + i, cy - i, cx + r, cy), .quad(cx + i, cy + i, cx, cy + r),
            .quad(cx - i, cy + i, cx - r, cy), .quad(cx - i, cy - i, cx, cy - r), .close]
}

/// Scalloped seal outline (12 bumps), starting at the top.
private func seal(_ cx: Double, _ cy: Double, _ r: Double, _ bump: Double) -> [PartPathCmd] {
    var cmds: [PartPathCmd] = []
    for step in 0...72 {
        let a = -90.0 + Double(step) * 5
        let rr = r + bump * cos(12 * (a + 90) * Double.pi / 180)
        let x = cx + rr * cos(a * Double.pi / 180)
        let y = cy + rr * sin(a * Double.pi / 180)
        cmds.append(step == 0 ? .move(x, y) : .line(x, y))
    }
    cmds.append(.close)
    return cmds
}

/// One horizontal wave from x = 3 to 21 at height y.
private func wave(_ y: Double) -> [PartPathCmd] {
    [.move(3, y), .quad(5.25, y - 2.4, 7.5, y), .quad(9.75, y + 2.4, 12, y), .quad(14.25, y - 2.4, 16.5, y), .quad(18.75, y + 2.4, 21, y)]
}

private func part(_ name: String, _ path: [PartPathCmd], _ style: PartStyle, alpha: Double = 1, pivot: (Double, Double) = (12, 12),
                  rest: Double = 1, _ tracks: [PartChannel: PartTrack]) -> IconPart {
    IconPart(name: name, path: path, style: style, alpha: alpha, ax: pivot.0, ay: pivot.1, tracks: tracks, restOpacity: rest)
}

// MARK: 1.2 (35) building blocks (every remaining icon is part-drawn)

/// A dot (closed rounded rect, starts its own sub-path, so several dots can share one path).
private func dot(_ cx: Double, _ cy: Double, _ r: Double) -> PartPathCmd { .rrect(x: cx - r, y: cy - r, w: 2 * r, h: 2 * r, r: r) }
/// An arc that starts its own sub-path.
private func arcPath(_ cx: Double, _ cy: Double, _ r: Double, _ from: Double, _ to: Double) -> [PartPathCmd] {
    let a = from * Double.pi / 180
    return [.move(cx + r * cos(a), cy + r * sin(a)), .arc(cx: cx, cy: cy, r: r, from: from, to: to)]
}
/// A line with an open arrow head at its end.
private func arrow(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, head: Double = 3.2) -> [PartPathCmd] {
    let angle = atan2(y2 - y1, x2 - x1)
    let spread = 0.62
    let ax = x2 - head * cos(angle - spread), ay = y2 - head * sin(angle - spread)
    let bx = x2 - head * cos(angle + spread), by = y2 - head * sin(angle + spread)
    return [.move(x1, y1), .line(x2, y2), .move(ax, ay), .line(x2, y2), .line(bx, by)]
}
/// A straight stroke.
private func seg(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> [PartPathCmd] { [.move(x1, y1), .line(x2, y2)] }
/// Closed polygon.
private func poly(_ points: [(Double, Double)]) -> [PartPathCmd] {
    guard let first = points.first else { return [] }
    return [.move(first.0, first.1)] + points.dropFirst().map { PartPathCmd.line($0.0, $0.1) } + [.close]
}
/// 1.3 Beta (38): y offset that keeps a point at `pointY` riding on a part squashed by `sy` around `baseY`
/// and moved by `y` (sampled into 60 linear steps a second), so a separate part stays attached to it.
private func ride(_ sy: PartTrack, _ y: PartTrack, pointY: Double, baseY: Double) -> PartTrack {
    let duration = max(sy.duration, y.duration)
    let steps = max(1, Int((duration * 60).rounded(.up)))
    func offset(_ t: Double) -> Double { (pointY - baseY) * (sy.value(at: t) - 1) + y.value(at: t) }
    let segs = (1...steps).map { i in l(offset(duration * Double(i) / Double(steps)), duration / Double(steps)) }
    return PartTrack(start: offset(0), segs: segs)
}
/// Hop: rises `h` after `delay`, lands softly.
private func hop(_ delay: Double, _ h: Double = 2.2) -> PartTrack { T(0, w(delay), o(-h, 0.12), sp(0, 0.32)) }
/// Swing around the pivot: back, through, settle.
private func swing(_ delay: Double, _ deg: Double) -> PartTrack { T(0, w(delay), o(-deg, 0.12), e(deg * 0.7, 0.16), sp(0, 0.34)) }
/// Squash and spring back.
private func squash(_ delay: Double, _ k: Double = 0.84) -> PartTrack { T(1, w(delay), o(k, 0.08), sp(1, 0.3)) }
/// Comes in from an offset.
private func enter(_ v: Double, _ delay: Double = 0) -> PartTrack { T(v, w(delay), sp(0, 0.4)) }
/// A push along one axis and back.
private func nudge(_ v: Double, _ delay: Double) -> PartTrack { T(0, w(delay), o(v, 0.1), sp(0, 0.32)) }
/// Visible only during the clip (`rest: 0` parts): appear at `delay`, hold, fade.
private func flash(_ delay: Double, hold: Double = 0.18) -> PartTrack { T(0, w(delay), l(1, 0.05), w(hold), l(0, 0.14)) }

/// 1.3 Beta (42): 「回到前台时显示欢迎」的整手剪影 — a single smooth closed silhouette on the 24 grid
/// (tilted open hand, four splayed fingers, side thumb, rounded wrist). Redrawn after the Apple / Telegram
/// flat-glyph look; one filled part so the whole hand rocks cleanly without parts drifting apart.
private let waveHand: [PartPathCmd] = [
    .move(9.97, 3.59),
    .curve(9.76, 3.65, 9.59, 4.04, 9.54, 4.52),
    .curve(9.49, 4.97, 9.57, 5.74, 9.65, 6.37),
    .curve(9.73, 7, 9.92, 7.79, 9.98, 8.31),
    .curve(10.06, 8.84, 10.14, 9.35, 10.08, 9.53),
    .curve(10.04, 9.72, 9.89, 9.66, 9.7, 9.42),
    .curve(9.51, 9.19, 9.23, 8.6, 8.95, 8.12),
    .curve(8.67, 7.64, 8.33, 6.92, 8.04, 6.52),
    .curve(7.73, 6.13, 7.37, 5.77, 7.14, 5.74),
    .curve(6.92, 5.7, 6.71, 5.96, 6.66, 6.34),
    .curve(6.61, 6.71, 6.72, 7.39, 6.84, 7.96),
    .curve(6.95, 8.54, 7.23, 9.29, 7.34, 9.77),
    .curve(7.46, 10.25, 7.58, 10.71, 7.53, 10.85),
    .curve(7.49, 11, 7.3, 10.87, 7.05, 10.64),
    .curve(6.8, 10.42, 6.39, 9.84, 6.06, 9.52),
    .curve(5.73, 9.21, 5.3, 8.8, 5.04, 8.75),
    .curve(4.8, 8.69, 4.59, 8.89, 4.55, 9.22),
    .curve(4.51, 9.54, 4.65, 10.15, 4.83, 10.71),
    .curve(5.01, 11.28, 5.35, 11.95, 5.63, 12.59),
    .curve(5.91, 13.23, 6.23, 13.88, 6.52, 14.52),
    .curve(6.83, 15.17, 7.09, 15.83, 7.41, 16.47),
    .curve(7.71, 17.1, 8.01, 17.75, 8.39, 18.32),
    .curve(8.79, 18.91, 9.22, 19.47, 9.73, 19.9),
    .curve(10.24, 20.33, 10.86, 20.7, 11.47, 20.9),
    .curve(12.1, 21.11, 12.82, 21.2, 13.47, 21.16),
    .curve(14.12, 21.1, 14.8, 20.9, 15.37, 20.6),
    .curve(15.94, 20.28, 16.47, 19.83, 16.89, 19.32),
    .curve(17.32, 18.81, 17.64, 18.18, 17.92, 17.54),
    .curve(18.2, 16.9, 18.38, 16.21, 18.57, 15.51),
    .curve(18.76, 14.83, 18.92, 14.09, 19.07, 13.41),
    .curve(19.21, 12.74, 19.39, 11.99, 19.45, 11.43),
    .curve(19.49, 10.87, 19.5, 10.29, 19.37, 10.04),
    .curve(19.25, 9.77, 18.93, 9.71, 18.65, 9.85),
    .curve(18.36, 9.97, 17.97, 10.48, 17.66, 10.81),
    .curve(17.34, 11.12, 17.04, 11.65, 16.78, 11.78),
    .curve(16.52, 11.91, 16.29, 11.86, 16.09, 11.58),
    .curve(15.89, 11.3, 15.73, 10.71, 15.6, 10.12),
    .curve(15.46, 9.52, 15.38, 8.73, 15.28, 8.03),
    .curve(15.18, 7.33, 15.12, 6.52, 14.98, 5.92),
    .curve(14.84, 5.3, 14.64, 4.66, 14.43, 4.36),
    .curve(14.23, 4.06, 13.93, 3.93, 13.72, 4.1),
    .curve(13.53, 4.26, 13.36, 4.78, 13.24, 5.31),
    .curve(13.14, 5.84, 13.14, 6.67, 13.1, 7.24),
    .curve(13.06, 7.81, 13.06, 8.45, 12.99, 8.72),
    .curve(12.91, 8.98, 12.8, 9.04, 12.66, 8.85),
    .curve(12.52, 8.67, 12.35, 8.14, 12.17, 7.62),
    .curve(11.98, 7.1, 11.79, 6.32, 11.55, 5.74),
    .curve(11.33, 5.15, 11.04, 4.46, 10.78, 4.1),
    .curve(10.51, 3.74, 10.17, 3.52, 9.97, 3.59),
    .close,
]

private let thin = PartStyle.stroke(1.8)
private let line = PartStyle.stroke(2.1)
private let bold = PartStyle.stroke(2.4)

// MARK: The drawings

enum PartIconLibrary {
    /// Symbols the app draws as part icons (the SF Symbol name stays the key; the glyph clip remains the
    /// fallback where no size is given, e.g. plain rows).
    static func icon(_ symbol: String) -> PartIcon? { table[symbol] }

    /// The 8 设置 root rows.
    static let rootSymbols = ["person.2.fill", "play.circle.fill", "brain.head.profile", "wand.and.stars.inverse",
                              "iphone.gen3", "paintbrush.fill", "lock.shield.fill", "info.circle.fill"]
    /// The 课程 cover's icons.
    static let coverSymbols = ["house", "arrow.clockwise", "arrow.right", "clock", "list.bullet.clipboard", "chevron.up.chevron.down"]
    /// 设置 › 动画 rows drawn as parts.
    static let motionSymbols = ["power.circle.fill", "sparkles", "wand.and.stars", "circle.dashed", "checkmark.seal.fill", "water.waves"]

    /// The icons as played (IconMotion's amplitude / pace applied once).
    static let played: [String: PartIcon] = table.mapValues { $0.scaled() }

    static let table: [String: PartIcon] = {
        var all: [String: PartIcon] = [:]
        for icon in icons { all[icon.symbol] = icon }
        return all
    }()

    static let icons: [PartIcon] = rootIcons + coverIcons + motionIcons + extraA + extraB + extraC + extraD + b37Icons

    // ── 设置 root
    private static let rootIcons: [PartIcon] = [
        PartIcon(symbol: "person.2.fill", parts: [
            part("后面的身体", [.move(14.2, 13.2), .curve(17.8, 11.9, 21.6, 13.6, 21.4, 18.2)], line, alpha: 0.55,
                 [.y: enter(-6, 0.12)]),
            part("后面的头", [.circle(cx: 16.6, cy: 7.6, r: 2.6)], .fill, alpha: 0.55, pivot: (16.6, 7.6),
                 [.y: T(-7, w(0.12), sp(0, 0.32), w(0.16), o(-1.4, 0.1), sp(0, 0.22)),
                  .scale: T(1, w(0.46), o(0.88, 0.06), sp(1, 0.22))]),
            part("前面的身体", [.move(3.2, 19.6), .curve(3.6, 14.4, 15, 14.4, 15.4, 19.6)], bold,
                 [.y: enter(-6)]),
            part("前面的头", [.circle(cx: 9.3, cy: 8.4, r: 3.3)], .fill, pivot: (9.3, 8.4),
                 [.y: T(-8, w(0.04), sp(0, 0.36), w(0.3), o(-1.4, 0.1), sp(0, 0.22)),
                  .scale: T(1, w(0.42), o(0.9, 0.08), sp(1, 0.26))]),
        ], summary: "前面的人从上方先落下来，头落地压一下再回弹，后面的人随后落下并轻轻点头"),
        PartIcon(symbol: "play.circle.fill", parts: [
            part("圆环", [.circle(cx: 12, cy: 12, r: 8.6)], line,
                 [.y: enter(-6), .rotation: T(0, w(0.4), o(-8, 0.1), sp(0, 0.3))]),
            part("播放键", [.move(10, 8.2), .line(16.4, 12), .line(10, 15.8), .close], .fill, pivot: (12.2, 12),
                 [.y: enter(-8, 0.04), .scale: T(1, w(0.36), o(0.86, 0.08), sp(1, 0.24)), .rotation: T(-90, w(0.2), sp(0, 0.4)),
                  .opacity: T(1, w(0.6), l(0, 0.06), w(0.16), l(1, 0.06))]),
            part("暂停左", [.rrect(x: 9.2, y: 8.3, w: 2.2, h: 7.4, r: 0.8)], .fill, rest: 0,
                 [.opacity: T(0, w(0.6), l(1, 0.06), w(0.16), l(0, 0.06)), .y: T(0, w(0.6), o(-1, 0.08), sp(0, 0.14))]),
            part("暂停右", [.rrect(x: 12.6, y: 8.3, w: 2.2, h: 7.4, r: 0.8)], .fill, rest: 0,
                 [.opacity: T(0, w(0.6), l(1, 0.06), w(0.16), l(0, 0.06)), .y: T(0, w(0.64), o(-1, 0.08), sp(0, 0.12))]),
        ], summary: "圆环和播放键一起从上方落进位置，播放键转正后弹一下，再变成暂停（两条竖杠先后跳一下），最后变回播放"),
        PartIcon(symbol: "brain.head.profile", parts: [
            part("气泡", [.rrect(x: 3, y: 6, w: 15, h: 11, r: 4)], line, pivot: (6, 17),
                 [.scale: popIn(0.34), .sx: T(1, w(0.05), o(1.12, 0.1), sp(1, 0.3))]),
            part("尾巴", [.move(7, 17), .line(5.5, 20.5), .line(11, 17)], line, [.opacity: show(after: 0.16)]),
            part("点 1", [.circle(cx: 7, cy: 11.5, r: 1.25)], .fill, pivot: (7, 11.5),
                 [.scale: popIn(0.22, delay: 0.25), .y: T(0, w(0.25), o(-1.5, 0.08), sp(0, 0.2))]),
            part("点 2", [.circle(cx: 10.5, cy: 11.5, r: 1.25)], .fill, pivot: (10.5, 11.5),
                 [.scale: popIn(0.22, delay: 0.33), .y: T(0, w(0.33), o(-1.5, 0.08), sp(0, 0.2))]),
            part("点 3", [.circle(cx: 14, cy: 11.5, r: 1.25)], .fill, pivot: (14, 11.5),
                 [.scale: popIn(0.22, delay: 0.41), .y: T(0, w(0.41), o(-1.5, 0.08), sp(0, 0.2))]),
            part("星芒", star(20, 4, 2.6), .fill, pivot: (20, 4),
                 [.scale: popIn(0.3, delay: 0.5), .rotation: T(-90, w(0.5), sp(0, 0.35))]),
        ], summary: "对话气泡一压一弹地鼓起来，三个点一个接一个跳出（像在思考），右上角星芒转着亮起"),
        PartIcon(symbol: "wand.and.stars.inverse", parts: [
            part("魔杖", [.move(4.5, 19.5), .line(14.5, 9.5)], bold, pivot: (4.5, 19.5),
                 [.trim: drawIn(0.2), .rotation: T(0, w(0.12), o(16, 0.1), e(-14, 0.14), sp(0, 0.38))]),
            part("大星", star(16.8, 7.2, 3.4), .fill, pivot: (16.8, 7.2),
                 [.scale: popIn(0.3, delay: 0.3), .rotation: T(-120, w(0.3), sp(0, 0.4))]),
            part("小星", star(20.5, 13, 1.9), .fill, pivot: (20.5, 13), [.scale: popIn(0.25, delay: 0.45)]),
            part("远星", star(10.8, 3.6, 1.7), .fill, pivot: (10.8, 3.6), [.scale: popIn(0.25, delay: 0.55)]),
        ], summary: "魔杖从握柄处往后一扬、用力挥出再回弹，杖头大星转着冒出，两颗小星先后闪现"),
        // 1.4.3 (53): 实时活动设置页 — Apple SF iphone.gen3 原形（机身环 + 标准灵动岛 + 小白条），不再用 platter 大胶囊。
        PartIcon(symbol: "iphone.gen3", parts: [
            part("机身", SFPhone.phoneBody, .fill, pivot: (12, 22),
                 [.sy: T(1, w(0.52), o(0.9, 0.08), sp(1, 0.32)), .sx: T(1, w(0.52), o(1.06, 0.08), sp(1, 0.32))]),
            part("灵动岛", SFPhone.phoneIsland, .fill, pivot: (12, 5.2),
                 [.sx: T(0.72, w(0.08), o(2.3, 0.16), w(0.12), sp(1, 0.4)), .sy: T(0.78, w(0.08), o(1.9, 0.16), w(0.12), sp(1, 0.4)),
                  .y: T(0, w(0.08), o(0.45, 0.16), w(0.12), sp(0, 0.4))]),
            part("小白条", SFPhone.phoneHomeBar, .fill, pivot: (12, 18.95), [.sx: T(1, w(0.32), o(0.25, 0.1), sp(1, 0.4))]),
        ], summary: "顶部灵动岛向两边、向下展开成实时活动，停一下再缩回胶囊，底部小白条一收再划出，机身落地一压一弹"),
        PartIcon(symbol: "paintbrush.fill", parts: [
            part("笔杆", [.move(19.5, 3.5), .line(12.4, 11.4)], bold, pivot: (19.5, 3.5),
                 [.rotation: T(0, o(-10, 0.12), e(16, 0.22), sp(0, 0.4))]),
            part("笔头", [.move(11.2, 10.6), .line(13.4, 12.8), .curve(13.4, 15.4, 11, 17.6, 7, 17.6), .curve(7, 14.2, 8.5, 10.6, 11.2, 10.6), .close],
                 .fill, pivot: (19.5, 3.5), [.rotation: T(0, o(-10, 0.12), e(16, 0.22), sp(0, 0.4))]),
            part("颜料", [.move(3.5, 21), .curve(7, 19.2, 9.5, 22.5, 13, 20.8), .curve(15.5, 19.6, 18, 20, 20.5, 21)], thin, alpha: 0.85,
                 [.trim: drawIn(0.45, delay: 0.15)]),
        ], summary: "画笔绕笔杆顶端先往回一收，再大幅刷过去、回弹，底下随笔刷出一道颜料"),
        PartIcon(symbol: "lock.shield.fill", parts: [
            part("盾牌", [.move(12, 2.6), .line(19.2, 5.4), .line(19.2, 11), .curve(19.2, 15.8, 16.2, 19.4, 12, 21.4),
                        .curve(7.8, 19.4, 4.8, 15.8, 4.8, 11), .line(4.8, 5.4), .close], line, pivot: (12, 21.4),
                 [.y: enter(-6), .scale: T(1, w(0.62), o(0.92, 0.07), sp(1, 0.25))]),
            part("锁身", [.rrect(x: 8.8, y: 11.2, w: 6.4, h: 5.2, r: 1.2)], .fill, pivot: (12, 13.8),
                 [.y: T(-7, w(0.06), sp(0, 0.34)), .scale: T(1, w(0.36), o(0.86, 0.06), sp(1, 0.22))]),
            part("锁梁", [.move(10.2, 11.4), .line(10.2, 9.6), .arc(cx: 12, cy: 9.6, r: 1.8, from: 180, to: 360), .line(13.8, 11.4)],
                 PartStyle.stroke(1.7), pivot: (13.8, 11.4),
                 [.y: T(-6, w(0.1), sp(0, 0.34), w(0.12), o(-2.2, 0.12), w(0.08), e(0.4, 0.07), sp(0, 0.22)),
                  .rotation: T(0, w(0.36), o(-28, 0.1), w(0.06), e(0, 0.08))]),
        ], summary: "盾牌、锁身和锁梁先后从上方落进位置，锁梁落地后向上弹开、转一下再扣回，整面盾一震"),
        PartIcon(symbol: "info.circle.fill", parts: [
            part("圆环", [.circle(cx: 12, cy: 12, r: 8.6)], line, [.trim: drawIn(0.42)]),
            part("竖笔", [.move(12, 10.8), .line(12, 16.4)], PartStyle.stroke(2.3), [.trim: drawIn(0.2, delay: 0.25)]),
            part("圆点", [.circle(cx: 12, cy: 7.6, r: 1.35)], .fill, pivot: (12, 7.6),
                 [.y: T(-9, w(0.38), e(0, 0.12), o(-2, 0.1), sp(0, 0.22)), .opacity: show(after: 0.38)]),
        ], summary: "圆环画一圈，「i」的竖笔从上往下写出，圆点从上方掉下来、弹一下停住"),
    ]

    // ── 课程封面
    private static let coverIcons: [PartIcon] = [
        PartIcon(symbol: "house", parts: [
            part("屋顶", [.move(3.2, 11.6), .line(12, 3.8), .line(20.8, 11.6)], line, pivot: (12, 3.8),
                 [.y: T(-6, sp(0, 0.4)), .opacity: T(0, l(1, 0.1))]),
            part("墙", [.move(5.8, 9.6), .line(5.8, 20), .line(18.2, 20), .line(18.2, 9.6)], line, [.trim: drawIn(0.35, delay: 0.15)]),
            part("门", [.rrect(x: 10.2, y: 14, w: 3.6, h: 6, r: 1)], .fill, pivot: (12, 20), [.scale: popIn(0.3, delay: 0.45)]),
        ], summary: "屋顶从上方落下回弹，墙沿着画出，最后门从地面弹出来"),
        // 1.3 Beta (38): retraced from SF arrow.clockwise (b38/geo): arc centre (12, 13.74), centre-line r 7.1,
        // 0° → 286°; the chevron (45° wings, horizontal axis) sits on the arc end exactly as in the SF glyph.
        // The head rides the end of the arc while it draws (same curve, same timing), then the arrow kicks on.
        PartIcon(symbol: "arrow.clockwise", parts: [
            part("圆弧", [.arc(cx: 12, cy: 13.74, r: 7.1, from: 0, to: 286)], line, pivot: (12, 13.74),
                 [.y: enter(-6), .rotation: T(0, w(0.42), o(14, 0.1), sp(0, 0.34))]),
            part("箭头", SFArrows.clockwiseHead, line, pivot: (12, 13.74),
                 [.y: enter(-8, 0.05), .rotation: T(-268.84, e(0, 0.42), o(14, 0.1), sp(0, 0.34))]),
            part("速度线", arcPath(12, 13.74, 10, 296, 326), thin, pivot: (12, 13.74), rest: 0,
                 [.opacity: flash(0.42, hold: 0.06), .rotation: T(-24, w(0.42), o(0, 0.22))]),
        ], summary: "圆弧和箭头一起从上方落进位置，箭头顶着圆弧末端沿圈一冲，带出一道速度线，再弹回原位"),
        // 1.3 Beta (38): SF arrow.right skeleton — shaft (4.49 → 19.51, y 12), 45° chevron to (13.57, 6.06 / 17.94).
        PartIcon(symbol: "arrow.right", parts: [
            part("箭杆", seg(4.49, 12, 19.51, 12), line, [.trim: drawIn(0.2), .x: T(0, w(0.2), o(-2.2, 0.1), e(4, 0.12), sp(0, 0.35))]),
            part("箭头", [.move(13.57, 6.06), .line(19.51, 12), .line(13.57, 17.94)], line,
                 [.opacity: show(after: 0.1), .x: T(0, w(0.24), o(-2.2, 0.1), e(5, 0.12), sp(0, 0.38))]),
        ], summary: "箭杆划出，箭头往后一缩蓄力，再向前冲出去、弹回原位（箭头比箭杆晚一点）"),
        PartIcon(symbol: "clock", parts: [
            part("表盘", [.circle(cx: 12, cy: 12, r: 8.6)], line, [.trim: drawIn(0.4)]),
            part("时针", [.move(12, 12), .line(12, 7.6)], line, [.rotation: T(-120, w(0.2), sp(0, 0.5))]),
            part("分针", [.move(12, 12), .line(15.6, 14.2)], line, [.rotation: T(0, w(0.2), e(720, 0.5), l(0, 0.001))]),
            part("轴心", [.circle(cx: 12, cy: 12, r: 1.2)], .fill, [.scale: popIn(0.25, delay: 0.15)]),
        ], summary: "表盘画一圈，分针飞快转两圈，时针转回位置，中间的轴心弹出"),
        PartIcon(symbol: "list.bullet.clipboard", parts: [
            part("夹板", [.rrect(x: 5, y: 4, w: 14, h: 17.5, r: 2.6)], line, [.trim: drawIn(0.4)]),
            part("夹子", [.rrect(x: 9, y: 2.4, w: 6, h: 3.4, r: 1.2)], .fill, [.y: T(-4, w(0.25), sp(0, 0.3)), .opacity: show(after: 0.25)]),
            part("第一行", [.move(8.5, 10), .line(15.5, 10)], thin, [.trim: drawIn(0.18, delay: 0.35)]),
            part("第二行", [.move(8.5, 13.5), .line(15.5, 13.5)], thin, [.trim: drawIn(0.18, delay: 0.43)]),
            part("第三行", [.move(8.5, 17), .line(13, 17)], thin, [.trim: drawIn(0.18, delay: 0.51)]),
        ], summary: "夹板画出，夹子从上方夹下来，三行字一行接一行写出"),
        PartIcon(symbol: "chevron.up.chevron.down", parts: [
            part("上", [.move(8, 9.6), .line(12, 5.6), .line(16, 9.6)], line, [.y: T(1.5, o(-2.2, 0.14), sp(0, 0.3))]),
            part("下", [.move(8, 14.4), .line(12, 18.4), .line(16, 14.4)], line, [.y: T(-1.5, w(0.06), o(2.2, 0.14), sp(0, 0.3))]),
        ], summary: "上下两个箭头先收拢，再一前一后向外弹开，像展开菜单"),
    ]

    // ── 设置 › 动画
    private static let motionIcons: [PartIcon] = [
        PartIcon(symbol: "power.circle.fill", parts: [
            part("圆环", [.arc(cx: 12, cy: 12.8, r: 8, from: -60, to: 240)], line, [.trim: drawIn(0.45)]),
            part("竖线", [.move(12, 3), .line(12, 11.5)], line,
                 [.y: T(-5, w(0.3), e(0, 0.12), o(1.5, 0.08), sp(0, 0.3)), .opacity: show(after: 0.3)]),
        ], summary: "电源圆环沿弧画出，竖线从上方按下去、压到底再弹回，像按下开关"),
        PartIcon(symbol: "sparkles", parts: [
            part("大星", star(9.5, 13.5, 6.6), .fill, pivot: (9.5, 13.5),
                 [.scale: T(0, sp(1, 0.35), w(0.2), o(0.8, 0.08), sp(1, 0.25)), .rotation: T(-90, sp(0, 0.45))]),
            part("小星", star(18, 6.2, 3.4), .fill, pivot: (18, 6.2),
                 [.scale: popIn(0.3, delay: 0.18), .rotation: T(90, w(0.18), sp(0, 0.4))]),
            part("微星", star(18.4, 16.8, 2.2), .fill, pivot: (18.4, 16.8), [.scale: popIn(0.28, delay: 0.32)]),
        ], summary: "大星转着弹出，小星从反方向转出，最小的星最后闪现，大星再「眨」一下"),
        PartIcon(symbol: "wand.and.stars", parts: [
            part("魔杖", [.move(4.5, 19.5), .line(14.5, 9.5)], bold, pivot: (4.5, 19.5),
                 [.trim: drawIn(0.18), .rotation: T(0, w(0.1), o(-14, 0.1), e(18, 0.14), sp(0, 0.4))]),
            part("大星", star(16.8, 7.2, 3.4), .fill, pivot: (16.8, 7.2),
                 [.scale: popIn(0.3, delay: 0.28), .rotation: T(120, w(0.28), sp(0, 0.4))]),
            part("远星", star(10.8, 3.6, 1.7), .fill, pivot: (10.8, 3.6), [.scale: popIn(0.25, delay: 0.4)]),
            part("小星", star(20.5, 13, 1.9), .fill, pivot: (20.5, 13), [.scale: popIn(0.25, delay: 0.5)]),
        ], summary: "魔杖先往左收、再朝右一挥回弹，杖头大星反向转出，两颗小星从左到右依次闪现"),
        PartIcon(symbol: "circle.dashed", parts: [
            part("虚线环", [.circle(cx: 12, cy: 12, r: 8.6)], PartStyle.dashed(2.1, [2.4, 2.6]), [.rotation: T(0, e(360, 0.7), l(0, 0.001))]),
            part("进度", [.circle(cx: 12, cy: 12, r: 8.6)], line, rest: 0,
                 [.trim: drawIn(0.45, delay: 0.1), .opacity: T(1, w(0.6), l(0, 0.15))]),
        ], summary: "虚线环转一圈，同时一道实线进度沿着环画满，再淡出回到虚线"),
        PartIcon(symbol: "checkmark.seal.fill", parts: [
            part("徽章", seal(12, 12, 8.2, 0.9), PartStyle.stroke(1.9), [.trim: drawIn(0.45), .rotation: T(-30, sp(0, 0.6))]),
            part("对勾", [.move(8.3, 12.3), .line(11, 15), .line(16, 9.4)], line,
                 [.trim: drawIn(0.2, delay: 0.35), .scale: T(1, w(0.55), o(1.25, 0.08), sp(1, 0.25))]),
        ], summary: "花边徽章转着画出一圈，对勾一笔打上，再用力放大一下落定"),
        PartIcon(symbol: "water.waves", parts: [
            part("上波", wave(7), line, [.trim: drawIn(0.35), .x: T(0, o(-1.5, 0.15), e(1.5, 0.2), sp(0, 0.3))]),
            part("中波", wave(12), line, [.trim: drawIn(0.35, delay: 0.1), .x: T(0, w(0.1), o(-1.5, 0.15), e(1.5, 0.2), sp(0, 0.3))]),
            part("下波", wave(17), line, [.trim: drawIn(0.35, delay: 0.2), .x: T(0, w(0.2), o(-1.5, 0.15), e(1.5, 0.2), sp(0, 0.3))]),
        ], summary: "三道波纹从上到下依次画出，并且一道接一道左右流动"),
    ]
    // ── 1.2 (35): every remaining icon row is part-drawn too (关于, 关于 uXueScript, 使用说明, 账号, 运行, AI,
    // 动画, 实时活动, 欢迎区与外观, 隐私与数据, AI 设置, 进度). Same rules as above: our own 24-grid drawings,
    // 2–6 named parts, staggered, overshoot + soft settle, end frame = the static icon.
    static let extraSymbols: [String] = (extraA + extraB + extraC + extraD).map(\.symbol)

    private static let extraA: [PartIcon] = [
        PartIcon(symbol: "archivebox.fill", parts: [
            part("箱身", [.rrect(x: 4.5, y: 10, w: 15, h: 10.5, r: 1.6)], line, pivot: (12, 20.5),
                 [.y: enter(-7), .scale: squash(0.32, 0.88)]),
            part("箱盖", [.rrect(x: 3, y: 5, w: 18, h: 4.6, r: 1.2)], .fill, pivot: (12, 9.6),
                 [.y: T(-9, w(0.08), sp(0, 0.4)), .rotation: T(0, w(0.4), o(-10, 0.1), sp(0, 0.3))]),
            part("把手", seg(9.5, 14, 14.5, 14), thin, [.trim: drawIn(0.2, delay: 0.5)]),
        ], summary: "箱子从上方落下、落地一压，箱盖随后盖上并掀一下再扣好，把手最后画出"),
        // 1.3 Beta (38): SF arrow.up.and.down.circle skeleton — ring r 8.25; one shaft split at the centre,
        // vertices (12, 7.24) / (12, 16.76), 45° wings to (9.38 | 14.62, 9.84 / 14.16).
        PartIcon(symbol: "arrow.up.and.down.circle.fill", parts: [
            part("圆环", [.circle(cx: 12, cy: 12, r: 8.25)], line, [.y: enter(-6)]),
            part("上箭头", [.move(12, 12), .line(12, 7.24), .move(9.38, 9.84), .line(12, 7.24), .line(14.62, 9.84)], line,
                 [.y: T(-8, w(0.06), sp(0, 0.36), w(0.12), o(-1.8, 0.1), sp(0, 0.28))]),
            part("下箭头", [.move(12, 12), .line(12, 16.76), .move(9.38, 14.16), .line(12, 16.76), .line(14.62, 14.16)], line,
                 [.y: T(-8, w(0.12), sp(0, 0.36), w(0.06), o(1.8, 0.1), sp(0, 0.28))]),
        ], summary: "圆环和上下箭头一起从上方落下，上箭头落地后向上一弹，下箭头接着向下一弹"),
        // 1.3 Beta (38): SF arrow.up.and.down.text.horizontal — thin shaft x 2.92 with the SF filled triangle
        // heads (tips y 3.85 / 20.15), four lines (y 5.09 / 9.70 / 14.30 / 18.90, x 8.69 → 22.77, last → 16.48).
        PartIcon(symbol: "arrow.up.and.down.text.horizontal", parts: [
            part("箭杆", seg(2.92, 6.8, 2.92, 17.2), thin,
                 [.y: T(-6, sp(0, 0.34), w(0.12), o(1.5, 0.08), o(-2.4, 0.12), sp(0, 0.3))]),
            part("箭头", SFArrows.textHeads, .fill,
                 [.y: T(-8, w(0.04), sp(0, 0.36), w(0.12), o(1.5, 0.08), o(-2.4, 0.12), sp(0, 0.3))]),
            part("第一行", seg(8.69, 5.09, 22.77, 5.09), PartStyle.stroke(1.7), [.x: enter(5, 0.1), .opacity: show(after: 0.1)]),
            part("第二行", seg(8.69, 9.7, 22.77, 9.7), PartStyle.stroke(1.7), [.x: enter(5, 0.16), .opacity: show(after: 0.16)]),
            part("第三行", seg(8.69, 14.3, 22.77, 14.3), PartStyle.stroke(1.7), [.x: enter(5, 0.22), .opacity: show(after: 0.22)]),
            part("第四行", seg(8.69, 18.9, 16.48, 18.9), PartStyle.stroke(1.7), [.x: enter(5, 0.28), .opacity: show(after: 0.28)]),
        ], summary: "左边的上下箭矢从上方落进位置、落地后一滑，右边四行文字依次从右侧滑进来"),
        // 1.3 Beta (38): SF arrow.up.left.and.arrow.down.right — corner heads (arms along the axes) at
        // (4.35, 4.35) / (19.65, 19.65), arms 5.6 long, diagonal shafts to (10.72, 10.72) / (13.28, 13.28).
        PartIcon(symbol: "arrow.up.left.and.arrow.down.right", parts: [
            part("左上箭头", [.move(10.72, 10.72), .line(4.35, 4.35), .move(9.98, 4.35), .line(4.35, 4.35), .line(4.35, 9.97)], line,
                 [.x: T(0, w(0.1), o(2.4, 0.12), o(-1.6, 0.12), sp(0, 0.3)), .y: T(0, w(0.1), o(2.4, 0.12), o(-1.6, 0.12), sp(0, 0.3))]),
            part("右下箭头", [.move(13.28, 13.28), .line(19.65, 19.65), .move(14.02, 19.65), .line(19.65, 19.65), .line(19.65, 14.03)], line,
                 [.x: T(0, w(0.16), o(-2.4, 0.12), o(1.6, 0.12), sp(0, 0.3)), .y: T(0, w(0.16), o(-2.4, 0.12), o(1.6, 0.12), sp(0, 0.3))]),
            part("中心点", [dot(12, 12, 1.1)], .fill, pivot: (12, 12), rest: 0,
                 [.opacity: flash(0.2, hold: 0.12), .scale: T(0, w(0.18), sp(1.4, 0.2), o(0, 0.14), l(1, 0.001))]),
        ], summary: "两个箭头先向中心收拢，再一前一后向外放大展开，中间闪出一个小点"),
        PartIcon(symbol: "bolt.fill", parts: [
            part("闪电", poly([(13.6, 2.4), (5.6, 13.2), (11, 13.2), (10, 21.6), (18.4, 10.4), (13, 10.4)]), .fill, pivot: (12, 12),
                 [.scale: T(0, sp(1, 0.3), w(0.08), o(0.82, 0.07), sp(1, 0.24)), .rotation: T(0, w(0.3), o(-8, 0.05), e(8, 0.06), e(-5, 0.06), sp(0, 0.2))]),
            part("火花左", seg(3.2, 7, 5.2, 8.4), thin, rest: 0, [.opacity: flash(0.4), .x: T(0, w(0.4), o(-1.5, 0.2), l(0, 0.01))]),
            part("火花右", seg(20.8, 15.4, 18.8, 14.2), thin, rest: 0, [.opacity: flash(0.46), .x: T(0, w(0.46), o(1.5, 0.2), l(0, 0.01))]),
        ], summary: "闪电从一点弹大、猛地一缩一放并抖三下，左右两侧各迸出一道火花"),
        PartIcon(symbol: "bolt", parts: [
            part("闪电", poly([(13.6, 2.4), (5.6, 13.2), (11, 13.2), (10, 21.6), (18.4, 10.4), (13, 10.4)]), PartStyle.stroke(1.9), pivot: (12, 12),
                 [.trim: drawIn(0.45), .rotation: T(0, w(0.45), o(-7, 0.05), e(7, 0.06), e(-4, 0.06), sp(0, 0.2))]),
            part("电光", [dot(12, 12, 1.4)], .fill, pivot: (12, 12), rest: 0, [.opacity: flash(0.45, hold: 0.1), .scale: T(1, w(0.45), o(5, 0.25), l(1, 0.01))]),
        ], summary: "闪电轮廓逐笔画出，再左右抖三下放电，中心一圈电光散开"),
        PartIcon(symbol: "book.fill", parts: [
            part("左页", [.move(11.4, 6.2), .curve(8.6, 4.6, 5.4, 4.6, 3, 5.6), .line(3, 18.8), .curve(5.4, 17.8, 8.6, 17.8, 11.4, 19.4), .close],
                 .fill, pivot: (11.6, 12), [.sx: T(0.08, sp(1, 0.42))]),
            part("右页", [.move(12.6, 6.2), .curve(15.4, 4.6, 18.6, 4.6, 21, 5.6), .line(21, 18.8), .curve(18.6, 17.8, 15.4, 17.8, 12.6, 19.4), .close],
                 .fill, alpha: 0.85, pivot: (12.4, 12), [.sx: T(0.08, w(0.14), sp(1, 0.42))]),
            part("书脊", seg(12, 6, 12, 20.2), thin, alpha: 0.6, [.trim: drawIn(0.2, delay: 0.3)]),
        ], summary: "书先合着，左页翻开、右页跟着翻开，最后书脊画出"),
        PartIcon(symbol: "book.pages", parts: [
            part("封面", [.rrect(x: 5, y: 3, w: 14, h: 18, r: 2.2)], line, pivot: (12, 21), [.trim: drawIn(0.4), .rotation: swing(0.42, 6)]),
            part("书页一", seg(8.5, 8, 15.5, 8), thin, pivot: (8.5, 8), [.sx: T(0.05, w(0.3), sp(1, 0.3))]),
            part("书页二", seg(8.5, 11.5, 15.5, 11.5), thin, pivot: (8.5, 11.5), [.sx: T(0.05, w(0.38), sp(1, 0.3))]),
            part("书页三", seg(8.5, 15, 13.5, 15), thin, pivot: (8.5, 15), [.sx: T(0.05, w(0.46), sp(1, 0.3))]),
        ], summary: "书的外框画出，三页一页接一页翻开，整本书向后一仰再晃回来"),
        PartIcon(symbol: "bubble.left.and.bubble.right.fill", parts: [
            part("左气泡", [.rrect(x: 2, y: 3.5, w: 12.5, h: 9, r: 3.6), .move(4.5, 12), .line(3.6, 15.4), .line(8, 12.2), .close], .fill, pivot: (4, 14),
                 [.y: T(-7, sp(0, 0.38), w(0.18), o(1.6, 0.1), sp(0, 0.28)),
                  .scale: T(1, w(0.34), o(0.92, 0.08), sp(1, 0.3))]),
            part("右气泡", [.rrect(x: 9.5, y: 10, w: 12.5, h: 9, r: 3.6), .move(19.5, 18.5), .line(20.4, 21.8), .line(16, 18.6), .close], .fill, alpha: 0.65,
                 pivot: (20, 20), [.y: enter(-9, 0.1), .scale: T(1, w(0.46), o(0.92, 0.06), sp(1, 0.26)), .rotation: swing(0.38, 8)]),
        ], summary: "左边气泡先从上方落进位置、落地弹一下，右边气泡随后落下并回一下头，像一来一回对话"),
        PartIcon(symbol: "bubble.left.and.bubble.right", parts: [
            part("左气泡", [.rrect(x: 2, y: 3.5, w: 12.5, h: 9, r: 3.6)], thin, pivot: (8, 12.5), [.trim: drawIn(0.35), .y: hop(0.5, 1.6)]),
            part("左尾巴", [.move(4.8, 12.5), .line(3.8, 15.6), .line(8, 12.5)], thin, pivot: (8, 12.5), [.opacity: show(after: 0.3), .y: hop(0.5, 1.6)]),
            part("右气泡", [.rrect(x: 9.5, y: 10, w: 12.5, h: 9, r: 3.6)], thin, pivot: (16, 19), [.trim: drawIn(0.35, delay: 0.18), .y: hop(0.58, 1.6)]),
            part("右尾巴", [.move(19.2, 19), .line(20.2, 22), .line(16, 19)], thin, pivot: (16, 19), [.opacity: show(after: 0.48), .y: hop(0.58, 1.6)]),
        ], summary: "两个气泡依次逐笔画出，再一前一后跳起、落地回弹，像聊得起劲"),
        PartIcon(symbol: "capsule.on.capsule.fill", parts: [
            part("上胶囊", [.rrect(x: 4, y: 3.5, w: 16, h: 7, r: 3.5)], .fill, pivot: (12, 10.5),
                 [.y: T(0, o(2.4, 0.1), o(-3.2, 0.14), sp(0, 0.36)), .scale: T(1, o(0.92, 0.1), w(0.14), sp(1, 0.3))]),
            part("下胶囊", [.rrect(x: 4, y: 13.5, w: 16, h: 7, r: 3.5)], .fill, alpha: 0.7, pivot: (12, 20.5),
                 [.scale: squash(0.08, 0.86), .opacity: T(0.7, w(0.24), l(1, 0.1), l(0.7, 0.2), l(1, 0.001))]),
        ], summary: "上面的胶囊压下去再猛地弹起分开，下面的胶囊被压扁回弹，最后合在一起"),
        PartIcon(symbol: "chart.bar", parts: [
            part("底线", seg(3, 20.6, 21, 20.6), thin, [.trim: drawIn(0.25)]),
            part("左柱", seg(6.5, 19.6, 6.5, 13), PartStyle.stroke(3), [.trim: T(0, w(0.12), o(1, 0.22)), .scale: T(1, w(0.34), o(1.08, 0.08), sp(1, 0.25))]),
            part("中柱", seg(12, 19.6, 12, 6.5), PartStyle.stroke(3), [.trim: T(0, w(0.2), o(1, 0.24))]),
            part("右柱", seg(17.5, 19.6, 17.5, 10), PartStyle.stroke(3), [.trim: T(0, w(0.28), o(1, 0.22)), .opacity: T(1, w(0.6), l(0.4, 0.06), l(1, 0.1))]),
        ], summary: "底线画出，三根柱子从左到右依次从底部长高，左柱冲过头回落，右柱最后闪一下"),
        PartIcon(symbol: "checklist", parts: [
            part("勾一", [.move(3, 6.4), .line(4.6, 8), .line(7.4, 4.8)], line, [.trim: drawIn(0.16, delay: 0.05)]),
            part("勾二", [.move(3, 12.4), .line(4.6, 14), .line(7.4, 10.8)], line, [.trim: drawIn(0.16, delay: 0.22)]),
            part("勾三", [.move(3, 18.4), .line(4.6, 20), .line(7.4, 16.8)], line, [.trim: drawIn(0.16, delay: 0.39)]),
            part("行一", seg(10.5, 6.4, 21, 6.4), line, [.trim: drawIn(0.16, delay: 0.12)]),
            part("行二", seg(10.5, 12.4, 21, 12.4), line, [.trim: drawIn(0.16, delay: 0.29)]),
            part("行三", seg(10.5, 18.4, 18, 18.4), line, [.trim: drawIn(0.16, delay: 0.46), .x: nudge(1.6, 0.62)]),
        ], summary: "清单一行一行打勾、写字，最后一行写完向右轻推一下，像「搞定」"),
        PartIcon(symbol: "checkmark.circle.fill", parts: [
            part("圆圈", [.circle(cx: 12, cy: 12, r: 8.8)], line, pivot: (12, 12), [.trim: drawIn(0.4), .scale: squash(0.62, 0.9)]),
            part("对勾", [.move(7.8, 12.4), .line(10.8, 15.4), .line(16.4, 8.8)], bold, pivot: (12, 12),
                 [.trim: drawIn(0.22, delay: 0.32), .scale: T(1, w(0.56), o(0.7, 0.08), sp(1, 0.3))]),
        ], summary: "圆圈画一圈，对勾一笔打上，然后整枚缩成一点再「啵」地弹大"),
        PartIcon(symbol: "checkmark.seal", parts: [
            part("花边", seal(12, 12, 8.2, 0.9), PartStyle.stroke(1.7), [.trim: drawIn(0.45), .rotation: T(40, sp(0, 0.6))]),
            part("对勾", [.move(8.3, 12.3), .line(11, 15), .line(16, 9.4)], line, pivot: (12, 12),
                 [.trim: drawIn(0.2, delay: 0.38), .rotation: T(0, w(0.58), o(-12, 0.08), sp(0, 0.3))]),
        ], summary: "徽章花边反着转一圈画出，对勾打上后像盖章一样一歪再回正"),
        // 1.3 Beta (38): counter-clockwise ring arrow (no SVG export of this symbol): ring centre (12.4, 12), r 8.6,
        // gap 150°–200° on the left; the head follows the SF arrow.clockwise rule (axis 16° off the tangent,
        // 45° wings) at the 200° end. The head rides the arc end while it draws, then the hands run backwards.
        PartIcon(symbol: "clock.arrow.circlepath", parts: [
            part("环形箭头", [.arc(cx: 12.4, cy: 12, r: 8.6, from: 510, to: 200)],
                 thin, pivot: (12.4, 12), [.trim: T(0.06, e(1, 0.45)), .rotation: T(0, w(0.45), o(-12, 0.1), sp(0, 0.32))]),
            part("箭头尖", SFArrows.historyHead, thin, pivot: (12.4, 12),
                 [.rotation: T(291.4, e(0, 0.45), o(-12, 0.1), sp(0, 0.32))]),
            part("时针", seg(12.4, 12, 12.4, 7.6), line, pivot: (12.4, 12), [.rotation: T(0, w(0.2), e(-360, 0.55), l(0, 0.001))]),
            part("分针", seg(12.4, 12, 15.4, 14), line, pivot: (12.4, 12), [.rotation: T(0, w(0.2), e(-720, 0.55), l(0, 0.001))]),
            part("轴心", [dot(12.4, 12, 1.1)], .fill, pivot: (12.4, 12), [.scale: T(1, w(0.72), o(1.6, 0.08), sp(1, 0.22))]),
        ], summary: "环形箭头顶着弧线末端逆时针画出一圈，表针倒着转一圈，轴心最后一弹，像回到过去"),
    ]

    private static let extraB: [PartIcon] = [
        // 1.3 Beta (38): SF dock.arrow.down.rectangle skeleton — frame rrect, shaft x 12 (7.44 → 12.88), 45° wings
        // to (8.93 | 15.07, 10.03), filled dock (5.35…18.68 × 14.57…17.36).
        PartIcon(symbol: "dock.arrow.down.rectangle", parts: [
            part("外框", [.rrect(x: 2.28, y: 4.59, w: 19.45, h: 14.83, r: 2.05)], thin, [.trim: drawIn(0.4)]),
            part("向下箭头", [.move(12, 7.44), .line(12, 12.88), .move(8.93, 10.03), .line(12, 12.88), .line(15.07, 10.03)], line,
                 [.y: T(0, w(0.2), o(-1.6, 0.1), e(1.2, 0.12), sp(0, 0.3)), .opacity: show(after: 0.15)]),
            part("底栏", [.rrect(x: 5.35, y: 14.57, w: 13.33, h: 2.79, r: 1)], .fill, pivot: (12, 17.36), [.sx: T(1, w(0.42), o(0.6, 0.08), sp(1, 0.3))]),
        ], summary: "外框画出，箭头先往上一提再猛地压下去，底栏被压得一收再弹开"),
        PartIcon(symbol: "forward.end.fill", parts: [
            part("三角", poly([(4, 5.6), (15, 12), (4, 18.4)]), .fill, [.x: T(-6, sp(0, 0.4)), .opacity: T(0, l(1, 0.08))]),
            part("竖线", [.rrect(x: 16.6, y: 5.6, w: 3.2, h: 12.8, r: 1.2)], .fill, pivot: (18.2, 12), [.x: nudge(2, 0.3), .scale: squash(0.3, 0.9)]),
        ], summary: "三角从左边冲过来撞上竖线，竖线被撞得往右一退再弹回"),
        PartIcon(symbol: "forward.fill", parts: [
            part("左三角", poly([(2.5, 6.4), (11.5, 12), (2.5, 17.6)]), .fill, [.x: T(0, o(-2, 0.1), o(3.5, 0.14), sp(0, 0.34)), .opacity: T(0, l(1, 0.08))]),
            part("右三角", poly([(11.5, 6.4), (20.5, 12), (11.5, 17.6)]), .fill, [.x: T(0, w(0.1), o(-2, 0.1), o(3.5, 0.14), sp(0, 0.34)), .opacity: show(after: 0.08)]),
        ], summary: "两个三角先后后撤再向前冲，一前一后回到原位"),
        // 1.4.3 (53): Apple SF gauge.with.needle — 完整圆环 + 水滴指针，不再塞圆点刻度；整只图标绕圆心转动时长出指针摆动。
        PartIcon(symbol: "gauge.with.needle", parts: [
            part("表盘", [.circle(cx: 12, cy: 12, r: 8.82)], thin,
                 [.y: enter(-6), .rotation: T(0, w(0.4), o(-12, 0.08), sp(0, 0.28))]),
            part("指针", [
                .move(12, 13.44), .quad(11.6, 13.44, 11.28, 13.24), .quad(10.96, 13.04, 10.74, 12.71),
                .line(7.54, 8.01), .quad(7.39, 7.79, 7.45, 7.61), .quad(7.51, 7.42, 7.7, 7.36),
                .quad(7.89, 7.29, 8.1, 7.44), .line(12.82, 10.82), .quad(13.11, 11.02, 13.28, 11.32),
                .quad(13.44, 11.63, 13.44, 12), .quad(13.44, 12.39, 13.25, 12.72), .quad(13.06, 13.05, 12.73, 13.24),
                .quad(12.4, 13.44, 12, 13.44), .close
            ], .fill, pivot: (12, 12),
                 [.y: T(-8, w(0.06), sp(0, 0.34)), .scale: T(1, w(0.42), o(0.86, 0.08), sp(1, 0.24)),
                  .rotation: T(0, w(0.2), o(-28, 0.06), e(384, 0.46), sp(360, 0.2), l(0, 0.001))]),
        ], summary: "表盘从上方落进位置并轻轻转会正，指针随后落下，蓄力后顺时针转满一整圈、回弹到位"),
        // 1.4.3 (53): 按压回弹 — Apple SF hand.point.up.left.fill 原形（一整只指向手），不再用棒状手指加方块手掌。
        PartIcon(symbol: "hand.point.up.left.fill", parts: [
            part("手掌", [
                .move(15.97, 21.04), .quad(14.44, 21.6, 12.9, 21.5), .quad(11.35, 21.41, 9.87, 20.57),
                .quad(8.39, 19.73, 7.06, 18.05), .line(3.7, 13.82), .quad(3.62, 13.71, 3.54, 13.58),
                .quad(3.46, 13.46, 3.4, 13.29), .quad(3.25, 12.87, 3.43, 12.47), .quad(3.6, 12.06, 4.12, 11.87),
                .quad(4.43, 11.76, 4.74, 11.84), .quad(5.05, 11.91, 5.35, 12.24), .line(8.02, 15.08),
                .quad(8.17, 15.24, 8.3, 15.29), .quad(8.43, 15.33, 8.54, 15.28), .quad(8.67, 15.24, 8.74, 15.1),
                .quad(8.81, 14.96, 8.74, 14.77), .line(4.88, 4.17), .quad(4.68, 3.62, 4.87, 3.18),
                .quad(5.06, 2.75, 5.55, 2.57), .quad(6.01, 2.4, 6.44, 2.61), .quad(6.87, 2.82, 7.07, 3.37),
                .line(9.74, 10.72), .quad(9.84, 10.99, 10.01, 11.08), .quad(10.17, 11.17, 10.35, 11.1),
                .quad(10.51, 11.05, 10.58, 10.87), .quad(10.65, 10.69, 10.56, 10.43), .line(9.73, 8.16),
                .quad(9.64, 7.92, 9.74, 7.73), .quad(9.84, 7.55, 10.12, 7.45), .quad(10.76, 7.22, 11.35, 7.47),
                .quad(11.94, 7.72, 12.25, 8.58), .line(12.65, 9.66), .quad(12.75, 9.93, 12.92, 10.02),
                .quad(13.09, 10.11, 13.26, 10.05), .quad(13.42, 9.98, 13.49, 9.81), .quad(13.56, 9.64, 13.46, 9.37),
                .line(13.03, 8.19), .quad(12.85, 7.69, 13.43, 7.49), .quad(14.08, 7.24, 14.69, 7.54),
                .quad(15.29, 7.84, 15.57, 8.61), .line(15.78, 9.19), .quad(15.88, 9.46, 16.05, 9.55),
                .quad(16.22, 9.64, 16.39, 9.58), .quad(16.55, 9.51, 16.62, 9.34), .quad(16.69, 9.17, 16.59, 8.9),
                .line(16.27, 8.02), .quad(16.16, 7.71, 16.49, 7.59), .quad(16.96, 7.42, 17.48, 7.61),
                .quad(18.01, 7.79, 18.48, 8.32), .quad(18.95, 8.85, 19.27, 9.71), .line(19.92, 11.51),
                .quad(20.75, 13.8, 20.58, 15.68), .quad(20.4, 17.55, 19.24, 18.91),
                .quad(18.08, 20.27, 15.97, 21.04), .close
            ], .fill, pivot: (12, 20), [.x: T(0, o(1.2, 0.12), o(-1.8, 0.1), sp(0, 0.32)), .y: T(0, o(1.2, 0.12), o(-1.8, 0.1), sp(0, 0.32)),
                    .scale: T(1, w(0.24), o(0.9, 0.1), sp(1, 0.3))]),
            part("波纹", arcPath(5.4, 4.0, 2.0, 0, 360), thin, pivot: (5.4, 4.0), rest: 0,
                 [.opacity: flash(0.32), .scale: T(0.4, w(0.32), o(1.55, 0.28), l(1, 0.001))]),
        ], summary: "手掌先往回收，再朝左上用力一戳压一下，指尖冒出波纹，随后弹回原位"),
        // 1.2 (36, user 15:25 / 15:28): the 免责声明 hand traced from SF Symbols hand.raised(.fill) — the static end frame
        // matches the system glyph (thumb on the right, four slim round-tipped fingers, palm tapering into a round bottom).
        // Parts: palm (pivots on the wrist), thumb and fingers (each pivots on its own base; x/y keys keep them attached
        // while the palm waves). Motion like Telegram's waving hand: springy rise, thumb then index → pinky pop out with a
        // bounce, a small anticipation dip, a big swing / smaller swing / small swing with damping (fingers flex and fan
        // with each swing), a tiny landing squash. Generated by b36/sf_hand.py + sf_emit.py (preview disclaimer-A-sf.png).
        PartIcon(symbol: "hand.raised.fill", parts: [
            part("手掌", [.move(5.14, 15.19), .line(5.14, 13.4), .quad(5.14, 12.45, 6.04, 12.36),
                 .quad(6.61, 12.29, 6.94, 12.22), .quad(7.12, 12.09, 7.33, 11.97), .quad(7.53, 11.85, 7.76, 11.74),
                 .quad(8.67, 11.34, 9.56, 11.16), .quad(9.78, 11.12, 10.01, 11.09), .quad(10.24, 11.06, 10.46, 11.04),
                 .quad(11.37, 10.97, 12.26, 11.15), .quad(12.48, 11.19, 12.69, 11.25), .quad(12.89, 11.31, 13.07, 11.38),
                 .quad(14.19, 11.63, 14.87, 12.26), .line(14.87, 13.98), .quad(14.87, 14.25, 14.98, 14.35),
                 .quad(15.08, 14.46, 15.23, 14.46), .quad(15.35, 14.46, 15.47, 14.37), .quad(15.59, 14.28, 15.69, 14.04),
                 .line(16, 13.36), .quad(17.18, 12.96, 17.64, 15.33), .quad(17.44, 15.9, 17.24, 16.43),
                 .quad(17.03, 16.97, 16.8, 17.46), .quad(16.24, 18.76, 15.43, 19.61), .quad(14.63, 20.47, 13.55, 20.88),
                 .quad(12.47, 21.3, 11.08, 21.3), .quad(9.8, 21.3, 8.72, 20.89), .quad(7.63, 20.49, 6.83, 19.71),
                 .quad(6.02, 18.92, 5.58, 17.79), .quad(5.14, 16.66, 5.14, 15.19), .close], .fill, pivot: (11.08, 21.3),
                 [.y: T(4, sp(0, 0.34), w(0.16), e(0.5, 0.08), o(-0.2, 0.13), o(0, 0.15), e(0, 0.13), e(0.3, 0.12), sp(0, 0.22)),
                  .rotation: T(0, w(0.5), e(3, 0.08), o(-11, 0.13), o(7.5, 0.15), e(-4, 0.13), e(1.5, 0.12), sp(0, 0.22)),
                  .opacity: T(0, l(1, 0.06))]),
            part("拇指", [.move(15.69, 14.04), .line(16.88, 11.43), .quad(17.14, 10.87, 17.41, 10.62),
                 .quad(17.67, 10.38, 18.05, 10.38), .quad(18.4, 10.38, 18.63, 10.59), .quad(18.86, 10.79, 18.86, 11.14),
                 .quad(18.86, 11.32, 18.79, 11.61), .quad(18.71, 11.9, 18.61, 12.24), .quad(18.5, 12.58, 18.4, 12.89),
                 .quad(18.21, 13.54, 18.03, 14.15), .quad(17.84, 14.75, 17.64, 15.33), .quad(17.44, 15.9, 17.24, 16.43),
                 .line(16.22, 15.81), .line(15.49, 14.61), .close], .fill, pivot: (16.54, 14.99),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.8, 0.08), o(-1.05, 0.13), o(0.8, 0.15), e(-0.36, 0.13), e(0.45, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.32, 0.08), o(-1.35, 0.13), o(0.74, 0.15), e(-0.46, 0.13), e(0.16, 0.12), sp(0, 0.22)),
                  .rotation: T(-35, w(0.08), sp(0, 0.28), w(0.14), e(2.55, 0.08), o(-9.35, 0.13), o(6.38, 0.15), e(-3.4, 0.13), e(1.27, 0.12), sp(0, 0.22)),
                  .scale: T(0.6, w(0.08), sp(1, 0.28)), .opacity: T(0, w(0.08), l(1, 0.06))]),
            part("食指", [.rrect(x: 13.07, y: 4.05, w: 1.8, h: 9.48, r: 0.9)], .fill, pivot: (13.97, 11.59),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.67, 0.08), o(-0.46, 0.13), o(0.51, 0.15), e(-0.16, 0.13), e(0.38, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.5, 0.08), o(-1.92, 0.13), o(1.22, 0.15), e(-0.69, 0.13), e(0.25, 0.12), sp(0, 0.22)),
                  .rotation: T(-8, w(0.14), sp(0, 0.24), w(0.12), e(2.79, 0.08), o(-7.82, 0.13), o(6.97, 0.15), e(-2.84, 0.13), e(1.39, 0.12), sp(0, 0.22)),
                  .scale: T(0.38, w(0.14), sp(1, 0.24))]),
            part("中指", [.rrect(x: 10.46, y: 2.7, w: 1.8, h: 10.83, r: 0.9)], .fill, pivot: (11.36, 11.05),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.54, 0.08), o(0.05, 0.13), o(0.18, 0.15), e(0.02, 0.13), e(0.31, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.54, 0.08), o(-1.95, 0.13), o(1.33, 0.15), e(-0.71, 0.13), e(0.27, 0.12), sp(0, 0.22)),
                  .rotation: T(-2, w(0.18), sp(0, 0.24), w(0.08), e(2.45, 0.08), o(-8.18, 0.13), o(6.12, 0.15), e(-2.97, 0.13), e(1.22, 0.12), sp(0, 0.22)),
                  .scale: T(0.38, w(0.18), sp(1, 0.24))]),
            part("无名指", [.rrect(x: 7.76, y: 3.51, w: 1.8, h: 10.34, r: 0.9)], .fill, pivot: (8.66, 11.44),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.4, 0.08), o(0.55, 0.13), o(-0.18, 0.15), e(0.21, 0.13), e(0.24, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.52, 0.08), o(-1.79, 0.13), o(1.31, 0.15), e(-0.68, 0.13), e(0.26, 0.12), sp(0, 0.22)),
                  .rotation: T(5, w(0.22), sp(0, 0.24), w(0.04), e(2.06, 0.08), o(-8.74, 0.13), o(5.14, 0.15), e(-3.18, 0.13), e(1.03, 0.12), sp(0, 0.22)),
                  .scale: T(0.38, w(0.22), sp(1, 0.24))]),
            part("小指", [.rrect(x: 5.14, y: 6.22, w: 1.8, h: 8.26, r: 0.9)], .fill, pivot: (6.04, 12.45),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.26, 0.08), o(1.01, 0.13), o(-0.53, 0.15), e(0.39, 0.13), e(0.17, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.47, 0.08), o(-1.52, 0.13), o(1.22, 0.15), e(-0.6, 0.13), e(0.23, 0.12), sp(0, 0.22)),
                  .rotation: T(10, w(0.26), sp(0, 0.24), w(0), e(1.69, 0.08), o(-9.2, 0.13), o(4.23, 0.15), e(-3.35, 0.13), e(0.85, 0.12), sp(0, 0.22)),
                  .scale: T(0.38, w(0.26), sp(1, 0.24))]),
        ], summary: "手掌带点回弹地从下方升起，拇指先张开，食指到小指一根接一根弹出；先往反方向轻轻一沉，再绕手腕大幅挥一下、小幅挥回、再轻摆一下，手指随摆动微微张合，最后轻轻落定"),
        PartIcon(symbol: "hand.raised", parts: [
            part("手掌", [.move(5.55, 12.56), .line(5.55, 13.12), .line(5.55, 13.68), .line(5.55, 14.24),
                 .line(5.55, 14.8), .line(5.55, 15.31), .line(5.58, 15.84), .line(5.64, 16.4), .line(5.74, 16.93),
                 .line(5.9, 17.53), .line(6.1, 18.05), .line(6.34, 18.52), .line(6.65, 19.01), .line(7.04, 19.48),
                 .line(7.48, 19.89), .line(7.92, 20.21), .line(8.4, 20.48), .line(8.92, 20.71), .line(9.42, 20.86),
                 .line(10.01, 20.99), .line(10.56, 21.05), .line(11.09, 21.07), .line(11.62, 21.05), .line(12.13, 20.99),
                 .line(12.66, 20.89), .line(13.17, 20.74), .line(13.7, 20.53), .line(14.15, 20.29), .line(14.59, 20),
                 .line(15, 19.67), .line(15.38, 19.29), .line(15.73, 18.87), .line(16.04, 18.43), .line(16.34, 17.91),
                 .line(16.57, 17.45), .line(16.79, 16.94), .line(16.85, 16.78)], PartStyle.stroke(1), pivot: (11.08, 21.3),
                 [.y: T(4, sp(0, 0.34), w(0.16), e(0.5, 0.08), o(-0.2, 0.13), o(0, 0.15), e(0, 0.13), e(0.3, 0.12), sp(0, 0.22)),
                  .rotation: T(0, w(0.5), e(3, 0.08), o(-11, 0.13), o(7.5, 0.15), e(-4, 0.13), e(1.5, 0.12), sp(0, 0.22)),
                  .opacity: T(0, l(1, 0.06))]),
            part("拇指", [.move(16.88, 16.7), .line(17.07, 16.17), .line(17.25, 15.64), .line(17.44, 15.11),
                 .line(17.63, 14.59), .line(17.82, 14.06), .line(18.01, 13.53), .line(18.19, 13), .line(18.38, 12.47),
                 .line(18.56, 11.94), .line(18.61, 11.39), .line(18.42, 10.91), .line(18.03, 10.58), .line(17.49, 10.48),
                 .line(16.96, 10.66), .line(16.61, 11.05), .line(16.39, 11.54), .line(16.17, 12.05)], PartStyle.stroke(1), pivot: (16.54, 14.99),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.8, 0.08), o(-1.05, 0.13), o(0.8, 0.15), e(-0.36, 0.13), e(0.45, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.32, 0.08), o(-1.35, 0.13), o(0.74, 0.15), e(-0.46, 0.13), e(0.16, 0.12), sp(0, 0.22)),
                  .rotation: T(-35, w(0.08), sp(0, 0.28), w(0.14), e(2.55, 0.08), o(-9.35, 0.13), o(6.38, 0.15), e(-3.4, 0.13), e(1.27, 0.12), sp(0, 0.22)),
                  .scale: T(0.6, w(0.08), sp(1, 0.28)), .opacity: T(0, w(0.08), l(1, 0.06))]),
            part("食指", [.move(12.49, 11.73), .line(12.49, 5.47), .arc(cx: 13.66, cy: 5.47, r: 1.16, from: 180, to: 360),
                 .line(14.82, 13.85), .quad(14.82, 14.23, 15.07, 14.23), .quad(15.27, 14.23, 15.4, 13.94),
                 .line(16.17, 12.05)], PartStyle.stroke(1), pivot: (13.97, 11.59),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.67, 0.08), o(-0.46, 0.13), o(0.51, 0.15), e(-0.16, 0.13), e(0.38, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.5, 0.08), o(-1.92, 0.13), o(1.22, 0.15), e(-0.69, 0.13), e(0.25, 0.12), sp(0, 0.22)),
                  .rotation: T(-8, w(0.14), sp(0, 0.24), w(0.12), e(2.79, 0.08), o(-7.82, 0.13), o(6.97, 0.15), e(-2.84, 0.13), e(1.39, 0.12), sp(0, 0.22)),
                  .scale: T(0.38, w(0.14), sp(1, 0.24))]),
            part("中指", [.move(10.18, 11.73), .line(10.18, 4.38), .arc(cx: 11.34, cy: 4.38, r: 1.16, from: 180, to: 360),
                 .line(12.49, 11.73)], PartStyle.stroke(1), pivot: (11.36, 11.05),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.54, 0.08), o(0.05, 0.13), o(0.18, 0.15), e(0.02, 0.13), e(0.31, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.54, 0.08), o(-1.95, 0.13), o(1.33, 0.15), e(-0.71, 0.13), e(0.27, 0.12), sp(0, 0.22)),
                  .rotation: T(-2, w(0.18), sp(0, 0.24), w(0.08), e(2.45, 0.08), o(-8.18, 0.13), o(6.12, 0.15), e(-2.97, 0.13), e(1.22, 0.12), sp(0, 0.22)),
                  .scale: T(0.38, w(0.18), sp(1, 0.24))]),
            part("无名指", [.move(7.87, 12.18), .line(7.87, 5.45), .arc(cx: 9.03, cy: 5.45, r: 1.15, from: 180, to: 360),
                 .line(10.18, 11.73)], PartStyle.stroke(1), pivot: (8.66, 11.44),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.4, 0.08), o(0.55, 0.13), o(-0.18, 0.15), e(0.21, 0.13), e(0.24, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.52, 0.08), o(-1.79, 0.13), o(1.31, 0.15), e(-0.68, 0.13), e(0.26, 0.12), sp(0, 0.22)),
                  .rotation: T(5, w(0.22), sp(0, 0.24), w(0.04), e(2.06, 0.08), o(-8.74, 0.13), o(5.14, 0.15), e(-3.18, 0.13), e(1.03, 0.12), sp(0, 0.22)),
                  .scale: T(0.38, w(0.22), sp(1, 0.24))]),
            part("小指", [.move(5.55, 12.58), .line(5.55, 7.69), .arc(cx: 6.71, cy: 7.69, r: 1.16, from: 180, to: 360),
                 .line(7.87, 12.18)], PartStyle.stroke(1), pivot: (6.04, 12.45),
                 [.y: T(4, w(0.02), sp(0, 0.32), w(0.16), e(0.26, 0.08), o(1.01, 0.13), o(-0.53, 0.15), e(0.39, 0.13), e(0.17, 0.12), sp(0, 0.22)),
                  .x: T(0, w(0.5), e(0.47, 0.08), o(-1.52, 0.13), o(1.22, 0.15), e(-0.6, 0.13), e(0.23, 0.12), sp(0, 0.22)),
                  .rotation: T(10, w(0.26), sp(0, 0.24), w(0), e(1.69, 0.08), o(-9.2, 0.13), o(4.23, 0.15), e(-3.35, 0.13), e(0.85, 0.12), sp(0, 0.22)),
                  .scale: T(0.38, w(0.26), sp(1, 0.24))]),
        ], summary: "关于 uXueScript 的线框举手：轮廓从下方弹起，拇指和四指依次弹出，绕手腕挥两下半、手指随之张合，最后轻轻落定"),
        // 1.4.3 (53): 触感反馈 — Apple SF hand.tap.fill 原形（指向手 + 指尖点按圈），不再用棒状手指加方块手掌。
        PartIcon(symbol: "hand.tap.fill", parts: [
            part("手指", [
                .move(16.31, 21.13), .quad(15, 21.6, 13.69, 21.52), .quad(12.38, 21.44, 11.13, 20.72),
                .quad(9.87, 20.01, 8.74, 18.59), .line(5.9, 15.01), .quad(5.83, 14.91, 5.76, 14.8),
                .quad(5.69, 14.7, 5.64, 14.56), .quad(5.51, 14.2, 5.66, 13.86), .quad(5.82, 13.52, 6.25, 13.36),
                .quad(6.52, 13.26, 6.78, 13.33), .quad(7.04, 13.39, 7.29, 13.67), .line(9.56, 16.07),
                .quad(9.69, 16.21, 9.8, 16.25), .quad(9.91, 16.29, 10, 16.25), .quad(10.11, 16.21, 10.17, 16.09),
                .quad(10.23, 15.98, 10.17, 15.81), .line(6.89, 6.83), .quad(6.73, 6.36, 6.89, 5.99),
                .quad(7.05, 5.62, 7.47, 5.47), .quad(7.86, 5.33, 8.22, 5.51), .quad(8.58, 5.68, 8.75, 6.15),
                .line(11.02, 12.38), .quad(11.1, 12.61, 11.24, 12.68), .quad(11.38, 12.76, 11.54, 12.7),
                .quad(11.67, 12.66, 11.73, 12.51), .quad(11.79, 12.35, 11.71, 12.13), .line(11.01, 10.21),
                .quad(10.93, 10, 11.02, 9.85), .quad(11.1, 9.69, 11.34, 9.6), .quad(11.89, 9.41, 12.38, 9.62),
                .quad(12.88, 9.84, 13.14, 10.57), .line(13.48, 11.48), .quad(13.56, 11.71, 13.71, 11.79),
                .quad(13.85, 11.87, 14, 11.81), .quad(14.13, 11.76, 14.19, 11.61), .quad(14.25, 11.46, 14.17, 11.23),
                .line(13.8, 10.24), .quad(13.65, 9.81, 14.14, 9.64), .quad(14.7, 9.43, 15.21, 9.69),
                .quad(15.72, 9.94, 15.96, 10.59), .line(16.14, 11.08), .quad(16.22, 11.31, 16.36, 11.38),
                .quad(16.51, 11.46, 16.65, 11.41), .quad(16.79, 11.36, 16.85, 11.21),
                .quad(16.9, 11.06, 16.82, 10.83), .line(16.55, 10.09), .quad(16.46, 9.83, 16.73, 9.73),
                .quad(17.13, 9.58, 17.58, 9.74), .quad(18.03, 9.9, 18.42, 10.35), .quad(18.82, 10.79, 19.09, 11.52),
                .line(19.65, 13.05), .quad(20.36, 14.99, 20.2, 16.58), .quad(20.05, 18.17, 19.07, 19.32),
                .quad(18.09, 20.47, 16.31, 21.13), .close
            ], .fill, pivot: (12, 21), [.y: T(0, w(0.04), o(-1.8, 0.12), o(1.0, 0.1), sp(0, 0.32)),
                    .scale: T(1, w(0.16), o(0.94, 0.1), sp(1, 0.32))]),
            part("点按圈", [
                .move(7.88, 2.39), .quad(8.76, 2.39, 9.52, 2.72), .quad(10.29, 3.05, 10.87, 3.63),
                .quad(11.45, 4.21, 11.78, 4.98), .quad(12.11, 5.75, 12.11, 6.63), .quad(12.11, 6.7, 12.11, 6.76),
                .quad(12.11, 6.81, 12.11, 6.85), .quad(12.09, 7.06, 11.94, 7.18), .quad(11.78, 7.3, 11.59, 7.3),
                .quad(11.41, 7.3, 11.26, 7.18), .quad(11.11, 7.06, 11.1, 6.81), .quad(11.1, 6.74, 11.1, 6.71),
                .quad(11.1, 6.67, 11.1, 6.63), .quad(11.1, 5.73, 10.67, 5), .quad(10.24, 4.27, 9.5, 3.84),
                .quad(8.77, 3.4, 7.88, 3.4), .quad(6.98, 3.4, 6.25, 3.84), .quad(5.52, 4.27, 5.08, 5),
                .quad(4.65, 5.73, 4.65, 6.63), .quad(4.65, 7.22, 4.84, 7.75), .quad(5.04, 8.28, 5.4, 8.7),
                .quad(5.55, 8.89, 5.53, 9.08), .quad(5.5, 9.27, 5.35, 9.39), .quad(5.2, 9.52, 5.02, 9.52),
                .quad(4.9, 9.52, 4.79, 9.47), .quad(4.67, 9.42, 4.58, 9.3), .quad(4.13, 8.74, 3.88, 8.06),
                .quad(3.64, 7.38, 3.64, 6.63), .quad(3.64, 5.75, 3.97, 4.98), .quad(4.3, 4.21, 4.88, 3.63),
                .quad(5.46, 3.05, 6.23, 2.72), .quad(7, 2.39, 7.88, 2.39), .close
            ], .fill, pivot: (8.0, 6.0), [.opacity: T(0, w(0.18), l(1, 0.06)),
                    .scale: T(0.5, w(0.18), bo(1.08, 0.24), sp(1, 0.2))]),
        ], summary: "手指先抬起蓄力，再朝左上用力点下去，指尖的点按圈跟着弹开稳住"),
        // 1.3 Beta (43): exact iOS 「隐私与安全性」 hand geometry (SF Symbols hand.raised.fill: palm, right thumb,
        // four tight round-tipped fingers) as ONE fill part — no split capsules, no traced screenshot corners.
        // It waves around the wrist at the same PartIcon pace as every settings row; arcs flash on the swing side.
        PartIcon(symbol: "hand.wave.fill", parts: [
            part("手掌", [.move(5.14, 15.19), .line(5.14, 13.4), .quad(5.14, 12.45, 6.04, 12.36),
                 .quad(6.61, 12.29, 6.94, 12.22), .quad(7.12, 12.09, 7.33, 11.97), .quad(7.53, 11.85, 7.76, 11.74),
                 .quad(8.67, 11.34, 9.56, 11.16), .quad(9.78, 11.12, 10.01, 11.09), .quad(10.24, 11.06, 10.46, 11.04),
                 .quad(11.37, 10.97, 12.26, 11.15), .quad(12.48, 11.19, 12.69, 11.25), .quad(12.89, 11.31, 13.07, 11.38),
                 .quad(14.19, 11.63, 14.87, 12.26), .line(14.87, 13.98), .quad(14.87, 14.25, 14.98, 14.35),
                 .quad(15.08, 14.46, 15.23, 14.46), .quad(15.35, 14.46, 15.47, 14.37), .quad(15.59, 14.28, 15.69, 14.04),
                 .line(16, 13.36), .quad(17.18, 12.96, 17.64, 15.33), .quad(17.44, 15.9, 17.24, 16.43),
                 .quad(17.03, 16.97, 16.8, 17.46), .quad(16.24, 18.76, 15.43, 19.61), .quad(14.63, 20.47, 13.55, 20.88),
                 .quad(12.47, 21.3, 11.08, 21.3), .quad(9.8, 21.3, 8.72, 20.89), .quad(7.63, 20.49, 6.83, 19.71),
                 .quad(6.02, 18.92, 5.58, 17.79), .quad(5.14, 16.66, 5.14, 15.19), .close,
                 .move(15.69, 14.04), .line(16.88, 11.43), .quad(17.14, 10.87, 17.41, 10.62),
                 .quad(17.67, 10.38, 18.05, 10.38), .quad(18.4, 10.38, 18.63, 10.59), .quad(18.86, 10.79, 18.86, 11.14),
                 .quad(18.86, 11.32, 18.79, 11.61), .quad(18.71, 11.9, 18.61, 12.24), .quad(18.5, 12.58, 18.4, 12.89),
                 .quad(18.21, 13.54, 18.03, 14.15), .quad(17.84, 14.75, 17.64, 15.33), .quad(17.44, 15.9, 17.24, 16.43),
                 .line(16.22, 15.81), .line(15.49, 14.61), .close,
                 .rrect(x: 13.07, y: 4.05, w: 1.8, h: 9.48, r: 0.9),
                 .rrect(x: 10.46, y: 2.7, w: 1.8, h: 10.83, r: 0.9),
                 .rrect(x: 7.76, y: 3.51, w: 1.8, h: 10.34, r: 0.9),
                 .rrect(x: 5.14, y: 6.22, w: 1.8, h: 8.26, r: 0.9)], .fill, pivot: (11.08, 21.3),
                 [.rotation: T(0, o(18, 0.12), e(-16, 0.14), e(18, 0.14), e(-16, 0.14), sp(0, 0.24)),
                  .scale: T(0.88, sp(1, 0.32))]),
            part("右动线近", [.move(21.1, 7.4), .curve(21.8, 8.0, 22.15, 8.85, 22.15, 9.9)], PartStyle.stroke(1.4),
                 alpha: 0.95, pivot: (11.08, 21.3), rest: 0,
                 [.opacity: T(0, w(0.06), l(1, 0.05), w(0.07), l(0, 0.12), w(0.04), l(1, 0.05), w(0.08), l(0, 0.13))]),
            part("右动线远", [.move(22.25, 6.2), .curve(22.85, 6.85, 23.15, 7.75, 23.15, 8.95)], PartStyle.stroke(1.15),
                 alpha: 0.65, pivot: (11.08, 21.3), rest: 0,
                 [.opacity: T(0, w(0.08), l(1, 0.05), w(0.07), l(0, 0.12), w(0.04), l(1, 0.05), w(0.08), l(0, 0.13))]),
            part("左动线近", [.move(3.0, 7.4), .curve(2.3, 8.0, 1.95, 8.85, 1.95, 9.9)], PartStyle.stroke(1.4),
                 alpha: 0.95, pivot: (11.08, 21.3), rest: 0,
                 [.opacity: T(0, w(0.2), l(1, 0.05), w(0.06), l(0, 0.11), w(0.07), l(1, 0.05), w(0.07), l(0, 0.14))]),
            part("左动线远", [.move(1.75, 6.2), .curve(1.15, 6.85, 0.85, 7.75, 0.85, 8.95)], PartStyle.stroke(1.15),
                 alpha: 0.65, pivot: (11.08, 21.3), rest: 0,
                 [.opacity: T(0, w(0.22), l(1, 0.05), w(0.06), l(0, 0.11), w(0.07), l(1, 0.05), w(0.07), l(0, 0.14))]),
        ], summary: "和 iOS 隐私手势同款的长手指手掌绕手腕左右各摇两下，摆向哪边就闪哪边的两道圆头弧线，最后回弹稳住"),
        PartIcon(symbol: "hare.fill", parts: [
            part("身体", [.move(4.5, 17), .curve(4.5, 12, 13, 10.8, 16, 13), .curve(18.4, 15, 16.6, 19, 11, 19), .curve(7.6, 19, 4.5, 19, 4.5, 17), .close],
                 .fill, pivot: (11, 19), [.y: T(0, o(-3, 0.14), sp(0, 0.24), w(0.04), o(-2, 0.12), sp(0, 0.26)), .rotation: T(0, o(-8, 0.14), sp(0, 0.24), w(0.04), o(-6, 0.12), sp(0, 0.26))]),
            part("头", [dot(17.4, 11.6, 2.8)], .fill, pivot: (17.4, 11.6), [.y: T(0, w(0.03), o(-3, 0.14), sp(0, 0.24), w(0.04), o(-2, 0.12), sp(0, 0.23))]),
            part("耳朵", seg(16.4, 9.6, 14.4, 3.6) + seg(18.6, 9.4, 19.6, 3.4), PartStyle.stroke(2), pivot: (17.4, 10),
                 [.y: T(0, w(0.03), o(-3, 0.14), sp(0, 0.24), w(0.04), o(-2, 0.12), sp(0, 0.23)), .rotation: T(0, w(0.06), o(-18, 0.12), sp(0, 0.3), w(0.08), o(-12, 0.1), sp(0, 0.2))]),
            part("尾巴", [dot(4.2, 15.6, 1.4)], .fill, pivot: (4.2, 15.6), [.scale: T(0, sp(1, 0.18), o(1.5, 0.08), sp(1, 0.2), w(0.12), o(1.4, 0.06), sp(1, 0.2))]),
        ], summary: "兔子向前蹦两下，耳朵随着跳动往后甩，尾巴一抖一抖"),
        // 1.4.3 (53): 使用旧版主页 — Apple SF house.fill 原形（墙体、屋顶、烟囱、门洞四个子路径），墙屋层次清楚。
        PartIcon(symbol: "house.fill", parts: [
            part("墙", [
                .move(4.73, 18.9), .line(4.73, 11.95), .line(11.48, 6.3), .quad(11.72, 6.09, 11.98, 6.09),
                .quad(12.25, 6.09, 12.5, 6.3), .line(19.25, 11.96), .line(19.25, 18.9),
                .quad(19.25, 19.73, 18.79, 20.18), .quad(18.32, 20.64, 17.49, 20.64), .line(6.5, 20.64),
                .quad(5.67, 20.64, 5.2, 20.18), .quad(4.73, 19.73, 4.73, 18.9), .close
            ], .fill, pivot: (12, 20.6), [.y: enter(-7, 0.02), .scale: squash(0.34, 0.9), .opacity: T(0, l(1, 0.08))]),
            part("屋顶", [
                .move(2.88, 11.94), .quad(2.59, 11.94, 2.43, 11.77), .quad(2.27, 11.59, 2.27, 11.38),
                .quad(2.27, 11.25, 2.33, 11.13), .quad(2.38, 11, 2.5, 10.9), .line(11.06, 3.72),
                .quad(11.5, 3.35, 11.99, 3.35), .quad(12.49, 3.35, 12.92, 3.72), .line(21.48, 10.9),
                .quad(21.61, 11, 21.66, 11.13), .quad(21.72, 11.25, 21.72, 11.38), .quad(21.72, 11.59, 21.55, 11.77),
                .quad(21.39, 11.94, 21.1, 11.94), .quad(20.96, 11.94, 20.84, 11.87),
                .quad(20.72, 11.8, 20.61, 11.71), .line(12.31, 4.75), .quad(12.16, 4.62, 11.99, 4.62),
                .quad(11.83, 4.62, 11.68, 4.75), .line(3.38, 11.71), .quad(3.27, 11.8, 3.15, 11.87),
                .quad(3.03, 11.94, 2.88, 11.94), .close
            ], .fill, pivot: (12, 3.4), [.y: T(-10, w(0.12), sp(0, 0.38)), .rotation: T(0, w(0.48), o(-5, 0.08), sp(0, 0.26)),
                    .opacity: show(after: 0.12)]),
            part("烟囱", [
                .move(17.49, 7.9), .line(17.49, 5.84), .quad(17.49, 5.6, 17.64, 5.45),
                .quad(17.79, 5.31, 18.03, 5.31), .line(18.85, 5.31), .quad(19.09, 5.31, 19.24, 5.45),
                .quad(19.38, 5.6, 19.38, 5.84), .line(19.38, 9.5), .close
            ], .fill, pivot: (18.7, 7.5), [.y: T(-11, w(0.12), sp(0, 0.38)), .opacity: show(after: 0.12)]),
            part("门洞", [
                .move(9.73, 19.5), .line(14.25, 19.5), .line(14.25, 14.52), .quad(14.25, 14.25, 14.09, 14.09),
                .quad(13.93, 13.92, 13.66, 13.92), .line(10.33, 13.92), .quad(10.06, 13.92, 9.9, 14.09),
                .quad(9.73, 14.25, 9.73, 14.52), .close
            ], .erase, pivot: (12, 19.5), [.opacity: T(0, w(0.42), l(1, 0.06)), .sx: T(0.05, w(0.42), bo(1.04, 0.22), sp(1, 0.2))]),
        ], summary: "房子从上方落下，屋顶和烟囱随后落到墙上，被压一下又弹一下，门洞最后张开"),
        // 1.3 (46): 「进入应用时显示欢迎页」的日出/晨光图标 — a round half sun over a rounded arch horizon,
        // five round-capped rays fanned left / top / right. No square walls (the old house.fill read as a cube).
        PartIcon(symbol: "sunrise.fill", parts: [
            part("太阳", [.move(6.7, 17.4), .arc(cx: 12, cy: 17.4, r: 5.3, from: 180, to: 360), .close], .fill,
                 pivot: (12, 17.4),
                 [.y: T(2.8, w(0.06), o(-3.2, 0.2), bo(0.45, 0.34), sp(0, 0.26)),
                  .scale: T(0.74, w(0.06), o(0.88, 0.12), bo(1.14, 0.3), sp(1, 0.26))]),
            part("地平线", [.move(3.2, 20.6), .quad(12, 18.4, 20.8, 20.6)], PartStyle.stroke(1.9), pivot: (12, 20.2),
                 [.trim: drawIn(0.3, delay: 0.03),
                  .sy: T(0.62, w(0.06), bo(1.08, 0.26), sp(1, 0.24)),
                  .sx: T(0.78, w(0.06), o(1.06, 0.18), bo(1, 0.28)),
                  .y: T(1.4, w(0.04), o(-1.0, 0.2), bo(0, 0.3))]),
            part("上光芒", seg(12, 10.5, 12, 8.2), PartStyle.stroke(1.55), pivot: (12, 17.4),
                 [.scale: T(0.25, w(0.1), bo(1.28, 0.26), sp(1, 0.26)),
                  .y: T(1.6, w(0.1), o(-1.2, 0.16), bo(0, 0.28)),
                  .opacity: T(0, w(0.08), l(1, 0.08))]),
            part("左光芒", seg(8.0, 11.5, 6.3, 9.9) + seg(5.5, 14.7, 3.7, 14.2), PartStyle.stroke(1.55), pivot: (12, 17.4),
                 [.scale: T(0.25, w(0.14), bo(1.22, 0.26), sp(1, 0.24)),
                  .rotation: T(0, w(0.14), o(-9, 0.16), bo(0, 0.3)),
                  .opacity: T(0, w(0.12), l(1, 0.08))]),
            part("右光芒", seg(16.0, 11.5, 17.7, 9.9) + seg(18.5, 14.7, 20.3, 14.2), PartStyle.stroke(1.55), pivot: (12, 17.4),
                 [.scale: T(0.25, w(0.2), bo(1.22, 0.26), sp(1, 0.24)),
                  .rotation: T(0, w(0.2), o(9, 0.16), bo(0, 0.3)),
                  .opacity: T(0, w(0.18), l(1, 0.08))]),
        ], summary: "太阳从拱形地平线后弹起，五根圆头光芒由左到右错开向外展开、回弹稳住"),
        PartIcon(symbol: "info.square.fill", parts: [
            part("方框", [.rrect(x: 3.2, y: 3.2, w: 17.6, h: 17.6, r: 4)], line, pivot: (12, 20.8),
                 [.trim: drawIn(0.4), .rotation: T(0, w(0.58), o(-6, 0.08), sp(0, 0.3))]),
            part("竖笔", seg(12, 11, 12, 16.6), PartStyle.stroke(2.4), [.trim: drawIn(0.18, delay: 0.25)]),
            part("圆点", [dot(12, 7.6, 1.4)], .fill, pivot: (12, 7.6), [.y: T(-9, w(0.38), e(0, 0.14), o(-1.6, 0.08), sp(0, 0.2)), .opacity: show(after: 0.38)]),
        ], summary: "方框画出，「i」的竖笔写出，圆点从上方掉下来，把方框砸得一歪再回正"),
        // 1.3 Beta (38): a true mini iPhone — SF iphone.gen3.radiowaves.left.and.right outlines (body ring,
        // Dynamic Island capsule top-centre, home indicator bottom-centre, two waves each side), 0.3174 grid / unit.
        PartIcon(symbol: "iphone.radiowaves.left.and.right", parts: [
            part("机身", SFPhone.phoneBody, .fill, pivot: (12, 21.15),
                 [.sy: T(1, w(0.5), o(0.9, 0.08), sp(1, 0.34)), .sx: T(1, w(0.5), o(1.06, 0.08), sp(1, 0.34)),
                  .rotation: T(0, o(-6, 0.07), e(5, 0.09), e(-3, 0.08), sp(0, 0.26))]),
            part("灵动岛", SFPhone.phoneIsland, .fill, pivot: (12, 5.2),
                 [.sx: T(1, w(0.08), o(2.2, 0.16), w(0.12), sp(1, 0.4)), .sy: T(1, w(0.08), o(1.9, 0.16), w(0.12), sp(1, 0.4)),
                  .y: T(0, w(0.08), o(0.5, 0.16), w(0.12), sp(0, 0.4))]),
            part("小白条", SFPhone.phoneHomeBar, .fill, pivot: (12, 18.95), [.sx: T(1, w(0.3), o(0.3, 0.1), sp(1, 0.4))]),
            part("近波", SFPhone.waveLeftNear + SFPhone.waveRightNear, .fill, pivot: (12, 12),
                 [.scale: T(0.82, w(0.18), sp(1, 0.4)), .opacity: T(0, w(0.18), l(1, 0.06), w(0.1), l(0.35, 0.12), l(1, 0.12))]),
            part("远波", SFPhone.waveLeftFar + SFPhone.waveRightFar, .fill, pivot: (12, 12),
                 [.scale: T(0.86, w(0.28), sp(1, 0.4)), .opacity: T(0, w(0.28), l(1, 0.06), w(0.1), l(0.35, 0.12), l(1, 0.12))]),
        ], summary: "手机左右轻摇，顶部灵动岛向两边展开、停一下再缩回，两侧电波由近到远荡出两次，底部小白条一收，机身落地一压一弹"),
    ]

    private static let extraC: [PartIcon] = [
        PartIcon(symbol: "list.bullet.indent", parts: [
            part("圆点", [dot(4, 6, 1.4), dot(8, 12, 1.4), dot(8, 18, 1.4)], .fill, [.y: enter(-5), .opacity: T(0, l(1, 0.1))]),
            part("第一行", seg(7.5, 6, 21, 6), line, [.trim: drawIn(0.2, delay: 0.15)]),
            part("第二行", seg(11.5, 12, 21, 12), line, [.trim: drawIn(0.2, delay: 0.25), .x: nudge(-2.4, 0.5)]),
            part("第三行", seg(11.5, 18, 19, 18), line, [.trim: drawIn(0.2, delay: 0.35), .x: nudge(-2.4, 0.56)]),
        ], summary: "圆点从上方落下，三行依次写出，缩进的两行后撤一下再向右推进一格"),
        PartIcon(symbol: "list.bullet.rectangle.portrait.fill", parts: [
            part("纸张", [.rrect(x: 4.5, y: 2.8, w: 15, h: 18.4, r: 2.8)], line, pivot: (12, 21.2), [.trim: drawIn(0.38), .scale: squash(0.5, 0.9)]),
            part("圆点", [dot(8.4, 8, 1.1), dot(8.4, 12, 1.1), dot(8.4, 16, 1.1)], .fill, [.opacity: T(0, w(0.2), l(1, 0.12))]),
            part("第一行", seg(11, 8, 16.5, 8), thin, [.trim: drawIn(0.16, delay: 0.26)]),
            part("第二行", seg(11, 12, 16.5, 12), thin, [.trim: drawIn(0.16, delay: 0.34)]),
            part("第三行", seg(11, 16, 15, 16), thin, [.trim: drawIn(0.16, delay: 0.42), .x: nudge(1.8, 0.6)]),
        ], summary: "竖版清单的边框画出，三行逐行写出，整页一缩，最后一行向右推出再弹回"),
        PartIcon(symbol: "list.bullet.rectangle", parts: [
            part("纸张", [.rrect(x: 2.5, y: 4.5, w: 19, h: 15, r: 2.8)], line, [.trim: drawIn(0.38), .x: T(0, w(0.55), o(-1.6, 0.1), o(2, 0.1), sp(0, 0.25))]),
            part("圆点", [dot(6.6, 9, 1.1), dot(6.6, 12.5, 1.1), dot(6.6, 16, 1.1)], .fill, [.scale: popIn(0.25, delay: 0.2)]),
            part("第一行", seg(9.4, 9, 18, 9), thin, [.trim: drawIn(0.16, delay: 0.26)]),
            part("第二行", seg(9.4, 12.5, 18, 12.5), thin, [.trim: drawIn(0.16, delay: 0.34)]),
            part("第三行", seg(9.4, 16, 15, 16), thin, [.trim: drawIn(0.16, delay: 0.42)]),
        ], summary: "日志框画出，一行行写出，整页后撤再向右推一下，像翻到下一条"),
        // 1.4.3 (53): 实时题号 — Apple SF number.circle（圆环 + 官方 # 轮廓），替代拥挤的 list.number。
        PartIcon(symbol: "number.circle", parts: [
            part("圆圈", [.circle(cx: 12, cy: 12, r: 8.82)], thin, [.trim: drawIn(0.36)]),
            part("井号", [
                .move(9.62, 16.5), .quad(9.37, 16.5, 9.21, 16.32), .quad(9.05, 16.13, 9.11, 15.88),
                .line(9.51, 13.93), .line(8.57, 13.93), .quad(8.36, 13.93, 8.23, 13.8),
                .quad(8.1, 13.66, 8.1, 13.45), .quad(8.1, 13.21, 8.25, 13.05), .quad(8.4, 12.9, 8.65, 12.9),
                .line(9.73, 12.9), .line(10.15, 10.9), .line(9.24, 10.9), .quad(9.03, 10.9, 8.9, 10.76),
                .quad(8.77, 10.63, 8.77, 10.41), .quad(8.77, 10.18, 8.92, 10.02), .quad(9.08, 9.87, 9.32, 9.87),
                .line(10.37, 9.87), .line(10.79, 7.86), .quad(10.89, 7.4, 11.38, 7.4),
                .quad(11.64, 7.4, 11.79, 7.58), .quad(11.95, 7.77, 11.89, 8.02), .line(11.5, 9.87),
                .line(13.34, 9.87), .line(13.77, 7.86), .quad(13.86, 7.4, 14.36, 7.4),
                .quad(14.61, 7.4, 14.76, 7.58), .quad(14.92, 7.76, 14.88, 8.02), .line(14.49, 9.87),
                .line(15.4, 9.87), .quad(15.61, 9.87, 15.75, 10), .quad(15.88, 10.14, 15.88, 10.35),
                .quad(15.88, 10.58, 15.72, 10.74), .quad(15.57, 10.9, 15.33, 10.9), .line(14.28, 10.9),
                .line(13.85, 12.9), .line(14.74, 12.9), .quad(14.94, 12.9, 15.07, 13.03),
                .quad(15.21, 13.17, 15.21, 13.38), .quad(15.21, 13.61, 15.05, 13.77),
                .quad(14.9, 13.93, 14.66, 13.93), .line(13.63, 13.93), .line(13.19, 16.02),
                .quad(13.09, 16.5, 12.58, 16.5), .quad(12.33, 16.5, 12.18, 16.32), .quad(12.03, 16.13, 12.08, 15.88),
                .line(12.49, 13.94), .line(10.65, 13.94), .line(10.21, 16.02), .quad(10.11, 16.5, 9.62, 16.5),
                .close, .move(10.81, 12.98), .line(12.75, 12.98), .line(13.2, 10.82), .line(11.25, 10.82), .close
            ], .fill, pivot: (12, 12), [.opacity: show(after: 0.26), .scale: T(0.55, w(0.26), bo(1.08, 0.26), sp(1, 0.22))]),
        ], summary: "圆圈逐笔画出，中间的井号缩一下再弹开稳住"),
        PartIcon(symbol: "move.3d", parts: [
            part("上箭头", arrow(12, 12.6, 12, 3.4, head: 3), line, [.trim: drawIn(0.24), .y: nudge(-1.6, 0.5)]),
            part("右箭头", arrow(12, 12.6, 19.6, 17.4, head: 3), line, [.trim: drawIn(0.24, delay: 0.12), .x: nudge(1.6, 0.56)]),
            part("左箭头", arrow(12, 12.6, 4.4, 17.4, head: 3), line, [.trim: drawIn(0.24, delay: 0.24), .x: nudge(-1.6, 0.62)]),
        ], summary: "三个方向的箭头依次伸出，再各自朝外一探，像手机倾斜时的纵深"),
        PartIcon(symbol: "number", parts: [
            part("左竖", seg(10, 3.6, 8, 20.4), line, [.y: enter(-6)]),
            part("右竖", seg(16, 3.6, 14, 20.4), line, [.y: enter(-6, 0.06)]),
            part("上横", seg(4.4, 9, 20, 9), line, [.y: enter(-8, 0.12)]),
            part("下横", seg(4, 15, 19.6, 15), line,
                 [.y: enter(-9, 0.18), .rotation: T(0, w(0.56), o(-10, 0.1), sp(0, 0.3))]),
        ], summary: "井号四笔先后从上方落进位置，最后一横落地后像计数器翻页一样摆一下"),
        PartIcon(symbol: "paintpalette.fill", parts: [
            part("调色盘", [.move(12, 3.2), .curve(17.6, 3.2, 21, 7, 21, 11.2), .curve(21, 14.4, 18, 14.6, 16.6, 14.8), .curve(14.6, 15, 15.4, 17.4, 15.2, 18.4),
                        .curve(14.8, 20.4, 13, 20.8, 12, 20.8), .curve(6.8, 20.8, 3, 16.8, 3, 12), .curve(3, 7, 6.8, 3.2, 12, 3.2), .close], line, pivot: (12, 12),
                 [.rotation: T(-30, sp(0, 0.5))]),
            part("红点", [dot(7.6, 11, 1.5)], .fill, pivot: (7.6, 11), [.scale: popIn(0.25, delay: 0.2), .y: hop(0.45, 1.6)]),
            part("黄点", [dot(10.6, 7.2, 1.5)], .fill, pivot: (10.6, 7.2), [.scale: popIn(0.25, delay: 0.27), .y: hop(0.52, 1.6)]),
            part("蓝点", [dot(15.4, 7.6, 1.5)], .fill, pivot: (15.4, 7.6), [.scale: popIn(0.25, delay: 0.34), .y: hop(0.59, 1.6)]),
        ], summary: "调色盘转一下，盘上的颜料点一个接一个冒出并依次跳起"),
        PartIcon(symbol: "paintpalette", parts: [
            part("调色盘", [.move(12, 3.2), .curve(17.6, 3.2, 21, 7, 21, 11.2), .curve(21, 14.4, 18, 14.6, 16.6, 14.8), .curve(14.6, 15, 15.4, 17.4, 15.2, 18.4),
                        .curve(14.8, 20.4, 13, 20.8, 12, 20.8), .curve(6.8, 20.8, 3, 16.8, 3, 12), .curve(3, 7, 6.8, 3.2, 12, 3.2), .close], thin, pivot: (12, 12),
                 [.trim: drawIn(0.45), .rotation: swing(0.4, 8)]),
            part("颜料", [dot(7.6, 11, 1.3), dot(10.6, 7.2, 1.3), dot(15.4, 7.6, 1.3)], .fill, [.opacity: T(0, w(0.3), l(1, 0.15)), .scale: popIn(0.3, delay: 0.3)]),
        ], summary: "调色盘轮廓逐笔画出，颜料点一起冒出，盘子摆一下停住"),
        PartIcon(symbol: "paperplane.fill", parts: [
            part("纸飞机", poly([(2.6, 11.2), (21, 3), (14.2, 21), (11.2, 13.4)]), .fill, pivot: (12, 12),
                 [.y: T(-8, sp(0, 0.38), w(0.1), o(1.8, 0.08), sp(0, 0.3)),
                  .x: T(0, w(0.38), o(-1.2, 0.08), sp(0, 0.3))]),
            part("航迹", seg(2.4, 21.6, 8.4, 15.6), PartStyle.dashed(1.4, [1.6, 1.8]), rest: 0,
                 [.opacity: flash(0.42, hold: 0.14), .trim: drawIn(0.26, delay: 0.42)]),
        ], summary: "纸飞机从上方落进位置，落地轻弹一下，左下角拖出一小段虚线航迹"),
        PartIcon(symbol: "pause.circle.fill", parts: [
            part("圆环", [.circle(cx: 12, cy: 12, r: 8.8)], line, [.trim: drawIn(0.4)]),
            part("左竖杠", [.rrect(x: 8.8, y: 7.6, w: 2.4, h: 8.8, r: 0.9)], .fill, pivot: (10, 16.4), [.scale: popIn(0.28, delay: 0.25), .y: hop(0.55, 1.6)]),
            part("右竖杠", [.rrect(x: 12.8, y: 7.6, w: 2.4, h: 8.8, r: 0.9)], .fill, pivot: (14, 16.4), [.scale: popIn(0.28, delay: 0.33), .y: hop(0.62, 1.6)]),
        ], summary: "圆环逐笔画出，暂停的两条竖杠一前一后弹出，再依次跳一下，像「回来继续」"),
        PartIcon(symbol: "person.crop.circle.badge.plus", parts: [
            part("圆圈", arcPath(11, 12.5, 8.4, -30, 290), line, [.y: enter(-6)]),
            part("头", [dot(11, 10, 2.8)], .fill, pivot: (11, 10), [.y: T(-8, w(0.06), sp(0, 0.34))]),
            part("肩膀", [.move(6, 18), .curve(7.4, 14.6, 14.6, 14.6, 16, 18)], line, [.y: enter(-8, 0.12)]),
            part("加号", seg(19, 2.6, 19, 8.6) + seg(16, 5.6, 22, 5.6), bold, pivot: (19, 5.6),
                 [.y: enter(-9, 0.18), .rotation: T(-90, w(0.18), sp(0, 0.36))]),
        ], summary: "人像圆圈和加号先后从上方落下，加号一边落一边转正，头、肩膀和加号依次归位"),
        PartIcon(symbol: "person.fill", parts: [
            part("头", [dot(12, 7.6, 3.8)], .fill, pivot: (12, 11.4), [.scale: popIn(0.3), .rotation: T(0, w(0.38), o(14, 0.1), e(-8, 0.12), sp(0, 0.28))]),
            part("身体", [.move(4.4, 21), .curve(4.8, 15, 19.2, 15, 19.6, 21), .close], .fill, pivot: (12, 21), [.y: enter(4, 0.1), .opacity: show(after: 0.1)]),
            part("对勾", [.move(17.2, 6), .line(18.6, 7.4), .line(21, 4.6)], thin, rest: 0, [.opacity: flash(0.5, hold: 0.2), .trim: drawIn(0.16, delay: 0.5)]),
        ], summary: "人像的头弹出、身体升起，头点一下，旁边冒出一个对勾又收回"),
        PartIcon(symbol: "photo.on.rectangle.angled", parts: [
            part("后面的照片", poly([(2.6, 8.6), (15.4, 5.2), (16.6, 9.6), (3.8, 13)]), thin, alpha: 0.6, [.trim: drawIn(0.3)]),
            part("前面的照片", [.rrect(x: 6.5, y: 8.5, w: 15, h: 11.5, r: 2)], line, pivot: (14, 20),
                 [.rotation: T(-24, w(0.1), sp(0, 0.45)), .x: T(-3, w(0.1), sp(0, 0.45))]),
            part("山", [.move(8.6, 18.2), .line(12.4, 14), .line(15, 16.6), .line(17, 14.8), .line(20, 18.2)], thin, [.trim: drawIn(0.24, delay: 0.42)]),
            part("太阳", [dot(17.4, 11.8, 1.3)], .fill, pivot: (17.4, 11.8), [.scale: popIn(0.25, delay: 0.55)]),
        ], summary: "后面的照片画出，前面的照片甩过来摆正，山的轮廓画出，太阳最后升起"),
        PartIcon(symbol: "play.circle", parts: [
            part("圆圈", [.circle(cx: 12, cy: 12, r: 8.8)], thin, [.trim: drawIn(0.4)]),
            part("播放键", poly([(10, 8), (16.2, 12), (10, 16)]), thin, pivot: (12.4, 12), [.trim: drawIn(0.25, delay: 0.25), .scale: squash(0.55, 0.8),
                  .opacity: T(1, w(0.7), l(0, 0.05), w(0.16), l(1, 0.14))]),
            part("暂停", seg(10.2, 8.4, 10.2, 15.6) + seg(13.8, 8.4, 13.8, 15.6), thin, rest: 0, [.opacity: flash(0.7, hold: 0.16)]),
        ], summary: "圆圈和播放键逐笔画出，播放键一压一弹，短暂变成暂停再变回播放"),
    ]

    // ── 1.3 Beta (37): 设置 › 欢迎区与外观 › 「灵动底栏图标」 (「Telegram 式底栏」 in 37).
    static let b37Symbols: [String] = b37Icons.map(\.symbol)

    private static let b37Icons: [PartIcon] = [
        PartIcon(symbol: "dock.rectangle", parts: [
            part("外框", [.rrect(x: 3, y: 3.5, w: 18, h: 17, r: 3)], line, [.trim: drawIn(0.4)]),
            part("底栏", [.rrect(x: 5.6, y: 14.2, w: 12.8, h: 3.8, r: 1.9)], thin, pivot: (12, 16.1),
                 [.y: T(5, w(0.1), sp(0, 0.36)), .opacity: show(after: 0.1), .sx: T(1, w(0.5), o(1.12, 0.08), sp(1, 0.28))]),
            part("选中块", [.rrect(x: 6.8, y: 15, w: 3.4, h: 2.2, r: 1.1)], .fill, pivot: (8.5, 16.1),
                 [.scale: popIn(0.24, delay: 0.28), .x: T(0, w(0.42), o(7.2, 0.14), w(0.06), sp(0, 0.3)),
                  .sx: T(1, w(0.42), o(1.8, 0.07), sp(1, 0.16), w(0.04), o(1.8, 0.07), sp(1, 0.16))]),
        ], summary: "外框画出，玻璃底栏从下方弹上来，选中块弹出后像果冻一样拉长滑到右边、再滑回来"),
    ]

    private static let extraD: [PartIcon] = [
        PartIcon(symbol: "play.rectangle.fill", parts: [
            part("画框", [.rrect(x: 2.5, y: 4.5, w: 19, h: 15, r: 3.6)], line, pivot: (12, 12), [.trim: drawIn(0.38), .scale: squash(0.6, 0.9)]),
            part("播放键", poly([(10, 8.4), (15.8, 12), (10, 15.6)]), .fill, pivot: (12.4, 12),
                 [.scale: popIn(0.3, delay: 0.2), .opacity: T(1, w(0.48), l(0, 0.05), w(0.16), l(1, 0.08))]),
            part("暂停", [.rrect(x: 9.4, y: 8.4, w: 2, h: 7.2, r: 0.8), .rrect(x: 12.6, y: 8.4, w: 2, h: 7.2, r: 0.8)], .fill, rest: 0,
                 [.opacity: flash(0.48, hold: 0.12)]),
        ], summary: "画框画出，播放键弹进来，变成暂停再变回播放，画框一缩一放"),
        PartIcon(symbol: "plus.forwardslash.minus", parts: [
            part("加号", seg(7, 3.4, 7, 10.6) + seg(3.4, 7, 10.6, 7), line, pivot: (7, 7), [.rotation: T(-90, sp(0, 0.45)), .scale: popIn(0.3)]),
            part("斜线", seg(17.6, 4, 6.4, 20), line, [.trim: drawIn(0.25, delay: 0.2)]),
            part("减号", seg(13.4, 17, 20.6, 17), line, pivot: (17, 17), [.sx: T(0.05, w(0.4), sp(1, 0.35))]),
        ], summary: "加号转着弹出，斜线一笔划过，减号从中间向两边伸开"),
        PartIcon(symbol: "questionmark.circle", parts: [
            part("圆圈", [.circle(cx: 12, cy: 12, r: 8.8)], thin, [.trim: drawIn(0.4)]),
            part("问号", [.move(9.2, 9.4), .curve(9.2, 7, 14.8, 6.8, 14.8, 9.4), .curve(14.8, 11.4, 12, 11.4, 12, 13.8)], line, pivot: (12, 14),
                 [.trim: drawIn(0.28, delay: 0.2), .rotation: T(0, w(0.5), o(-14, 0.12), e(10, 0.14), sp(0, 0.3))]),
            part("圆点", [dot(12, 16.8, 1.25)], .fill, pivot: (12, 16.8), [.y: T(-6, w(0.42), sp(0, 0.3)), .opacity: show(after: 0.42)]),
        ], summary: "圆圈画出，问号逐笔写出，圆点落下，问号歪头想一想再回正"),
        PartIcon(symbol: "questionmark.square.dashed", parts: [
            part("虚线框", [.rrect(x: 3.2, y: 3.2, w: 17.6, h: 17.6, r: 3.6)], PartStyle.dashed(1.8, [2.2, 2.4]), pivot: (12, 12),
                 [.scale: T(1, w(0.1), o(0.86, 0.1), sp(1, 0.35)), .rotation: T(0, w(0.1), e(180, 0.45), l(0, 0.001))]),
            part("问号", [.move(9.2, 9.4), .curve(9.2, 7, 14.8, 6.8, 14.8, 9.4), .curve(14.8, 11.4, 12, 11.4, 12, 13.6)], line, pivot: (12, 13.6),
                 [.rotation: T(0, w(0.3), o(-16, 0.12), e(14, 0.16), sp(0, 0.3)), .scale: popIn(0.3)]),
            part("圆点", [dot(12, 16.6, 1.25)], .fill, pivot: (12, 16.6), [.scale: popIn(0.25, delay: 0.2)]),
        ], summary: "虚线框一缩一放并转过去一格，问号弹出后左右摆头想一想"),
        PartIcon(symbol: "sparkle", parts: [
            part("星芒", star(12, 12, 8.6), .fill, pivot: (12, 12),
                 [.y: enter(-7), .rotation: T(-45, sp(0, 0.42)),
                  .scale: T(1, w(0.1), o(0.78, 0.08), sp(1, 0.28))]),
            part("光点左", [dot(4.4, 5, 1.1)], .fill, pivot: (4.4, 5), rest: 0, [.opacity: flash(0.3), .scale: T(0.3, w(0.3), o(1.4, 0.2), l(1, 0.001))]),
            part("光点右", [dot(19.6, 19, 1.1)], .fill, pivot: (19.6, 19), rest: 0, [.opacity: flash(0.4), .scale: T(0.3, w(0.4), o(1.4, 0.2), l(1, 0.001))]),
        ], summary: "星芒从上方旋转着落进位置，落地收一下再弹开，两颗光点在对角先后一闪"),
        PartIcon(symbol: "sparkles.rectangle.stack", parts: [
            part("后卡片", seg(5.5, 4.6, 18.5, 4.6), thin, alpha: 0.6, [.trim: drawIn(0.2), .y: hop(0.3, 1.2)]),
            part("卡片", [.rrect(x: 3, y: 7.4, w: 18, h: 13.6, r: 3)], line, pivot: (12, 21),
                 [.y: T(0, w(0.1), o(1.6, 0.08), o(-2.4, 0.14), sp(0, 0.3)), .rotation: T(0, w(0.26), o(-6, 0.1), sp(0, 0.28))]),
            part("星星", star(12, 14.2, 4), .fill, pivot: (12, 14.2), [.scale: T(0, w(0.3), sp(1, 0.3), w(0.08), o(0.8, 0.08), sp(1, 0.22))]),
        ], summary: "卡片堆蹲下跳起、空中歪一下，落地后中间的星星弹出并呼吸一次"),
        // 1.4.3 (53): 自动静音 — Apple SF speaker.slash.fill 原形（喇叭上下两半 + 独立斜线），不再自绘白线盖喇叭。
        PartIcon(symbol: "speaker.slash.fill", parts: [
            part("喇叭上半", [
                .move(16.59, 14.41), .line(9.45, 7.29), .line(9.98, 7.29), .quad(10.1, 7.29, 10.2, 7.19),
                .line(14.4, 3.31), .quad(14.73, 3.01, 14.98, 2.85), .quad(15.24, 2.7, 15.56, 2.7),
                .quad(16.02, 2.7, 16.31, 3.02), .quad(16.59, 3.33, 16.59, 3.77), .close
            ], .fill, pivot: (12, 12), [.x: T(0, w(0.06), o(-0.9, 0.12), sp(0, 0.36)), .y: T(0, w(0.06), o(0.8, 0.1), o(-0.6, 0.1), sp(0, 0.36))]),
            part("喇叭下半", [
                .move(6.77, 15.31), .quad(5.84, 15.31, 5.38, 14.84), .quad(4.91, 14.37, 4.91, 13.38),
                .line(4.91, 9.45), .quad(4.91, 8.51, 5.35, 8.05), .line(16.54, 19.23),
                .quad(16.45, 19.64, 16.19, 19.86), .quad(15.94, 20.08, 15.56, 20.08),
                .quad(15.25, 20.08, 14.98, 19.94), .quad(14.7, 19.8, 14.4, 19.51), .line(9.96, 15.42),
                .quad(9.85, 15.31, 9.69, 15.31), .close
            ], .fill, pivot: (12, 12), [.x: T(0, w(0.06), o(0.9, 0.12), sp(0, 0.36)), .y: T(0, w(0.06), o(-0.8, 0.1), o(0.6, 0.1), sp(0, 0.36))]),
            part("斜线", [
                .move(19.92, 21.12), .line(3.13, 4.35), .quad(2.94, 4.16, 2.94, 3.88), .quad(2.94, 3.6, 3.13, 3.42),
                .quad(3.33, 3.22, 3.6, 3.22), .quad(3.88, 3.22, 4.07, 3.42), .line(20.85, 20.19),
                .quad(21.05, 20.39, 21.05, 20.66), .quad(21.05, 20.93, 20.85, 21.12),
                .quad(20.66, 21.32, 20.39, 21.32), .quad(20.11, 21.32, 19.92, 21.12), .close
            ], .fill, pivot: (12, 12), [.opacity: T(0, w(0.3), l(1, 0.06)), .scale: T(0.55, w(0.3), bo(1.08, 0.26), sp(1, 0.22)),
                    .rotation: T(0, w(0.3), o(-12, 0.1), sp(0, 0.3))]),
        ], summary: "喇叭上下两半先向中间一夹再弹开，斜线转着落下盖住喇叭，变成静音"),
        PartIcon(symbol: "square.grid.2x2.fill", parts: [
            part("左上", [.rrect(x: 3.5, y: 3.5, w: 7.6, h: 7.6, r: 2)], .fill, pivot: (7.3, 7.3), [.scale: popIn(0.3), .rotation: T(-90, sp(0, 0.4))]),
            part("右上", [.rrect(x: 12.9, y: 3.5, w: 7.6, h: 7.6, r: 2)], .fill, pivot: (16.7, 7.3), [.scale: popIn(0.3, delay: 0.08), .rotation: T(-90, w(0.08), sp(0, 0.4))]),
            part("右下", [.rrect(x: 12.9, y: 12.9, w: 7.6, h: 7.6, r: 2)], .fill, pivot: (16.7, 16.7), [.scale: popIn(0.3, delay: 0.16), .rotation: T(-90, w(0.16), sp(0, 0.4))]),
            part("左下", [.rrect(x: 3.5, y: 12.9, w: 7.6, h: 7.6, r: 2)], .fill, pivot: (7.3, 16.7), [.scale: popIn(0.3, delay: 0.24), .rotation: T(-90, w(0.24), sp(0, 0.4))]),
        ], summary: "四个方块顺时针一个接一个转着弹出，像拼好的四宫格"),
        PartIcon(symbol: "square.stack.3d.down.forward.fill", parts: [
            part("后层", [.rrect(x: 7, y: 3, w: 12, h: 3.4, r: 1.4)], .fill, alpha: 0.5, [.y: enter(-5, 0.2), .opacity: show(after: 0.2)]),
            part("中层", [.rrect(x: 5, y: 7.4, w: 14, h: 3.6, r: 1.4)], .fill, alpha: 0.75, [.y: enter(-5, 0.1), .opacity: show(after: 0.1)]),
            part("前层", [.rrect(x: 3, y: 12, w: 18, h: 9, r: 2.4)], .fill, pivot: (12, 21), [.y: enter(-6), .scale: squash(0.4, 0.86)]),
        ], summary: "三层卡片从前到后依次落下，最前面一层被压扁回弹"),
        PartIcon(symbol: "square.stack.3d.up.fill", parts: [
            part("底层", poly([(12, 13), (21, 17), (12, 21), (3, 17)]), .fill, alpha: 0.5, pivot: (12, 21),
                 [.y: enter(-5), .scale: T(1, w(0.32), o(0.86, 0.08), sp(1, 0.24))]),
            part("中层", poly([(12, 8.6), (21, 12.6), (12, 16.6), (3, 12.6)]), .fill, alpha: 0.75,
                 [.y: T(-7, w(0.06), sp(0, 0.36), w(0.12), o(1.2, 0.08), o(-2.4, 0.12), sp(0, 0.26))]),
            part("顶层", poly([(12, 3), (21, 7), (12, 11), (3, 7)]), .fill, pivot: (12, 7),
                 [.y: T(-9, w(0.12), sp(0, 0.36), w(0.08), o(1.4, 0.08), o(-3.6, 0.14), sp(0, 0.28)),
                  .rotation: T(0, w(0.12), o(-10, 0.12), sp(0, 0.3))]),
        ], summary: "三层方块先后从上方落成堆，落地时底层被压扁回弹，顶层接着跳起歪一下，中层跟着跳"),
        PartIcon(symbol: "sun.horizon", parts: [
            part("地平线", seg(2.6, 18.5, 21.4, 18.5), line, [.trim: drawIn(0.3)]),
            part("太阳", arcPath(12, 18, 5.4, 180, 360), line, pivot: (12, 18), [.y: T(6, w(0.12), sp(0, 0.5)), .opacity: show(after: 0.12)]),
            part("光芒", seg(12, 4, 12, 7.6) + seg(5, 7.8, 7.4, 10.2) + seg(19, 7.8, 16.6, 10.2), thin, pivot: (12, 18),
                 [.trim: drawIn(0.24, delay: 0.42), .rotation: T(-20, w(0.42), sp(0, 0.4))]),
        ], summary: "地平线画出，太阳从地平线下升起，光芒随后展开并转到位"),
        PartIcon(symbol: "sun.max.fill", parts: [
            part("太阳", [dot(12, 12, 4.4)], .fill, pivot: (12, 12), [.scale: T(0.4, sp(1.2, 0.25), o(0.8, 0.1), sp(1, 0.25))]),
            part("光芒", seg(12, 1.8, 12, 4.4) + seg(12, 19.6, 12, 22.2) + seg(1.8, 12, 4.4, 12) + seg(19.6, 12, 22.2, 12)
                 + seg(4.8, 4.8, 6.6, 6.6) + seg(17.4, 17.4, 19.2, 19.2) + seg(19.2, 4.8, 17.4, 6.6) + seg(4.8, 19.2, 6.6, 17.4), line, pivot: (12, 12),
                 [.rotation: T(0, w(0.1), e(180, 0.5), l(0, 0.001)), .scale: T(1, w(0.08), o(0.7, 0.12), sp(1, 0.4))]),
        ], summary: "太阳先收成小太阳再放大，光芒随之一缩一放并转过去一格"),
            PartIcon(symbol: "tag.fill", parts: [
            part("标签", [.move(3.4, 4.6), .line(11, 3.4), .line(20.6, 13), .line(13, 20.6), .line(3.4, 11), .close], line, pivot: (7, 7),
                 [.trim: drawIn(0.35), .rotation: T(0, w(0.3), o(14, 0.14), e(-10, 0.16), e(5, 0.14), sp(0, 0.24))]),
            part("标签孔", [dot(7.4, 7.4, 1.6)], .fill, pivot: (7.4, 7.4), [.scale: T(0, w(0.2), sp(1, 0.25), w(0.28), o(1.5, 0.07), sp(1, 0.2))]),
        ], summary: "版本标签沿边画出，挂在顶端左右荡两下，停住时标签孔一弹"),
        PartIcon(symbol: "text.bubble.fill", parts: [
            part("气泡", [.rrect(x: 2.6, y: 3.6, w: 18.8, h: 13.4, r: 4), .move(6.4, 16.6), .line(5.6, 21), .line(11, 16.8), .close], line, pivot: (6, 18),
                 [.scale: T(0, sp(1, 0.38)), .y: T(-4, sp(0, 0.4))]),
            part("第一行", seg(7, 8.4, 17, 8.4), line, [.trim: drawIn(0.18, delay: 0.3)]),
            part("第二行", seg(7, 12.2, 14, 12.2), line, [.trim: drawIn(0.18, delay: 0.42)]),
        ], summary: "提示气泡由小弹入并落下，里面的两行文字依次写出"),
        PartIcon(symbol: "textformat", parts: [
            part("大字母 A", [.move(2.6, 19), .line(8, 5.4), .line(13.4, 19)], line, pivot: (8, 19),
                 [.y: T(-7, sp(0, 0.36), w(0.16), o(2, 0.1), sp(0, 0.28))]),
            part("横笔", seg(4.8, 14.2, 11.2, 14.2), line, pivot: (8, 19),
                 [.y: T(-9, w(0.06), sp(0, 0.36), w(0.12), o(2, 0.1), sp(0, 0.28))]),
            part("小字母 a", arcPath(17.4, 15.8, 3, 0, 360) + seg(20.4, 12.4, 20.4, 19), line, pivot: (17.4, 19),
                 [.y: T(-9, w(0.12), sp(0, 0.36), w(0.1), o(2, 0.1), sp(0, 0.28)),
                  .rotation: T(0, w(0.56), o(10, 0.12), sp(0, 0.3))]),
        ], summary: "大写 A、横笔和小写 a 先后从上方落进位置，落地后依次起跳，小写字母歪一下头"),
        PartIcon(symbol: "timer", parts: [
            part("表圈", [.circle(cx: 12, cy: 13, r: 8.2)], line, pivot: (12, 13), [.trim: drawIn(0.4), .scale: squash(0.66, 0.9)]),
            part("指针", seg(12, 13, 12, 8.2), line, pivot: (12, 13), [.rotation: T(0, w(0.15), e(360, 0.55), l(0, 0.001))]),
            part("按钮", seg(9.6, 2.6, 14.4, 2.6) + seg(12, 2.6, 12, 4.8), line, [.y: T(0, w(0.6), o(1.6, 0.06), sp(0, 0.26))]),
        ], summary: "表圈逐笔画出，指针转一圈，顶上的按钮被用力按下，整只表一震弹回"),
        PartIcon(symbol: "tray.full.fill", parts: [
            part("托盘", [.move(3, 13), .line(3, 20.4), .line(21, 20.4), .line(21, 13), .line(16, 13), .line(15, 15.4), .line(9, 15.4), .line(8, 13), .close],
                 line, pivot: (12, 20.4), [.scale: squash(0.32, 0.86)]),
            part("上层纸", seg(6.5, 5.4, 17.5, 5.4), line, [.y: enter(-6), .opacity: T(0, l(1, 0.08))]),
            part("下层纸", seg(5, 9.2, 19, 9.2), line, [.y: enter(-8, 0.1), .opacity: show(after: 0.1)]),
        ], summary: "两张纸从上方先后落进托盘，托盘被砸得一沉再弹起"),
        PartIcon(symbol: "waveform.path.ecg", parts: [
            part("心电线", [.move(2, 12.4), .line(7, 12.4), .line(9, 7.4), .line(12, 18), .line(15, 4.6), .line(17, 12.4), .line(22, 12.4)], line, pivot: (12, 12),
                 [.trim: drawIn(0.45), .scale: T(1, w(0.48), o(1.14, 0.07), sp(1, 0.16), o(1.1, 0.07), sp(1, 0.2))]),
            part("光点", [dot(15, 4.6, 1.4)], .fill, pivot: (15, 4.6), rest: 0, [.opacity: flash(0.3, hold: 0.3), .scale: T(0.4, w(0.3), o(1.6, 0.2), sp(1, 0.2))]),
        ], summary: "心电线逐笔画出，峰顶亮起一点，接着「怦怦」两下有力的心跳"),
        PartIcon(symbol: "waveform", parts: [
            part("第一条", seg(4, 10, 4, 14), line, pivot: (4, 12), [.scale: T(0.3, sp(1.6, 0.2), sp(1, 0.28))]),
            part("第二条", seg(8, 7, 8, 17), line, pivot: (8, 12), [.scale: T(0.3, w(0.06), sp(1.3, 0.2), sp(1, 0.28))]),
            part("第三条", seg(12, 3.6, 12, 20.4), line, pivot: (12, 12), [.scale: T(0.3, w(0.12), sp(1.2, 0.2), sp(1, 0.28))]),
            part("第四条", seg(16, 7, 16, 17), line, pivot: (16, 12), [.scale: T(0.3, w(0.18), sp(1.3, 0.2), sp(1, 0.28))]),
            part("第五条", seg(20, 10, 20, 14), line, pivot: (20, 12), [.scale: T(0.3, w(0.24), sp(1.6, 0.2), sp(1, 0.28))]),
        ], summary: "五条声波从左到右一收一放，像音量表一样依次跳动"),
        PartIcon(symbol: "film.fill", parts: [
            part("胶片", [.rrect(x: 4, y: 2.6, w: 16, h: 18.8, r: 2.4)], line, [.trim: drawIn(0.4)]),
            part("左齿孔", [dot(6.6, 6, 0.9), dot(6.6, 10, 0.9), dot(6.6, 14, 0.9), dot(6.6, 18, 0.9)], .fill,
                 [.y: T(-4, w(0.2), e(0, 0.5)), .opacity: show(after: 0.2)]),
            part("右齿孔", [dot(17.4, 6, 0.9), dot(17.4, 10, 0.9), dot(17.4, 14, 0.9), dot(17.4, 18, 0.9)], .fill,
                 [.y: T(-4, w(0.26), e(0, 0.5)), .opacity: show(after: 0.26)]),
            part("画格", seg(9.4, 12, 14.6, 12), thin, pivot: (12, 12), [.sx: T(0.05, w(0.4), sp(1, 0.3))]),
        ], summary: "胶片外框画出，两侧齿孔像胶片转动一样往下走，中间的画格展开"),
        PartIcon(symbol: "metronome.fill", parts: [
            part("机身", poly([(6.6, 21), (9.8, 3), (14.2, 3), (17.4, 21)]), line, [.trim: drawIn(0.4)]),
            part("摆杆", seg(12, 18, 15.6, 6), line, pivot: (12, 18),
                 [.rotation: T(0, w(0.2), e(-34, 0.2), e(0, 0.2), e(-20, 0.18), sp(0, 0.26))]),
            part("摆锤", [dot(14.4, 10.2, 1.4)], .fill, pivot: (12, 18), [.rotation: T(0, w(0.2), e(-34, 0.2), e(0, 0.2), e(-20, 0.18), sp(0, 0.26))]),
        ], summary: "节拍器外壳画出，摆杆带着摆锤从容地左右摆两下，节奏不紧不慢"),
        PartIcon(symbol: "speaker.wave.2.circle.fill", parts: [
            part("圆环", [.circle(cx: 12, cy: 12, r: 9)], line, [.trim: drawIn(0.4)]),
            part("喇叭", poly([(6.4, 10), (8.8, 10), (11.6, 7.4), (11.6, 16.6), (8.8, 14), (6.4, 14)]), .fill, pivot: (9, 12), [.scale: popIn(0.3, delay: 0.15)]),
            part("近声波", arcPath(11.6, 12, 3, -45, 45), thin, [.opacity: T(0, w(0.35), l(1, 0.08), l(0.3, 0.14), l(1, 0.14))]),
            part("远声波", arcPath(11.6, 12, 5.6, -45, 45), thin, [.opacity: T(0, w(0.45), l(1, 0.08), l(0.3, 0.14), l(1, 0.14))]),
        ], summary: "圆环画出，喇叭弹出，两道声波由近到远亮起、一明一暗，像和其他声音混在一起"),
        // 1.7.5 (81): 联网搜索（AI 设置抽屉实验开关）.
        PartIcon(symbol: "magnifyingglass", parts: [
            part("镜框", [.circle(cx: 10, cy: 10, r: 6.3)], line, pivot: (10, 10),
                 [.y: enter(-7), .rotation: T(0, w(0.34), o(-12, 0.1), sp(0, 0.3))]),
            part("镜柄", seg(14.7, 14.7, 20.2, 20.2), bold, pivot: (14.7, 14.7),
                 [.trim: drawIn(0.16, delay: 0.28), .rotation: T(0, w(0.44), o(-10, 0.1), sp(0, 0.3))]),
        ], summary: "镜框从上方落下回弹并轻转一下，镜柄随后画出、向下一摆再停稳"),
    ]
}

// MARK: Visibility gate (1.2 (33) — icons play only when their row is really on screen)

/// 1.2 (33, user: icons below the fold had already played when scrolled to). Each icon measures its own
/// frame against the page's scroll viewport; the clip starts only when ≥ 60 % of it is visible, once per
/// page visit, never while the page scrolls (it waits for the scroll to settle) and not if it leaves
/// the screen before its start. Pure state machine; the view calls `fired()` when the clip really starts.
///
/// 1.2 (34, user: sub-page icons never moved): the gate keeps the last measured share instead of a
/// one-way `visible` flag, so every event (a measurement, the page appearing again, a new visit, the
/// scroll settling) re-evaluates the same rule from the same facts. An unknown viewport (`nil`) keeps
/// the last measurement instead of counting as "off-screen"; a disappearance only cancels a pending
/// start and the next appearance re-evaluates (b33 zeroed the row on `onDisappear` and nothing ever
/// measured it again, because the frame had not changed).
struct IconVisibilityGate: Equatable {
    static let threshold = 0.6

    enum Action: Equatable {
        case stay
        /// Schedule the clip (the view adds the page's push / stagger delay).
        case schedule
        /// Cancel a scheduled start that has not fired.
        case cancel
    }

    /// Last measured share of the icon inside the viewport (nil = never measured).
    private(set) var fraction: Double?
    /// In the view tree (onAppear / onDisappear; a measurement > 0 also means it is there).
    private(set) var attached = true
    private(set) var scrolling = false
    /// A start is scheduled and has not fired.
    private(set) var scheduled = false
    /// Played during this visit.
    private(set) var played = false

    var visible: Bool { attached && (fraction ?? 0) >= Self.threshold }

    /// Kept for source compatibility; a visible icon now starts even while scrolling.
    var pending: Bool { false }

    /// Share of the icon's height inside the viewport band [top, bottom] (same coordinate space).
    static func fraction(minY: Double, maxY: Double, top: Double, bottom: Double) -> Double {
        measured(minY: minY, maxY: maxY, top: top, bottom: bottom) ?? 0
    }

    /// Like `fraction`, but nil when the band or the frame is not known yet (no decision).
    static func measured(minY: Double, maxY: Double, top: Double, bottom: Double) -> Double? {
        let height = maxY - minY
        guard height > 0, bottom > top else { return nil }
        let overlap = min(maxY, bottom) - max(minY, top)
        return max(0, min(1, overlap / height))
    }

    /// A new measurement (nil = viewport unknown: keep the last one).
    mutating func update(fraction: Double?, scrolling: Bool) -> Action {
        if let fraction {
            self.fraction = fraction
            if fraction > 0 { attached = true }
        }
        self.scrolling = scrolling
        return evaluate()
    }

    mutating func scrollChanged(scrolling: Bool) -> Action {
        self.scrolling = scrolling
        return evaluate()
    }

    /// The row (re)appeared in the view tree: decide again from the last measurement.
    mutating func appeared() -> Action {
        attached = true
        return evaluate()
    }

    /// The row left the view tree: a pending start is cancelled; the measurement is kept.
    mutating func disappeared() -> Action {
        attached = false
        return evaluate()
    }

    /// A new visit of the page (pushed / shown again): plays again if it is on screen.
    mutating func newVisit(scrolling: Bool) -> Action {
        played = false
        self.scrolling = scrolling
        return evaluate()
    }

    /// The clip started (also when the row's own action replays it).
    mutating func fired() {
        played = true
        scheduled = false
    }

    private mutating func evaluate() -> Action {
        // 1.7.5: once the icon is ≥ 60 % visible it plays immediately — scrolling / inertia no longer
        // delays the start (the 60 % gate still keeps off-screen icons silent; once per visit).
        if visible && !played {
            if scheduled { return .stay }
            scheduled = true
            return .schedule
        }
        if scheduled {
            scheduled = false
            return .cancel
        }
        return .stay
    }
}

// MARK: 1.3 Beta (38) — 「灵动底栏图标」 tab icons

/// Gear outline with `teeth` flat-topped teeth (outer radius `outer`, root radius `inner`), clockwise from
/// the top tooth.
/// 1.3 Beta (38): arrow heads retraced from the SF Symbols skeletons (b38/geo.py, overlay-checked).
enum SFArrows {
    /// arrow.clockwise: arc end (13.96, 6.92) → chevron vertex (15.33, 6.98), wing caps (11.57, 3.17) / (11.58, 10.77).
    static let clockwiseHead: [PartPathCmd] = [.move(13.96, 6.92), .line(15.33, 6.98), .move(11.57, 3.17), .line(15.33, 6.98), .line(11.58, 10.77)]
    /// clock.arrow.circlepath: arc end at 200° (4.32, 9.06) → vertex (3.55, 10.11), wings (2.87, 5.78) / (7.88, 9.42).
    static let historyHead: [PartPathCmd] = [.move(4.32, 9.06), .line(3.55, 10.11), .move(2.87, 5.78), .line(3.55, 10.11), .line(7.88, 9.42)]
    /// arrow.up.and.down.text.horizontal: the two SF filled heads (rounded triangles).
    static let textHeads: [PartPathCmd] = [
        .move(2.48, 4.07), .quad(2.91, 3.5, 3.35, 4.07), .line(5.05, 6.33), .quad(5.4, 7.31, 4.63, 7.31), .line(1.19, 7.31),
        .quad(0.42, 7.31, 0.78, 6.33), .close,
        .move(2.48, 19.93), .quad(2.91, 20.5, 3.35, 19.93), .line(5.05, 17.66), .quad(5.4, 16.69, 4.63, 16.69), .line(1.19, 16.69),
        .quad(0.42, 16.69, 0.78, 17.66), .close,
    ]
}

/// 1.3 Beta (38): SF iphone.gen3 family outlines on the row grid (0.3174 grid / SF unit, generated by b38/emit.py).
enum SFPhone {
    /// iphone.gen3 body ring (outer + inner contour)
    static let phoneBody: [PartPathCmd] = [.move(8.86, 21.15), .quad(8.15, 21.15, 7.63, 20.88), .quad(7.11, 20.6, 6.82, 20.1), .quad(6.54, 19.59, 6.54, 18.9), .line(6.54, 5.1), .quad(6.54, 4.41, 6.82, 3.9), .quad(7.11, 3.4, 7.63, 3.12), .quad(8.15, 2.85, 8.86, 2.85), .line(15.14, 2.85), .quad(15.86, 2.85, 16.38, 3.12), .quad(16.9, 3.4, 17.19, 3.9), .quad(17.48, 4.41, 17.48, 5.1), .line(17.48, 18.9), .quad(17.48, 19.59, 17.19, 20.1), .quad(16.9, 20.6, 16.38, 20.88), .quad(15.86, 21.15, 15.14, 21.15), .close, .move(9.01, 19.95), .line(15.0, 19.95), .quad(15.62, 19.95, 15.94, 19.64), .quad(16.26, 19.33, 16.26, 18.73), .line(16.26, 5.27), .quad(16.26, 4.67, 15.94, 4.36), .quad(15.62, 4.05, 15.0, 4.05), .line(9.01, 4.05), .quad(8.39, 4.05, 8.07, 4.36), .quad(7.74, 4.67, 7.74, 5.27), .line(7.74, 18.73), .quad(7.74, 19.33, 8.07, 19.64), .quad(8.39, 19.95, 9.01, 19.95), .close]
    /// iphone.gen3 Dynamic Island capsule
    static let phoneIsland: [PartPathCmd] = [.move(10.97, 5.76), .quad(10.73, 5.76, 10.57, 5.6), .quad(10.4, 5.44, 10.4, 5.2), .quad(10.4, 4.97, 10.57, 4.81), .quad(10.73, 4.65, 10.97, 4.65), .line(13.05, 4.65), .quad(13.28, 4.65, 13.45, 4.81), .quad(13.61, 4.97, 13.61, 5.2), .quad(13.61, 5.44, 13.45, 5.6), .quad(13.28, 5.76, 13.05, 5.76), .close]
    /// iphone.gen3 home indicator
    static let phoneHomeBar: [PartPathCmd] = [.move(10.17, 19.31), .quad(10.01, 19.31, 9.9, 19.21), .quad(9.8, 19.11, 9.8, 18.95), .quad(9.8, 18.78, 9.9, 18.68), .quad(10.01, 18.58, 10.17, 18.58), .line(13.85, 18.58), .quad(14.01, 18.58, 14.11, 18.68), .quad(14.22, 18.78, 14.22, 18.95), .quad(14.22, 19.11, 14.11, 19.21), .quad(14.01, 19.31, 13.85, 19.31), .close]
    /// radiowaves left outer
    static let waveLeftFar: [PartPathCmd] = [.move(1.63, 17.92), .quad(1.44, 18.13, 1.17, 18.12), .quad(0.89, 18.11, 0.68, 17.87), .quad(-0.41, 16.71, -1.01, 15.2), .quad(-1.61, 13.69, -1.61, 12.0), .quad(-1.61, 10.87, -1.34, 9.82), .quad(-1.07, 8.77, -0.56, 7.84), .quad(-0.05, 6.9, 0.68, 6.13), .quad(0.89, 5.89, 1.17, 5.89), .quad(1.44, 5.88, 1.63, 6.09), .quad(1.81, 6.29, 1.76, 6.54), .quad(1.72, 6.79, 1.52, 7.01), .quad(0.61, 8.01, 0.11, 9.28), .quad(-0.39, 10.56, -0.39, 12.0), .quad(-0.39, 13.45, 0.11, 14.72), .quad(0.61, 16.0, 1.52, 16.99), .quad(1.72, 17.21, 1.76, 17.46), .quad(1.81, 17.71, 1.63, 17.92), .close]
    /// radiowaves left inner
    static let waveLeftNear: [PartPathCmd] = [.move(4.06, 15.43), .quad(3.87, 15.64, 3.59, 15.64), .quad(3.3, 15.63, 3.1, 15.38), .quad(2.52, 14.69, 2.2, 13.82), .quad(1.88, 12.96, 1.88, 12.0), .quad(1.88, 11.04, 2.2, 10.18), .quad(2.52, 9.31, 3.1, 8.62), .quad(3.3, 8.37, 3.59, 8.37), .quad(3.87, 8.36, 4.06, 8.57), .quad(4.24, 8.77, 4.19, 9.02), .quad(4.14, 9.26, 3.96, 9.49), .quad(3.53, 9.99, 3.32, 10.64), .quad(3.1, 11.29, 3.1, 12.0), .quad(3.1, 12.72, 3.32, 13.36), .quad(3.53, 14.01, 3.96, 14.51), .quad(4.14, 14.74, 4.19, 14.99), .quad(4.24, 15.23, 4.06, 15.43), .close]
    /// radiowaves right outer
    static let waveRightFar: [PartPathCmd] = [.move(22.38, 17.92), .quad(22.19, 17.71, 22.24, 17.46), .quad(22.28, 17.21, 22.48, 16.99), .quad(23.39, 16.0, 23.89, 14.72), .quad(24.39, 13.45, 24.39, 12.0), .quad(24.39, 10.56, 23.89, 9.28), .quad(23.39, 8.01, 22.48, 7.01), .quad(22.28, 6.79, 22.24, 6.54), .quad(22.19, 6.29, 22.38, 6.09), .quad(22.56, 5.88, 22.83, 5.89), .quad(23.11, 5.89, 23.33, 6.13), .quad(24.05, 6.9, 24.56, 7.84), .quad(25.07, 8.77, 25.34, 9.82), .quad(25.61, 10.87, 25.61, 12.0), .quad(25.61, 13.69, 25.01, 15.2), .quad(24.42, 16.71, 23.33, 17.87), .quad(23.11, 18.11, 22.83, 18.12), .quad(22.56, 18.13, 22.38, 17.92), .close]
    /// radiowaves right inner
    static let waveRightNear: [PartPathCmd] = [.move(19.94, 15.43), .quad(19.76, 15.23, 19.81, 14.99), .quad(19.86, 14.74, 20.04, 14.51), .quad(20.48, 14.01, 20.69, 13.36), .quad(20.9, 12.72, 20.9, 12.0), .quad(20.9, 11.29, 20.69, 10.64), .quad(20.48, 9.99, 20.04, 9.49), .quad(19.86, 9.26, 19.81, 9.02), .quad(19.76, 8.77, 19.94, 8.57), .quad(20.13, 8.36, 20.41, 8.37), .quad(20.7, 8.37, 20.91, 8.62), .quad(21.49, 9.31, 21.81, 10.18), .quad(22.13, 11.04, 22.13, 12.0), .quad(22.13, 12.96, 21.81, 13.82), .quad(21.49, 14.69, 20.91, 15.38), .quad(20.7, 15.63, 20.41, 15.64), .quad(20.13, 15.64, 19.94, 15.43), .close]
    /// platter.filled.top.iphone: the expanded island (a Live Activity)
    static let phonePlatter: [PartPathCmd] = [.move(9.65, 7.79), .quad(9.29, 7.79, 9.08, 7.57), .quad(8.86, 7.35, 8.86, 6.98), .line(8.86, 5.98), .quad(8.86, 5.61, 9.08, 5.4), .quad(9.29, 5.18, 9.65, 5.18), .line(14.35, 5.18), .quad(14.71, 5.18, 14.92, 5.4), .quad(15.14, 5.61, 15.14, 5.98), .line(15.14, 6.98), .quad(15.14, 7.35, 14.92, 7.57), .quad(14.71, 7.79, 14.35, 7.79), .close]
}

/// 1.3 Beta (38): the five tab icons, drawn in the system tab bar (UI/AnimatedTabIcons.swift renders each
/// frame into the tab's image). The rest frame IS the SF Symbol the native bar shows for that tab (fill
/// variant: book.fill / chart.bar.fill / sparkles / gearshape.fill / doc.text.fill) — outlines taken from
/// the SF Symbols SVG exports (github.com/brendanballon/sfsymbols-svg), scaled to the size the iOS 26 tab bar
/// draws them (gear 23.7 pt: 0.411 pt per SF unit, measured on a 1.2 (36) screen recording), centred on
/// (12, 12) of a 24 pt grid (1 grid unit = 1 pt). doc.text.fill has no SVG export: traced from the same
/// recording at 3×. 1.3 Beta (40): 设置 (12-tooth gear + spoked wheel + axle) and AI 设置 (magic wand) are
/// our own SF-style designs instead (b40/design.py). Every frame starts and ends on that glyph (no jump on tap); parts stay rigid (moves,
/// turns, whole-part scale / stretch only — never a deformed outline) and inside a 34 pt image.
enum TabBarIcons {
    /// Played size / speed (own knobs; designed at 1 : 1).
    static let amplitude = 1.0
    static let pace = 1.1

    static func icon(_ key: String) -> PartIcon? { table[key] }

    static let played: [String: PartIcon] = table.mapValues { $0.scaled(amplitude: amplitude, pace: pace) }

    static let table: [String: PartIcon] = {
        var all: [String: PartIcon] = [:]
        for icon in icons { all[icon.symbol] = icon }
        return all
    }()

    // MARK: SF glyphs on the tab grid (generated by b38/emit.py)
    /// book.fill left page
    static let bookLeft: [PartPathCmd] = [.move(5.53, 1.76), .quad(6.68, 1.76, 7.74, 2.05), .quad(8.79, 2.35, 9.67, 2.91), .quad(10.54, 3.46, 11.13, 4.26), .quad(11.28, 4.46, 11.32, 4.57), .quad(11.36, 4.67, 11.36, 4.89), .line(11.36, 21.49), .quad(11.36, 21.7, 11.23, 21.82), .quad(11.11, 21.94, 10.92, 21.94), .quad(10.72, 21.94, 10.53, 21.78), .quad(9.97, 21.3, 9.25, 20.92), .quad(8.52, 20.54, 7.67, 20.32), .quad(6.83, 20.11, 5.88, 20.11), .quad(4.41, 20.11, 3.02, 20.57), .quad(1.62, 21.04, 0.57, 21.99), .quad(0.41, 22.11, 0.25, 22.18), .quad(0.09, 22.24, -0.11, 22.24), .quad(-0.47, 22.24, -0.68, 22.04), .quad(-0.88, 21.84, -0.88, 21.5), .line(-0.88, 5.58), .quad(-0.88, 5.3, -0.86, 5.16), .quad(-0.84, 5.02, -0.75, 4.85), .quad(-0.16, 3.87, 0.84, 3.18), .quad(1.84, 2.49, 3.06, 2.12), .quad(4.28, 1.76, 5.53, 1.76), .close]
    /// book.fill right page
    static let bookRight: [PartPathCmd] = [.move(18.48, 1.76), .quad(19.73, 1.76, 20.94, 2.12), .quad(22.16, 2.49, 23.17, 3.18), .quad(24.17, 3.87, 24.75, 4.85), .quad(24.85, 5.01, 24.87, 5.15), .quad(24.88, 5.3, 24.88, 5.58), .line(24.88, 21.5), .quad(24.88, 21.84, 24.68, 22.04), .quad(24.48, 22.24, 24.11, 22.24), .quad(23.92, 22.24, 23.75, 22.18), .quad(23.59, 22.11, 23.44, 21.99), .quad(22.38, 21.04, 20.99, 20.57), .quad(19.59, 20.11, 18.12, 20.11), .quad(17.18, 20.11, 16.33, 20.32), .quad(15.48, 20.54, 14.75, 20.92), .quad(14.03, 21.3, 13.47, 21.78), .quad(13.29, 21.94, 13.08, 21.94), .quad(12.9, 21.94, 12.78, 21.82), .quad(12.65, 21.7, 12.65, 21.49), .line(12.65, 4.89), .quad(12.65, 4.67, 12.69, 4.57), .quad(12.72, 4.46, 12.87, 4.26), .quad(13.47, 3.46, 14.34, 2.91), .quad(15.21, 2.35, 16.27, 2.05), .quad(17.33, 1.76, 18.48, 1.76), .close]
    /// chart.bar.fill bar 1
    static let barLow: [PartPathCmd] = [.move(0.1, 22.63), .quad(-1.01, 22.63, -1.58, 22.08), .quad(-2.14, 21.54, -2.14, 20.45), .line(-2.14, 10.15), .quad(-2.14, 9.06, -1.58, 8.52), .quad(-1.01, 7.98, 0.1, 7.98), .line(3.53, 7.98), .quad(4.65, 7.98, 5.21, 8.52), .quad(5.78, 9.06, 5.78, 10.15), .line(5.78, 20.45), .quad(5.78, 21.54, 5.21, 22.08), .quad(4.65, 22.63, 3.53, 22.63), .close]
    /// chart.bar.fill bar 2
    static let barMid: [PartPathCmd] = [.move(10.28, 22.63), .quad(9.17, 22.63, 8.6, 22.08), .quad(8.04, 21.54, 8.04, 20.45), .line(8.04, 6.86), .quad(8.04, 5.78, 8.6, 5.23), .quad(9.17, 4.68, 10.28, 4.68), .line(13.7, 4.68), .quad(14.82, 4.68, 15.39, 5.23), .quad(15.96, 5.78, 15.96, 6.86), .line(15.96, 20.45), .quad(15.96, 21.54, 15.39, 22.08), .quad(14.82, 22.63, 13.7, 22.63), .close]
    /// chart.bar.fill bar 3
    static let barHigh: [PartPathCmd] = [.move(20.46, 22.63), .quad(19.35, 22.63, 18.78, 22.08), .quad(18.21, 21.54, 18.21, 20.45), .line(18.21, 3.55), .quad(18.21, 2.46, 18.78, 1.92), .quad(19.35, 1.37, 20.46, 1.37), .line(23.88, 1.37), .quad(25.0, 1.37, 25.57, 1.92), .quad(26.14, 2.46, 26.14, 3.55), .line(26.14, 20.45), .quad(26.14, 21.54, 25.57, 22.08), .quad(25.0, 22.63, 23.88, 22.63), .close]
    /// doc.text.fill (no SVG export): page with the top-right corner cut, traced at 3× from the native bar.
    static let docPage: [PartPathCmd] = [.move(4.33, 0), .line(10.7, 0), .quad(11.5, 0, 11.5, 0.8), .line(11.5, 9.0),
                                         .quad(11.5, 10, 12.5, 10), .line(20.87, 10), .quad(21.67, 10, 21.67, 10.8),
                                         .line(21.67, 22), .quad(21.67, 24, 19.67, 24), .line(4.33, 24),
                                         .quad(2.33, 24, 2.33, 22), .line(2.33, 2), .quad(2.33, 0, 4.33, 0), .close]
    /// doc.text.fill folded corner (a rounded right triangle beside the cut).
    static let docFold: [PartPathCmd] = [.move(12.67, 1.2), .quad(12.67, 0.33, 13.3, 0.93), .line(21.07, 8.26),
                                         .quad(21.67, 8.83, 20.8, 8.83), .line(13.47, 8.83), .quad(12.67, 8.83, 12.67, 8.03), .close]

    // MARK: 1.3 Beta (43) Apple 设置式「三辐轮 + 柔齿圈」— generated for the 24 pt tab grid
    /// Outer 12-tooth gear: soft, round-topped teeth.
    static let gearBOuter: [PartPathCmd] = [.move(12.00, 2.93), .line(12.16, 2.93), .line(12.32, 2.93), .line(12.47, 2.94), .line(12.63, 2.95), .line(12.80, 2.86), .line(12.99, 2.54), .line(13.22, 2.09), .line(13.46, 1.62), .line(13.70, 1.24), .line(13.93, 1.08), .line(14.12, 1.10), .line(14.31, 1.14), .line(14.50, 1.18), .line(14.69, 1.23), .line(14.87, 1.28), .line(15.06, 1.33), .line(15.25, 1.39), .line(15.43, 1.44), .line(15.61, 1.50), .line(15.79, 1.58), .line(15.90, 1.83), .line(15.93, 2.28), .line(15.90, 2.81), .line(15.87, 3.31), .line(15.88, 3.69), .line(15.98, 3.84), .line(16.12, 3.91), .line(16.26, 3.99), .line(16.40, 4.06), .line(16.54, 4.14), .line(16.67, 4.22), .line(16.81, 4.30), .line(16.94, 4.39), .line(17.07, 4.48), .line(17.26, 4.49), .line(17.59, 4.30), .line(18.01, 4.02), .line(18.45, 3.74), .line(18.85, 3.54), .line(19.13, 3.50), .line(19.28, 3.62), .line(19.43, 3.75), .line(19.57, 3.88), .line(19.71, 4.02), .line(19.85, 4.15), .line(19.98, 4.29), .line(20.12, 4.43), .line(20.25, 4.57), .line(20.38, 4.72), .line(20.50, 4.87), .line(20.46, 5.15), .line(20.26, 5.55), .line(19.98, 5.99), .line(19.70, 6.41), .line(19.51, 6.74), .line(19.52, 6.93), .line(19.61, 7.06), .line(19.70, 7.19), .line(19.78, 7.33), .line(19.86, 7.46), .line(19.94, 7.60), .line(20.01, 7.74), .line(20.09, 7.88), .line(20.16, 8.02), .line(20.31, 8.12), .line(20.69, 8.13), .line(21.19, 8.10), .line(21.72, 8.07), .line(22.17, 8.10), .line(22.42, 8.21), .line(22.50, 8.39), .line(22.56, 8.57), .line(22.61, 8.75), .line(22.67, 8.94), .line(22.72, 9.13), .line(22.77, 9.31), .line(22.82, 9.50), .line(22.86, 9.69), .line(22.90, 9.88), .line(22.92, 10.07), .line(22.76, 10.30), .line(22.38, 10.54), .line(21.91, 10.78), .line(21.46, 11.01), .line(21.14, 11.20), .line(21.05, 11.37), .line(21.06, 11.53), .line(21.07, 11.68), .line(21.07, 11.84), .line(21.07, 12.00), .line(21.07, 12.16), .line(21.07, 12.32), .line(21.06, 12.47), .line(21.05, 12.63), .line(21.14, 12.80), .line(21.46, 12.99), .line(21.91, 13.22), .line(22.38, 13.46), .line(22.76, 13.70), .line(22.92, 13.93), .line(22.90, 14.12), .line(22.86, 14.31), .line(22.82, 14.50), .line(22.77, 14.69), .line(22.72, 14.87), .line(22.67, 15.06), .line(22.61, 15.25), .line(22.56, 15.43), .line(22.50, 15.61), .line(22.42, 15.79), .line(22.17, 15.90), .line(21.72, 15.93), .line(21.19, 15.90), .line(20.69, 15.87), .line(20.31, 15.88), .line(20.16, 15.98), .line(20.09, 16.12), .line(20.01, 16.26), .line(19.94, 16.40), .line(19.86, 16.54), .line(19.78, 16.67), .line(19.70, 16.81), .line(19.61, 16.94), .line(19.52, 17.07), .line(19.51, 17.26), .line(19.70, 17.59), .line(19.98, 18.01), .line(20.26, 18.45), .line(20.46, 18.85), .line(20.50, 19.13), .line(20.38, 19.28), .line(20.25, 19.43), .line(20.12, 19.57), .line(19.98, 19.71), .line(19.85, 19.85), .line(19.71, 19.98), .line(19.57, 20.12), .line(19.43, 20.25), .line(19.28, 20.38), .line(19.13, 20.50), .line(18.85, 20.46), .line(18.45, 20.26), .line(18.01, 19.98), .line(17.59, 19.70), .line(17.26, 19.51), .line(17.07, 19.52), .line(16.94, 19.61), .line(16.81, 19.70), .line(16.67, 19.78), .line(16.54, 19.86), .line(16.40, 19.94), .line(16.26, 20.01), .line(16.12, 20.09), .line(15.98, 20.16), .line(15.88, 20.31), .line(15.87, 20.69), .line(15.90, 21.19), .line(15.93, 21.72), .line(15.90, 22.17), .line(15.79, 22.42), .line(15.61, 22.50), .line(15.43, 22.56), .line(15.25, 22.61), .line(15.06, 22.67), .line(14.87, 22.72), .line(14.69, 22.77), .line(14.50, 22.82), .line(14.31, 22.86), .line(14.12, 22.90), .line(13.93, 22.92), .line(13.70, 22.76), .line(13.46, 22.38), .line(13.22, 21.91), .line(12.99, 21.46), .line(12.80, 21.14), .line(12.63, 21.05), .line(12.47, 21.06), .line(12.32, 21.07), .line(12.16, 21.07), .line(12.00, 21.07), .line(11.84, 21.07), .line(11.68, 21.07), .line(11.53, 21.06), .line(11.37, 21.05), .line(11.20, 21.14), .line(11.01, 21.46), .line(10.78, 21.91), .line(10.54, 22.38), .line(10.30, 22.76), .line(10.07, 22.92), .line(9.88, 22.90), .line(9.69, 22.86), .line(9.50, 22.82), .line(9.31, 22.77), .line(9.13, 22.72), .line(8.94, 22.67), .line(8.75, 22.61), .line(8.57, 22.56), .line(8.39, 22.50), .line(8.21, 22.42), .line(8.10, 22.17), .line(8.07, 21.72), .line(8.10, 21.19), .line(8.13, 20.69), .line(8.12, 20.31), .line(8.02, 20.16), .line(7.88, 20.09), .line(7.74, 20.01), .line(7.60, 19.94), .line(7.46, 19.86), .line(7.33, 19.78), .line(7.19, 19.70), .line(7.06, 19.61), .line(6.93, 19.52), .line(6.74, 19.51), .line(6.41, 19.70), .line(5.99, 19.98), .line(5.55, 20.26), .line(5.15, 20.46), .line(4.87, 20.50), .line(4.72, 20.38), .line(4.57, 20.25), .line(4.43, 20.12), .line(4.29, 19.98), .line(4.15, 19.85), .line(4.02, 19.71), .line(3.88, 19.57), .line(3.75, 19.43), .line(3.62, 19.28), .line(3.50, 19.13), .line(3.54, 18.85), .line(3.74, 18.45), .line(4.02, 18.01), .line(4.30, 17.59), .line(4.49, 17.26), .line(4.48, 17.07), .line(4.39, 16.94), .line(4.30, 16.81), .line(4.22, 16.67), .line(4.14, 16.54), .line(4.06, 16.40), .line(3.99, 16.26), .line(3.91, 16.12), .line(3.84, 15.98), .line(3.69, 15.88), .line(3.31, 15.87), .line(2.81, 15.90), .line(2.28, 15.93), .line(1.83, 15.90), .line(1.58, 15.79), .line(1.50, 15.61), .line(1.44, 15.43), .line(1.39, 15.25), .line(1.33, 15.06), .line(1.28, 14.87), .line(1.23, 14.69), .line(1.18, 14.50), .line(1.14, 14.31), .line(1.10, 14.12), .line(1.08, 13.93), .line(1.24, 13.70), .line(1.62, 13.46), .line(2.09, 13.22), .line(2.54, 12.99), .line(2.86, 12.80), .line(2.95, 12.63), .line(2.94, 12.47), .line(2.93, 12.32), .line(2.93, 12.16), .line(2.93, 12.00), .line(2.93, 11.84), .line(2.93, 11.68), .line(2.94, 11.53), .line(2.95, 11.37), .line(2.86, 11.20), .line(2.54, 11.01), .line(2.09, 10.78), .line(1.62, 10.54), .line(1.24, 10.30), .line(1.08, 10.07), .line(1.10, 9.88), .line(1.14, 9.69), .line(1.18, 9.50), .line(1.23, 9.31), .line(1.28, 9.13), .line(1.33, 8.94), .line(1.39, 8.75), .line(1.44, 8.57), .line(1.50, 8.39), .line(1.58, 8.21), .line(1.83, 8.10), .line(2.28, 8.07), .line(2.81, 8.10), .line(3.31, 8.13), .line(3.69, 8.12), .line(3.84, 8.02), .line(3.91, 7.88), .line(3.99, 7.74), .line(4.06, 7.60), .line(4.14, 7.46), .line(4.22, 7.33), .line(4.30, 7.19), .line(4.39, 7.06), .line(4.48, 6.93), .line(4.49, 6.74), .line(4.30, 6.41), .line(4.02, 5.99), .line(3.74, 5.55), .line(3.54, 5.15), .line(3.50, 4.87), .line(3.62, 4.72), .line(3.75, 4.57), .line(3.88, 4.43), .line(4.02, 4.29), .line(4.15, 4.15), .line(4.29, 4.02), .line(4.43, 3.88), .line(4.57, 3.75), .line(4.72, 3.62), .line(4.87, 3.50), .line(5.15, 3.54), .line(5.55, 3.74), .line(5.99, 4.02), .line(6.41, 4.30), .line(6.74, 4.49), .line(6.93, 4.48), .line(7.06, 4.39), .line(7.19, 4.30), .line(7.33, 4.22), .line(7.46, 4.14), .line(7.60, 4.06), .line(7.74, 3.99), .line(7.88, 3.91), .line(8.02, 3.84), .line(8.12, 3.69), .line(8.13, 3.31), .line(8.10, 2.81), .line(8.07, 2.28), .line(8.10, 1.83), .line(8.21, 1.58), .line(8.39, 1.50), .line(8.57, 1.44), .line(8.75, 1.39), .line(8.94, 1.33), .line(9.13, 1.28), .line(9.31, 1.23), .line(9.50, 1.18), .line(9.69, 1.14), .line(9.88, 1.10), .line(10.07, 1.08), .line(10.30, 1.24), .line(10.54, 1.62), .line(10.78, 2.09), .line(11.01, 2.54), .line(11.20, 2.86), .line(11.37, 2.95), .line(11.53, 2.94), .line(11.68, 2.93), .line(11.84, 2.93), .close]
    /// Inner three-spoke wheel rim (outer disc, then erased inside).
    static let gearBRim: [PartPathCmd] = [.circle(cx: 12.0, cy: 12.0, r: 7.1)]
    /// Three rounded spokes at 0° / 120° / 240° (one points right, two to the left, like Apple 设置).
    static let gearBSpokes: [PartPathCmd] = [.move(13.55, 11.20), .line(18.65, 11.20), .quad(19.45, 12.00, 18.65, 12.80), .line(13.55, 12.80), .quad(12.75, 12.00, 13.55, 11.20), .close, .move(11.92, 13.74), .line(9.37, 18.16), .quad(8.28, 18.45, 7.98, 17.36), .line(10.53, 12.94), .quad(11.62, 12.65, 11.92, 13.74), .close, .move(10.53, 11.06), .line(7.98, 6.64), .quad(8.27, 5.55, 9.37, 5.84), .line(11.92, 10.26), .quad(11.62, 11.35, 10.53, 11.06), .close]

    /// Wand: the slanted stick (grip end rounded) and its short tip piece, one path.
    static let wandStick: [PartPathCmd] = [.move(5.3, 21.1), .quad(4.1, 22.3, 2.9, 21.1), .line(2.9, 21.1), .quad(1.7, 19.9, 2.9, 18.7), .line(8.7, 12.9), .quad(9.02, 12.58, 9.34, 12.9), .line(11.1, 14.66), .quad(11.42, 14.98, 11.1, 15.3), .close, .move(12.41, 13.99), .quad(12.09, 14.31, 11.77, 13.99), .line(10.01, 12.23), .quad(9.69, 11.91, 10.01, 11.59), .line(10.96, 10.63), .quad(11.6, 10.0, 12.23, 10.63), .line(13.37, 11.77), .quad(14.0, 12.4, 13.37, 13.04), .close]
    /// Wand: four-pointed star at the tip, centre (16.9, 7.1), r 5.7.
    static let wandStar: [PartPathCmd] = [.move(16.9, 1.4), .quad(17.81, 6.19, 22.6, 7.1), .quad(17.81, 8.01, 16.9, 12.8), .quad(15.99, 8.01, 11.2, 7.1), .quad(15.99, 6.19, 16.9, 1.4), .close]
    /// Wand: small star, upper left.
    static let wandDotA: [PartPathCmd] = [.move(6.0, 2.7), .quad(6.45, 5.05, 8.8, 5.5), .quad(6.45, 5.95, 6.0, 8.3), .quad(5.55, 5.95, 3.2, 5.5), .quad(5.55, 5.05, 6.0, 2.7), .close]
    /// Wand: small star, lower right.
    static let wandDotB: [PartPathCmd] = [.move(20.5, 15.2), .quad(20.85, 17.05, 22.7, 17.4), .quad(20.85, 17.75, 20.5, 19.6), .quad(20.15, 17.75, 18.3, 17.4), .quad(20.15, 17.05, 20.5, 15.2), .close]

    /// 1.3 Beta (43) 设置 gear: lively Telegram-style squash, overshoot and rebound.
    /// Outer 12-tooth ring turns clockwise past six teeth to +204°, rebounds −14° and wobbles home at +180° (= 0°).
    private static let gearBTurn = T(0, w(0.04), o(-12, 0.09), o(204, 0.28), o(168, 0.13), o(187, 0.10), o(177, 0.08), o(180, 0.07), l(0, 0.001))
    /// Jelly squash / stretch while spinning (all channels share the same key times).
    private static let gearBSX = T(1, w(0.04), o(0.86, 0.09), o(1.12, 0.28), o(0.94, 0.13), o(1.045, 0.10), o(0.985, 0.08), o(1, 0.07))
    private static let gearBSY = T(1, w(0.04), o(0.82, 0.09), o(0.94, 0.28), o(1.07, 0.13), o(0.965, 0.10), o(1.012, 0.08), o(1, 0.07))
    /// Inner three-spoke wheel starts 40 ms later, counter-clockwise past one spoke pitch to −142°, rebounds to −106°,
    /// and settles at −120° (a 120° turn = identical pose, so the 1 ms snap to 0 is invisible).
    private static let gearBInnerTurn = T(0, w(0.08), o(-14, 0.08), o(-142, 0.15), o(-106, 0.13), o(-126, 0.11), o(-118, 0.09), o(-120, 0.15), l(0, 0.001))
    private static let gearBInnerPulse = T(1, w(0.08), o(0.84, 0.08), o(1.08, 0.15), o(0.93, 0.13), o(1.05, 0.11), o(0.98, 0.09), o(1, 0.15))
    /// Centre axle: shrinks in the wind-up, pops to 1.42×, dips and bounces once more.
    private static let gearBHubPop = T(1, w(0.10), o(0.65, 0.08), o(1.42, 0.12), o(0.88, 0.10), o(1.16, 0.08), o(0.96, 0.07), o(1, 0.24))
    /// 魔法棒: wind back −10°, flick +16°, bounce home (pivot = the grip).
    private static let wandSwing = T(0, o(-10, 0.13), o(16, 0.11), bo(0, 0.46))
    /// The tip star rides the swinging stick.
    private static let wandTip = orbit(wandSwing, point: (16.9, 7.1), pivot: (4.2, 19.8))

    /// 日志 page motion shared by every part of the page (pivot = the page's bottom edge).
    private static let docSquash = T(1, o(0.86, 0.1), sp(1, 0.4))
    private static let docWiden = T(1, o(1.06, 0.1), sp(1, 0.4))
    private static let docLift = T(0, w(0.1), o(-2.2, 0.12), sp(0, 0.4))

    static let icons: [PartIcon] = [
        // 课程 — the two pages fold in to the spine, spring open like wings with a flap, two sparks fly out.
        PartIcon(symbol: "tab.book", parts: [
            part("左页", bookLeft, .fill, pivot: (11.36, 12),
                 [.sx: T(1, o(0.16, 0.1), w(0.04), sp(1, 0.5)),
                  .y: T(0, o(1.4, 0.1), o(-2.4, 0.14), sp(0, 0.42)),
                  .rotation: T(0, w(0.22), o(-9, 0.12), sp(0, 0.42))]),
            part("右页", bookRight, .fill, pivot: (12.65, 12),
                 [.sx: T(1, o(0.16, 0.1), w(0.1), sp(1, 0.5)),
                  .y: T(0, o(1.4, 0.1), o(-2.4, 0.14), sp(0, 0.42)),
                  .rotation: T(0, w(0.28), o(9, 0.12), sp(0, 0.42))]),
            part("左光点", star(6.4, -1.2, 1.5), .fill, pivot: (6.4, -1.2), rest: 0,
                 [.opacity: T(0, w(0.2), l(1, 0.04), w(0.22), l(0, 0.16)), .x: T(5.6, w(0.2), o(0, 0.34)),
                  .y: T(9, w(0.2), o(0, 0.34)), .scale: T(0.3, w(0.2), sp(1, 0.3), w(0.1), o(0.4, 0.12), l(1, 0.001))]),
            part("右光点", star(17.8, -2, 1.9), .fill, pivot: (17.8, -2), rest: 0,
                 [.opacity: T(0, w(0.26), l(1, 0.04), w(0.22), l(0, 0.16)), .x: T(-5.8, w(0.26), o(0, 0.34)),
                  .y: T(9.8, w(0.26), o(0, 0.34)), .rotation: T(-90, w(0.26), o(0, 0.4)),
                  .scale: T(0.3, w(0.26), sp(1, 0.3), w(0.1), o(0.4, 0.12), l(1, 0.001))]),
        ], summary: "两页书先往书脊合拢，再像翅膀一样先后弹开、扇一下，书一沉一跳，书脊上方迸出两颗小星"),
        // 进度 — the bars drop, grow back one after another with a spring, then bounce like an equaliser.
        PartIcon(symbol: "tab.chart", parts: [
            part("左柱", barLow, .fill, pivot: (1.82, 22.63),
                 [.sy: T(1, o(0.3, 0.1), sp(1, 0.42), w(0.12), o(0.8, 0.08), sp(1, 0.3))]),
            part("中柱", barMid, .fill, pivot: (12, 22.63),
                 [.sy: T(1, o(0.3, 0.1), w(0.07), sp(1, 0.42), w(0.12), o(0.8, 0.08), sp(1, 0.3))]),
            part("右柱", barHigh, .fill, pivot: (22.18, 22.63),
                 [.sy: T(1, o(0.3, 0.1), w(0.14), sp(1, 0.42), w(0.12), o(0.8, 0.08), sp(1, 0.3))]),
        ], summary: "三根柱子一起往下一缩，再从左到右依次弹着长高，最后像均衡器一样再一根接一根跳一下"),
        // 设置 — 1.3 Beta (43) Apple-style 12-tooth soft ring + 3-spoke inner wheel + hub.
        // Same PartIcon pipeline / 120 fps cache / rhythm as every other tab icon; played ≈ 0.87 s.
        // Outer: squash to 0.86/0.82, spin +204° by 0.41 s, rebound 168°, wobble 187° / 177° and settle 180° (six teeth).
        // Inner (starts 0.08 s): −142° by 0.31 s, rebound −106°, settle −120° (one spoke pitch).
        // Hub starts 0.10 s, pops 1.42× then bounces. Last 1 ms snaps rotations to 0.
        PartIcon(symbol: "tab.gear", parts: [
            part("外齿圈", gearBOuter, .fill, [.rotation: gearBTurn, .sx: gearBSX, .sy: gearBSY]),
            part("外圈镂空", [.circle(cx: 12.0, cy: 12.0, r: 7.95)], .erase, [.rotation: gearBTurn, .sx: gearBSX, .sy: gearBSY]),
            part("内轮轮缘", gearBRim, .fill, [.rotation: gearBInnerTurn, .scale: gearBInnerPulse]),
            part("内轮镂空", [.circle(cx: 12.0, cy: 12.0, r: 5.9)], .erase, [.rotation: gearBInnerTurn, .scale: gearBInnerPulse]),
            part("三根辐条", gearBSpokes, .fill, [.rotation: gearBInnerTurn, .scale: gearBInnerPulse]),
            part("轴承间隙", [.circle(cx: 12.0, cy: 12.0, r: 1.55)], .erase, [.rotation: gearBInnerTurn, .scale: gearBInnerPulse]),
            part("中心轴", [.circle(cx: 12.0, cy: 12.0, r: 1.14)], .fill, [.rotation: gearBInnerTurn, .scale: gearBHubPop]),
        ], summary: "齿轮先往左一沉、压扁蓄力，再弹起来顺时针转过六个齿、拉宽压扁；三辐内轮晚一点反向更快转一辐间距，冲过头后两轮一起回弹抖两下，中心轴缩下去再弹出来，最后落回和静止一模一样的姿态"),
        // AI 设置 — 1.3 Beta (40) magic wand. Design time (×1.1 played ≈ 0.83 s): stick winds back −10° (0–0.13),
        // flicks +16° (0.13–0.24), bounces home by 0.70 · tip star rides the tip, crouches 0.8, flashes 1.32 with a
        // +90° spin (4-point star: same look) and bounces back · the two small stars shrink away, burst from the tip
        // 50 ms apart (0.22 / 0.27), fly out on arcs and fade, then pop back home (0.50 / 0.53 → 0.72 / 0.75).
        PartIcon(symbol: "tab.wand", parts: [
            part("棒身", wandStick, .fill, pivot: (4.2, 19.8), [.rotation: wandSwing]),
            part("尖端星", wandStar, .fill, pivot: (16.9, 7.1),
                 [.scale: T(1, o(0.8, 0.13), o(1.32, 0.12), bo(1, 0.42)), .rotation: T(0, w(0.17), o(90, 0.3), w(0.229), l(0, 0.001)), .x: wandTip.x, .y: wandTip.y]),
            part("星点甲", wandDotA, .fill, pivot: (6, 5.5),
                 [.scale: T(1, w(0.02), o(0, 0.08), w(0.12), l(0.5, 0.001), o(1, 0.08), l(0.55, 0.16), w(0.039), l(0, 0.001), bo(1, 0.22)), .x: T(0, w(0.22), l(13.885, 0.001), l(19, 0.24), w(0.039), l(0, 0.001)), .y: T(0, w(0.22), l(5.55, 0.001), o(-5.3, 0.24), w(0.039), l(0, 0.001)), .opacity: T(1, w(0.3), l(0, 0.161), w(0.041), l(1, 0.001))]),
            part("星点乙", wandDotB, .fill, pivot: (20.5, 17.4),
                 [.scale: T(1, w(0.05), o(0, 0.08), w(0.14), l(0.5, 0.001), o(1, 0.08), l(0.55, 0.16), w(0.019), l(0, 0.001), bo(1, 0.22)), .x: T(0, w(0.27), l(-1.824, 0.001), o(5.5, 0.24), w(0.019), l(0, 0.001)), .y: T(0, w(0.27), l(-8.232, 0.001), e(4.1, 0.24), w(0.019), l(0, 0.001)), .opacity: T(1, w(0.35), l(0, 0.161), w(0.021), l(1, 0.001))]),
        ], summary: "魔法棒先往后蓄力一转，再快速一挥、过头回弹，尖端的星星跟着一闪放大，两颗小星点一前一后从尖端迸出、沿弧线飞出淡去，再回到原位"),
        // 日志 — the page presses down, the folded corner tucks in and flips back, the two lines are written
        // again left to right.
        PartIcon(symbol: "tab.doc", parts: [
            part("纸张", docPage, .fill, pivot: (12, 24), [.sy: docSquash, .sx: docWiden, .y: docLift]),
            // The corner rides on the squashed page (same sy, plus the page's offset at the corner's pivot),
            // then tucks in and flips back around its own corner.
            part("折角", docFold, .fill, pivot: (12.67, 8.83),
                 [.sy: docSquash, .y: ride(docSquash, docLift, pointY: 8.83, baseY: 24),
                  .scale: T(1, w(0.06), o(0.25, 0.1), w(0.08), sp(1, 0.42)), .rotation: T(0, w(0.06), o(-40, 0.1), w(0.08), sp(0, 0.42))]),
            // The lines are cut out of the page, so they share its squash / widen / lift exactly (same pivot).
            part("第一行", seg(7.67, 14.83, 16.33, 14.83), .eraseStroke(1.33), pivot: (12, 24),
                 [.sy: docSquash, .sx: docWiden, .y: docLift, .trim: T(1, l(0, 0.08), w(0.14), o(1, 0.24))]),
            part("第二行", seg(7.67, 18.83, 16.33, 18.83), .eraseStroke(1.33), pivot: (12, 24),
                 [.sy: docSquash, .sx: docWiden, .y: docLift,
                  .trim: T(1, l(0, 0.08), w(0.28), o(1, 0.24)), .x: T(0, w(0.6), o(1.2, 0.08), sp(0, 0.28))]),
        ], summary: "纸张往下一压再弹起，右上角折角跟着纸张走、往里一收又翻回来，两行字先消失，再从左到右一行接一行写出"),
    ]
}
