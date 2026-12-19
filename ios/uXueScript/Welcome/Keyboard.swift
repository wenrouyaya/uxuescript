import SwiftUI

// Build 14: the window-level tap-to-dismiss-keyboard recognizer (KeyboardDismissTap, build 8–13)
// is gone. It was a UITapGestureRecognizer on the UIWindow — an ancestor of the 课程 web view — and
// is one of the three build-8/9 suspects for the 课程 tap crash (-[UIGestureRecognizer
// _delayTouchesForEvent:inPhase:] inserting nil; build 7 had no such recognizer and did not crash).
// The keyboard now closes only through SwiftUI: 「完成」 above the keyboard (@FocusState → nil),
// scrolling the page (.scrollDismissesKeyboard), and leaving the field. The app adds NO UIKit
// gesture recognizer anywhere (CI guard).

/// 「完成」 above the keyboard, shown only by the view whose field is focused (several tabs adding
/// keyboard toolbars at once would duplicate the button).
struct KeyboardDoneToolbar: ToolbarContent {
    let visible: Bool
    let done: () -> Void

    var body: some ToolbarContent {
        // Build 12: the keyboard toolbar item exists only while this view's own field is focused
        // (a mounted page no longer keeps an empty keyboard toolbar around while the 课程 web
        // view becomes first responder).
        if visible {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成", action: done).fontWeight(.semibold)
            }
        }
    }
}
