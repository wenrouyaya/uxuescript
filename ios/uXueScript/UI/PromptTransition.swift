import SwiftUI

/// 1.1 (26), user 2026-12-21 14:23: the 课程 glass confirm (ConfirmCard in PromptLayer) appears
/// like an iOS alert — the card fades in while it settles from 1.08× to 1×, with a short spring,
/// and fades out when it is answered; the dimming behind it only fades. This is the ONLY animated
/// in-page prompt: other in-page hints / toasts stay without animation, the web view is never
/// animated or blurred (the transition is on the card inside PromptLayer, an overlay above it).
/// Nothing in the web scripts changes; the answer path is unchanged (`PromptRequest.finish` once).
enum PromptTransition {
    /// Spring of the entrance / exit.
    static let duration: Double = 0.28
    static let animation: Animation = .spring(duration: duration, bounce: 0)
    /// Start scale of the card (iOS alerts settle from slightly larger).
    static let startScale: CGFloat = 1.08
    /// Card: fade + scale in, fade out.
    static let card: AnyTransition = .asymmetric(
        insertion: .opacity.combined(with: .scale(scale: startScale)),
        removal: .opacity
    )
    /// Dimming backdrop: fade only.
    static let backdrop: AnyTransition = .opacity
}

/// The confirm prompt is the 「提交前复核」 review (injected/chaoxing/questions/review.js) when its
/// title is this; it opens as a native sheet instead of the glass card.
enum SubmitReview {
    static let title = "提交前复核"

    static func isReview(_ title: String?) -> Bool { title == Self.title }
}
