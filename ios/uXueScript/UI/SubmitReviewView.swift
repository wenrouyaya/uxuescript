import SwiftUI

/// 1.1 (26) 「提交前复核」 (default off, 设置 › 课程): before the page scripts submit a chapter quiz
/// or a homework by themselves, the user sees what the app filled in and decides. A stock sheet
/// (full page: glass sections + the shared blur-in entrance); it cannot be swiped away — the user
/// picks 「确认提交」 or 「暂不提交」, and the prompt is answered exactly once.
struct SubmitReviewView: View {
    let prompt: PromptRequest
    let onAnswer: (Bool) -> Void
    @State private var answered = false

    /// First lines of the message: what happens; the rest: one line per filled question.
    private var lines: [String] { prompt.message.components(separatedBy: "\n") }
    private var intro: [String] { Array(lines.prefix { !$0.isEmpty }) }
    private var answers: [String] {
        Array(lines.drop { !$0.isEmpty }).filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationStack {
            GlassPageStack {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(intro, id: \.self) { line in
                        Text(line)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RowMetrics.horizontalPadding + RowMetrics.sideMargin)
                .revealItem(.text, delay: 0)
                if !answers.isEmpty {
                    GlassSection("本软件填写的答案", footer: "取消后不会提交，网页上的答案会保留，用户可以逐题核对后自己提交。", order: 1) {
                        ForEach(Array(answers.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
            .background { AmbientBackground(animated: false) }
            .paletteTint()
            .pageEntrance()
            .navigationTitle(SubmitReview.title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(true)
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            Button(role: .cancel) {
                finish(false)
            } label: {
                Text(prompt.cancelLabel == "No" ? "暂不提交" : prompt.cancelLabel)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glass)
            Button {
                finish(true)
            } label: {
                Text(prompt.confirmLabel == "Yes" ? "确认提交" : prompt.confirmLabel)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(answered)
        .padding(.horizontal, RowMetrics.sideMargin)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func finish(_ value: Bool) {
        guard !answered else { return }
        answered = true
        onAnswer(value)
    }
}
