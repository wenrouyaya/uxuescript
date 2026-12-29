import Foundation

// 1.2 (31): 「图标动效」 — every icon of 设置 (root rows, every sub-page row), 关于, 免责声明, 使用说明,
// 版本更新历史, AI 设置 and 进度 › 学习总览 has its OWN short choreography (user 2026-12-22 15:23 /
// 15:25 / 15:34: Telegram-like, not a generic shake). Pure data (Foundation only, unit-tested): each
// choreography combines
//   • SF Symbols effects at given times (iOS 26 Draw On — strokes drawn on layer by layer —, bounce /
//     wiggle / rotate / breathe / pulse by layer, so the parts of a symbol move separately), and
//   • keyframe tracks for the symbol's own transform (rotation with overshoot, squash & stretch, hops,
//     slides), played with SwiftUI `keyframeAnimator`, and
//   • an optional magic-replace morph to a related symbol and back (e.g. muted speaker → sound waves).
// Every transform track ends at rest (0° / 100 % / 0 pt), so an icon always settles where it started.
// No assets are copied; no Lottie / third-party code. Played once per page visit when the icon first
// scrolls into view and again on tap; off with 「图标动效」, 「全部动画」 or 「减弱动态效果」.

enum IconFX: String, CaseIterable, Equatable {
    case draw, bounceUp, bounceDown, wiggleLeft, wiggleRight, wiggleClockwise, wiggleUp, wiggleForward
    case rotateClockwise, rotateCounterClockwise, breathe, pulse
}

/// One keyframe: target value, duration (s), spring (overshoots) or cubic.
struct IconKey: Equatable {
    var value: Double
    var duration: Double
    var spring: Bool
}

/// Where the symbol pivots for its rotation / scale.
enum IconAnchor: String, Equatable { case center, bottom, top, bottomLeading, bottomTrailing }

struct IconStep: Equatable {
    var at: Double
    var fx: IconFX
}

struct IconSwap: Equatable {
    var symbol: String
    var at: Double
    var back: Double
}

struct IconChoreo: Equatable {
    var steps: [IconStep] = []
    var rotation: [IconKey] = []
    var scale: [IconKey] = []
    var x: [IconKey] = []
    var y: [IconKey] = []
    var swap: IconSwap?
    var anchor: IconAnchor = .center
    /// What it does, in words (report / tests).
    var summary: String = ""

    /// Length of the whole choreography (s).
    var duration: Double {
        let tracks = [rotation, scale, x, y].map { $0.reduce(0) { $0 + $1.duration } }
        let fx = steps.map { $0.at + 0.6 }
        let morph = swap.map { [$0.back + 0.35] } ?? []
        return (tracks + fx + morph).max() ?? 0
    }

    /// How many separate moves it is made of (effects, moving tracks, morph).
    var parts: Int {
        steps.count + [rotation, scale, x, y].filter { !$0.isEmpty }.count + (swap == nil ? 0 : 1)
    }
}

// MARK: Building blocks

private func k(_ value: Double, _ duration: Double) -> IconKey { IconKey(value: value, duration: duration, spring: false) }
private func s(_ value: Double, _ duration: Double) -> IconKey { IconKey(value: value, duration: duration, spring: true) }
private func fx(_ at: Double, _ effect: IconFX) -> IconStep { IconStep(at: at, fx: effect) }

/// Tilt to `a`°, overshoot back, settle.
private func tilt(_ a: Double, delay: Double = 0) -> [IconKey] {
    (delay > 0 ? [k(0, delay)] : []) + [k(a, 0.14), s(-a * 0.4, 0.2), s(0, 0.3)]
}
/// Hop up `h` pt and land with a small squash.
private func hop(_ h: Double, delay: Double = 0) -> [IconKey] {
    (delay > 0 ? [k(0, delay)] : []) + [k(-h, 0.14), k(h * 0.25, 0.12), s(0, 0.3)]
}
/// Squash, stretch, settle.
private func squash(_ low: Double = 0.78, _ high: Double = 1.16, delay: Double = 0) -> [IconKey] {
    (delay > 0 ? [k(1, delay)] : []) + [k(low, 0.1), s(high, 0.18), s(1, 0.3)]
}
/// Slide `d` pt, overshoot back, settle.
private func slide(_ d: Double, delay: Double = 0) -> [IconKey] {
    (delay > 0 ? [k(0, delay)] : []) + [k(d, 0.14), s(-d * 0.3, 0.18), s(0, 0.28)]
}
/// Drops in from `h` pt above and bounces.
private func dropIn(_ h: Double) -> [IconKey] { [k(-h, 0.01), s(2, 0.22), s(0, 0.3)] }
/// Shakes `n` times (± a°) then settles.
private func shake(_ a: Double, _ n: Int) -> [IconKey] {
    var keys: [IconKey] = []
    for i in 0..<n { keys.append(k(i % 2 == 0 ? a : -a, 0.07)) }
    keys.append(s(0, 0.25))
    return keys
}

