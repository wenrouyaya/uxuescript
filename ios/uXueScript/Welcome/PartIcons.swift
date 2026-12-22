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

    static let icons: [PartIcon] = rootIcons + coverIcons + motionIcons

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
