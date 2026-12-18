import SwiftUI
import WidgetKit

/// Widget extension of uXueScript: only the AI-answering Live Activity (no Home Screen widgets).
@main
struct UXSLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        SolveLiveActivity()
    }
}