private func pre(_ delay: Double, _ rest: Double) -> [IconKey] { delay > 0 ? [k(rest, delay)] : [] }
/// 1.2 (33): crouch, leap `h` pt, land with a small rebound, settle (y track: anticipation → action → settle).
private func leap(_ h: Double, delay: Double = 0) -> [IconKey] {
    pre(delay, 0) + [k(1.2, 0.09), k(-h, 0.17), s(h * 0.12, 0.15), s(0, 0.24)]
}
/// 1.2 (33): the squash & stretch that goes with `leap` (scale track).
private func leapScale(delay: Double = 0) -> [IconKey] {
    pre(delay, 1) + [k(0.86, 0.09), k(1.12, 0.17), s(0.94, 0.15), s(1, 0.24)]
}
/// 1.2 (33): wind back, swing to `a`°, overshoot back, small second swing, settle.
private func swing(_ a: Double, delay: Double = 0) -> [IconKey] {
    pre(delay, 0) + [k(-a * 0.3, 0.1), k(a, 0.16), s(-a * 0.45, 0.18), s(a * 0.15, 0.16), s(0, 0.22)]
}
/// 1.2 (33): back off, dash `d` pt, overshoot back, settle.
private func dash(_ d: Double, delay: Double = 0) -> [IconKey] {
    pre(delay, 0) + [k(-d * 0.3, 0.1), k(d, 0.13), s(-d * 0.25, 0.16), s(0, 0.24)]
}
/// 1.2 (33): shrink to a point and pop back bigger, settle (scale track).
private func pop(delay: Double = 0) -> [IconKey] {
    pre(delay, 1) + [k(0.3, 0.08), s(1.2, 0.2), s(0.95, 0.14), s(1, 0.2)]
}
/// 1.2 (33): wind back and spin one full turn (a whole turn looks like rest; the last 1 ms key resets it).
private func spin(_ direction: Double = 1, delay: Double = 0) -> [IconKey] {
    pre(delay, 0) + [k(-12 * direction, 0.1), k(360 * direction, 0.42), k(0, 0.001)]
}

