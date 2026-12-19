import SwiftUI
import UIKit

/// Corner radius of an inset-grouped cell: iOS 26's rounder sections, 10 pt before.
enum CellMetrics {
    static var cornerRadius: CGFloat {
        if #available(iOS 26.0, *) { return 24 }
        return 10
    }
    static let horizontalPadding: CGFloat = 20
    static let verticalPadding: CGFloat = 8
    /// Text leading of a `SettingsIcon` row (padding + 28 pt badge + 14 pt spacing): its separator starts here.
    static let iconTextLeading: CGFloat = horizontalPadding + 28 + 14
}

/// The row's own inset-grouped background: a segment of the section's continuous rounded
/// rectangle (first row rounds its top corners, last row its bottom ones, a single row all four),
/// in `secondarySystemGroupedBackground` (follows dark mode), with an inset hairline separator
/// under every row but the last.
struct CellBackground: View {
    var position: CellPosition
    var separatorLeading: CGFloat
    var pressed = false
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let radius = CellMetrics.cornerRadius
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: position.roundsTop ? radius : 0,
            bottomLeadingRadius: position.roundsBottom ? radius : 0,
            bottomTrailingRadius: position.roundsBottom ? radius : 0,
            topTrailingRadius: position.roundsTop ? radius : 0,
            style: .continuous)
        ZStack(alignment: .bottomLeading) {
            if position.drawsBackground {
                shape.fill(Color(.secondarySystemGroupedBackground))
            }
            if pressed {
                shape.fill(Color(.systemFill))
            }
            if position.hasSeparator {
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 1 / max(displayScale, 1))
                    .padding(.leading, separatorLeading)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Pressed state of a tappable row (its `CellButtonStyle`), so the row's own background can draw
/// the native grey highlight under the whole cell.
private struct CellPressedKey: EnvironmentKey {
    static let defaultValue: Binding<Bool>? = nil
}

extension EnvironmentValues {
    fileprivate var cellPressed: Binding<Bool>? {
        get { self[CellPressedKey.self] }
        set { self[CellPressedKey.self] = newValue }
    }
}

/// One row of a native list on 进度 / AI 设置 / 设置 / 日志. The system row background and
/// separator are hidden; the row draws its own (see `CellBackground`) inside the animated content,
/// so background + content float up, sharpen and fade in together (`RevealRow`).
struct RevealCell: ViewModifier {
    var position: CellPosition
    var separatorLeading: CGFloat
    @Environment(\.defaultMinListRowHeight) private var minRowHeight
    @State private var pressed = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, CellMetrics.horizontalPadding)
            .padding(.vertical, CellMetrics.verticalPadding)
            .frame(maxWidth: .infinity, minHeight: max(minRowHeight, 44), alignment: .leading)
            .environment(\.cellPressed, $pressed)
            .background(CellBackground(position: position, separatorLeading: separatorLeading, pressed: pressed))
            .revealRow()
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// Tappable rows (Button / Link) in a revealed cell: tinted (red for destructive, grey when
/// disabled) like a native list button; the whole cell highlights while pressed.
struct CellButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CellButtonLabel(configuration: configuration)
    }

    private struct CellButtonLabel: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.cellPressed) private var cellPressed

        var body: some View {
            configuration.label
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onChange(of: configuration.isPressed) { _, isPressed in
                    cellPressed?.wrappedValue = isPressed && isEnabled
                }
        }

        private var foreground: AnyShapeStyle {
            if !isEnabled { return AnyShapeStyle(HierarchicalShapeStyle.tertiary) }
            if configuration.role == .destructive { return AnyShapeStyle(Color.red) }
            return AnyShapeStyle(TintShapeStyle())
        }
    }
}

extension View {
    /// A list row whose own background (and separator) reveals with it. `position` is the row's
    /// place in its section; `separatorLeading` where its separator starts (text leading).
    func revealCell(_ position: CellPosition, separatorLeading: CGFloat = CellMetrics.horizontalPadding) -> some View {
        modifier(RevealCell(position: position, separatorLeading: separatorLeading))
    }

    /// `revealCell` for a row whose label is a `SettingsIcon` (separator starts at the title).
    func revealIconCell(_ position: CellPosition) -> some View {
        revealCell(position, separatorLeading: CellMetrics.iconTextLeading)
    }

    /// A tappable row: native-looking list button inside a revealed cell.
    func cellButton() -> some View { buttonStyle(CellButtonStyle()) }

    /// Section header / footer text: reveals in order with the rows.
    func revealHeader() -> some View { revealRow() }
}
