import SwiftUI

// DIAGNOSTIC BUILD ONLY (branch ios-diag-target18): build 12 code with the deployment target
// lowered from 26.0 to 18.0. These wrappers only exist so it compiles; on an iOS 26+ device they
// take the iOS 26 branch, so the UI and behaviour are the same as build 12.
extension View {
    @ViewBuilder
    func diagGlass<S: Shape>(_ shape: S) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            self
        }
    }

    @ViewBuilder
    func diagSoftTopEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }
}