enum IconChoreography {
    /// symbol → choreography. Several rows share a symbol only when they show the same thing on
    /// different pages (e.g. 学习总览 in 设置 and in 进度).
    static let table: [String: IconChoreo] = [
        // ── 设置 root
        "person.2.fill": IconChoreo(steps: [fx(0, .bounceUp), fx(0.32, .wiggleLeft)], y: hop(3),
                                    summary: "两个人像按层先后弹起（前后错开），再一起向左探头"),
        "play.circle.fill": IconChoreo(steps: [fx(0, .draw)], rotation: tilt(-12, delay: 0.25), scale: squash(0.85, 1.12, delay: 0.25),
                                       swap: IconSwap(symbol: "pause.circle.fill", at: 0.45, back: 0.85),
                                       summary: "圆环逐笔画出，播放键回弹，变形成暂停再变回播放"),
        "brain.head.profile": IconChoreo(steps: [fx(0, .draw), fx(0.55, .breathe)], rotation: swing(-9, delay: 0.3), anchor: .bottom,
                                         summary: "侧脸轮廓逐笔画出，头先后仰再用力点一下，脑子「呼吸」一下"),
        "wand.and.stars.inverse": IconChoreo(steps: [fx(0.2, .bounceUp)], rotation: [k(-28, 0.16), s(14, 0.2), s(0, 0.32)], anchor: .bottomLeading,
                                             summary: "魔杖从左下角挥起、回摆过头再落定，星星按层弹出"),
        "iphone.gen3": IconChoreo(steps: [fx(0, .draw), fx(0.35, .bounceDown)], scale: squash(0.9, 1.08, delay: 0.3),
                                           summary: "手机外框逐笔画出，顶部灵动岛向两边展开成实时活动再缩回，机身落地一压一弹"),
        "paintbrush.fill": IconChoreo(rotation: [k(-22, 0.14), k(18, 0.16), k(-10, 0.14), s(0, 0.3)], x: [k(-2, 0.14), k(2, 0.16), s(0, 0.4)],
                                      anchor: .bottomTrailing, summary: "画笔绕笔尾左右刷两下，同时横向带过，回弹停住"),
        "lock.shield.fill": IconChoreo(steps: [fx(0.1, .bounceDown)], y: hop(2, delay: 0.05),
                                       swap: IconSwap(symbol: "checkmark.shield.fill", at: 0.35, back: 0.9),
                                       summary: "盾牌下压一弹，锁变形为对勾再变回锁"),
        "info.circle.fill": IconChoreo(steps: [fx(0, .draw), fx(0.28, .bounceDown)], y: [k(-5, 0.01), s(1.5, 0.2), s(0, 0.3)],
                                       summary: "「i」的竖笔逐笔画出，圆点从上方掉下并回弹（按层分开动）"),
        // ── 运行
        "gauge.with.needle": IconChoreo(steps: [fx(0, .draw)], rotation: [k(0, 0.2), k(-35, 0.16), s(20, 0.24), s(0, 0.3)],
                                         summary: "圆环表盘逐笔画出，水滴指针先回零再甩过头、回弹到位"),
        "timer": IconChoreo(steps: [fx(0, .draw), fx(0.3, .rotateClockwise)], scale: [k(1, 0.55), k(0.9, 0.08), s(1.08, 0.14), s(1, 0.22)],
                            y: [k(0, 0.55), k(2, 0.08), s(-2, 0.14), s(0, 0.22)],
                            summary: "表圈逐笔画出，指针转一圈，顶上按钮被用力按下、整只表一震弹回"),
        "speaker.slash.fill": IconChoreo(scale: squash(0.88, 1.1), y: hop(2),
                                         summary: "喇叭两半先向中间一夹，整只图标轻跳一下，斜线转着落下盖住喇叭，变成静音"),
        "house.fill": IconChoreo(steps: [fx(0.2, .bounceUp)], y: dropIn(6), summary: "房子从上方落下，屋顶和烟囱先后落到墙上，门洞最后张开"),
        // 1.3 (46): the part drawing lives in PartIcons.swift (sunrise.fill); this entry describes it.
        "sunrise.fill": IconChoreo(steps: [fx(0.1, .bounceUp), fx(0.25, .breathe)], scale: squash(0.8, 1.15),
                                   summary: "太阳从圆头拱形地平线后弹起，五根光芒由左到右错开向外展开、回弹稳住"),
        "arrow.clockwise": IconChoreo(rotation: [k(0, 0.06), k(210, 0.34), k(360, 0.42), k(0, 0.001)],
                                      scale: squash(0.82, 1.08, delay: 0.06),
                                      summary: "刷新箭头先往下一缩蓄力，再顺时针快速转一整圈，停下时轻轻一弹"),
        "arrow.up.and.down.text.horizontal": IconChoreo(scale: leapScale(), y: [k(2, 0.08), k(-5, 0.14), k(4, 0.16), s(-1, 0.14), s(0, 0.22)],
                                                        summary: "先下蹲蓄力，再向上猛滑、向下回弹，像页面被甩动后停住"),
        "list.bullet.rectangle.portrait.fill": IconChoreo(steps: [fx(0, .draw)], scale: leapScale(delay: 0.35), x: dash(3, delay: 0.35),
                                                          summary: "清单逐行画出，整页向后一缩再向右推出、弹回"),
        "sun.max.fill": IconChoreo(steps: [fx(0.1, .rotateClockwise)], scale: squash(0.82, 1.18),
                                   swap: IconSwap(symbol: "sun.min.fill", at: 0.05, back: 0.4),
                                   summary: "太阳先收成小太阳再放大，光芒按层转一圈"),
        "waveform": IconChoreo(steps: [fx(0.05, .pulse)], scale: [k(0.7, 0.1), s(1.25, 0.16), k(0.85, 0.12), s(1.12, 0.14), s(1, 0.22)],
                               summary: "声波像音量表一样一收一放、连跳两下，同时明暗起伏"),
        "bolt.fill": IconChoreo(steps: [fx(0.3, .pulse)], rotation: shake(9, 3), scale: squash(0.8, 1.2),
                                summary: "闪电猛地一缩一放并抖三下，再闪一下光"),
        "forward.end.fill": IconChoreo(steps: [fx(0.1, .wiggleForward)], x: [k(5, 0.14), k(-2, 0.14), s(0, 0.3)],
                                       summary: "快进三角向右冲到竖线，撞一下弹回"),
        // ── AI
        // 1.7.6 (82): 联网搜索（AI 设置抽屉实验开关；部件动画在同名 PartIcon）.
        "magnifyingglass": IconChoreo(steps: [fx(0.08, .draw), fx(0.36, .bounceDown)], y: dropIn(6), scale: squash(0.86, 1.12, delay: 0.2),
                                       summary: "镜框从上方落下回弹，镜柄随后画出并轻摆"),
        "bubble.left.and.bubble.right.fill": IconChoreo(steps: [fx(0, .bounceUp), fx(0.3, .wiggleRight)], y: hop(2),
                                                        summary: "左边气泡先弹起，右边气泡接着弹起并回一下头，像一来一回对话"),
        "forward.fill": IconChoreo(steps: [fx(0.05, .wiggleForward)], x: [k(4, 0.12), k(-1, 0.12), k(3, 0.12), s(0, 0.3)],
                                   summary: "两个三角先后向前冲两次，再回位"),
        "paperplane.fill": IconChoreo(rotation: [k(-14, 0.12), s(0, 0.3)], x: [k(10, 0.22), k(-10, 0.01), s(0, 0.32)], y: [k(-8, 0.22), k(8, 0.01), s(0, 0.32)],
                                      summary: "纸飞机抬头往右上飞出画面，再从左下滑回原位"),
        "checklist": IconChoreo(steps: [fx(0, .draw), fx(0.5, .bounceUp)], rotation: swing(7, delay: 0.45), anchor: .bottomLeading,
                                summary: "清单逐行画出，打完勾后整张清单向后一仰再弹回，像「搞定」"),
        "questionmark.square.dashed": IconChoreo(steps: [fx(0.15, .wiggleLeft)], rotation: tilt(-16), scale: squash(0.85, 1.12),
                                                 summary: "问号歪头想一想（左右摆），虚线框一缩一放"),
        // ── 账号
        "person.crop.circle.badge.plus": IconChoreo(steps: [fx(0, .draw)], scale: pop(delay: 0.35),
                                                    summary: "人像圆圈逐笔画出，整枚缩小再「啵」地弹大，加号随之冒出"),
        // ── 动画
        "power.circle.fill": IconChoreo(steps: [fx(0, .draw), fx(0.3, .bounceDown)], y: [k(-4, 0.12), s(1, 0.2), s(0, 0.3)],
                                        summary: "电源圆环逐笔画出，竖线从上方按下并回弹，像按下开关"),
        "sparkles": IconChoreo(steps: [fx(0, .bounceUp), fx(0.3, .breathe)], rotation: tilt(12), scale: squash(0.8, 1.15),
                               summary: "大小三颗星按层先后闪出，整组转一下再呼吸一次"),
        "hare.fill": IconChoreo(rotation: [k(-10, 0.12), k(6, 0.12), s(0, 0.28)], x: [k(6, 0.12), k(-3, 0.12), k(4, 0.1), s(0, 0.28)], y: [k(-4, 0.12), k(0, 0.1), k(-3, 0.1), s(0, 0.28)],
                           summary: "兔子向前蹦两下（前倾、落地、再蹦），回到原地"),
        "water.waves": IconChoreo(steps: [fx(0, .pulse)], x: [k(-3, 0.18), k(3, 0.22), k(-1.5, 0.2), s(0, 0.3)],
                                  summary: "三道波纹按层依次起伏，同时左右流动"),
        "list.bullet.indent": IconChoreo(x: dash(3, delay: 0.35), y: dropIn(8),
                                         summary: "行从上方落下回弹，然后后撤一下再向右推进一格（缩进）"),
        "square.stack.3d.down.forward.fill": IconChoreo(steps: [fx(0.5, .bounceDown)], scale: leapScale(), y: leap(4),
                                                        summary: "三层卡片下蹲蓄力、向上弹起，落下时再被压扁回弹"),
        "arrow.up.left.and.arrow.down.right": IconChoreo(scale: [k(0.7, 0.14), s(1.25, 0.2), s(1, 0.3)],
                                                         swap: IconSwap(symbol: "arrow.down.right.and.arrow.up.left", at: 0.05, back: 0.4),
                                                         summary: "两个箭头先向内收拢，再向外放大展开，像卡片放大"),
        "arrow.up.and.down.circle.fill": IconChoreo(steps: [fx(0.1, .wiggleUp)], y: [k(-5, 0.14), k(4, 0.16), k(-2, 0.14), s(0, 0.32)],
                                                    summary: "圆钮上下弹两次，像被手指甩动后弹性回位"),
        "textformat": IconChoreo(steps: [fx(0, .draw)], rotation: swing(-8, delay: 0.4), y: leap(3, delay: 0.4),
                                 summary: "两个字母逐笔写出，然后起跳并歪头，落地回弹"),
        "number": IconChoreo(rotation: [k(-90, 0.16), s(0, 0.4)], scale: squash(0.75, 1.15), summary: "井号像计数器一样翻转一下，缩放后落定"),
        "plus.forwardslash.minus": IconChoreo(rotation: spin(), scale: pop(delay: 0.55),
                                              summary: "先往回拧一下，再整组转一圈，落定时缩成一点再弹大"),
        "square.stack.3d.up.fill": IconChoreo(rotation: swing(-6, delay: 0.25), scale: leapScale(), y: leap(5),
                                              summary: "方块堆蹲下蓄力、高高跳起，空中歪一下，落地压扁回弹"),
        "wand.and.stars": IconChoreo(steps: [fx(0.18, .bounceUp)], rotation: [k(24, 0.16), s(-12, 0.2), s(0, 0.3)], anchor: .bottomLeading,
                                     summary: "魔杖向右一挥（回摆过头），星星按层冒出"),
        "hand.point.up.left.fill": IconChoreo(scale: [k(1.08, 0.1), k(0.78, 0.12), s(1.06, 0.16), s(1, 0.22)], x: [k(1.5, 0.1), k(-4, 0.12), s(0.5, 0.16), s(0, 0.22)],
                                              y: [k(1.5, 0.1), k(-4, 0.12), s(0.5, 0.16), s(0, 0.22)],
                                              summary: "手掌先往回收，再朝左上用力一戳（按下缩小），弹回原位"),
        "capsule.on.capsule.fill": IconChoreo(scale: leapScale(), y: [k(1.5, 0.09), k(-6, 0.16), s(1, 0.16), s(0, 0.24)],
                                              summary: "上面的胶囊先压下再猛地分离弹起，落回去融合"),
        "circle.dashed": IconChoreo(steps: [fx(0, .rotateClockwise)], scale: squash(0.85, 1.1, delay: 0.2),
                                    swap: IconSwap(symbol: "circle.inset.filled", at: 0.35, back: 0.85),
                                    summary: "虚线环转一圈，变成填满的进度环再变回虚线"),
        "hand.tap.fill": IconChoreo(steps: [fx(0.25, .pulse)], scale: [k(1.08, 0.1), k(0.75, 0.1), s(1.05, 0.18), s(1, 0.22)], y: [k(-1.5, 0.1), k(2.5, 0.1), s(0, 0.3)],
                                    summary: "手指先抬起蓄力，再朝左上点下去（缩小、下沉），指尖的点按圈跟着弹开"),
        "photo.on.rectangle.angled": IconChoreo(rotation: swing(-12), x: dash(2.5),
                                                summary: "相框先往回转，再甩过去一摆、带着横移，像翻看照片后停稳"),
        "move.3d": IconChoreo(rotation: [k(18, 0.18), k(-14, 0.2), s(0, 0.32)], x: slide(2), y: slide(-2, delay: 0.1),
                              summary: "三个方向的箭头一起倾斜晃动，像手机倾斜时的纵深"),
        "sparkle": IconChoreo(steps: [fx(0.1, .breathe)], rotation: [k(45, 0.2), s(0, 0.4)], scale: [k(0.6, 0.12), s(1.25, 0.2), s(1, 0.3)],
                              summary: "星芒转 45° 收缩再放大闪一下，像光晕"),
        "checkmark.seal.fill": IconChoreo(steps: [fx(0, .draw), fx(0.35, .bounceUp)], rotation: tilt(10, delay: 0.3),
                                          summary: "徽章外圈逐笔画出，对勾按层弹出，整枚徽章晃一下"),
        "text.bubble.fill": IconChoreo(steps: [fx(0.15, .pulse)], scale: [k(0.6, 0.01), s(1.12, 0.22), s(1, 0.3)], y: dropIn(4),
                                       summary: "提示气泡由小弹入、落下，里面的文字行按层闪现"),
        // ── 实时活动
        "play.rectangle.fill": IconChoreo(scale: squash(0.88, 1.1), swap: IconSwap(symbol: "pause.rectangle.fill", at: 0.1, back: 0.6),
                                          summary: "播放键变形成暂停、再变回播放，画框一缩一放"),
        "square.grid.2x2.fill": IconChoreo(rotation: spin(), scale: [k(0.8, 0.1), s(1.15, 0.3), s(1, 0.25)],
                                           summary: "四宫格向后一拧再整体转一圈，落定时一缩一放"),
        "checkmark.circle.fill": IconChoreo(steps: [fx(0, .draw)], scale: pop(delay: 0.45),
                                            summary: "圆圈和对勾逐笔画出，再缩成一点「啵」地弹大，像打勾确认"),
        "number.circle": IconChoreo(steps: [fx(0, .draw)], scale: squash(0.86, 1.12, delay: 0.3),
                                    summary: "圆圈逐笔画出，井号缩一下再弹开，整只图标跟着一压一弹"),
        // 1.2 (34) 「后台中断提示」.
        "pause.circle.fill": IconChoreo(steps: [fx(0, .draw)], scale: squash(0.85, 1.12, delay: 0.35),
                                        swap: IconSwap(symbol: "play.circle.fill", at: 0.5, back: 0.85),
                                        summary: "圆环逐笔画出，暂停键一压一弹，变成播放再变回暂停，像「回来继续」"),
        // ── 欢迎区与外观
        "person.fill": IconChoreo(steps: [fx(0.1, .bounceUp)], rotation: tilt(-8, delay: 0.2),
                                  swap: IconSwap(symbol: "person.fill.checkmark", at: 0.35, back: 0.9),
                                  summary: "人像弹起点头，旁边冒出对勾再收回"),
        "dock.arrow.down.rectangle": IconChoreo(scale: [k(1.06, 0.1), k(0.84, 0.14), s(1.05, 0.16), s(1, 0.24)], y: [k(-2, 0.1), k(5, 0.14), s(-1.5, 0.16), s(0, 0.24)],
                                                summary: "先往上一提，再猛地压下去收进底栏，弹回原位"),
        "dock.rectangle": IconChoreo(scale: [k(0.9, 0.1), s(1.08, 0.16), s(1, 0.26)], x: [k(-2, 0.12), s(2.5, 0.16), s(0, 0.28)],
                                     summary: "底栏图标先一缩，再左右滑一下像选中块在底栏里移动，回弹落定"),
        "hand.wave.fill": IconChoreo(rotation: [k(18, 0.12), k(-16, 0.14), k(18, 0.14), k(-16, 0.14), s(0, 0.26)], y: hop(2), anchor: .bottom,
                                     summary: "整只手掌绕手腕左右各摇两下，两侧动线跟摆向闪现，像挥手打招呼"),
        "paintpalette.fill": IconChoreo(steps: [fx(0.1, .bounceUp)], rotation: [k(-18, 0.16), s(10, 0.2), s(0, 0.3)],
                                        summary: "调色盘转一下，盘上的颜料点按层依次跳起"),
        // ── 隐私与数据
        "list.bullet.rectangle": IconChoreo(steps: [fx(0, .draw)], x: dash(2.5, delay: 0.42),
                                            summary: "日志一行行写出，整页后撤再向右推一下，像翻到下一条"),
        // ── 关于
        "book.fill": IconChoreo(steps: [fx(0.2, .bounceUp)], rotation: tilt(-10), swap: IconSwap(symbol: "book.closed.fill", at: 0.05, back: 0.45),
                                summary: "书合上再翻开，书页按层弹一下"),
        "clock.arrow.circlepath": IconChoreo(steps: [fx(0, .draw), fx(0.3, .rotateCounterClockwise)], scale: pop(delay: 0.6),
                                             summary: "环形箭头逐笔画出，表针倒着转一圈，最后整只表一缩一弹，像回到过去"),
        // 1.2 (36): fallback clip of the part-drawn SF-style hand (PartIcons): springy rise, anticipation, wave 2½ times.
        "hand.raised.fill": IconChoreo(rotation: [k(0, 0.5), k(3, 0.08), k(-11, 0.13), k(7.5, 0.15), k(-4, 0.13), k(1.5, 0.12), s(0, 0.22)],
                                       y: [k(6, 0.01), s(0, 0.34)], anchor: .bottom,
                                       summary: "手掌回弹着从下方升起，先轻轻一沉，再绕手腕挥两下半、逐渐停住，像「请先阅读」"),
        "tag.fill": IconChoreo(steps: [fx(0.5, .bounceDown)], rotation: [k(-25, 0.14), k(15, 0.14), k(-8, 0.12), s(0, 0.3)], anchor: .top,
                               summary: "版本标签挂在顶端左右荡两下，停住时标签孔按层一弹"),
        "info.square.fill": IconChoreo(steps: [fx(0, .draw), fx(0.28, .bounceDown)], rotation: swing(8, delay: 0.4), anchor: .bottom,
                                       summary: "「i」的竖笔画出，圆点从上方掉下，方框被砸得一歪再回正"),
        // ── AI 设置
        // 1.2 (35): switch rows of this build (drawn as part icons; these glyph clips are only the fallback).
        "film.fill": IconChoreo(steps: [fx(0, .draw)], y: dropIn(5),
                                summary: "胶片逐笔画出，从上方滑下来落定"),
        "metronome.fill": IconChoreo(steps: [fx(0, .wiggleClockwise)], scale: squash(0.9, 1.06, delay: 0.3),
                                     summary: "节拍器左右摆两下，再轻轻一压回弹"),
        "speaker.wave.2.circle.fill": IconChoreo(steps: [fx(0, .draw)], scale: squash(0.86, 1.1, delay: 0.3),
                                                 summary: "圆环和声波逐笔画出，喇叭一压一弹"),
        "archivebox.fill": IconChoreo(steps: [fx(0.5, .bounceDown)], scale: [k(1, 0.2), k(0.82, 0.1), s(1.08, 0.16), s(1, 0.22)], y: dropIn(8),
                                      summary: "箱子从上方落下，落地被压扁再回弹，箱盖按下又弹起，像把答案收好"),
        "tray.full.fill": IconChoreo(steps: [fx(0.3, .bounceDown)], y: dropIn(7), swap: IconSwap(symbol: "tray.fill", at: 0.45, back: 0.9),
                                     summary: "纸张从上方落进托盘，托盘被砸得一沉，清空再装满"),
        // ── 关于 uXueScript › 功能介绍 / 免责声明（线框图标）
        "book.pages": IconChoreo(steps: [fx(0, .draw)], rotation: swing(-12, delay: 0.38), anchor: .bottom,
                                 summary: "书页逐笔画出，然后整本书向后一仰再翻过来、晃两下停住"),
        "checkmark.seal": IconChoreo(steps: [fx(0, .draw)], rotation: [k(0, 0.3), k(-20, 0.14), s(0, 0.35)],
                                     summary: "徽章花边和对勾逐笔画出，徽章转一下盖章"),
        "bubble.left.and.bubble.right": IconChoreo(steps: [fx(0, .draw)], scale: leapScale(delay: 0.4), y: leap(3, delay: 0.4),
                                                   summary: "两个气泡依次画出，再一起蹲下、跳起、落地回弹，像聊得起劲"),
        "chart.bar": IconChoreo(steps: [fx(0.5, .pulse)], scale: [k(0.25, 0.01), s(1.22, 0.24), s(0.94, 0.16), s(1, 0.22)], anchor: .bottom,
                                summary: "柱状图从底部一下子长高、冲过头再回落，最后闪一下"),
        "sun.horizon": IconChoreo(steps: [fx(0.2, .rotateClockwise)], y: [k(6, 0.01), s(-1, 0.3), s(0, 0.3)],
                                  summary: "太阳从地平线下升起，光芒按层转动"),
        "iphone.radiowaves.left.and.right": IconChoreo(steps: [fx(0, .pulse), fx(0.4, .pulse)], rotation: shake(7, 4), scale: pop(delay: 0.35),
                                                       summary: "手机像来电一样左右震动四下，缩一下再弹大，两侧电波闪两次"),
        "bolt": IconChoreo(steps: [fx(0, .draw)], rotation: shake(8, 3), summary: "闪电逐笔画出，再抖三下放电"),
        "paintpalette": IconChoreo(steps: [fx(0, .draw)], rotation: [k(0, 0.3), k(-16, 0.14), s(0, 0.3)],
                                   summary: "调色盘轮廓和颜料点逐笔画出，盘子转一下"),
        "hand.raised": IconChoreo(rotation: [k(0, 0.5), k(3, 0.08), k(-11, 0.13), k(7.5, 0.15), k(-4, 0.13), k(1.5, 0.12), s(0, 0.22)],
                                  y: [k(6, 0.01), s(0, 0.34)], anchor: .bottom,
                                  summary: "线框举手从下方弹起，反向轻沉后绕手腕挥两下半，摆幅一次比一次小"),
        // ── 使用说明的分组图标
        "play.circle": IconChoreo(steps: [fx(0, .draw)], scale: pop(delay: 0.45), swap: IconSwap(symbol: "pause.circle", at: 0.5, back: 0.95),
                                  summary: "圆圈和播放键逐笔画出，弹一下后变成暂停再变回播放"),
        "sparkles.rectangle.stack": IconChoreo(steps: [fx(0.55, .breathe)], rotation: swing(-6, delay: 0.25), y: leap(4),
                                               summary: "卡片堆蹲下跳起、空中歪一下，落地后星星呼吸一次"),
        "waveform.path.ecg": IconChoreo(steps: [fx(0, .draw)], scale: [k(1, 0.45), k(1.25, 0.08), k(0.95, 0.08), k(1.18, 0.08), s(1, 0.25)],
                                        summary: "心电线逐笔画出，接着「怦怦」两下有力的心跳"),
        "questionmark.circle": IconChoreo(steps: [fx(0, .draw)], rotation: swing(-16, delay: 0.35), anchor: .bottom,
                                          summary: "问号逐笔写出，向后一仰再大幅歪头、晃两下停住，像在想"),
    ]

