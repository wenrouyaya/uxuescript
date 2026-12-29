import Foundation
import SwiftUI

/// 1.4.5 (55): native-only 识别本页题目 UI. A top strip on the 课程 web page and a compact glass
/// pill docked into each native page's own free slot (top bar / bottom above tab bar / toolbar).
/// Every view here only projects `ManualAnswerController`; the web page never receives UI.
enum ManualAnswerDockPlacement: Equatable {
    case topBarTrailing
    case bottomCenter
}

enum ManualAnswerTime {
    static func text(_ date: Date, startedAt: Date?, finishedAt: Date?) -> String {
        guard let startedAt else { return "00:00" }
        let end = finishedAt ?? date
        let seconds = max(0, Int(end.timeIntervalSince(startedAt)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

@MainActor
private enum ManualAnswerCopy {
    static func activeTitle(_ c: ManualAnswerController) -> String {
        if let tool = c.toolStatus { return tool.short }
        switch c.phase {
        case .detecting: return "识别中"
        case .thinking: return c.isAuto && c.detailedReasoning && c.answering ? "整理答案" : "思考中"
        case .filling: return "填写中"
        default: return ""
        }
    }

    static func activeHeadline(_ c: ManualAnswerController) -> String {
        if let tool = c.toolStatus { return tool.headline }
        switch c.phase {
        case .detecting: return "正在识别本页题目"
        case .thinking:
            if c.isAuto && c.detailedReasoning && c.answering { return "AI 正在整理答案" }
            return "AI 正在思考"
        case .filling: return "正在填写答案"
        default: return ""
        }
    }

    static func activeDetail(_ c: ManualAnswerController) -> String {
        if let tool = c.toolStatus {
            var text = tool.detail
            if c.batchTotal > 0 { text += " · 第 \(min(c.batchDone + 1, c.batchTotal))/\(c.batchTotal) 批" }
            return text
        }
        switch c.phase {
        case .detecting:
            return "检查当前页面有没有可作答的题目"
        case .thinking:
            var parts: [String] = []
            if c.isAuto {
                if c.total > 0 { parts.append("共 \(c.total) 道题") }
            } else {
                parts.append("已识别 \(c.total) 道题")
            }
            if c.batchTotal > 0 { parts.append("第 \(min(c.batchDone + 1, c.batchTotal))/\(c.batchTotal) 批") }
            if c.isAuto && !c.reasoningEnabled {
                parts.append("已关闭思考过程显示")
            } else if c.detailedReasoning && c.answering {
                parts.append("模型正在整理答案")
            } else if c.reasoning.isEmpty {
                parts.append("等待模型返回")
            } else if c.detailedReasoning {
                parts.append("已收到 \(c.reasoning.count) 字思考 · 点开查看")
            } else {
                parts.append("点开查看思考过程")
            }
            if c.showLiveAnswers && !c.answers.isEmpty { parts.append("已返回 \(c.answers.count) 题") }
            return parts.joined(separator: " · ")
        case .filling:
            if c.isAuto {
                var parts = ["答案已返回 \(c.answers.count) 题，正在填到页面"]
                if c.filled > 0 { parts.append("已填 \(c.filled) 题") }
                return parts.joined(separator: " · ")
            }
            return "已识别 \(c.total) 道题，正在把答案填到页面"
        default:
            return ""
        }
    }

    static func autoCompleteTitle(_ c: ManualAnswerController) -> String {
        if c.expectPageFill {
            return c.filled > 0 ? "已填完 \(c.filled) 道题" : "答案已返回，暂未填写题目"
        }
        return "回答已生成"
    }

    static func autoCompleteSubtitle(_ c: ManualAnswerController) -> String {
        c.expectPageFill ? "答案已填在页面上，稍后自动收起" : "已写回页面，稍后自动收起"
    }

    static func compactFinishedTitle(_ c: ManualAnswerController) -> String {
        switch c.phase {
        case .completed: return c.expectPageFill ? "已填完" : "已生成"
        case .partial: return "部分完成"
        case .failed: return "作答失败"
        default: return ""
        }
    }

    static func returnTitle(_ phase: ManualAnswerController.Phase) -> String {
        switch phase {
        case .completed: return "已作答 · 去提交"
        case .partial: return "需人工处理 · 去网页"
        case .failed: return "作答失败 · 去网页"
        default: return "回到课程"
        }
    }
}

// MARK: - 课程页：工具栏下方悬浮条

struct ManualAnswerCourseOverlay: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController

    init(session: AccountSession) {
        _session = ObservedObject(wrappedValue: session)
        _manual = ObservedObject(wrappedValue: session.manualAnswer)
    }

    var body: some View {
        // 1.5 (57): auto runs never cover the native confirm / prompt card.
        if manual.isVisible && !(manual.isAuto && (session.prompt?.isOpen ?? false)) {
            VStack(spacing: 0) {
                ManualAnswerCoursePanel(session: session, manual: manual)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .frame(maxWidth: 500)
        }
    }
}

private struct ManualAnswerCoursePanel: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if manual.isActive {
                activeRow
            } else {
                finishedRow
            }
            if manual.expanded {
                ManualAnswerDetail(manual: manual)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("manualAnswer.coursePanel")
    }

    private var activeRow: some View {
        TimelineView(.periodic(from: manual.startedAt ?? Date(), by: 1)) { context in
            HStack(alignment: .center, spacing: 9) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ManualAnswerCopy.activeHeadline(manual))
                        .font(.subheadline.weight(.semibold))
                    Text(ManualAnswerCopy.activeDetail(manual))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 6)
                Text(ManualAnswerTime.text(context.date, startedAt: manual.startedAt, finishedAt: manual.finishedAt))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                expandButton
            }
        }
    }

