import SwiftUI

/// Row title with a small SF Symbol in a rounded-square colour badge, like iOS Settings.
/// Used sparingly (设置 only), from a few system colours.
struct SettingsIcon: View {
    let title: String
    let symbol: String
    var color: Color = .blue

    init(_ title: String, symbol: String, color: Color = .blue) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        // Fixed geometry (28 pt badge, 14 pt gap) so the row's own separator can start exactly at
        // the title (`RowMetrics.iconTextLeading`), like iOS Settings.
        HStack(alignment: .center, spacing: RowMetrics.iconSpacing) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: RowMetrics.iconColumn, height: RowMetrics.iconColumn)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color))
                .accessibilityHidden(true)
            Text(title)
        }
    }
}