    /// The choreography of a symbol (every symbol used by an animated icon has one; unknown → nil,
    /// the icon then stays still).
    static func choreo(_ symbol: String) -> IconChoreo? { table[symbol] }

    /// Symbols drawn by animated icons in this build (设置 root + sub-pages, 关于, 免责声明, 使用说明,
    /// 版本更新历史, AI 设置, 进度 › 学习总览). Tests check every one has a choreography.
    static var usedSymbols: [String] {
        var list = SettingsPage.allCases.map(\.symbol)
        list += FeatureCatalog.entries.map(\.symbol)
        list += SettingsSymbols.fixedRows.values
        list += UsageGuide.sections.map(\.symbol)
        list += SettingsSymbols.aboutFeatures + SettingsSymbols.extra
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }
}

/// 1.2 (31): symbols of the fixed (non-switch) rows, by `SettingsItem.id`.
enum SettingsSymbols {
    static let fixedRows: [String: String] = [
        "newAccount": "person.crop.circle.badge.plus",
        "lockSpeed": "gauge.with.needle", "switchingCd": "timer", "muteWebview": "speaker.slash.fill",
        "oldHome": "house.fill", "pageScrollFix": "arrow.up.and.down.text.horizontal",
        "keepScreenOn": "sun.max.fill", "backgroundAudio": "waveform", "pageKeepAlive": "bolt.fill", "skipCountdown": "forward.end.fill",
        "autoDiscuss": "bubble.left.and.bubble.right.fill", "keepSpeedOnWatchDuration": "forward.fill",
        "autoSubmitWork": "paperplane.fill", "reviewBeforeSubmit": "checklist", "autoSubmitExam": "checkmark.seal.fill",
        "promptOnDetectedQuestions": "questionmark.circle", "answerUnmarkedQuiz": "questionmark.square.dashed", "answerOtherTasks": "questionmark.circle",
        "pageAnimations": "sparkles", "animationSpeed": "hare.fill", "backgroundFlow": "water.waves",
        "nickname": "person.fill", "tabBarMinimize": "dock.arrow.down.rectangle", "courseWebTabBarMinimize": "dock.arrow.down.rectangle",
        "telegramTabBar": "dock.rectangle", "showWelcomeOnLaunch": "sunrise.fill", "showWelcomeIntro": "text.bubble.fill",
        "welcomeReturn": "hand.wave.fill", "orbSpeed": "hare.fill",
        "background": "paintpalette.fill", "logLevel": "list.bullet.rectangle",
        "guide": "book.fill", "releaseHistory": "clock.arrow.circlepath", "disclaimer": "hand.raised.fill",
        "version": "tag.fill", "aboutApp": "info.square.fill",
    ]

