import SwiftUI

/// Build 25: the forced read of 《免责声明与隐私政策》 (DisclaimerConsent / DisclaimerGate). Covers the
/// whole app above both layers until 「我已阅读并同意」 is tapped; that button stays disabled for 3 s
/// (time-based countdown 「我已阅读并同意（3）」…) and there is no other way out — no 跳过, no swipe
/// to dismiss (it is not a sheet), no close button. The web views keep loading underneath and are
/// never animated or blurred: this is an opaque sibling above them, mounted only while it is shown
/// (like the welcome layer), so its button is not around afterwards. Same glass page and blur-in
/// entrance as the other native pages. Stock SwiftUI only; state is written in task / button actions.
struct DisclaimerGateView: View {
    @ObservedObject private var gate = DisclaimerGate.shared
    @State private var remaining = DisclaimerConsent.countdown
    @State private var agreed = false

    var body: some View {
        NavigationStack {
            GlassPageStack {
                DisclaimerSections()
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .safeAreaInset(edge: .bottom, spacing: 0) { agreeBar }
            .background { AmbientBackground(animated: false) }
            .paletteTint()
            .pageEntrance()
            .navigationTitle("请先阅读免责声明")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            // Time-based (not scroll-based): wall clock since the gate appeared.
            let start = Date()
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if Task.isCancelled { return }
                let left = DisclaimerConsent.remaining(elapsed: Date().timeIntervalSince(start))
                if left != remaining { remaining = left }
            }
        }
    }

    private var agreeBar: some View {
        VStack(spacing: 8) {
            Button {
                guard DisclaimerConsent.canAgree(remaining: remaining), !agreed else { return }
                agreed = true
                gate.agree()
            } label: {
                Text(DisclaimerConsent.buttonTitle(remaining: remaining))
                    .font(.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(!DisclaimerConsent.canAgree(remaining: remaining) || agreed)
            .animation(.snappy, value: remaining)
            .accessibilityHint(remaining > 0 ? "请先阅读，\(remaining) 秒后可以点按" : "同意后进入应用")
            Text("同意后不会再次强制显示，之后可在 设置 › 关于 › 免责声明 随时查看。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        // Build 26: the button lines up with the glass cards above (same side margin).
        .padding(.horizontal, RowMetrics.sideMargin)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }
}
