import SwiftUI
import UIKit
import WebKit

/// Tap anywhere outside a text field ends editing (number pads have no return key). Installed once
/// on the key window; never interferes with the course web view, text inputs, or alerts.
@MainActor
final class KeyboardDismissTap: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismissTap()
    private weak var window: UIWindow?
    private weak var recognizer: UITapGestureRecognizer?
    private var wantsEnabled = false

    func install() {
        guard let window = WebStage.keyWindow() else {
            DispatchQueue.main.async { KeyboardDismissTap.shared.install() }
            return
        }
        guard window !== self.window else { return }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        // Build 12: never delays or cancels touches (the build-11 crash on 课程 was UIKit's
        // touch-delaying path, -[UIGestureRecognizer _delayTouchesForEvent:inPhase:]).
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        tap.isEnabled = wantsEnabled
        window.addGestureRecognizer(tap)
        self.window = window
        recognizer = tap
    }

    /// Only on the native pages (进度 / AI 设置 / 设置 / 日志 in front). Disabled on the 课程 tab
    /// and the welcome area, so no app recognizer is in the window's gesture environment while
    /// the course web view gets touches.
    func setEnabled(_ enabled: Bool) {
        wantsEnabled = enabled
        if recognizer?.isEnabled != enabled { recognizer?.isEnabled = enabled }
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        recognizer.view?.endEditing(true)
    }

    nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        MainActor.assumeIsolated {
            var view = touch.view
            while let current = view {
                // Never take part in touches on the course web views (or their stage): the page
                // gets its taps exactly as without this recognizer.
                if current is WKWebView || current === WebStage.shared.container { return false }
                if current is UITextField || current is UITextView { return false }
                if current.next is UIAlertController { return false }
                view = current.superview
            }
            return true
        }
    }

    nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                       shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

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