    /// 关于 uXueScript › 功能介绍 + its 免责声明 row.
    static let aboutFeatures = ["book.pages", "sparkles", "checkmark.seal", "bubble.left.and.bubble.right", "chart.bar",
                                "sun.horizon", "iphone.radiowaves.left.and.right", "bolt", "paintpalette", "hand.raised"]
    /// AI 设置 › 本地答案缓存 「已缓存」.
    static let extra = ["tray.full.fill"]

    static func symbol(_ id: String) -> String { fixedRows[id] ?? "circle" }
}

// MARK: 1.2 (33) — how big / how slow

/// 1.2 (33, user: 「更大、更慢」): the two knobs every icon clip (glyph clips and part-drawn icons) is
/// played with. Authored values stay as designed; playback multiplies them.
enum IconMotion {
    /// Motion amplitude: rotation angles below a half turn (whole turns stay whole), offsets and the
    /// scale's distance from 100 % are multiplied by this.
    static let amplitude = 1.6
    /// Playback length: every key's duration — and the springs' response — is multiplied by this.
    static let pace = 1.5
    /// Response of the springy / smooth keys at this pace (SwiftUI's default 0.5 s × pace), so a slower
    /// clip still overshoots and settles like a spring instead of crawling.
    static var springResponse: Double { 0.5 * pace }

