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
}

/// What a part's pose is made of.
enum PartChannel: String, CaseIterable {
    case trim, rotation, x, y, scale, sx, opacity

    var rest: Double {
        switch self {
        case .trim, .scale, .sx, .opacity: return 1
        case .rotation, .x, .y: return 0
        }
    }
}

enum PartCurve: Equatable {
    case linear, easeOut, easeInOut, spring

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
            case .scale, .sx: return v == 0 ? 0 : max(0, 1 + (v - 1) * amplitude)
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
                 scale: value(.scale, at: t), sx: value(.sx, at: t), opacity: value(.opacity, at: t))
    }

    /// The pose the clip ends on (the static icon).
    var rest: PartPose {
        PartPose(trim: 1, rotation: 0, x: 0, y: 0, scale: 1, sx: 1, opacity: restOpacity)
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
                              "platter.filled.top.iphone", "paintbrush.fill", "lock.shield.fill", "info.circle.fill"]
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
                 [.trim: drawIn(0.3, delay: 0.25)]),
            part("后面的头", [.circle(cx: 16.6, cy: 7.6, r: 2.6)], .fill, alpha: 0.55, pivot: (16.6, 7.6),
                 [.scale: popIn(0.3, delay: 0.22), .y: T(0, w(0.5), o(-1.6, 0.1), sp(0, 0.25))]),
            part("前面的身体", [.move(3.2, 19.6), .curve(3.6, 14.4, 15, 14.4, 15.4, 19.6)], bold,
                 [.trim: drawIn(0.35)]),
            part("前面的头", [.circle(cx: 9.3, cy: 8.4, r: 3.3)], .fill, pivot: (9.3, 8.4),
                 [.scale: popIn(0.32, delay: 0.12), .y: T(-3, w(0.12), sp(0, 0.36))]),
        ], summary: "前面的人先画出肩膀、头「啵」地弹出来，后面的人随后探出并点一下头"),
        PartIcon(symbol: "play.circle.fill", parts: [
            part("圆环", [.circle(cx: 12, cy: 12, r: 8.6)], line, [.trim: drawIn(0.45)]),
            part("播放键", [.move(10, 8.2), .line(16.4, 12), .line(10, 15.8), .close], .fill, pivot: (12.2, 12),
                 [.scale: popIn(0.35, delay: 0.2), .rotation: T(-90, w(0.2), sp(0, 0.4)),
                  .opacity: T(1, w(0.6), l(0, 0.06), w(0.16), l(1, 0.06))]),
            part("暂停左", [.rrect(x: 9.2, y: 8.3, w: 2.2, h: 7.4, r: 0.8)], .fill, rest: 0,
                 [.opacity: T(0, w(0.6), l(1, 0.06), w(0.16), l(0, 0.06)), .y: T(0, w(0.6), o(-1, 0.08), sp(0, 0.14))]),
            part("暂停右", [.rrect(x: 12.6, y: 8.3, w: 2.2, h: 7.4, r: 0.8)], .fill, rest: 0,
                 [.opacity: T(0, w(0.6), l(1, 0.06), w(0.16), l(0, 0.06)), .y: T(0, w(0.64), o(-1, 0.08), sp(0, 0.12))]),
        ], summary: "圆环沿一圈画出，播放键转着弹进来，变成暂停（两条竖杠先后跳一下）再变回播放"),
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
        PartIcon(symbol: "platter.filled.top.iphone", parts: [
            part("机身", [.rrect(x: 6, y: 2.5, w: 12, h: 19, r: 3.2)], line, pivot: (12, 21.5),
                 [.trim: drawIn(0.45), .scale: T(1, w(0.6), o(0.93, 0.07), sp(1, 0.22))]),
            part("灵动岛", [.rrect(x: 9.6, y: 4.9, w: 4.8, h: 2, r: 1)], .fill, pivot: (12, 5.9),
                 [.scale: popIn(0.2, delay: 0.25), .sx: T(1, w(0.35), o(1.6, 0.14), sp(1, 0.36)), .y: T(0, w(0.35), o(0.6, 0.14), sp(0, 0.3))]),
            part("横条", [.move(10.2, 19), .line(13.8, 19)], thin, [.trim: drawIn(0.18, delay: 0.4)]),
        ], summary: "手机外框沿边画出，灵动岛弹出后向两边展开再缩回，底部横条划出，机身轻轻一震"),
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
                 [.trim: drawIn(0.4), .scale: T(1, w(0.62), o(0.92, 0.07), sp(1, 0.25))]),
            part("锁身", [.rrect(x: 8.8, y: 11.2, w: 6.4, h: 5.2, r: 1.2)], .fill, pivot: (12, 13.8), [.scale: popIn(0.3, delay: 0.25)]),
            part("锁梁", [.move(10.2, 11.4), .line(10.2, 9.6), .arc(cx: 12, cy: 9.6, r: 1.8, from: 180, to: 360), .line(13.8, 11.4)],
                 PartStyle.stroke(1.7), pivot: (13.8, 11.4),
                 [.y: T(0, w(0.3), o(-2.6, 0.14), w(0.12), e(0.4, 0.07), sp(0, 0.2)), .rotation: T(0, w(0.38), o(-28, 0.1), w(0.06), e(0, 0.08))]),
        ], summary: "盾牌沿边画出，锁身弹出，锁梁向上弹开、转出去，再「咔」地扣回，整面盾一震"),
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
        PartIcon(symbol: "arrow.clockwise", parts: [
            part("圆弧", [.arc(cx: 12, cy: 12.6, r: 7.6, from: -30, to: 270)], line, pivot: (12, 12.6),
                 [.trim: drawIn(0.4), .rotation: T(0, w(0.3), o(-20, 0.1), e(360, 0.5), l(0, 0.001))]),
            part("箭头", [.move(9.2, 2.2), .line(12.3, 5.0), .line(9.2, 7.8)], line, pivot: (12, 12.6),
                 [.opacity: show(after: 0.35), .rotation: T(0, w(0.3), o(-20, 0.1), e(360, 0.5), l(0, 0.001))]),
        ], summary: "圆弧沿一圈画出、箭头出现，然后往回一拧，整个刷新箭头顺时针转一圈"),
        PartIcon(symbol: "arrow.right", parts: [
            part("箭杆", [.move(4, 12), .line(19, 12)], line, [.trim: drawIn(0.2), .x: T(0, w(0.2), o(-2.2, 0.1), e(4, 0.12), sp(0, 0.35))]),
            part("箭头", [.move(13, 5.8), .line(19.4, 12), .line(13, 18.2)], line,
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
        PartIcon(symbol: "arrow.up.and.down.circle.fill", parts: [
            part("圆环", [.circle(cx: 12, cy: 12, r: 8.8)], line, [.trim: drawIn(0.42)]),
            part("上箭头", arrow(12, 11, 12, 5.4, head: 2.8), line, [.y: T(0, w(0.22), o(-2.6, 0.12), sp(0, 0.34))]),
            part("下箭头", arrow(12, 13, 12, 18.6, head: 2.8), line, [.y: T(0, w(0.32), o(2.6, 0.12), sp(0, 0.34))]),
        ], summary: "圆环画一圈，上箭头向上一弹，下箭头接着向下一弹，像被手指甩动"),
        PartIcon(symbol: "arrow.up.and.down.text.horizontal", parts: [
            part("双向箭头", arrow(6, 12, 6, 3.5, head: 2.6) + arrow(6, 12, 6, 20.5, head: 2.6), line,
                 [.trim: drawIn(0.3), .y: T(0, w(0.3), o(1.5, 0.08), o(-2.4, 0.12), sp(0, 0.3))]),
            part("第一行", seg(11, 7, 20.5, 7), line, [.x: enter(5, 0.12), .opacity: show(after: 0.12)]),
            part("第二行", seg(11, 12, 20.5, 12), line, [.x: enter(5, 0.2), .opacity: show(after: 0.2)]),
            part("第三行", seg(11, 17, 17.5, 17), line, [.x: enter(5, 0.28), .opacity: show(after: 0.28)]),
        ], summary: "左边的上下箭头画出后先下蹲再向上一滑，右边三行文字依次从右侧滑进来"),
        PartIcon(symbol: "arrow.up.left.and.arrow.down.right", parts: [
            part("左上箭头", arrow(10.8, 10.8, 4.4, 4.4, head: 3.4), line,
                 [.x: T(0, w(0.1), o(2.4, 0.12), o(-1.6, 0.12), sp(0, 0.3)), .y: T(0, w(0.1), o(2.4, 0.12), o(-1.6, 0.12), sp(0, 0.3))]),
            part("右下箭头", arrow(13.2, 13.2, 19.6, 19.6, head: 3.4), line,
                 [.x: T(0, w(0.16), o(-2.4, 0.12), o(1.6, 0.12), sp(0, 0.3)), .y: T(0, w(0.16), o(-2.4, 0.12), o(1.6, 0.12), sp(0, 0.3))]),
            part("中心点", [dot(12, 12, 1.1)], .fill, pivot: (12, 12), [.scale: T(0, w(0.18), sp(1, 0.25), w(0.1), o(0, 0.1), sp(1, 0.2))]),
        ], summary: "两个箭头先向中心收拢，再一前一后向外放大展开，中间的小点一闪"),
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
                 [.scale: popIn(0.32), .y: hop(0.3, 1.8)]),
            part("右气泡", [.rrect(x: 9.5, y: 10, w: 12.5, h: 9, r: 3.6), .move(19.5, 18.5), .line(20.4, 21.8), .line(16, 18.6), .close], .fill, alpha: 0.65,
                 pivot: (20, 20), [.scale: popIn(0.32, delay: 0.18), .rotation: swing(0.4, 8)]),
        ], summary: "左边气泡先弹出并跳一下，右边气泡接着弹出、回一下头，像一来一回对话"),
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
        PartIcon(symbol: "clock.arrow.circlepath", parts: [
            part("环形箭头", arcPath(12, 12, 9, 200, 500), thin, [.trim: drawIn(0.45)]),
            part("箭头尖", [.move(1.6, 8.4), .line(3.6, 11.4), .line(6.6, 9.6)], thin, [.opacity: show(after: 0.42)]),
            part("时针", seg(12, 12, 12, 7.4), line, [.rotation: T(0, w(0.2), e(-360, 0.55), l(0, 0.001))]),
            part("分针", seg(12, 12, 15, 14), line, pivot: (12, 12), [.rotation: T(0, w(0.2), e(-720, 0.55), l(0, 0.001))]),
            part("轴心", [dot(12, 12, 1.1)], .fill, pivot: (12, 12), [.scale: T(1, w(0.72), o(1.6, 0.08), sp(1, 0.22))]),
        ], summary: "环形箭头逐笔画出，表针倒着转一圈，轴心最后一弹，像回到过去"),
    ]

    private static let extraB: [PartIcon] = [
        PartIcon(symbol: "dock.arrow.down.rectangle", parts: [
            part("外框", [.rrect(x: 3, y: 3.5, w: 18, h: 17, r: 3)], line, [.trim: drawIn(0.4)]),
            part("向下箭头", arrow(12, 6, 12, 13.2, head: 3), line, [.y: T(0, w(0.2), o(-2, 0.1), e(2.6, 0.12), sp(0, 0.3)), .opacity: show(after: 0.15)]),
            part("底栏", seg(6.5, 17, 17.5, 17), bold, pivot: (12, 17), [.sx: T(1, w(0.42), o(0.6, 0.08), sp(1, 0.3))]),
        ], summary: "外框画出，箭头先往上一提再猛地压下去，底栏被压得一收再弹开"),
        PartIcon(symbol: "forward.end.fill", parts: [
            part("三角", poly([(4, 5.6), (15, 12), (4, 18.4)]), .fill, [.x: T(-6, sp(0, 0.4)), .opacity: T(0, l(1, 0.08))]),
            part("竖线", [.rrect(x: 16.6, y: 5.6, w: 3.2, h: 12.8, r: 1.2)], .fill, pivot: (18.2, 12), [.x: nudge(2, 0.3), .scale: squash(0.3, 0.9)]),
        ], summary: "三角从左边冲过来撞上竖线，竖线被撞得往右一退再弹回"),
        PartIcon(symbol: "forward.fill", parts: [
            part("左三角", poly([(2.5, 6.4), (11.5, 12), (2.5, 17.6)]), .fill, [.x: T(0, o(-2, 0.1), o(3.5, 0.14), sp(0, 0.34)), .opacity: T(0, l(1, 0.08))]),
            part("右三角", poly([(11.5, 6.4), (20.5, 12), (11.5, 17.6)]), .fill, [.x: T(0, w(0.1), o(-2, 0.1), o(3.5, 0.14), sp(0, 0.34)), .opacity: show(after: 0.08)]),
        ], summary: "两个三角先后后撤再向前冲，一前一后回到原位"),
        PartIcon(symbol: "gauge.with.dots.needle.67percent", parts: [
            part("表盘", arcPath(12, 14, 9, 160, 380), line, [.trim: drawIn(0.4)]),
            part("刻度", [dot(5.8, 13.4, 1), dot(8, 8.6, 1), dot(12, 6.6, 1), dot(16, 8.6, 1)], .fill, [.opacity: T(0, w(0.15), l(1, 0.2))]),
            part("指针", seg(12, 14, 16.6, 9.6), line, pivot: (12, 14), [.rotation: T(-100, w(0.25), o(20, 0.2), sp(0, 0.4))]),
            part("轴心", [dot(12, 14, 1.6)], .fill, pivot: (12, 14), [.scale: popIn(0.25, delay: 0.2)]),
        ], summary: "表盘逐笔画出、刻度亮起，指针从零位甩过头再回弹到位"),
        PartIcon(symbol: "hand.point.up.left.fill", parts: [
            part("手指", seg(14, 13.5, 7, 6.5), PartStyle.stroke(3), [.x: T(0, o(1.8, 0.12), o(-1.6, 0.1), sp(0, 0.3)), .y: T(0, o(1.8, 0.12), o(-1.6, 0.1), sp(0, 0.3))]),
            part("手掌", [.rrect(x: 11, y: 11.5, w: 9, h: 9.5, r: 3.4)], .fill, pivot: (15.5, 16),
                 [.x: T(0, o(1.8, 0.12), o(-1.6, 0.1), sp(0, 0.3)), .y: T(0, o(1.8, 0.12), o(-1.6, 0.1), sp(0, 0.3)), .scale: squash(0.22, 0.9)]),
            part("波纹", arcPath(6, 5.5, 3.2, 0, 360), thin, pivot: (6, 5.5), rest: 0, [.opacity: flash(0.22), .scale: T(0.4, w(0.22), o(1.6, 0.3), l(1, 0.001))]),
        ], summary: "手指先往回收，再朝左上用力一戳，指尖冒出一圈波纹，手掌弹回原位"),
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
        PartIcon(symbol: "hand.tap.fill", parts: [
            part("手指", seg(12, 19, 12, 9.4), PartStyle.stroke(3), [.y: T(0, o(-2.2, 0.12), o(1.6, 0.08), sp(0, 0.3))]),
            part("手掌", [.rrect(x: 8.4, y: 14, w: 9, h: 8, r: 3.2)], .fill, pivot: (12.9, 22),
                 [.y: T(0, o(-2.2, 0.12), o(1.6, 0.08), sp(0, 0.3)), .scale: squash(0.2, 0.9)]),
            part("波纹", arcPath(12, 8, 4.2, 200, 340), thin, pivot: (12, 8), rest: 0,
                 [.opacity: flash(0.22, hold: 0.12), .scale: T(0.5, w(0.22), o(1.5, 0.3), l(1, 0.001))]),
        ], summary: "手指先抬起蓄力，再用力点下去，指尖上方的波纹扩散一次"),
        PartIcon(symbol: "hand.wave.fill", parts: [
            part("手掌", [.rrect(x: 6, y: 9.5, w: 10, h: 12, r: 4)], .fill, pivot: (11, 21.5),
                 [.rotation: T(0, o(-14, 0.14), e(12, 0.18), e(-10, 0.16), e(6, 0.14), sp(0, 0.28)), .scale: T(0.7, sp(1, 0.32))]),
            part("手指", seg(8, 10, 7, 4.5) + seg(10.6, 9.6, 10.4, 3.2) + seg(13.2, 9.6, 13.6, 4) + seg(15.4, 11.5, 17, 7.4), PartStyle.stroke(2.4),
                 pivot: (11, 21.5), [.rotation: T(0, o(-14, 0.14), e(12, 0.18), e(-10, 0.16), e(6, 0.14), sp(0, 0.28)), .scale: T(0.7, sp(1, 0.32))]),
            part("动线一", arcPath(12, 10, 9, -60, -20), thin, rest: 0, [.opacity: flash(0.12, hold: 0.3)]),
            part("动线二", arcPath(12, 10, 9, 200, 240), thin, rest: 0, [.opacity: flash(0.3, hold: 0.3)]),
        ], summary: "手掌绕手腕来回挥两下，两侧的动线一左一右闪现，像打招呼"),
        PartIcon(symbol: "hare.fill", parts: [
            part("身体", [.move(4.5, 17), .curve(4.5, 12, 13, 10.8, 16, 13), .curve(18.4, 15, 16.6, 19, 11, 19), .curve(7.6, 19, 4.5, 19, 4.5, 17), .close],
                 .fill, pivot: (11, 19), [.y: T(0, o(-3, 0.14), sp(0, 0.24), w(0.04), o(-2, 0.12), sp(0, 0.26)), .rotation: T(0, o(-8, 0.14), sp(0, 0.24), w(0.04), o(-6, 0.12), sp(0, 0.26))]),
            part("头", [dot(17.4, 11.6, 2.8)], .fill, pivot: (17.4, 11.6), [.y: T(0, w(0.03), o(-3, 0.14), sp(0, 0.24), w(0.04), o(-2, 0.12), sp(0, 0.23))]),
            part("耳朵", seg(16.4, 9.6, 14.4, 3.6) + seg(18.6, 9.4, 19.6, 3.4), PartStyle.stroke(2), pivot: (17.4, 10),
                 [.y: T(0, w(0.03), o(-3, 0.14), sp(0, 0.24), w(0.04), o(-2, 0.12), sp(0, 0.23)), .rotation: T(0, w(0.06), o(-18, 0.12), sp(0, 0.3), w(0.08), o(-12, 0.1), sp(0, 0.2))]),
            part("尾巴", [dot(4.2, 15.6, 1.4)], .fill, pivot: (4.2, 15.6), [.scale: T(0, sp(1, 0.18), o(1.5, 0.08), sp(1, 0.2), w(0.12), o(1.4, 0.06), sp(1, 0.2))]),
        ], summary: "兔子向前蹦两下，耳朵随着跳动往后甩，尾巴一抖一抖"),
        PartIcon(symbol: "house.fill", parts: [
            part("墙", [.move(5.6, 10), .line(5.6, 20.4), .line(18.4, 20.4), .line(18.4, 10), .close], .fill, pivot: (12, 20.4),
                 [.y: enter(-6), .scale: squash(0.36, 0.9), .opacity: T(0, l(1, 0.08))]),
            part("屋顶", [.move(2.6, 11.6), .line(12, 3.4), .line(21.4, 11.6)], bold, pivot: (12, 3.4),
                 [.y: T(-9, w(0.12), sp(0, 0.4)), .opacity: show(after: 0.12), .rotation: T(0, w(0.5), o(-6, 0.08), sp(0, 0.25))]),
        ], summary: "房子从上方落下，屋顶随后落到墙上，被压一下又弹一下"),
        PartIcon(symbol: "info.square.fill", parts: [
            part("方框", [.rrect(x: 3.2, y: 3.2, w: 17.6, h: 17.6, r: 4)], line, pivot: (12, 20.8),
                 [.trim: drawIn(0.4), .rotation: T(0, w(0.58), o(-6, 0.08), sp(0, 0.3))]),
            part("竖笔", seg(12, 11, 12, 16.6), PartStyle.stroke(2.4), [.trim: drawIn(0.18, delay: 0.25)]),
            part("圆点", [dot(12, 7.6, 1.4)], .fill, pivot: (12, 7.6), [.y: T(-9, w(0.38), e(0, 0.14), o(-1.6, 0.08), sp(0, 0.2)), .opacity: show(after: 0.38)]),
        ], summary: "方框画出，「i」的竖笔写出，圆点从上方掉下来，把方框砸得一歪再回正"),
        PartIcon(symbol: "iphone.radiowaves.left.and.right", parts: [
            part("手机", [.rrect(x: 8.6, y: 3.5, w: 6.8, h: 17, r: 2)], line, pivot: (12, 12),
                 [.rotation: T(0, o(-9, 0.06), e(9, 0.08), e(-9, 0.08), e(9, 0.08), sp(0, 0.24)), .scale: squash(0.54, 0.86)]),
            part("左近波", arcPath(12, 12, 6, 150, 210), thin, [.opacity: T(0, w(0.18), l(1, 0.05), l(0.2, 0.12), l(1, 0.12))]),
            part("左远波", arcPath(12, 12, 9.5, 150, 210), thin, [.opacity: T(0, w(0.26), l(1, 0.05), l(0.2, 0.12), l(1, 0.12))]),
            part("右近波", arcPath(12, 12, 6, -30, 30), thin, [.opacity: T(0, w(0.18), l(1, 0.05), l(0.2, 0.12), l(1, 0.12))]),
            part("右远波", arcPath(12, 12, 9.5, -30, 30), thin, [.opacity: T(0, w(0.26), l(1, 0.05), l(0.2, 0.12), l(1, 0.12))]),
        ], summary: "手机像来电一样左右震动四下，再一缩一弹，两侧电波由近到远闪两次"),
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
        PartIcon(symbol: "list.number", parts: [
            part("数字 1", [.move(3.6, 4.8), .line(5.2, 3.6), .line(5.2, 8.6)], thin, [.trim: drawIn(0.14)]),
            part("数字 2", [.move(3.4, 11), .quad(5, 9.4, 6.4, 10.8), .line(3.4, 14.6), .line(6.6, 14.6)], thin, [.trim: drawIn(0.16, delay: 0.14)]),
            part("数字 3", [.move(3.5, 16.6), .quad(6.4, 16, 5.6, 18.2), .line(4.4, 18.4), .move(5.6, 18.4), .quad(7, 20.6, 3.4, 20.6)], thin,
                 [.trim: drawIn(0.18, delay: 0.3)]),
            part("第一行", seg(9.5, 6, 21, 6), line, [.trim: drawIn(0.16, delay: 0.08)]),
            part("第二行", seg(9.5, 12.6, 21, 12.6), line, [.trim: drawIn(0.16, delay: 0.24)]),
            part("第三行", seg(9.5, 19, 18, 19), line, [.trim: drawIn(0.16, delay: 0.4), .y: T(0, w(0.58), o(1.4, 0.08), o(-2, 0.1), sp(0, 0.24))]),
        ], summary: "1、2、3 逐个写出，每个数字后面的一行跟着画出，最后一行蹲一下再跳起落定"),
        PartIcon(symbol: "move.3d", parts: [
            part("上箭头", arrow(12, 12.6, 12, 3.4, head: 3), line, [.trim: drawIn(0.24), .y: nudge(-1.6, 0.5)]),
            part("右箭头", arrow(12, 12.6, 19.6, 17.4, head: 3), line, [.trim: drawIn(0.24, delay: 0.12), .x: nudge(1.6, 0.56)]),
            part("左箭头", arrow(12, 12.6, 4.4, 17.4, head: 3), line, [.trim: drawIn(0.24, delay: 0.24), .x: nudge(-1.6, 0.62)]),
        ], summary: "三个方向的箭头依次伸出，再各自朝外一探，像手机倾斜时的纵深"),
        PartIcon(symbol: "number", parts: [
            part("左竖", seg(10, 3.6, 8, 20.4), line, [.trim: drawIn(0.18)]),
            part("右竖", seg(16, 3.6, 14, 20.4), line, [.trim: drawIn(0.18, delay: 0.1)]),
            part("上横", seg(4.4, 9, 20, 9), line, [.trim: drawIn(0.18, delay: 0.2)]),
            part("下横", seg(4, 15, 19.6, 15), line, [.trim: drawIn(0.18, delay: 0.3), .rotation: T(0, w(0.5), o(-10, 0.1), sp(0, 0.3))]),
        ], summary: "井号四笔依次写出，最后一横像计数器翻页一样摆一下"),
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
                 [.x: T(0, o(-1.6, 0.1), e(10, 0.2), l(-10, 0.001), sp(0, 0.4)), .y: T(0, o(1.6, 0.1), e(-10, 0.2), l(10, 0.001), sp(0, 0.4)),
                  .opacity: T(1, w(0.22), l(0, 0.08), w(0.05), l(1, 0.12))]),
            part("航迹", seg(2.4, 21.6, 8.4, 15.6), PartStyle.dashed(1.4, [1.6, 1.8]), rest: 0, [.opacity: flash(0.42, hold: 0.2), .trim: drawIn(0.22, delay: 0.42)]),
        ], summary: "纸飞机抬头往右上飞出画面，再拖着一道虚线航迹从左下滑回原位"),
        PartIcon(symbol: "pause.circle.fill", parts: [
            part("圆环", [.circle(cx: 12, cy: 12, r: 8.8)], line, [.trim: drawIn(0.4)]),
            part("左竖杠", [.rrect(x: 8.8, y: 7.6, w: 2.4, h: 8.8, r: 0.9)], .fill, pivot: (10, 16.4), [.scale: popIn(0.28, delay: 0.25), .y: hop(0.55, 1.6)]),
            part("右竖杠", [.rrect(x: 12.8, y: 7.6, w: 2.4, h: 8.8, r: 0.9)], .fill, pivot: (14, 16.4), [.scale: popIn(0.28, delay: 0.33), .y: hop(0.62, 1.6)]),
        ], summary: "圆环逐笔画出，暂停的两条竖杠一前一后弹出，再依次跳一下，像「回来继续」"),
        PartIcon(symbol: "person.crop.circle.badge.plus", parts: [
            part("圆圈", arcPath(11, 12.5, 8.4, -30, 290), line, [.trim: drawIn(0.4)]),
            part("头", [dot(11, 10, 2.8)], .fill, pivot: (11, 10), [.scale: popIn(0.3, delay: 0.2)]),
            part("肩膀", [.move(6, 18), .curve(7.4, 14.6, 14.6, 14.6, 16, 18)], line, [.trim: drawIn(0.22, delay: 0.3)]),
            part("加号", seg(19, 2.6, 19, 8.6) + seg(16, 5.6, 22, 5.6), bold, pivot: (19, 5.6),
                 [.scale: popIn(0.3, delay: 0.45), .rotation: T(-90, w(0.45), sp(0, 0.4))]),
        ], summary: "人像圆圈逐笔画出，头和肩膀依次出现，加号转着「啵」地冒出来"),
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

    // ── 1.3 Beta (37): 设置 › 欢迎区与外观 › 「Telegram 式底栏」.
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
                 [.rotation: T(-45, sp(0, 0.45)), .scale: T(0, sp(1, 0.35), w(0.12), o(0.7, 0.08), sp(1, 0.25))]),
            part("光点左", [dot(4.4, 5, 1.1)], .fill, pivot: (4.4, 5), rest: 0, [.opacity: flash(0.3), .scale: T(0.3, w(0.3), o(1.4, 0.2), l(1, 0.001))]),
            part("光点右", [dot(19.6, 19, 1.1)], .fill, pivot: (19.6, 19), rest: 0, [.opacity: flash(0.4), .scale: T(0.3, w(0.4), o(1.4, 0.2), l(1, 0.001))]),
        ], summary: "星芒转 45° 弹出，收缩一下再放大，两颗光点在对角先后一闪，像光晕"),
        PartIcon(symbol: "sparkles.rectangle.stack", parts: [
            part("后卡片", seg(5.5, 4.6, 18.5, 4.6), thin, alpha: 0.6, [.trim: drawIn(0.2), .y: hop(0.3, 1.2)]),
            part("卡片", [.rrect(x: 3, y: 7.4, w: 18, h: 13.6, r: 3)], line, pivot: (12, 21),
                 [.y: T(0, w(0.1), o(1.6, 0.08), o(-2.4, 0.14), sp(0, 0.3)), .rotation: T(0, w(0.26), o(-6, 0.1), sp(0, 0.28))]),
            part("星星", star(12, 14.2, 4), .fill, pivot: (12, 14.2), [.scale: T(0, w(0.3), sp(1, 0.3), w(0.08), o(0.8, 0.08), sp(1, 0.22))]),
        ], summary: "卡片堆蹲下跳起、空中歪一下，落地后中间的星星弹出并呼吸一次"),
        PartIcon(symbol: "speaker.slash.fill", parts: [
            part("喇叭", poly([(3, 9), (7, 9), (12, 4.8), (12, 19.2), (7, 15), (3, 15)]), .fill, pivot: (7.5, 12), [.scale: squash(0.05, 0.9)]),
            part("声波", arcPath(12, 12, 4.2, -40, 40) + arcPath(12, 12, 7.4, -40, 40), thin, rest: 0,
                 [.opacity: T(0, w(0.1), l(1, 0.06), w(0.2), l(0, 0.12)), .scale: T(0.6, w(0.1), o(1.2, 0.3), l(1, 0.001))]),
            part("斜线", seg(3.6, 3.4, 20.4, 20.6), bold, [.trim: drawIn(0.25, delay: 0.45)]),
        ], summary: "喇叭一缩，声波一圈圈冒出又消失，最后一道斜线划过，变成静音"),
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
            part("底层", poly([(12, 13), (21, 17), (12, 21), (3, 17)]), .fill, alpha: 0.5, pivot: (12, 21), [.scale: squash(0.5, 0.86), .opacity: T(0, l(1, 0.1))]),
            part("中层", poly([(12, 8.6), (21, 12.6), (12, 16.6), (3, 12.6)]), .fill, alpha: 0.75, [.y: T(0, w(0.08), o(1.2, 0.08), o(-3, 0.14), sp(0, 0.3))]),
            part("顶层", poly([(12, 3), (21, 7), (12, 11), (3, 7)]), .fill, pivot: (12, 7),
                 [.y: T(0, o(1.4, 0.08), o(-4.4, 0.16), sp(0, 0.32)), .rotation: T(0, w(0.12), o(-10, 0.12), sp(0, 0.3))]),
        ], summary: "方块堆先蹲下蓄力，顶层高高跳起、空中歪一下，中层跟着跳，落地时底层被压扁回弹"),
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
            part("大字母 A", [.move(2.6, 19), .line(8, 5.4), .line(13.4, 19)], line, pivot: (8, 19), [.trim: drawIn(0.3), .y: hop(0.5, 2)]),
            part("横笔", seg(4.8, 14.2, 11.2, 14.2), line, pivot: (8, 19), [.trim: drawIn(0.12, delay: 0.3), .y: hop(0.5, 2)]),
            part("小字母 a", arcPath(17.4, 15.8, 3, 0, 360) + seg(20.4, 12.4, 20.4, 19), line, pivot: (17.4, 19),
                 [.trim: drawIn(0.3, delay: 0.2), .y: hop(0.58, 2), .rotation: T(0, w(0.58), o(10, 0.12), sp(0, 0.3))]),
        ], summary: "大写 A 和小写 a 逐笔写出，然后先后起跳、小写字母歪一下头，落地回弹"),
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

    /// On screen but waiting for the scroll to settle.
    var pending: Bool { visible && scrolling && !played }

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
        if visible && !scrolling && !played {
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

// MARK: 1.3 Beta (37) — 「Telegram 式底栏」 tab icons

/// Gear outline with `teeth` flat-topped teeth (outer radius `outer`, root radius `inner`), clockwise from
/// the top tooth.
private func gear(_ cx: Double, _ cy: Double, outer: Double, inner: Double, teeth: Int) -> [PartPathCmd] {
    var cmds: [PartPathCmd] = []
    let step = 360.0 / Double(teeth)
    let topHalf = step * 0.2, rootHalf = step * 0.33
    func point(_ r: Double, _ a: Double) -> (Double, Double) {
        (cx + r * cos(a * Double.pi / 180), cy + r * sin(a * Double.pi / 180))
    }
    for i in 0..<teeth {
        let a = -90 + Double(i) * step
        let p0 = point(inner, a - rootHalf), p1 = point(outer, a - topHalf), p2 = point(outer, a + topHalf), p3 = point(inner, a + rootHalf)
        cmds.append(i == 0 ? .move(p0.0, p0.1) : .line(p0.0, p0.1))
        cmds += [.line(p1.0, p1.1), .line(p2.0, p2.1), .line(p3.0, p3.1),
                 .arc(cx: cx, cy: cy, r: inner, from: a + rootHalf, to: a + step - rootHalf)]
    }
    cmds.append(.close)
    return cmds
}

/// The five tab icons of the custom bar: our own 24-grid drawings, played on every tap of their tab
/// (re-taps included) — bigger and springier than the settings icons (the tab bar is the app's most
/// touched control), 2–6 parts each, staggered, end frame = the static icon. Kept out of
/// `PartIconLibrary.icons` (those are the settings / cover rows the icon audit counts separately).
enum TabBarIcons {
    /// Played size / speed of the tab icons (own knobs: snappier than IconMotion's 1.5× pace).
    static let amplitude = 1.25
    static let pace = 1.2

    static func icon(_ key: String) -> PartIcon? { table[key] }

    static let played: [String: PartIcon] = table.mapValues { $0.scaled(amplitude: amplitude, pace: pace) }

    static let table: [String: PartIcon] = {
        var all: [String: PartIcon] = [:]
        for icon in icons { all[icon.symbol] = icon }
        return all
    }()

    private static let pageL: [PartPathCmd] = [.move(11.4, 6.4), .curve(8.6, 4.8, 5.6, 4.8, 3.2, 5.8), .line(3.2, 18.6),
                                               .curve(5.6, 17.6, 8.6, 17.6, 11.4, 19.2)]
    private static let pageR: [PartPathCmd] = [.move(12.6, 6.4), .curve(15.4, 4.8, 18.4, 4.8, 20.8, 5.8), .line(20.8, 18.6),
                                               .curve(18.4, 17.6, 15.4, 17.6, 12.6, 19.2)]

    static let icons: [PartIcon] = [
        // 课程
        PartIcon(symbol: "tab.book", parts: [
            part("左页", pageL, line, pivot: (12, 12),
                 [.sx: T(0.08, sp(1, 0.42)), .y: T(0, o(1.4, 0.08), o(-2.4, 0.14), sp(0, 0.36))]),
            part("右页", pageR, line, pivot: (12, 12),
                 [.sx: T(0.08, w(0.12), sp(1, 0.42)), .y: T(0, w(0.04), o(1.4, 0.08), o(-2.4, 0.14), sp(0, 0.36))]),
            part("书脊", seg(12, 6.6, 12, 19.6), thin, alpha: 0.7, [.trim: drawIn(0.2, delay: 0.26)]),
            part("书签", poly([(15.4, 5.4), (18.2, 5.4), (18.2, 11.6), (16.8, 10.2), (15.4, 11.6)]), .fill, pivot: (16.8, 5.4),
                 [.y: T(-6, w(0.34), sp(0, 0.42)), .opacity: show(after: 0.34), .rotation: T(0, w(0.5), o(14, 0.1), e(-8, 0.14), sp(0, 0.3))]),
        ], summary: "书往下一沉再弹起，左右两页先后翻开，书脊画出，书签从上方落下并左右荡两下"),
        // 进度
        PartIcon(symbol: "tab.chart", parts: [
            part("底线", seg(3, 20.6, 21, 20.6), thin, [.trim: drawIn(0.22)]),
            part("左柱", seg(6.5, 19.2, 6.5, 13.4), PartStyle.stroke(3.2),
                 [.trim: T(0, w(0.06), o(1, 0.24)), .y: T(0, w(0.34), o(-2, 0.09), sp(0, 0.32))]),
            part("中柱", seg(12, 19.2, 12, 9.6), PartStyle.stroke(3.2),
                 [.trim: T(0, w(0.14), o(1, 0.26)), .y: T(0, w(0.44), o(-2, 0.09), sp(0, 0.32))]),
            part("右柱", seg(17.5, 19.2, 17.5, 6), PartStyle.stroke(3.2),
                 [.trim: T(0, w(0.22), o(1, 0.28)), .y: T(0, w(0.54), o(-2, 0.09), sp(0, 0.32))]),
            part("星点", star(20.8, 3.4, 1.9), .fill, pivot: (20.8, 3.4),
                 [.scale: popIn(0.3, delay: 0.5), .rotation: T(-120, w(0.5), sp(0, 0.4))]),
        ], summary: "底线画出，三根柱子从左到右依次长高，再像均衡器一样一根接一根跳一下，最高的柱顶转出一颗小星"),
        // AI 设置
        PartIcon(symbol: "tab.sparkles", parts: [
            part("大星", star(9.5, 13.5, 6.6), .fill, pivot: (9.5, 13.5),
                 [.scale: T(1, o(0.66, 0.1), sp(1.14, 0.2), sp(1, 0.3)),
                  .rotation: T(0, o(-24, 0.1), e(372, 0.36), sp(360, 0.26), l(0, 0.001))]),
            part("光圈", [.circle(cx: 9.5, cy: 13.5, r: 3)], PartStyle.stroke(0.7), pivot: (9.5, 13.5), rest: 0,
                 [.opacity: flash(0.12, hold: 0.06), .scale: T(1, w(0.12), o(3, 0.3), l(1, 0.01))]),
            part("小星", star(18, 6.2, 3.4), .fill, pivot: (18, 6.2),
                 [.x: T(-8.5, w(0.12), sp(0, 0.42)), .y: T(7.3, w(0.12), sp(0, 0.42)), .scale: T(0, w(0.12), sp(1, 0.36)),
                  .rotation: T(120, w(0.12), sp(0, 0.46))]),
            part("微星", star(18.4, 16.8, 2.2), .fill, pivot: (18.4, 16.8),
                 [.x: T(-8.9, w(0.22), sp(0, 0.42)), .y: T(-3.3, w(0.22), sp(0, 0.42)), .scale: T(0, w(0.22), sp(1, 0.34))]),
        ], summary: "大星先一缩、再整整转一圈并放大回弹，中心迸出一圈光，两颗小星从大星里飞出、转着落到各自的位置"),
        // 设置
        PartIcon(symbol: "tab.gear", parts: [
            part("齿轮", gear(12, 12, outer: 9.8, inner: 7.6, teeth: 8), line, pivot: (12, 12),
                 [.rotation: T(0, o(-28, 0.12), e(384, 0.5), sp(360, 0.3), l(0, 0.001)), .scale: T(1, o(0.84, 0.12), sp(1, 0.46))]),
            part("轴孔", [.circle(cx: 12, cy: 12, r: 3.1)], line, pivot: (12, 12),
                 [.scale: T(0, w(0.2), sp(1, 0.36)), .trim: drawIn(0.3, delay: 0.2)]),
            part("光环", [.circle(cx: 12, cy: 12, r: 10.8)], PartStyle.stroke(1.0), pivot: (12, 12), rest: 0,
                 [.opacity: flash(0.5, hold: 0.04), .scale: T(0.8, w(0.5), o(1.18, 0.24), l(1, 0.01))]),
        ], summary: "齿轮往回一拧蓄力，再顺时针整整转一圈、冲过头回弹，轴孔画出弹开，落定时外圈荡出一道光环"),
        // 日志
        PartIcon(symbol: "tab.doc", parts: [
            part("纸张", poly([(13.8, 2.8), (6.6, 2.8), (6.6, 21.2), (18.6, 21.2), (18.6, 7.6)]), line, pivot: (12.6, 21.2),
                 [.trim: drawIn(0.36), .scale: T(1, w(0.36), o(0.9, 0.07), sp(1, 0.3))]),
            part("折角", [.move(13.8, 2.8), .line(13.8, 7.6), .line(18.6, 7.6), .close], line, pivot: (13.8, 7.6),
                 [.scale: T(0, w(0.26), sp(1, 0.34)), .rotation: T(-90, w(0.26), sp(0, 0.4))]),
            part("第一行", seg(9.6, 11.6, 15.6, 11.6), thin, pivot: (9.6, 11.6), [.trim: T(0, w(0.34), o(1, 0.16))]),
            part("第二行", seg(9.6, 15, 15.6, 15), thin, pivot: (9.6, 15), [.trim: T(0, w(0.42), o(1, 0.16))]),
            part("第三行", seg(9.6, 18.4, 13.2, 18.4), thin, pivot: (9.6, 18.4),
                 [.trim: T(0, w(0.5), o(1, 0.14)), .x: T(0, w(0.64), o(1.6, 0.08), sp(0, 0.26))]),
        ], summary: "纸张沿边画出、轻轻一压，右上角折角翻下来，三行字一行接一行写出，最后一行像光标一样顿一下"),
    ]
}