    @ViewBuilder
    private var finishedRow: some View {
        if manual.isAuto {
            autoFinishedRow
        } else {
            manualFinishedRow
        }
    }

    /// 1.5 (57): automatic runs never offer a submit button here; they show the result briefly and hide.
    @ViewBuilder
    private var autoFinishedRow: some View {
        switch manual.phase {
        case .completed:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ManualAnswerCopy.autoCompleteTitle(manual))
                            .font(.subheadline.weight(.semibold))
                        Text(ManualAnswerCopy.autoCompleteSubtitle(manual))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    closeButton
                }
                if manual.showLiveAnswers && !manual.answers.isEmpty {
                    HStack {
                        Button(manual.expanded ? "收起解析" : "查看解析") {
                            manual.expanded.toggle()
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        Spacer(minLength: 0)
                    }
                }
            }
        case .partial:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(manual.skippedCount > 0
                             ? "已填完 \(manual.filled) 道题，还有 \(manual.skippedCount) 题需人工处理"
                             : "已填完 \(manual.filled) 道题，部分题目没有填写")
                            .font(.subheadline.weight(.semibold))
                        Text("没有自动提交，请核对后自己提交")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    closeButton
                }
                HStack {
                    Button(manual.expanded ? "收起详情" : "查看详情") {
                        manual.expanded.toggle()
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    Spacer(minLength: 0)
                    Button("知道了") { manual.dismiss() }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            }
        case .failed:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自动作答没有完成")
                            .font(.subheadline.weight(.semibold))
                        Text(manual.failure.isEmpty ? "请查看日志后重试" : manual.failure)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    closeButton
                }
                HStack {
                    Button(manual.expanded ? "收起详情" : "查看详情") {
                        manual.expanded.toggle()
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    Spacer(minLength: 0)
                    Button("知道了") { manual.dismiss() }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var manualFinishedRow: some View {
        switch manual.phase {
        case .completed:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已作答 \(max(manual.filled, manual.total)) 道题 · 是否提交？")
                            .font(.subheadline.weight(.semibold))
                        Text("确认后才会提交，答案已经填在页面上")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    closeButton
                }
                HStack(spacing: 8) {
                    if !manual.answers.isEmpty {
                        Button(manual.expanded ? "收起解析" : "查看解析") {
                            manual.expanded.toggle()
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                    }
                    Spacer(minLength: 0)
                    Button("提交") {
                        manual.submit(session: session)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .accessibilityIdentifier("manualAnswer.submit")
                }
            }
        case .partial:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(manual.skipped.isEmpty
                             ? "已填写 \(manual.filled) 道题，部分作答没有完成"
                             : "已填写 \(manual.filled) 道题，还有 \(manual.skipped.count) 题需人工处理")
                            .font(.subheadline.weight(.semibold))
                        Text("没有自动提交，请核对后自己提交")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    closeButton
                }
                HStack {
                    Button(manual.expanded ? "收起详情" : "查看详情") {
                        manual.expanded.toggle()
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    Spacer(minLength: 0)
                    Button("知道了") { manual.dismiss() }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            }
        case .failed:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("作答没有完成")
                            .font(.subheadline.weight(.semibold))
                        Text(manual.failure.isEmpty ? "请查看详情后重试" : manual.failure)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    closeButton
                }
                HStack {
                    Button(manual.expanded ? "收起详情" : "查看详情") {
                        manual.expanded.toggle()
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    Spacer(minLength: 0)
                    Button("知道了") { manual.dismiss() }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            }
        default:
            EmptyView()
        }
    }

    private var expandButton: some View {
        Button {
            manual.expanded.toggle()
        } label: {
            Image(systemName: manual.expanded ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.semibold))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(manual.expanded ? "收起思考过程" : "展开思考过程")
    }

    private var closeButton: some View {
        Button {
            manual.dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.caption.weight(.semibold))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("关闭")
    }
}

// MARK: - 其他页面的紧凑胶囊

struct ManualAnswerDock: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController
    let placement: ManualAnswerDockPlacement

    init(session: AccountSession, placement: ManualAnswerDockPlacement) {
        _session = ObservedObject(wrappedValue: session)
        _manual = ObservedObject(wrappedValue: session.manualAnswer)
        self.placement = placement
    }

    var body: some View {
        Group {
            if manual.isVisible && (manual.isActive || manual.awaitingReturn || manual.isAuto) {
                if placement == .topBarTrailing {
                    VStack(alignment: .trailing, spacing: 8) {
                        pill
                        if manual.expanded { detailCard }
                    }
                    .padding(.top, 11)
                    .padding(.trailing, 14)
                } else {
                    VStack(alignment: .center, spacing: 8) {
                        if manual.expanded { detailCard }
                        pill
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private var pill: some View {
        ManualAnswerCompactPill(session: session, manual: manual, compact: placement == .topBarTrailing)
    }

    private var detailCard: some View {
        ManualAnswerDetail(manual: manual)
            .padding(12)
            .frame(maxWidth: 330, alignment: .leading)
            .glassCard(cornerRadius: 20)
    }
}

private struct ManualAnswerCompactPill: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController
    let compact: Bool

    var body: some View {
        Group {
            if manual.awaitingReturn && !manual.isActive && !manual.isAuto {
                Button {
                    manual.retryReturn(session: session)
                } label: {
                    pillLabel(title: ManualAnswerCopy.returnTitle(manual.phase), icon: "arrow.uturn.left.circle.fill", progress: false, date: Date())
                }
                .buttonStyle(.plain)
                .accessibilityHint("回到课程网页")
            } else {
                TimelineView(.periodic(from: manual.startedAt ?? Date(), by: 1)) { context in
                    Button {
                        manual.expanded.toggle()
                    } label: {
                        pillLabel(title: manual.isActive ? ManualAnswerCopy.activeTitle(manual) : ManualAnswerCopy.compactFinishedTitle(manual),
                                  icon: nil, progress: manual.isActive, date: context.date)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(manual.isActive ? "查看思考过程" : "查看答案与解析")
                }
            }
        }
    }

    private func pillLabel(title: String, icon: String?, progress: Bool, date: Date) -> some View {
        HStack(spacing: 6) {
            if progress {
                ProgressView()
                    .controlSize(.mini)
            } else if let icon {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            if manual.isActive {
                Text(ManualAnswerTime.text(date, startedAt: manual.startedAt, finishedAt: manual.finishedAt))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if !manual.awaitingReturn && !compact {
                Image(systemName: manual.expanded ? "chevron.down" : "chevron.up")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .glassCapsule(interactive: true)
        .accessibilityIdentifier("manualAnswer.compactPill")
    }
}

/// System navigation-bar trailing badge on pushed pages (设置子页 / 学习总览), where there is no
/// room for the expanded panel; completion waiting to return stays tappable.
struct ManualAnswerToolbarBadge: View {
    @ObservedObject var session: AccountSession
    @ObservedObject var manual: ManualAnswerController

    init(session: AccountSession) {
        _session = ObservedObject(wrappedValue: session)
        _manual = ObservedObject(wrappedValue: session.manualAnswer)
    }

    var body: some View {
        Group {
            if manual.isAuto {
                if manual.isActive {
                    TimelineView(.periodic(from: manual.startedAt ?? Date(), by: 1)) { context in
                        label(date: context.date)
                    }
                } else if manual.isVisible {
                    label(date: Date())
                }
            } else if manual.awaitingReturn && !manual.isActive {
                Button {
                    manual.retryReturn(session: session)
                } label: {
                    label(date: Date())
                }
                .buttonStyle(.plain)
            } else if manual.isActive {
                TimelineView(.periodic(from: manual.startedAt ?? Date(), by: 1)) { context in
                    label(date: context.date)
                }
            }
        }
    }

    private func label(date: Date) -> some View {
        HStack(spacing: 5) {
            if manual.isActive {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: manual.isAuto && manual.phase == .failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").font(.caption)
            }
            Text(manual.isActive ? ManualAnswerCopy.activeTitle(manual)
                 : (manual.isAuto ? ManualAnswerCopy.compactFinishedTitle(manual) : "去提交"))
                .font(.caption.weight(.semibold))
            if manual.isActive {
                Text(ManualAnswerTime.text(date, startedAt: manual.startedAt, finishedAt: manual.finishedAt))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        // 1.4.6 (56): iOS 26 系统导航栏已给 ToolbarItem 套好玻璃胶囊，这里不再叠 .glassCapsule()。
        .accessibilityIdentifier("manualAnswer.toolbarBadge")
    }
}

// MARK: - 展开详情（思考过程 / 解析 / 人工题号）

struct ManualAnswerDetail: View {
    @ObservedObject var manual: ManualAnswerController

    private var title: String {
        if manual.isActive {
            if manual.detailedReasoning && manual.phase == .filling && !manual.answers.isEmpty { return "答案与解析" }
            return "AI 思考过程"
        }
        if manual.phase == .completed { return manual.isAuto ? "答案与解析" : "本页答案与解析" }
        if manual.phase == .partial { return "处理结果" }
        return "失败原因"
    }

    private var waitingText: String {
        if manual.phase == .filling { return "答案已返回，正在填到页面…" }
        if manual.isAuto && !manual.reasoningEnabled { return "已关闭自动答题思考过程显示，仍在等待答案…" }
        if manual.detailedReasoning && manual.answering { return "模型正在整理答案，随后会返回结果…" }
        return "模型还没有返回思考内容，仍在等待结果…"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                if manual.batchTotal > 0 && manual.isActive {
                    Text("\(manual.batchDone)/\(manual.batchTotal) 批")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                if manual.detailedReasoning && !manual.reasoning.isEmpty {
                    Text("\(manual.reasoning.count) 字")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            if manual.isActive {
                activeDetail
            } else {
                finishedDetail
            }
        }
    }

    @ViewBuilder
    private var activeDetail: some View {
        let hasLiveAnswers = manual.showLiveAnswers && !manual.answers.isEmpty
        if manual.reasoningBlocks.isEmpty && manual.reasoning.isEmpty && !hasLiveAnswers {
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text(waitingText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 10) {
                        if manual.detailedReasoning {
                            if manual.reasoningBlocks.isEmpty && manual.reasoning.isEmpty {
                                Text(waitingText)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            ForEach(manual.reasoningBlocks) { block in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(block.source)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Text(block.text)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                            }
                            if manual.answering && manual.phase == .thinking {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text("模型正在整理答案…")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            if !manual.reasoning.isEmpty {
                                Text(manual.reasoning)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            } else if hasLiveAnswers {
                                Text(waitingText)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if hasLiveAnswers {
                            Divider()
                            liveAnswersList
                        }
                        Color.clear.frame(height: 1).id("manualAnswer.reasoningEnd")
                    }
                }
                .frame(maxHeight: manual.detailedReasoning ? 320 : 220)
                .scrollIndicators(.hidden)
                .onChange(of: manual.reasoning) { _, _ in
                    proxy.scrollTo("manualAnswer.reasoningEnd", anchor: .bottom)
                }
                .onChange(of: manual.answers.count) { _, _ in
                    proxy.scrollTo("manualAnswer.reasoningEnd", anchor: .bottom)
                }
            }
        }
    }

    private var liveAnswersList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("已返回 \(manual.answers.count) 题")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(manual.answers.indices), id: \.self) { index in
                let item = manual.answers[index]
                VStack(alignment: .leading, spacing: 2) {
                    Text("第 \(item.index) 题 · \(item.content)")
                        .font(.footnote.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if !item.explanation.isEmpty {
                        Text(item.explanation)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var finishedDetail: some View {
        if manual.isAuto {
            if manual.skippedCount > 0 {
                Text("需人工处理的题数：\(manual.skippedCount) 题")
                    .font(.footnote.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if !manual.skipped.isEmpty {
            Text("需人工处理的题号：\(manual.skipped.joined(separator: "、"))")
                .font(.footnote.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        if !manual.failure.isEmpty {
            Text(manual.failure)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !manual.answers.isEmpty && (manual.showLiveAnswers || !manual.isAuto) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(manual.answers.indices), id: \.self) { index in
                        let item = manual.answers[index]
                        VStack(alignment: .leading, spacing: 3) {
                            Text("第 \(item.index) 题 · 答案：\(item.content)")
                                .font(.footnote.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            if !item.explanation.isEmpty {
                                Text(item.explanation)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxHeight: manual.detailedReasoning ? 320 : 220)
            .scrollIndicators(.hidden)
        } else if manual.phase == .completed && manual.failure.isEmpty {
            if manual.isAuto {
                Text(ManualAnswerCopy.autoCompleteSubtitle(manual))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if manual.skipped.isEmpty {
                Text("可以点「提交」进入核对，或关闭后自己在页面上检查。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