    static func amplify(_ value: Double, channel: IconClip.Channel, amplitude: Double) -> Double {
        switch channel {
        case .rotation, .fxRotation:
            return abs(value) < 180 ? value * amplitude : value
        case .x, .y, .fxX, .fxY:
            return value * amplitude
        case .scale, .fxScale:
            return max(0.02, 1 + (value - 1) * amplitude)
        case .opacity, .reveal, .mix:
            return value
        }
    }
}

// MARK: 1.2 (32) — icon clips (no SF Symbols effects)

/// 1.2 (32, user 17:25–17:28, crash on iPhone iOS 27.0.1 in RenderBox `RB::Symbol::Animation::apply`):
/// every icon choreography is played as a fixed, frame-driven CLIP on a static glyph — like a short
/// video. No `symbolEffect`, no symbol content transition: each SF Symbols effect of build 31 becomes
/// plain transform / opacity / mask keyframes of the whole glyph (draw on → left-to-right reveal mask,
/// bounce → hop + squash, wiggle → small rotation / shift, rotate → one turn, breathe → slow swell,
/// pulse → fade), and the magic-replace morph becomes a cross-fade to the other (static) symbol and back.
/// Every channel starts with a 1 ms key AT REST (a restart always begins at frame 0) and ends at rest
/// (the finished clip is the normal icon). Pure data, unit-tested.
struct IconClip: Equatable {
    /// Choreography tracks (as in build 31).
    var rotation: [IconKey] = []
    var scale: [IconKey] = []
    var x: [IconKey] = []
    var y: [IconKey] = []
    /// Former symbol effects, as whole-glyph transforms.
    var fxRotation: [IconKey] = []
    var fxScale: [IconKey] = []
    var fxX: [IconKey] = []
    var fxY: [IconKey] = []
    var opacity: [IconKey] = []
    /// Draw-on: width fraction of the reveal mask (1 = whole glyph).
    var reveal: [IconKey] = []
    /// Cross-fade to the swap symbol (0 = own symbol, 1 = swap symbol).
    var mix: [IconKey] = []
    var swapSymbol: String?

