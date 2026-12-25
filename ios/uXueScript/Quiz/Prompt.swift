import Foundation

/// Port of src-tauri/src/core/quiz/llm/prompt.rs and answers.rs.
struct PromptImage {
    var owner: String
    var marker: String
    var mime: String
    var base64: String

    var dataURL: String { "data:\(mime);base64,\(base64)" }
}

enum PromptPart {
    case text(String)
    case image(PromptImage)
}

struct Prompt {
    var system: String
    var parts: [PromptPart]
}

/// Raised for answer JSON/completeness failures; only these trigger the per-batch retry.
struct AnswerError: LocalizedError, CustomStringConvertible {
    let detail: String
    var errorDescription: String? { "答案格式错误: \(detail)" }
    var description: String { errorDescription ?? detail }
}

enum PromptBuilder {
    /// Fixed order; a rule is appended once when any question kind contains its keyword.
    static let rules: [(kind: String, file: String)] = [
        ("单选", "single"),
        ("多选", "multiple"),
        ("判断", "judgment"),
        ("填空", "completion"),
        ("分录", "entry"),
        ("简答", "short"),
        ("论述", "essay"),
        ("计算", "calculation"),
        ("翻译", "translation"),
        ("连线", "matching"),
    ]

    private static func ruleText(_ file: String) throws -> String {
        guard let text = Resources.text("Prompts/\(file).txt") else {
            throw QuizError("缺少内置提示词 \(file).txt")
        }
        return text
    }

    /// 1.4.6 (56): 上游提示词保持原样，iOS 端拼装系统提示词时追加内容规则。
    /// content 只放可直接填入页面的答案正文，避免模型把「此问题可以怎样回答」等铺垫填进题目。
    static let answerStyleRules = """
    补充输出要求（优先于上面的同类说明）：
    - content 只放可直接填入页面的最终答案正文，第一句就是答案内容；禁止写「此问题可以这样回答」「这道题可以从以下方面作答」「回答如下」「以下是答案」等转述题干、铺垫、引导语或作答建议，也不要加「答案：」「解析：」等标签。依据只写在 explanation。
    - 填空题和分录题的 content 不写「应填：」「答案：」等前缀；计算题和翻译题直接写解答或译文，不写「解答如下」「以下为译文」等开头。
    """

    static func instructions(_ batch: Batch) throws -> String {
        for item in batch.questions {
            let kind = item.question.data.kind
            if !rules.contains(where: { kind.contains($0.kind) }) {
                throw QuizError("题号 \(item.question.data.id) 的题型 \(kind) 尚未支持")
            }
        }
        var text = try ruleText("common")
        for rule in rules where batch.questions.contains(where: { $0.question.data.kind.contains(rule.kind) }) {
            text += "\n\n"
            text += try ruleText(rule.file)
        }
        text += "\n\n" + answerStyleRules
        return text
    }

    /// `PromptQuestion { #[serde(flatten)] data: &QuestionData, passages }` through json!:
    /// keys blank_count (null when absent), id, kind, options, passages, stem.
    static func questionJSON(_ item: ScopedQuestion) -> JSON {
        let data = item.question.data
        return .object([
            "id": .string(data.id),
            "kind": .string(data.kind),
            "stem": .string(data.stem),
            "options": .array(data.options.map { JSON.string($0) }),
            "blank_count": data.blankCount.map { JSON.int(Int64($0)) } ?? JSON.null,
            "passages": .array(item.passages.map { JSON.string($0) }),
        ])
    }

    private static func appendImages(_ parts: inout [PromptPart], _ images: ArraySlice<PromptImage>) {
        for image in images {
            parts.append(.text("\(image.owner) 的 [\(image.marker)]"))
            parts.append(.image(image))
        }
    }

    static func assemble(_ batch: Batch, images: [PromptImage], system: String) -> Prompt {
        var parts: [PromptPart] = []
        let context = batch.context.json
        if let dict = context.objectValue, !dict.isEmpty {
            parts.append(.text(JSON.object(["context": context]).serialized))
        }
        var cursor = 0
        for material in batch.materials {
            parts.append(.text(JSON.object(["passage": material.json]).serialized))
            let end = min(images.count, cursor + material.images.count)
            appendImages(&parts, images[cursor..<end])
            cursor = end
        }
        let questions = JSON.array(batch.questions.map(questionJSON))
        parts.append(.text(JSON.object(["questions": questions]).serialized))
        appendImages(&parts, images[cursor..<images.count])
        return Prompt(system: system, parts: parts)
    }

    static func build(_ batch: Batch) async throws -> Prompt {
        // Check kinds first so an unsupported batch does not download images.
        let system = try instructions(batch)
        let images = try await MediaLoader.load(sources(batch))
        return assemble(batch, images: images, system: system)
    }

    static func sources(_ batch: Batch) -> [(owner: String, images: [QuestionImage])] {
        var sources: [(owner: String, images: [QuestionImage])] = []
        for material in batch.materials {
            sources.append((owner: "材料 \(material.id)", images: material.images))
        }
        for item in batch.questions {
            sources.append((owner: "题号 \(item.question.data.id)", images: item.question.images))
        }
        return sources
    }

