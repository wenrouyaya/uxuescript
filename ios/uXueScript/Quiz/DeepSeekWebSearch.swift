import Foundation

/// 1.7.5 (81): DeepSeek 官方联网工具（实验性）的纯逻辑：资格判断、请求体改写、响应结果判定。
/// 仅内置 DeepSeek（api.deepseek.com）可用；所有改写只作用于单次请求副本。
enum DeepSeekWebSearch {
    enum Outcome: Equatable {
        case notTriggered
        case results(Int)
        case empty
        case failed([String])
    }

    static func available(snapshot: ProviderSnapshot) -> Bool {
        guard snapshot.id == "deepseek", !snapshot.provider.isCustom, snapshot.provider.proto == .openAIChatCompletions,
              let host = URL(string: snapshot.provider.baseUrl)?.host?.lowercased() else { return false }
        return host == "api.deepseek.com" || host == "api.deepseek.com.cn"
    }

    static let defaultsKey = "uxs.deepseekWebSearch.enabled"
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }
    static func requested(snapshot: ProviderSnapshot) -> Bool {
        available(snapshot: snapshot) && enabled
    }

    static let tool: JSON = .object(["type": .string("deepseek_web_search")])

    /// HTTP 400/422 响应是否指向联网工具 / 参数冲突；不把内容审核等普通 400 误判成工具问题。
    static func toolRelated(_ body: String) -> Bool {
        let lower = body.lowercased()
        if lower.contains("content exists risk") || lower.contains("content_filter") { return false }
        return lower.contains("deepseek_web_search") || lower.contains("web_search_options")
            || lower.contains("response_format") || lower.contains("tool_choice")
            || lower.contains("tools") || lower.contains("tool not") || lower.contains("unsupported tool")
    }

    static let promptSuffix = """

    本次已开启 DeepSeek 联网搜索（实验性）。你可以参考搜索结果，但检索资料仅用于判断，最终仍只返回约定的答案 JSON，不要输出引用、网址或搜索过程。若搜索没有结果、失败或资料不可靠，不要编造来源，直接依据已有知识照常作答。
    """

    /// 单次请求副本：加 tools，去掉与 DeepSeek 联网工具冲突的字段，并追加实验提示词。
    static func apply(to body: JSON, system: String) -> (body: JSON, system: String) {
        guard case .object(var dict) = body else { return (body, system) }
        dict.removeValue(forKey: "web_search_options")
        dict.removeValue(forKey: "tool_choice")
        if case .object(var fmt)? = dict["response_format"] {
            // DeepSeek: 声明联网工具时 response_format 非 text 会 400；只移除本副本。
            fmt.removeAll()
            dict.removeValue(forKey: "response_format")
        } else {
            dict.removeValue(forKey: "response_format")
        }
        dict["tools"] = .array([tool])
        if case .array(var messages)? = dict["messages"], !messages.isEmpty, case .object(var first) = messages[0] {
            first["content"] = .string(system + promptSuffix)
            messages[0] = .object(first)
            dict["messages"] = .array(messages)
        }
        return (.object(dict), system + promptSuffix)
    }

    /// 解析 Chat Completions 响应里的搜索调用结果；只看业务字段，不当作网络错误。
    static func outcome(in json: JSON) -> Outcome {
        let message = json.pointer("/choices/0/message") ?? json["message"]
        var calls: [JSON] = []
        if let raw = message?["server_tool_calls"]?.arrayValue {
            for item in raw {
                if let nested = item["calls"]?.arrayValue {
                    calls.append(contentsOf: nested)
                } else {
                    calls.append(item)
                }
            }
        }
        var resultCount = 0
        var failures: [String] = []
        var sawCall = false
        for call in calls {
            sawCall = true
            let status = call["status"]?.stringValue?.lowercased() ?? ""
            if let error = call["error"] {
                let code = error["code"]?.stringValue ?? error.stringValue ?? "unknown"
                failures.append(code)
                continue
            }
            if status == "failed" {
                failures.append("unavailable")
                continue
            }
            if let sources = call["sources"]?.arrayValue {
                resultCount += sources.count
            } else if let action = call["action"], let sources = action["sources"]?.arrayValue {
                resultCount += sources.count
            }
        }
        if resultCount == 0, let annotations = message?["annotations"]?.arrayValue, !annotations.isEmpty {
            resultCount = annotations.count
        }
        if resultCount > 0 { return .results(resultCount) }
        if !failures.isEmpty { return .failed(failures) }
        if sawCall { return .empty }
        return .notTriggered
    }

    /// 响应顶层是否有生成失败（HTTP 200 但 body 是 error / status=failed）。
    static func topLevelError(in json: JSON) -> String? {
        if let error = json["error"] {
            if error == .null { return nil }
            return error["message"]?.stringValue ?? error.serialized
        }
        if json["status"]?.stringValue == "failed" { return "server_error" }
        return nil
    }

    /// 容忍网页引用/代码块包裹，只取答案 JSON；失败仍抛 AnswerError 交给原有流程。
    static func parseAnswers(_ content: String) throws -> [AnswerItem] {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if let items = try? PromptBuilder.parseAnswerList(trimmed) { return items }
        var text = trimmed
        if text.hasPrefix("```") {
            if let firstBreak = text.firstIndex(of: "\n") { text = String(text[text.index(after: firstBreak)...]) }
            if let end = text.range(of: "```", options: .backwards) { text = String(text[..<end.lowerBound]) }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let items = try? PromptBuilder.parseAnswerList(text) { return items }
        }
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end {
            let candidate = String(text[start...end])
            if let items = try? PromptBuilder.parseAnswerList(candidate) { return items }
        }
        return try PromptBuilder.parseAnswerList(trimmed)
    }
}

/// 一次答题任务内的联网搜索熔断/失败计数（线程安全 actor）。
actor DeepSeekWebSearchSession {
    private var disabled = false
    private var consecutiveFailures = 0
    private let maximum: Int

    init(maximumFailures: Int = 2) { maximum = max(1, maximumFailures) }

    var isDisabled: Bool { disabled }

    func disable(_ reason: String) {
        guard !disabled else { return }
        disabled = true
        logWarn("DeepSeek 联网搜索已暂停，本次任务剩余批次按普通模式继续：\(reason)")
    }

    func note(_ outcome: DeepSeekWebSearch.Outcome, label: String) {
        switch outcome {
        case .results(let count):
            consecutiveFailures = 0
            logInfo("\(label)：联网搜索返回 \(count) 条结果")
        case .notTriggered:
            logInfo("\(label)：模型判断无需联网搜索")
        case .empty:
            logWarn("\(label)：联网搜索无结果，已按已有知识作答")
        case .failed(let codes):
            let reason = codes.joined(separator: ",")
            logWarn("\(label)：联网搜索失败（\(reason)）")
            fallbackCount(reason: reason, label: label)
        }
    }

    func noteFormatFailure(label: String) {
        logWarn("\(label)：联网搜索返回内容不是合法答案格式，已回退普通模式重试")
        fallbackCount(reason: "答案格式异常", label: label)
    }

    private func fallbackCount(reason: String, label: String) {
        consecutiveFailures += 1
        if consecutiveFailures >= maximum { disable("连续 \(consecutiveFailures) 批出现 \(reason)") }
    }
}