    static let restKey = 0.001

    /// Rest values per channel.
    enum Channel: CaseIterable {
        case rotation, scale, x, y, fxRotation, fxScale, fxX, fxY, opacity, reveal, mix
        var rest: Double {
            switch self {
            case .scale, .fxScale, .opacity, .reveal: return 1
            default: return 0
            }
        }
    }

    func keys(_ channel: Channel) -> [IconKey] {
        switch channel {
        case .rotation: return rotation
        case .scale: return scale
        case .x: return x
        case .y: return y
        case .fxRotation: return fxRotation
        case .fxScale: return fxScale
        case .fxX: return fxX
        case .fxY: return fxY
        case .opacity: return opacity
        case .reveal: return reveal
        case .mix: return mix
        }
    }

    /// Length of the clip (s): the longest channel.
    var duration: Double {
        Channel.allCases.map { keys($0).reduce(0) { $0 + $1.duration } }.max() ?? 0
    }

    private static func key(_ v: Double, _ d: Double, _ spring: Bool = false) -> IconKey {
        IconKey(value: v, duration: d, spring: spring)
    }

    /// The whole-glyph motion that stands in for one SF Symbols effect: (channel, keys from its start).
    static func motion(_ fx: IconFX) -> [(Channel, [IconKey])] {
        switch fx {
        case .draw:
            return [(.reveal, [key(0, 0.01), key(1, 0.45)])]
        case .bounceUp:
            return [(.fxY, [key(-4, 0.12), key(1, 0.1), key(0, 0.25, true)]),
                    (.fxScale, [key(1.1, 0.12), key(0.96, 0.1), key(1, 0.25, true)])]
        case .bounceDown:
            return [(.fxY, [key(3, 0.1), key(-1, 0.12), key(0, 0.25, true)]),
                    (.fxScale, [key(0.9, 0.1), key(1.04, 0.12), key(1, 0.25, true)])]
        case .wiggleLeft:
            return [(.fxRotation, [key(-10, 0.08), key(8, 0.1), key(-5, 0.1), key(0, 0.15, true)]),
                    (.fxX, [key(-2, 0.1), key(1, 0.12), key(0, 0.2, true)])]
        case .wiggleRight:
            return [(.fxRotation, [key(10, 0.08), key(-8, 0.1), key(5, 0.1), key(0, 0.15, true)]),
                    (.fxX, [key(2, 0.1), key(-1, 0.12), key(0, 0.2, true)])]
        case .wiggleClockwise:
            return [(.fxRotation, [key(12, 0.08), key(-8, 0.1), key(5, 0.1), key(0, 0.15, true)])]
        case .wiggleUp:
            return [(.fxY, [key(-2.5, 0.08), key(1.5, 0.1), key(-1, 0.1), key(0, 0.15, true)])]
        case .wiggleForward:
            return [(.fxX, [key(3, 0.1), key(-1, 0.12), key(0, 0.2, true)])]
        case .rotateClockwise:
            return [(.fxRotation, [key(360, 0.6), key(0, restKey)])]
        case .rotateCounterClockwise:
            return [(.fxRotation, [key(-360, 0.6), key(0, restKey)])]
        case .breathe:
            return [(.fxScale, [key(1.12, 0.3), key(1, 0.35)]),
                    (.opacity, [key(0.8, 0.3), key(1, 0.35)])]
        case .pulse:
            return [(.opacity, [key(0.45, 0.15), key(1, 0.25), key(0.6, 0.12), key(1, 0.2)])]
        }
    }

