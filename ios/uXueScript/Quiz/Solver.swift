import Foundation

/// Provider snapshot used by one solve (the API key comes from `KeyStore`: Keychain, else the file fallback).
struct ProviderSnapshot {
    var id: String
    var provider: LLMProvider
    var apiKey: String?
}

/// 1.7.5 (81): HTTP 层错误保留状态码与响应体，供联网工具冲突与普通错误分层判断。
struct ProviderHTTPError: LocalizedError, CustomStringConvertible {
    let status: Int
    let message: String
    let body: String
    var errorDescription: String? { message }
    var description: String { message }
}

/// Progress callbacks of one real solve (the Live Activity). `started` fires once, right before the
/// first batch is sent to the model; `batchFinished` once per batch as it completes.
struct SolveObserver {
    var started: (_ questions: Int, _ batches: Int) async -> Void
    var batchFinished: (_ answered: Int, _ failed: Bool) async -> Void
    /// 1.2 Beta (27): the account whose page asked (its page type decides whether the experimental
    /// DeepSeek web page may answer: 章节测验 / 作业 only, never 考试).
    var accountID: UUID? = nil
    /// 1.2 (32): the page's question list arrived (its leaf question count) / answers go back to it.
    var received: ((_ questions: Int) async -> Void)? = nil
    var returned: ((_ answered: Int) async -> Void)? = nil
    /// 1.4.5 (55): streamed model reasoning (仅手动「识别本页题目」开启时传入；自动任务保持普通请求).
    var reasoning: ((_ source: String, _ delta: String) async -> Void)? = nil
    /// 1.5 (57): one batch's answers as soon as they passed the self-check.
    var batchAnswers: ((_ source: String, _ answers: [AnswerItem]) async -> Void)? = nil
    /// 1.5 (57): the model started writing the answer (not thinking) for one batch.
    var contentStarted: ((_ source: String) async -> Void)? = nil
    /// 1.5 (57): detailed reasoning parsing (OpenRouter reasoning_details / answer stage).
    var detailedReasoning: Bool = false
    /// 1.7.6 (82): real-time tool stage (web search / dynamic font decoding); every result is transient.
    var toolStatus: ((_ status: AIToolStatus) async -> Void)? = nil
}

