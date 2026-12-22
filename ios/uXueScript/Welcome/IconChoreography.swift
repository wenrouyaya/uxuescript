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
        "brain.head.profile": IconChoreo(steps: [fx(0, .draw), fx(0.45, .breathe)], x: slide(-2, delay: 0.2),
                                         summary: "侧脸轮廓逐笔画出，脑子按层「呼吸」一下，头部轻轻前倾"),
        "wand.and.stars.inverse": IconChoreo(steps: [fx(0.2, .bounceUp)], rotation: [k(-28, 0.16), s(14, 0.2), s(0, 0.32)], anchor: .bottomLeading,
                                             summary: "魔杖从左下角挥起、回摆过头再落定，星星按层弹出"),
        "platter.filled.top.iphone": IconChoreo(steps: [fx(0, .draw), fx(0.35, .bounceDown)], scale: squash(0.9, 1.08, delay: 0.3),
                                                summary: "手机外框逐笔画出，顶部的灵动岛按层落下并弹一下"),
        "paintbrush.fill": IconChoreo(rotation: [k(-22, 0.14), k(18, 0.16), k(-10, 0.14), s(0, 0.3)], x: [k(-2, 0.14), k(2, 0.16), s(0, 0.4)],
                                      anchor: .bottomTrailing, summary: "画笔绕笔尾左右刷两下，同时横向带过，回弹停住"),
        "lock.shield.fill": IconChoreo(steps: [fx(0.1, .bounceDown)], y: hop(2, delay: 0.05),
                                       swap: IconSwap(symbol: "checkmark.shield.fill", at: 0.35, back: 0.9),
                                       summary: "盾牌下压一弹，锁变形为对勾再变回锁"),
        "info.circle.fill": IconChoreo(steps: [fx(0, .draw), fx(0.28, .bounceDown)], y: [k(-5, 0.01), s(1.5, 0.2), s(0, 0.3)],
                                       summary: "「i」的竖笔逐笔画出，圆点从上方掉下并回弹（按层分开动）"),
        // ── 运行
        "gauge.with.dots.needle.67percent": IconChoreo(steps: [fx(0, .draw)], rotation: [k(0, 0.2), k(-35, 0.16), s(20, 0.24), s(0, 0.3)],
                                                       summary: "表盘刻度逐笔画出，指针先回零再甩过头、回弹到位"),
        "timer": IconChoreo(steps: [fx(0, .draw), fx(0.3, .rotateClockwise)], y: hop(2, delay: 0.5),
                            summary: "表圈逐笔画出，指针按层转一圈，顶上的按钮被按下弹起"),
        "speaker.slash.fill": IconChoreo(scale: squash(0.88, 1.1), swap: IconSwap(symbol: "speaker.wave.3.fill", at: 0.1, back: 0.75),
                                         summary: "斜线抹去、声波一圈圈冒出，再收回成静音"),
        "house.fill": IconChoreo(steps: [fx(0.2, .bounceUp)], y: dropIn(6), summary: "房子从上方落下，屋顶和门按层先后弹一下"),
        "arrow.up.and.down.text.horizontal": IconChoreo(steps: [fx(0, .wiggleUp)], y: [k(-3, 0.14), k(3, 0.18), s(0, 0.3)],
                                                        summary: "上下箭头按层先上后下滑动，文字行跟着轻晃"),
        "list.bullet.rectangle.portrait.fill": IconChoreo(steps: [fx(0, .draw), fx(0.4, .bounceDown)], x: slide(2, delay: 0.3),
                                                          summary: "清单的每一行逐笔画出，行首圆点按层依次落下"),
        "sun.max.fill": IconChoreo(steps: [fx(0.1, .rotateClockwise)], scale: squash(0.82, 1.18),
                                   swap: IconSwap(symbol: "sun.min.fill", at: 0.05, back: 0.4),
                                   summary: "太阳先收成小太阳再放大，光芒按层转一圈"),
        "waveform": IconChoreo(steps: [fx(0, .pulse), fx(0.35, .bounceUp)], scale: squash(0.9, 1.08, delay: 0.1),
                               summary: "声波条按层一根根跳动，像音量起伏"),
        "bolt.fill": IconChoreo(steps: [fx(0.3, .pulse)], rotation: shake(9, 3), scale: squash(0.8, 1.2),
                                summary: "闪电猛地一缩一放并抖三下，再闪一下光"),
        "forward.end.fill": IconChoreo(steps: [fx(0.1, .wiggleForward)], x: [k(5, 0.14), k(-2, 0.14), s(0, 0.3)],
                                       summary: "快进三角向右冲到竖线，撞一下弹回"),
        // ── AI
        "bubble.left.and.bubble.right.fill": IconChoreo(steps: [fx(0, .bounceUp), fx(0.3, .wiggleRight)], y: hop(2),
                                                        summary: "左边气泡先弹起，右边气泡接着弹起并回一下头，像一来一回对话"),
        "forward.fill": IconChoreo(steps: [fx(0.05, .wiggleForward)], x: [k(4, 0.12), k(-1, 0.12), k(3, 0.12), s(0, 0.3)],
                                   summary: "两个三角先后向前冲两次，再回位"),
        "paperplane.fill": IconChoreo(rotation: [k(-14, 0.12), s(0, 0.3)], x: [k(10, 0.22), k(-10, 0.01), s(0, 0.32)], y: [k(-8, 0.22), k(8, 0.01), s(0, 0.32)],
                                      summary: "纸飞机抬头往右上飞出画面，再从左下滑回原位"),
        "checklist": IconChoreo(steps: [fx(0, .draw), fx(0.45, .bounceUp)], x: slide(1.5, delay: 0.4),
                                summary: "清单逐行画出、对勾一个个打上，然后整列轻弹"),
        "questionmark.square.dashed": IconChoreo(steps: [fx(0.15, .wiggleLeft)], rotation: tilt(-16), scale: squash(0.85, 1.12),
                                                 summary: "问号歪头想一想（左右摆），虚线框一缩一放"),
        // ── 账号
        "person.crop.circle.badge.plus": IconChoreo(steps: [fx(0, .draw), fx(0.35, .bounceUp)], scale: squash(0.85, 1.12, delay: 0.3),
                                                    summary: "人像圆圈逐笔画出，右下角的加号按层弹出"),
        // ── 动画
        "power.circle.fill": IconChoreo(steps: [fx(0, .draw), fx(0.3, .bounceDown)], y: [k(-4, 0.12), s(1, 0.2), s(0, 0.3)],
                                        summary: "电源圆环逐笔画出，竖线从上方按下并回弹，像按下开关"),
        "sparkles": IconChoreo(steps: [fx(0, .bounceUp), fx(0.3, .breathe)], rotation: tilt(12), scale: squash(0.8, 1.15),
                               summary: "大小三颗星按层先后闪出，整组转一下再呼吸一次"),
        "hare.fill": IconChoreo(rotation: [k(-10, 0.12), k(6, 0.12), s(0, 0.28)], x: [k(6, 0.12), k(-3, 0.12), k(4, 0.1), s(0, 0.28)], y: [k(-4, 0.12), k(0, 0.1), k(-3, 0.1), s(0, 0.28)],
                           summary: "兔子向前蹦两下（前倾、落地、再蹦），回到原地"),
        "water.waves": IconChoreo(steps: [fx(0, .pulse)], x: [k(-3, 0.18), k(3, 0.22), k(-1.5, 0.2), s(0, 0.3)],
                                  summary: "三道波纹按层依次起伏，同时左右流动"),
        "list.bullet.indent": IconChoreo(steps: [fx(0, .bounceDown), fx(0.3, .wiggleRight)], y: dropIn(5),
                                         summary: "每一行从上往下依次落入（瀑布），缩进的一行再向右推一下"),
        "square.stack.3d.down.forward.fill": IconChoreo(steps: [fx(0, .bounceDown)], scale: squash(0.86, 1.1), y: hop(2, delay: 0.15),
                                                        summary: "三层卡片从后往前按层压下，再整体弹回"),
        "arrow.up.left.and.arrow.down.right": IconChoreo(scale: [k(0.7, 0.14), s(1.25, 0.2), s(1, 0.3)],
                                                         swap: IconSwap(symbol: "arrow.down.right.and.arrow.up.left", at: 0.05, back: 0.4),
                                                         summary: "两个箭头先向内收拢，再向外放大展开，像卡片放大"),
        "arrow.up.and.down.circle.fill": IconChoreo(steps: [fx(0.1, .wiggleUp)], y: [k(-5, 0.14), k(4, 0.16), k(-2, 0.14), s(0, 0.32)],
                                                    summary: "圆钮上下弹两次，像被手指甩动后弹性回位"),
        "textformat": IconChoreo(steps: [fx(0, .draw)], scale: squash(0.9, 1.1, delay: 0.3), y: hop(3, delay: 0.3),
                                 summary: "大小两个字母逐笔写出，再一起跳一下"),
        "number": IconChoreo(rotation: [k(-90, 0.16), s(0, 0.4)], scale: squash(0.75, 1.15), summary: "井号像计数器一样翻转一下，缩放后落定"),
        "plus.forwardslash.minus": IconChoreo(steps: [fx(0, .bounceUp)], rotation: [k(0, 0.15), k(-20, 0.12), s(0, 0.3)],
                                              summary: "加号先弹起，斜线一扫，减号随后弹起（按层）"),
        "square.stack.3d.up.fill": IconChoreo(steps: [fx(0, .bounceUp), fx(0.35, .wiggleLeft)], y: hop(3),
                                              summary: "三层方块从下往上按层弹起，顶层再晃一下"),
        "wand.and.stars": IconChoreo(steps: [fx(0.18, .bounceUp)], rotation: [k(24, 0.16), s(-12, 0.2), s(0, 0.3)], anchor: .bottomLeading,
                                     summary: "魔杖向右一挥（回摆过头），星星按层冒出"),
        "hand.point.up.left.fill": IconChoreo(scale: [k(0.8, 0.1), s(1.08, 0.2), s(1, 0.3)], x: [k(-2, 0.1), s(0, 0.4)], y: [k(-2, 0.1), s(0, 0.4)],
                                              summary: "手指向左上点一下（按下缩小），再回弹"),
        "capsule.on.capsule.fill": IconChoreo(steps: [fx(0.1, .bounceUp)], scale: squash(0.85, 1.1, delay: 0.1), y: [k(-4, 0.16), s(0, 0.35)],
                                              summary: "上面的胶囊从下面的胶囊里分出来弹起，再融合回去"),
        "circle.dashed": IconChoreo(steps: [fx(0, .rotateClockwise)], scale: squash(0.85, 1.1, delay: 0.2),
                                    swap: IconSwap(symbol: "circle.inset.filled", at: 0.35, back: 0.85),
                                    summary: "虚线环转一圈，变成填满的进度环再变回虚线"),
        "hand.tap.fill": IconChoreo(steps: [fx(0.12, .pulse)], scale: [k(0.82, 0.1), s(1, 0.25)], y: [k(2, 0.1), s(0, 0.3)],
                                    summary: "手指点按下去（缩小、下沉），指尖的波纹按层扩散一次"),
        "photo.on.rectangle.angled": IconChoreo(steps: [fx(0.2, .bounceUp)], rotation: tilt(-10), x: slide(-2),
                                                summary: "后面的画框歪一下，前面的照片按层弹起，像背景在流动"),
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
        "square.grid.2x2.fill": IconChoreo(steps: [fx(0, .bounceUp), fx(0.3, .pulse)], rotation: tilt(-8, delay: 0.2),
                                           summary: "四个方块按层逐个弹起，再一起闪一下"),
        "checkmark.circle.fill": IconChoreo(steps: [fx(0, .draw)], scale: squash(0.85, 1.12, delay: 0.3),
                                            swap: IconSwap(symbol: "checkmark.circle", at: 0.55, back: 0.95),
                                            summary: "圆圈和对勾逐笔画出，填充褪去再填满"),
        "list.number": IconChoreo(steps: [fx(0, .draw), fx(0.4, .bounceDown)], x: slide(2, delay: 0.3),
                                  summary: "1、2、3 三行逐行写出，编号按层依次落下"),
        // ── 欢迎区与外观
        "person.fill": IconChoreo(steps: [fx(0.1, .bounceUp)], rotation: tilt(-8, delay: 0.2),
                                  swap: IconSwap(symbol: "person.fill.checkmark", at: 0.35, back: 0.9),
                                  summary: "人像弹起点头，旁边冒出对勾再收回"),
        "dock.arrow.down.rectangle": IconChoreo(steps: [fx(0, .bounceDown)], y: [k(3, 0.14), k(-2, 0.14), s(0, 0.3)],
                                                summary: "底栏箭头往下压，底栏缩一下再弹回"),
        "hand.wave.fill": IconChoreo(rotation: [k(20, 0.12), k(-12, 0.12), k(18, 0.12), k(-8, 0.12), s(0, 0.3)], y: hop(2), anchor: .bottom,
                                     summary: "手掌抬起，绕手腕来回挥两下，像打招呼"),
        "paintpalette.fill": IconChoreo(steps: [fx(0.1, .bounceUp)], rotation: [k(-18, 0.16), s(10, 0.2), s(0, 0.3)],
                                        summary: "调色盘转一下，盘上的颜料点按层依次跳起"),
        // ── 隐私与数据
        "list.bullet.rectangle": IconChoreo(steps: [fx(0, .draw)], scale: squash(0.9, 1.08, delay: 0.35), y: hop(2, delay: 0.35),
                                            summary: "日志的每一行逐笔写出，然后整页轻跳"),
        // ── 关于
        "book.fill": IconChoreo(steps: [fx(0.2, .bounceUp)], rotation: tilt(-10), swap: IconSwap(symbol: "book.closed.fill", at: 0.05, back: 0.45),
                                summary: "书合上再翻开，书页按层弹一下"),
        "clock.arrow.circlepath": IconChoreo(steps: [fx(0, .draw), fx(0.3, .rotateCounterClockwise)], scale: squash(0.9, 1.08, delay: 0.5),
                                             summary: "环形箭头逐笔画出，表针按层倒着转一圈，像回看历史"),
        "hand.raised.fill": IconChoreo(steps: [fx(0.3, .wiggleUp)], scale: squash(0.9, 1.1), y: [k(6, 0.01), s(-2, 0.22), s(0, 0.3)],
                                       summary: "手掌从下方举起停住，再轻轻晃一下，像「请先阅读」"),
        "tag.fill": IconChoreo(steps: [fx(0.5, .bounceDown)], rotation: [k(-25, 0.14), k(15, 0.14), k(-8, 0.12), s(0, 0.3)], anchor: .top,
                               summary: "版本标签挂在顶端左右荡两下，停住时标签孔按层一弹"),
        "info.square.fill": IconChoreo(steps: [fx(0, .draw), fx(0.28, .bounceDown)], scale: squash(0.9, 1.1, delay: 0.25),
                                       summary: "「i」的竖笔画出，圆点掉落回弹，方框一缩一放"),
        // ── AI 设置
        "archivebox.fill": IconChoreo(steps: [fx(0.15, .bounceDown)], scale: squash(0.88, 1.08, delay: 0.2), y: dropIn(5),
                                      summary: "箱盖掀起落下（按层），箱子下沉一弹，像把答案收进去"),
        "tray.full.fill": IconChoreo(steps: [fx(0, .bounceDown)], y: hop(2, delay: 0.2), swap: IconSwap(symbol: "tray.fill", at: 0.4, back: 0.85),
                                     summary: "纸张落进托盘，托盘清空再装满"),
        // ── 关于 uXueScript › 功能介绍 / 免责声明（线框图标）
        "book.pages": IconChoreo(steps: [fx(0, .draw), fx(0.4, .bounceUp)], rotation: tilt(-8, delay: 0.3),
                                 summary: "书页逐笔画出，再一页页翻起"),
        "checkmark.seal": IconChoreo(steps: [fx(0, .draw)], rotation: [k(0, 0.3), k(-20, 0.14), s(0, 0.35)],
                                     summary: "徽章花边和对勾逐笔画出，徽章转一下盖章"),
        "bubble.left.and.bubble.right": IconChoreo(steps: [fx(0, .draw), fx(0.4, .wiggleLeft)], y: hop(2, delay: 0.35),
                                                   summary: "两个气泡依次画出，再一起点头"),
        "chart.bar": IconChoreo(steps: [fx(0, .bounceUp), fx(0.3, .pulse)], scale: [k(1, 0.01), k(0.85, 0.12), s(1, 0.3)], anchor: .bottom,
                                summary: "柱子从底部按层一根根长高，像统计在增加"),
        "sun.horizon": IconChoreo(steps: [fx(0.2, .rotateClockwise)], y: [k(6, 0.01), s(-1, 0.3), s(0, 0.3)],
                                  summary: "太阳从地平线下升起，光芒按层转动"),
        "iphone.radiowaves.left.and.right": IconChoreo(steps: [fx(0, .pulse), fx(0.4, .bounceUp)], scale: squash(0.9, 1.08),
                                                       summary: "两侧的电波一圈圈向外扩散，手机一缩一放"),
        "bolt": IconChoreo(steps: [fx(0, .draw)], rotation: shake(8, 3), summary: "闪电逐笔画出，再抖三下放电"),
        "paintpalette": IconChoreo(steps: [fx(0, .draw)], rotation: [k(0, 0.3), k(-16, 0.14), s(0, 0.3)],
                                   summary: "调色盘轮廓和颜料点逐笔画出，盘子转一下"),
        "hand.raised": IconChoreo(steps: [fx(0, .draw), fx(0.4, .wiggleUp)], y: hop(2, delay: 0.3),
                                  summary: "手掌轮廓逐笔画出，再举起晃一下"),
        // ── 使用说明的分组图标
        "play.circle": IconChoreo(steps: [fx(0, .draw)], scale: squash(0.85, 1.12, delay: 0.35), summary: "圆圈和播放键逐笔画出，再回弹"),
        "sparkles.rectangle.stack": IconChoreo(steps: [fx(0, .bounceUp), fx(0.3, .breathe)], y: hop(2, delay: 0.1),
                                               summary: "卡片叠起，星星按层闪出并呼吸"),
        "waveform.path.ecg": IconChoreo(steps: [fx(0, .draw)], scale: squash(0.92, 1.08, delay: 0.45),
                                        summary: "心电线从左到右逐笔画出，像心跳一次"),
        "questionmark.circle": IconChoreo(steps: [fx(0, .draw)], rotation: tilt(-14, delay: 0.3), summary: "问号逐笔写出，再歪头一下"),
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
        "lockSpeed": "gauge.with.dots.needle.67percent", "switchingCd": "timer", "muteWebview": "speaker.slash.fill",
        "oldHome": "house.fill", "pageScrollFix": "arrow.up.and.down.text.horizontal",
        "keepScreenOn": "sun.max.fill", "backgroundAudio": "waveform", "pageKeepAlive": "bolt.fill", "skipCountdown": "forward.end.fill",
        "autoDiscuss": "bubble.left.and.bubble.right.fill", "keepSpeedOnWatchDuration": "forward.fill",
        "autoSubmitWork": "paperplane.fill", "reviewBeforeSubmit": "checklist", "answerUnmarkedQuiz": "questionmark.square.dashed",
        "pageAnimations": "sparkles", "animationSpeed": "hare.fill", "backgroundFlow": "water.waves",
        "nickname": "person.fill", "tabBarMinimize": "dock.arrow.down.rectangle", "welcomeReturn": "hand.wave.fill",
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

    static func make(_ c: IconChoreo) -> IconClip {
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