    /// Lays segments (start, keys) of one channel on a single timeline: holds at rest between them; a
    /// segment that would overlap the previous one starts when it ends (never two at once).
    static func timeline(_ rest: Double, _ segments: [(Double, [IconKey])]) -> [IconKey] {
        var out = [key(rest, restKey)]
        var cursor = 0.0
        for (start, keys) in segments.sorted(by: { $0.0 < $1.0 }) {
            let s = max(start, cursor)
            if s - cursor > 0.0005 { out.append(key(rest, s - cursor)) }
            out += keys
            cursor = s + keys.reduce(0) { $0 + $1.duration }
        }
        return out
    }

    static func make(_ c: IconChoreo, amplitude: Double = IconMotion.amplitude, pace: Double = IconMotion.pace) -> IconClip {
        base(c).scaled(amplitude: amplitude, pace: pace)
    }

    /// 1.2 (33): the clip at its authored size and speed, then `scaled` by IconMotion.
    func scaled(amplitude: Double, pace: Double) -> IconClip {
        var out = self
        func map(_ keys: [IconKey], _ channel: Channel) -> [IconKey] {
            keys.map { key in
                IconKey(value: IconMotion.amplify(key.value, channel: channel, amplitude: amplitude),
                        duration: key.duration == IconClip.restKey ? key.duration : key.duration * pace,
                        spring: key.spring)
            }
        }
        out.rotation = map(rotation, .rotation)
        out.scale = map(scale, .scale)
        out.x = map(x, .x)
        out.y = map(y, .y)
        out.fxRotation = map(fxRotation, .fxRotation)
        out.fxScale = map(fxScale, .fxScale)
        out.fxX = map(fxX, .fxX)
        out.fxY = map(fxY, .fxY)
        out.opacity = map(opacity, .opacity)
        out.reveal = map(reveal, .reveal)
        out.mix = map(mix, .mix)
        return out
    }

    static func base(_ c: IconChoreo) -> IconClip {
        var clip = IconClip()
        clip.rotation = timeline(0, [(0, c.rotation)])
        clip.scale = timeline(1, [(0, c.scale)])
        clip.x = timeline(0, [(0, c.x)])
        clip.y = timeline(0, [(0, c.y)])
        var segments: [Channel: [(Double, [IconKey])]] = [:]
        for step in c.steps {
            for (channel, keys) in motion(step.fx) { segments[channel, default: []].append((step.at, keys)) }
        }
        if let swap = c.swap {
            clip.swapSymbol = swap.symbol
            let hold = max(0, swap.back - swap.at - 0.3)
            segments[.mix, default: []].append((swap.at, [key(1, 0.3), key(1, hold), key(0, 0.3)]))
        }
        clip.fxRotation = timeline(0, segments[.fxRotation] ?? [])
        clip.fxScale = timeline(1, segments[.fxScale] ?? [])
        clip.fxX = timeline(0, segments[.fxX] ?? [])
        clip.fxY = timeline(0, segments[.fxY] ?? [])
        clip.opacity = timeline(1, segments[.opacity] ?? [])
        clip.reveal = timeline(1, segments[.reveal] ?? [])
        clip.mix = timeline(0, segments[.mix] ?? [])
        return clip
    }
}