    /// 1.2 Beta (29): a batch with its pictures loaded, minus the questions whose pictures could not
    /// be read. A question's own unreadable picture skips that question only; an unreadable picture
    /// of a shared material skips every question of the batch (they all read that material — the
    /// batcher groups questions by their material chain). `prompt` is nil when nothing is left.
    struct Prepared {
        var batch: Batch
        var prompt: Prompt?
        /// (question id, reason) of the questions skipped for a picture.
        var skipped: [(id: String, reason: String)]
    }

    static func prepare(_ batch: Batch, fetch: MediaLoader.Fetch? = nil) async throws -> Prepared {
        let system = try instructions(batch)
        let all = sources(batch)
        let loaded: MediaLoader.Outcome
        if let fetch {
            loaded = try await MediaLoader.loadEach(all, fetch: fetch)
        } else {
            loaded = try await MediaLoader.loadEach(all)
        }
        let materialCount = batch.materials.count
        if let index = loaded.failed.keys.filter({ $0 < materialCount }).min(), let reason = loaded.failed[index] {
            return Prepared(batch: batch, prompt: nil,
                            skipped: batch.questions.map { (id: $0.question.data.id, reason: reason) })
        }
        var skipped: [(id: String, reason: String)] = []
        var kept = batch
        kept.questions = []
        for (offset, item) in batch.questions.enumerated() {
            if let reason = loaded.failed[materialCount + offset] {
                skipped.append((id: item.question.data.id, reason: reason))
            } else {
                kept.questions.append(item)
            }
        }
        if kept.questions.isEmpty { return Prepared(batch: kept, prompt: nil, skipped: skipped) }
        // The images of skipped questions were dropped by loadEach, so assemble's order holds.
        let keptSystem = skipped.isEmpty ? system : try instructions(kept)
        return Prepared(batch: kept, prompt: assemble(kept, images: loaded.images, system: keptSystem), skipped: skipped)
    }

    /// 1.1 (26): the reply as a list (a bare array or `{"answers": [...]}`); format errors throw
    /// `AnswerError` (re-requested). Per-question checks are `AnswerCheck.review`.
    static func parseAnswerList(_ content: String) throws -> [AnswerItem] {
        let parsed: JSON
        do {
            parsed = try JSON.parse(content)
        } catch {
            throw AnswerError(detail: "JSON 解析失败: \(error.localizedDescription)")
        }
        let list: [JSON]
        if let array = parsed.arrayValue {
            list = array
        } else if let answers = parsed["answers"]?.arrayValue {
            list = answers
        } else {
            throw AnswerError(detail: "JSON 解析失败: data did not match any variant of untagged enum Output")
        }
        return try list.map { item in
            guard let index = item["index"]?.stringValue,
                  let explanation = item["explanation"]?.stringValue,
                  let content = item["content"]?.stringValue
            else {
                throw AnswerError(detail: "JSON 解析失败: data did not match any variant of untagged enum Output")
            }
            return AnswerItem(index: index, explanation: explanation, content: content)
        }
    }

    /// answers.rs `parse`: accepts a bare array or `{"answers": [...]}`, checks count, ids,
    /// non-empty content and blank counts, and returns answers in input order.
    static func parseAnswers(_ content: String, questions: [Question]) throws -> [AnswerItem] {
        let parsed: JSON
        do {
            parsed = try JSON.parse(content)
        } catch {
            throw AnswerError(detail: "JSON 解析失败: \(error.localizedDescription)")
        }
        let list: [JSON]
        if let array = parsed.arrayValue {
            list = array
        } else if let answers = parsed["answers"]?.arrayValue {
            list = answers
        } else {
            throw AnswerError(detail: "JSON 解析失败: data did not match any variant of untagged enum Output")
        }
        var answers: [AnswerItem] = []
        for item in list {
            guard let index = item["index"]?.stringValue,
                  let explanation = item["explanation"]?.stringValue,
                  let content = item["content"]?.stringValue
            else {
                throw AnswerError(detail: "JSON 解析失败: data did not match any variant of untagged enum Output")
            }
            answers.append(AnswerItem(index: index, explanation: explanation, content: content))
        }
        if answers.count != questions.count {
            throw AnswerError(detail: "预期 \(questions.count) 题，收到 \(answers.count) 个答案")
        }
        var ordered: [AnswerItem] = []
        for question in questions {
            guard let position = answers.firstIndex(where: { $0.index == question.data.id }) else {
                throw AnswerError(detail: "题号 \(question.data.id) 缺失或重复")
            }
            let answer = answers.remove(at: position)
            if answer.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw AnswerError(detail: "题号 \(question.data.id) 的答案为空")
            }
            if let count = question.data.blankCount {
                let blanks = answer.content.split(separator: ";", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                if blanks.count != count || blanks.contains(where: { $0.isEmpty }) {
                    throw AnswerError(detail: "题号 \(question.data.id) 需要 \(count) 个非空答案，收到 \(blanks.count) 项")
                }
            }
            ordered.append(answer)
        }
        return ordered
    }
}
