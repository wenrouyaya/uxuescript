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
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color))
        }
    }
}
