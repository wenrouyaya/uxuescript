import SwiftUI

// 1.3 Beta (39) AI 设置 drawers (user 13:42): every group of the AI 设置 tab starts folded to one title row with
// a one-line summary of its current state; a tap opens the group's full content, another tap folds it. The
// open / close uses a system spring, or no animation under 减弱动态效果 / 「全部动画」 off. No setting was
// removed or re-keyed — only where the rows are drawn changed.

/// The first row of a drawer card: group title, current-state summary, a chevron that turns when open.
/// A plain cell button (the whole row is the tap target); the chevron is an accessory glyph, not an icon.
struct DrawerHeaderRow: View {
    let title: String
    let summary: String
    let open: Bool
    /// 1.3 Beta (43): every AI 设置 drawer title carries an animated part icon like the other settings rows.
    var symbol: String = ""
    var color: Color = .blue
    /// 1.3 (46): bumped on every fold → open, so the title icon replays even though the row stays mounted.
    var replay: Int = 0
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                if symbol.isEmpty {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .layoutPriority(1)
                } else {
                    SettingsIcon(title, symbol: symbol, color: color, replay: replay, iconKey: "header")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .layoutPriority(1)
                }
                Spacer(minLength: 8)
                if !summary.isEmpty {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .cellButton()
        .iconRow()
        // 1.3 (46): opening is a light tap, folding back is softer.
        .uxsHaptic(trigger: open) { _, new in new ? .light : .soft }
        .accessibilityValue(open ? "已展开" : "已收起")
        .accessibilityHint(open ? "点一下收起" : "点一下展开")
    }
}

/// Which AI 设置 drawers are open (folded by default on every launch).
enum AIDrawer: String, CaseIterable {
    case solver, provider, connection, global, cache

    var title: String {
        switch self {
        case .solver: return "答题方式"
        case .provider: return "服务商与模型"
        case .connection: return "接口与 API Key"
        case .global: return "并发与批量"
        case .cache: return "本地答案缓存"
        }
    }

    /// 1.3 Beta (44): key prefix of this drawer's row icons; cleared when the drawer opens so
    /// its icons can be claimed again on the next open (and never before they are actually on screen).
    var iconNamespace: String { "ai.\(rawValue)." }

    /// The system spring for opening / closing; nil = no animation (减弱动态效果 / 「全部动画」 off).
    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.18)
    }
}