/// Ports of llm/protocol/{chat,responses,gemini,error}.rs, llm.rs and quiz.rs.
enum Solver {
    private static let templateChat = #"{"model":"","messages":[{"role":"system","content":""},{"role":"user","content":""}]}"#
    private static let templateGemini = #"""
    {"systemInstruction":{"parts":[{"text":""}]},"contents":[{"parts":[{"text":""}]}],"generationConfig":{"responseFormat":{"text":{"mimeType":"APPLICATION_JSON","schema":{"type":"array","items":{"type":"object","properties":{"index":{"type":"string","description":"题目的编号或索引，应与输入的题目列表中的题号对应"},"explanation":{"type":"string","description":"对题目的解析/分析内容，包含错别字的猜测与修正，以及对题目选项的分析，最后给出正确答案的选择理由"},"content":{"type":"string","description":"题目的答案，具体取决于题目的类型，通常是选项中的一个，如 A、B、C、D 等，或者是简答题的直接答案文本。"}},"required":["index","explanation","content"]}}}}}}
    """#
    private static let templateResponses = #"""
    {"model":"","instructions":"","input":"","text":{"format":{"type":"json_schema","name":"answer_lists","schema":{"type":"object","properties":{"answers":{"type":"array","items":{"type":"object","properties":{"index":{"type":"string"},"explanation":{"type":"string"},"content":{"type":"string"}},"required":["index","explanation","content"],"additionalProperties":false}}},"required":["answers"],"additionalProperties":false},"strict":true}}}
    """#

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        // reqwest has no default timeout; non-streaming answers can take minutes.
        config.timeoutIntervalForRequest = 600
        config.timeoutIntervalForResource = 1800
        config.httpAdditionalHeaders = [
            "User-Agent": "uXueScript/\(AppInfo.coreVersion)",
            "Accept": "application/json",
        ]
        return URLSession(configuration: config)
    }

    // MARK: error.rs

    private static func hint(_ status: Int, _ code: String?) -> String {
        switch (status, code) {
        case (429, "insufficient_quota"), (429, "quota_exceeded"):
            return "账户额度不够了，去服务商那边看看余额和账单。"
        case (400, "context_length_exceeded"):
            return "这批发给模型的内容太长了，把每批题数调小一点，或者换个模型。"
        case (400, _), (422, _):
            return "服务商拒绝了这次请求，看看服务端返回的信息，再核对请求内容和模型配置。"
        case (401, _):
            return "身份验证没过，检查一下 API Key。"
        case (403, _):
            return "服务商不让访问，检查账户权限、API Key 和模型权限。"
        case (404, _):
            return "没找到这个接口或模型，检查一下 Endpoint 和模型名称。"
        case (408, _), (504, _):
            return "服务响应超时了，稍后再试一次。"
        case (413, _):
            return "请求内容太大了，减少每批题数再试。"
        case (429, _):
            return "请求被限流了，稍后再试，也看看账户额度和请求频率。"
        case (500...599, _):
            return "模型服务暂时处理不了，稍后再试。"
        default:
            return "模型服务返回了错误，看看服务商的提示和接口配置。"
        }
    }

    private static func check(_ data: Data, _ response: HTTPURLResponse, _ snapshot: ProviderSnapshot) throws {
        guard !(200..<300).contains(response.statusCode) else { return }
        var body = String(decoding: data, as: UTF8.self)
        let code = (try? JSON.parse(data))?.pointer("/error/code")?.stringValue
        var advice = hint(response.statusCode, code)
        // Same condition as attaching the Authorization / x-goog-api-key header. Gemini answers a
        // missing key with 403, the OpenAI-compatible services with 401.
        let sentKey = !(snapshot.apiKey ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        if !sentKey && (response.statusCode == 401 || response.statusCode == 403) {
            advice = "还没填 API Key：先去 AI 设置里填好并保存。"
        }
        if let key = snapshot.apiKey, !key.isEmpty {
            body = body.replacingOccurrences(of: key, with: "[已隐藏 API Key]")
        }
        throw ProviderHTTPError(status: response.statusCode,
                                message: "\(snapshot.provider.name) API 请求失败（HTTP \(response.statusCode)）：\(advice) 服务端响应：\(body)",
                                body: body)
    }

    private static func jsonRequest(url: URL, body: JSON, headers: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        request.httpBody = Data(body.serialized.utf8)
        return request
    }

    private static func parseBody(_ data: Data) throws -> JSON {
        do {
            return try JSON.parse(data)
        } catch {
            throw QuizError("error decoding response body: \(error.localizedDescription)")
        }
    }

    private static func setting(_ object: inout JSON, _ key: String, _ value: JSON) {
        if case .object(var dict) = object {
            dict[key] = value
            object = .object(dict)
        }
    }

    // MARK: protocol/chat.rs

    private static func solveChat(_ snapshot: ProviderSnapshot, model: String, batch: Batch, prompt: Prompt, pool: RequestPool,
                                  streaming: Bool = false, source: String = "", observer: SolveObserver? = nil,
                                  webSearch: Bool = false, webSession: DeepSeekWebSearchSession? = nil) async throws -> [AnswerItem] {
        var body = try JSON.parse(templateChat)
        setting(&body, "model", .string(model))
        let userContent: [JSON] = prompt.parts.map { part in
            switch part {
            case .text(let text):
                return JSON.object(["type": .string("text"), "text": .string(text)])
            case .image(let image):
                return JSON.object(["type": .string("image_url"), "image_url": .object(["url": .string(image.dataURL)])])
            }
        }
        var systemText = prompt.system
        if let extra = snapshot.provider.extraBody?.value.objectValue, case .object(var dict) = body {
            for (key, value) in extra { dict[key] = value }
            body = .object(dict)
        }
        if body.pointer("/response_format/type")?.stringValue == "json_object" {
            systemText = "\(prompt.system)\n本次使用 JSON 对象模式：将输出数组放在 answers 字段中，只返回 {\"answers\": [...]} 对象。"
        }
        // messages are written before extra_body in Rust; an extra `messages` key would replace them,
        // and the json_object rewrite then patches messages[0].content. Keep that order.
        let messages: JSON = .array([
            .object(["role": .string("system"), "content": .string(prompt.system)]),
            .object(["role": .string("user"), "content": .array(userContent)]),
        ])
        if case .object(var dict) = body {
            if snapshot.provider.extraBody?.value["messages"] == nil {
                dict["messages"] = messages
            }
            if systemText != prompt.system, case .array(var items)? = dict["messages"], !items.isEmpty,
               case .object(var first) = items[0] {
                first["content"] = .string(systemText)
                items[0] = .object(first)
                dict["messages"] = .array(items)
            }
            body = .object(dict)
        }
        let webActive = webSearch && DeepSeekWebSearch.available(snapshot: snapshot)
        if webActive {
            let applied = DeepSeekWebSearch.apply(to: body, system: prompt.system)
            body = applied.body
        }

        guard let url = URL(string: snapshot.provider.baseUrl) else {
            throw QuizError("builder error: 无效的接口地址 \(snapshot.provider.baseUrl)")
        }
        var headers: [String: String] = [:]
        if let key = snapshot.apiKey, !key.trimmingCharacters(in: .whitespaces).isEmpty {
            headers["Authorization"] = "Bearer \(key)"
        }
        let requestBody = body
        if streaming {
            return try await solveChatStreaming(snapshot, url: url, body: requestBody, headers: headers,
                                                pool: pool, source: source, observer: observer)
        }
        if webActive { await observer?.toolStatus?(.webSearching) }
        do {
            let (data, response) = try await pool.send { jsonRequest(url: url, body: requestBody, headers: headers) }
            try check(data, response, snapshot)
            let json = try parseBody(data)
            if let top = DeepSeekWebSearch.topLevelError(in: json) {
                if webActive { await observer?.toolStatus?(.webSearchFailed("模型服务生成失败")) }
                throw QuizError("模型服务生成失败：\(top)")
            }
            guard let content = (json.pointer("/choices/0/message/content") ?? json.pointer("/message/content"))?.stringValue else {
                if webActive { await observer?.toolStatus?(.webSearchFailed("响应无法解析")) }
                throw QuizError("无法从 \(snapshot.provider.name) 响应提取文本。原始响应: \(json.serialized)")
            }
            if webActive {
                let outcome = DeepSeekWebSearch.outcome(in: json)
                await webSession?.note(outcome, label: "第 \(batch.firstID)–\(batch.lastID) 题")
                switch outcome {
                case .results(let count): await observer?.toolStatus?(.webSearchDone(count))
                case .empty: await observer?.toolStatus?(.webSearchEmpty)
                case .failed(let codes): await observer?.toolStatus?(.webSearchFailed(codes.joined(separator: "、")))
                case .notTriggered: await observer?.toolStatus?(.webSearchSkipped)
                }
                if case .failed = outcome, content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw AnswerError(detail: "联网搜索失败且没有返回答案")
                }
                return try DeepSeekWebSearch.parseAnswers(content)
            }
            return try PromptBuilder.parseAnswerList(content)
        } catch {
            if webActive, !(error is AnswerError) {
                await observer?.toolStatus?(.webSearchFailed("网络或服务异常"))
            }
            throw error
        }
    }

    /// 1.4.5 (55): streaming OpenAI Chat Completions (SSE). Reasoning fields seen in the wild:
    /// `reasoning_content` (DeepSeek / GLM / Qwen), `reasoning`, `thinking`; they are forwarded to
    /// the manual answer panel. The final answer JSON is still assembled from `delta.content`.
    private static func solveChatStreaming(_ snapshot: ProviderSnapshot, url: URL, body: JSON, headers: [String: String],
                                           pool: RequestPool, source: String, observer: SolveObserver? = nil) async throws -> [AnswerItem] {
        var streamBody = body
        setting(&streamBody, "stream", .bool(true))
        let requestBody = streamBody
        var content = ""
        var finalContent = ""
        var answerStarted = false
        let detailed = observer?.detailedReasoning == true
        let (data, response) = try await pool.sendStreaming({ jsonRequest(url: url, body: requestBody, headers: headers) }) { line in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("data:") else { return }
            let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !payload.isEmpty, payload != "[DONE]" else { return }
            guard let chunk = try? JSON.parse(Data(payload.utf8)) else { return }
            if let delta = chunk.pointer("/choices/0/delta") {
                let reason = reasoningText(delta, detailed: detailed)
                if !reason.isEmpty {
                    await observer?.reasoning?(source, reason)
                }
                if let piece = delta["content"]?.stringValue, !piece.isEmpty {
                    if !answerStarted, detailed {
                        answerStarted = true
                        await observer?.contentStarted?(source)
                    }
                    content += piece
                }
            }
            if let message = chunk.pointer("/choices/0/message/content")?.stringValue, !message.isEmpty {
                finalContent = message
            }
        }
        try check(data, response, snapshot)
        var text = content.isEmpty ? finalContent : content
        if text.isEmpty {
            let json = try parseBody(data)
            text = (json.pointer("/choices/0/message/content") ?? json.pointer("/message/content"))?.stringValue ?? ""
        }
        guard !text.isEmpty else {
            let raw = String(decoding: data.prefix(4000), as: UTF8.self)
            throw QuizError("无法从 \(snapshot.provider.name) 流式响应提取文本。原始响应: \(raw)")
        }
        return try PromptBuilder.parseAnswerList(text)
    }

    /// Reasoning fields of an OpenAI-compatible chunk (string or text-part array). 1.5 (57) also reads
    /// OpenRouter `reasoning_details` (summary / text) only when the 详细思考流 switch is on.
    private static func reasoningText(_ object: JSON, detailed: Bool = false) -> String {
        for key in ["reasoning_content", "reasoning", "thinking"] {
            if let text = object[key]?.stringValue, !text.isEmpty { return text }
            if let parts = object[key]?.arrayValue {
                let joined = parts.compactMap { $0["text"]?.stringValue ?? $0.stringValue }.joined()
                if !joined.isEmpty { return joined }
            }
        }
        if detailed, let details = object["reasoning_details"]?.arrayValue {
            let joined = details.compactMap { item -> String? in
                if let text = item["text"]?.stringValue, !text.isEmpty { return text }
                if let summary = item["summary"]?.stringValue, !summary.isEmpty { return summary }
                if let parts = item["summary"]?.arrayValue {
                    let text = parts.compactMap { $0["text"]?.stringValue ?? $0.stringValue }.joined()
                    return text.isEmpty ? nil : text
                }
                return nil
            }.joined()
            if !joined.isEmpty { return joined }
        }
        return ""
    }

    // MARK: protocol/responses.rs

    private static func solveResponses(_ snapshot: ProviderSnapshot, model: String, batch: Batch, prompt: Prompt, pool: RequestPool,
                                       streaming: Bool = false, source: String = "", observer: SolveObserver? = nil) async throws -> [AnswerItem] {
        var body = try JSON.parse(templateResponses)
        setting(&body, "model", .string(model))
        setting(&body, "instructions", .string("\(prompt.system)\n本次输出遵循 JSON Schema，将答案数组放在 answers 字段中。"))
        let content: [JSON] = prompt.parts.map { part in
            switch part {
            case .text(let text):
                return JSON.object(["type": .string("input_text"), "text": .string(text)])
            case .image(let image):
                return JSON.object(["type": .string("input_image"), "image_url": .string(image.dataURL)])
            }
        }
        setting(&body, "input", .array([.object(["role": .string("user"), "content": .array(content)])]))
        guard let url = URL(string: snapshot.provider.baseUrl) else {
            throw QuizError("builder error: 无效的接口地址 \(snapshot.provider.baseUrl)")
        }
        var headers: [String: String] = [:]
        if let key = snapshot.apiKey, !key.trimmingCharacters(in: .whitespaces).isEmpty {
            headers["Authorization"] = "Bearer \(key)"
        }
        let requestBody = body
        if streaming {
            return try await solveResponsesStreaming(snapshot, url: url, body: requestBody, headers: headers,
                                                     pool: pool, source: source, observer: observer)
        }
        let (data, response) = try await pool.send { jsonRequest(url: url, body: requestBody, headers: headers) }
        try check(data, response, snapshot)
        let json = try parseBody(data)
        guard let text = responsesText(json) else {
            throw QuizError("无法从 OpenAI 响应提取文本。原始响应: \(json.serialized)")
        }
        return try PromptBuilder.parseAnswerList(text)
    }

    private static func responsesText(_ json: JSON) -> String? {
        if let text = json.pointer("/output/1/content/0/text")?.stringValue { return text }
        if let outputs = json["output"]?.arrayValue {
            for output in outputs where output["type"]?.stringValue == "message" {
                if let text = output.pointer("/content/0/text")?.stringValue { return text }
            }
        }
        return json.pointer("/output_text")?.stringValue
    }

    /// 1.4.5 (55): streaming OpenAI Responses (SSE). Text deltas build the final answer JSON;
    /// reasoning-summary / reasoning-text deltas go to the manual answer panel.
    private static func solveResponsesStreaming(_ snapshot: ProviderSnapshot, url: URL, body: JSON, headers: [String: String],
                                                pool: RequestPool, source: String, observer: SolveObserver? = nil) async throws -> [AnswerItem] {
        var streamBody = body
        setting(&streamBody, "stream", .bool(true))
        let requestBody = streamBody
        var content = ""
        var finalText = ""
        var answerStarted = false
        let detailed = observer?.detailedReasoning == true
        let (data, response) = try await pool.sendStreaming({ jsonRequest(url: url, body: requestBody, headers: headers) }) { line in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("data:") else { return }
            let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !payload.isEmpty, payload != "[DONE]" else { return }
            guard let event = try? JSON.parse(Data(payload.utf8)) else { return }
            let type = event["type"]?.stringValue ?? ""
            if type == "response.output_text.delta", let delta = event["delta"]?.stringValue, !delta.isEmpty {
                if !answerStarted, detailed {
                    answerStarted = true
                    await observer?.contentStarted?(source)
                }
                content += delta
            } else if type.contains("reasoning"), let delta = event["delta"]?.stringValue, !delta.isEmpty {
                await observer?.reasoning?(source, delta)
            } else if type == "response.completed", let response = event["response"], let text = responsesText(response) {
                finalText = text
            }
        }
        try check(data, response, snapshot)
        var text = content.isEmpty ? finalText : content
        if text.isEmpty {
            let json = try parseBody(data)
            text = responsesText(json) ?? ""
        }
        guard !text.isEmpty else {
            let raw = String(decoding: data.prefix(4000), as: UTF8.self)
            throw QuizError("无法从 OpenAI 流式响应提取文本。原始响应: \(raw)")
        }
        return try PromptBuilder.parseAnswerList(text)
    }

    // MARK: protocol/gemini.rs

    private static func solveGemini(_ snapshot: ProviderSnapshot, model: String, batch: Batch, prompt: Prompt, pool: RequestPool,
                                    streaming: Bool = false, source: String = "", observer: SolveObserver? = nil) async throws -> [AnswerItem] {
        var body = try JSON.parse(templateGemini)
        let parts: [JSON] = prompt.parts.map { part in
            switch part {
            case .text(let text):
                return JSON.object(["text": .string(text)])
            case .image(let image):
                return JSON.object(["inline_data": .object(["mime_type": .string(image.mime), "data": .string(image.base64)])])
            }
        }
        setting(&body, "contents", .array([.object(["parts": .array(parts)])]))
        setting(&body, "systemInstruction", .object(["parts": .array([.object(["text": .string(prompt.system)])])]))
        guard let url = URL(string: "\(snapshot.provider.baseUrl)/\(model):generateContent") else {
            throw QuizError("builder error: 无效的接口地址 \(snapshot.provider.baseUrl)")
        }
        var headers: [String: String] = [:]
        if let key = snapshot.apiKey, !key.trimmingCharacters(in: .whitespaces).isEmpty {
            headers["x-goog-api-key"] = key
        }
        let requestBody = body
        if streaming {
            guard let streamURL = URL(string: "\(snapshot.provider.baseUrl)/\(model):streamGenerateContent?alt=sse") else {
                throw QuizError("builder error: 无效的接口地址 \(snapshot.provider.baseUrl)")
            }
            // 1.4.5 (55): ask Gemini thinking models for thought summaries; older models that reject
            // this key fail the streaming request and fall back to the normal request below.
            var streamBody = requestBody
            if case .object(var config)? = streamBody["generationConfig"] {
                config["includeThoughts"] = .bool(true)
                setting(&streamBody, "generationConfig", .object(config))
            }
            return try await solveGeminiStreaming(snapshot, url: streamURL, body: streamBody, headers: headers,
                                                  pool: pool, source: source, observer: observer)
        }
        let (data, response) = try await pool.send { jsonRequest(url: url, body: requestBody, headers: headers) }
        try check(data, response, snapshot)
        let json = try parseBody(data)
        guard let text = geminiText(json) else {
            throw QuizError("无法从 Google 响应提取文本。原始响应: \(json.serialized)")
        }
        return try PromptBuilder.parseAnswerList(text)
    }

    private static func geminiText(_ json: JSON) -> String? {
        let parts = json.pointer("/candidates/0/content/parts")?.arrayValue ?? []
        let text = parts.filter { $0["thought"]?.boolValue != true }
            .compactMap { $0["text"]?.stringValue }.joined()
        return text.isEmpty ? nil : text
    }

    /// 1.4.5 (55): streaming Gemini (`:streamGenerateContent?alt=sse`). Parts marked `thought: true`
    /// go to the manual answer panel; the other text parts build the answer JSON.
    private static func solveGeminiStreaming(_ snapshot: ProviderSnapshot, url: URL, body: JSON, headers: [String: String],
                                             pool: RequestPool, source: String, observer: SolveObserver? = nil) async throws -> [AnswerItem] {
        let requestBody = body
        var content = ""
        var answerStarted = false
        let detailed = observer?.detailedReasoning == true
        let (data, response) = try await pool.sendStreaming({ jsonRequest(url: url, body: requestBody, headers: headers) }) { line in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("data:") else { return }
            let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !payload.isEmpty, payload != "[DONE]" else { return }
            guard let chunk = try? JSON.parse(Data(payload.utf8)) else { return }
            let parts = chunk.pointer("/candidates/0/content/parts")?.arrayValue ?? []
            for part in parts {
                guard let text = part["text"]?.stringValue, !text.isEmpty else { continue }
                if part["thought"]?.boolValue == true {
                    await observer?.reasoning?(source, text)
                } else {
                    if !answerStarted, detailed {
                        answerStarted = true
                        await observer?.contentStarted?(source)
                    }
                    content += text
                }
            }
        }
        try check(data, response, snapshot)
        guard !content.isEmpty else {
            let raw = String(decoding: data.prefix(4000), as: UTF8.self)
            throw QuizError("无法从 Google 流式响应提取文本。原始响应: \(raw)")
        }
        return try PromptBuilder.parseAnswerList(content)
    }

    // MARK: llm.rs

    private static func dispatch(_ snapshot: ProviderSnapshot, model: String, batch: Batch, prompt: Prompt, pool: RequestPool,
                                 streaming: Bool = false, source: String = "", observer: SolveObserver? = nil,
                                 webSearch: Bool = false, webSession: DeepSeekWebSearchSession? = nil) async throws -> [AnswerItem] {
        switch snapshot.provider.proto {
        case .openAIChatCompletions:
            return try await solveChat(snapshot, model: model, batch: batch, prompt: prompt, pool: pool,
                                       streaming: streaming, source: source, observer: observer,
                                       webSearch: webSearch, webSession: webSession)
        case .openAIResponses:
            return try await solveResponses(snapshot, model: model, batch: batch, prompt: prompt, pool: pool,
                                            streaming: streaming, source: source, observer: observer)
        case .googleGemini:
            return try await solveGemini(snapshot, model: model, batch: batch, prompt: prompt, pool: pool,
                                         streaming: streaming, source: source, observer: observer)
        }
    }

    /// Only answer-format errors (unparsable reply) are re-requested, at most twice per request.
    /// 1.2 Beta (29): the prompt (pictures loaded) is built once by the caller (`PromptBuilder.prepare`).
    private static func requestAnswers(_ snapshot: ProviderSnapshot, model: String, batch: Batch, prompt: Prompt,
                                       pool: RequestPool, observer: SolveObserver? = nil,
                                       source: String = "", webSession: DeepSeekWebSearchSession? = nil) async throws -> [AnswerItem] {
        let maxRetries = 2
        var attempt = 0
        var webTried = false
        while true {
            var web = false
            if webSession != nil && !webTried {
                let disabled = await webSession?.isDisabled ?? true
                web = !disabled
            }
            do {
                if observer?.reasoning != nil && !web {
                    do {
                        return try await dispatch(snapshot, model: model, batch: batch, prompt: prompt, pool: pool,
                                                  streaming: true, source: source, observer: observer)
                    } catch let error as AnswerError {
                        throw error
                    } catch {
                        logWarn("流式请求失败，改用普通请求重试：\(describe(error))")
                    }
                }
                return try await dispatch(snapshot, model: model, batch: batch, prompt: prompt, pool: pool,
                                          source: source, observer: observer,
                                          webSearch: web, webSession: webSession)
            } catch let error as AnswerError {
                if web {
                    webTried = true
                    await webSession?.noteFormatFailure(label: "第 \(batch.firstID)–\(batch.lastID) 题")
                    await observer?.toolStatus?(.webSearchFailed("答案格式异常"))
                    logWarn("联网搜索返回格式异常，改用普通模式重试：\(error.description)")
                    continue
                }
                guard attempt < maxRetries else { throw error }
                logWarn("题号 \(batch.firstID)–\(batch.lastID) 的批次\(error.description)，重试 \(attempt + 1)/\(maxRetries)")
                attempt += 1
            } catch let error as ProviderHTTPError {
                if web && (error.status == 400 || error.status == 422) && DeepSeekWebSearch.toolRelated(error.body) {
                    webTried = true
                    await webSession?.disable("联网工具或参数不被当前 DeepSeek 模型支持")
                    await observer?.toolStatus?(.webSearchUnsupported)
                    logWarn("DeepSeek 联网工具不可用，改用普通模式重试：\(error.message)")
                    continue
                }
                throw error
            }
        }
    }

    /// One batch's answers and how many of its questions were skipped because a picture could not
    /// be read (1.2 Beta (29)).
    struct BatchAnswers {
        var answers: [AnswerItem]
        var imageSkipped: Int
    }

    /// 1.1 (26): every answer is checked against its question (`AnswerCheck`); the questions that
    /// fail are asked once more on their own, and what still fails is skipped (not filled) and
    /// logged. A batch with no acceptable answer at all fails like before.
    /// 1.2 Beta (29): a question whose picture cannot be read is skipped (not filled, logged) before
    /// asking, like a question that fails the self-check; the rest of the batch is asked as usual.
    /// A batch whose every question was skipped for pictures sends nothing and is not an error.
    private static func solveBatch(_ snapshot: ProviderSnapshot, model: String, batch: Batch, pool: RequestPool,
                                   original: [String: String], observer: SolveObserver? = nil,
                                   webSession: DeepSeekWebSearchSession? = nil) async throws -> BatchAnswers {
        func list(_ failed: [(id: String, reason: String)]) -> String {
            failed.map { "\(QuestionAliases.describe($0.id, original: original))：\($0.reason)" }.joined(separator: "；")
        }
        let prepared = try await PromptBuilder.prepare(batch)
        if !prepared.skipped.isEmpty {
            logWarn("以下题目的图片无法读取，已跳过不填（同批其他题照常作答）：\(list(prepared.skipped))")
        }
        guard let prompt = prepared.prompt else {
            return BatchAnswers(answers: [], imageSkipped: prepared.skipped.count)
        }
        let work = prepared.batch
        let questions = work.questions.map { $0.question }
        var review = AnswerCheck.review(try await requestAnswers(snapshot, model: model, batch: work, prompt: prompt, pool: pool,
                                                                observer: observer, source: "第 \(batch.firstID)–\(batch.lastID) 题",
                                        webSession: webSession),
                                        questions: questions)
        var imageSkipped = prepared.skipped.count
        if !review.failed.isEmpty {
            logWarn("答案自查未通过 \(review.failed.count) 题，重新询问一次：\(list(review.failed))")
            let failedIDs = Set(review.failed.map { $0.id })
            var retry = work
            retry.questions = work.questions.filter { failedIDs.contains($0.question.data.id) }
            do {
                let again = try await PromptBuilder.prepare(retry)
                if !again.skipped.isEmpty {
                    logWarn("重新询问时以下题目的图片无法读取，已跳过不填：\(list(again.skipped))")
                    imageSkipped += again.skipped.count
                }
                if let retryPrompt = again.prompt {
                    let checked = AnswerCheck.review(
                        try await requestAnswers(snapshot, model: model, batch: again.batch, prompt: retryPrompt, pool: pool,
                                                 observer: observer, source: "第 \(batch.firstID)–\(batch.lastID) 题（重试）",
                                                 webSession: webSession),
                        questions: again.batch.questions.map { $0.question })
                    review.answers += checked.answers
                    review.failed = checked.failed + again.skipped
                } else {
                    review.failed = again.skipped
                }
            } catch {
                logWarn("重新询问失败：\(describe(error))")
            }
            if !review.failed.isEmpty {
                logWarn("以下题目两次自查都未通过，已跳过不填：\(list(review.failed))")
            }
        }
        if review.answers.isEmpty {
            throw QuizError("没有通过自查的答案：\(list(review.failed))")
        }
        // Question order, like before.
        let order = Dictionary(uniqueKeysWithValues: questions.enumerated().map { ($1.data.id, $0) })
        return BatchAnswers(answers: review.answers.sorted { (order[$0.index] ?? 0) < (order[$1.index] ?? 0) },
                            imageSkipped: imageSkipped)
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? QuizError { return error.message }
        if let error = error as? ProviderHTTPError { return error.message }
        if let error = error as? AnswerError { return error.description }
        if let error = error as? URLError {
            return "error sending request: \(error.localizedDescription)"
        }
        return error.localizedDescription
    }

    static func solveFolio(_ snapshot: ProviderSnapshot, folio: Folio, general: GeneralConfig, allowPartial: Bool, observer: SolveObserver? = nil) async throws -> [AnswerItem] {
        let provider = snapshot.provider
        guard let index = provider.chosenModel, index >= 0, index < provider.models.count else {
            throw QuizError("未为提供商 [\(provider.name)] 选择有效模型")
        }
        let model = provider.models[index]
        // 1.1 (26): page-local aliases (page_1 …) in the prompt; answers come back on the page's ids.
        let (aliased, original) = QuestionAliases.apply(folio)
        let batches = try Batcher.prepare(aliased, size: general.batchSize)
        let questionCount = batches.reduce(0) { $0 + $1.questions.count }
        logDebug("将使用 [\(provider.name)] 提供商模型 [\(model)] 进行推理 (题目总数: \(questionCount), 分组大小: \(general.batchSize), 最大并发: \(general.concurrency))")

        let session = makeSession()
        defer { session.finishTasksAndInvalidate() }
        let pool = RequestPool(concurrency: general.concurrency, session: session)
        let webSession: DeepSeekWebSearchSession? = DeepSeekWebSearch.requested(snapshot: snapshot)
            ? DeepSeekWebSearchSession() : nil
        if webSession != nil {
            logInfo("DeepSeek 联网搜索已开启（实验性），本次任务将按批次自动尝试并支持普通模式回退")
        }
        await observer?.started(questionCount, batches.count)

        let results: [Result<BatchAnswers, Error>] = await withTaskGroup(of: (Int, Result<BatchAnswers, Error>).self) { group in
            for (offset, batch) in batches.enumerated() {
                group.addTask {
                    do {
                        let answers = try await solveBatch(snapshot, model: model, batch: batch, pool: pool,
                                                           original: original, observer: observer, webSession: webSession)
                        return (offset, .success(answers))
                    } catch {
                        let first = original[batch.firstID] ?? batch.firstID
                        let last = original[batch.lastID] ?? batch.lastID
                        let message = "题号 \(first)–\(last) 求解失败，未提交答案: \(describe(error))"
                        return (offset, .failure(QuizError(message)))
                    }
                }
            }
            var collected = [Result<BatchAnswers, Error>?](repeating: nil, count: batches.count)
            for await (offset, result) in group {
                collected[offset] = result
                if let observer {
                    switch result {
                    case .success(let items):
                        await observer.batchFinished(items.answers.count, items.answers.isEmpty)
                        let batch = batches[offset]
                        await observer.batchAnswers?("第 \(batch.firstID)–\(batch.lastID) 题", items.answers)
                    case .failure: await observer.batchFinished(0, true)
                    }
                }
            }
            return collected.map { $0 ?? .failure(QuizError("批次未返回结果")) }
        }

        var answers: [AnswerItem] = []
        var failures: [String] = []
        var imageSkipped = 0
        for result in results {
            switch result {
            case .success(let items):
                answers += items.answers
                imageSkipped += items.imageSkipped
            case .failure(let error): failures.append(describe(error))
            }
        }
        // 1.2 Beta (29): nothing answered and only pictures to blame — fail like an empty solve.
        if answers.isEmpty && failures.isEmpty && imageSkipped > 0 {
            throw QuizError("\(imageSkipped) 题的图片都无法读取，没有可作答的题目")
        }
        if imageSkipped > 0 {
            logWarn("成功求解 \(answers.count) 题，\(imageSkipped) 题因图片无法读取已跳过（未填写）")
        }
        if !failures.isEmpty {
            let message = "成功求解 \(answers.count) 题，失败 \(failures.count) 批。\(failures.joined(separator: "；"))"
            if !allowPartial || answers.isEmpty {
                throw QuizError(message)
            }
            logWarn(message)
        }
        return QuestionAliases.restore(answers, original: original)
    }

    /// quiz.rs `solve`: decrypt with the font table, then solve with the active provider.
    static func solve(_ snapshot: ProviderSnapshot?, activeID: String, folio: Folio, general: GeneralConfig, allowPartial: Bool, observer: SolveObserver? = nil) async throws -> [AnswerItem] {
        let decrypted = await FontMapper.decryptDynamic(folio, enabled: DynamicFontSettings.enabled) { status in
            await observer?.toolStatus?(status)
        }
        if decrypted.entries.isEmpty { throw QuizError("题目解析没成功") }
        await observer?.received?(decrypted.questionCount)
        // 1.2 Beta (30): 本地答案缓存 — identical questions answered before (answers that passed the
        // self-check) are not sent again. Counts only in the log, never answers.
        let cache = AnswerCache.shared
        var work = decrypted
        var cached: [AnswerItem] = []
        var keys: [String: String] = [:]
        // 1.4.6 (56): 旧版本缓存里的文本题答案也去掉「此问题可以…：」等开场铺垫。
        var kinds: [String: String] = [:]
        func collectKinds(_ entries: [Entry]) {
            for entry in entries {
                switch entry {
                case .question(let question): kinds[question.data.id] = question.data.kind
                case .section(let section): collectKinds(section.entries)
                }
            }
        }
        collectKinds(decrypted.entries)
        func clean(_ items: [AnswerItem]) -> [AnswerItem] {
            items.map { item in
                var copy = item
                if let kind = kinds[item.index] {
                    copy.content = AnswerText.sanitize(item.content, kind: kind)
                }
                return copy
            }
        }
        if cache.enabled {
            let split = cache.split(decrypted)
            cached = split.hits
            keys = split.keys
            if !cached.isEmpty {
                logInfo("[答案缓存] 本机缓存命中 \(cached.count) 题，这些题不再询问模型")
                if split.remainingQuestions == 0 {
                    await observer?.returned?(cached.count)
                    return clean(cached)
                }
                work = split.remaining
            }
        }
        let answers: [AnswerItem]
        // 1.2 Beta (27): 答题方式 = DeepSeek 网页版（实验）, on a 章节测验 / 作业 page only.
        if await DeepSeekSolver.usesWeb(accountID: observer?.accountID) {
            answers = try await DeepSeekSolver.solveFolio(snapshot, folio: work, general: general,
                                                          allowPartial: allowPartial, observer: observer)
        } else {
            guard let snapshot else { throw QuizError("找不到这个模型服务商 [\(activeID)]") }
            answers = try await solveFolio(snapshot, folio: work, general: general, allowPartial: allowPartial, observer: observer)
        }
        if cache.enabled {
            let saved = cache.store(answers, keys: keys)
            if saved > 0 { logDebug("[答案缓存] 已在本机保存 \(saved) 题的答案") }
        }
        await observer?.returned?(cached.count + answers.count)
        return clean(cached) + clean(answers)
    }

    /// quiz.rs `check_model`: a fixed short-answer probe.
    static func checkModel(_ snapshot: ProviderSnapshot?, activeID: String, general: GeneralConfig) async throws {
        guard let snapshot else { throw QuizError("找不到这个模型服务商 [\(activeID)]") }
        let probe = Folio(entries: [.question(Question(data: QuestionData(id: "1", kind: "简答题", stem: "天空为什么是蓝色的？请用一句话回答。", options: [], blankCount: nil), images: []))],
                          font: nil, context: FolioContext())
        _ = try await solveFolio(snapshot, folio: probe, general: general, allowPartial: false)
    }

    /// config/llm/ollama.rs `fetch_models`.
    static func fetchOllamaModels(baseURL: String) async -> [String] {
        let base: String
        if let slash = baseURL.range(of: "/", options: .backwards) {
            base = String(baseURL[..<slash.lowerBound])
        } else {
            base = baseURL
        }
        guard let url = URL(string: "\(base)/tags") else { return [] }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let models = (try? JSON.parse(data))?["models"]?.arrayValue else {
                logWarn("Ollama 模型列表解析失败（HTTP \(status)）")
                return []
            }
            return models.compactMap { $0["model"]?.stringValue }
        } catch {
            logWarn("Ollama 模型列表没请求成功：\(error.localizedDescription)")
            return []
        }
    }
}
