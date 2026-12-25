import Foundation

/// 1.1 (26): answer self-check before anything is filled in (user, 2026-12-21).
///
/// - `QuestionAliases`: before a page goes to the model every leaf question gets a page-local
///   alias (`page_1`, `page_2`, … in page order), so the model can neither shift nor mix up the
///   page's own numbering (several sections that each start at 1, sub-questions 3.1 …). The
///   answers are mapped back to the page's ids before they reach the page script.
/// - `AnswerCheck`: every answer is checked against its own question: answered, option letters
///   that exist in THIS question, exactly one for 单选 / 判断, no duplicates for 多选, the right
///   number of non-empty blanks for 填空 / 分录. Failed questions are asked once more (Solver);
///   still failing → skipped (not filled) and logged.
///
/// Pure (no UI, no network) — unit-tested on the host (ios/Tests/AnswerCheckTests).
enum QuestionAliases {
    static let prefix = "page_"

    /// A deep copy of `folio` with every leaf question id replaced by `page_N` (page order), and
    /// the alias → original id table.
    static func apply(_ folio: Folio) -> (folio: Folio, original: [String: String]) {
        var original: [String: String] = [:]
        var next = 0
        func walk(_ entries: [Entry]) -> [Entry] {
            entries.map { entry in
                switch entry {
                case .question(var question):
                    next += 1
                    let alias = "\(prefix)\(next)"
                    original[alias] = question.data.id
                    question.data.id = alias
                    return .question(question)
                case .section(let section):
                    return .section(FolioSection(title: section.title, passage: section.passage,
                                                 entries: walk(section.entries)))
                }
            }
        }
        let entries = walk(folio.entries)
        return (Folio(entries: entries, font: folio.font, context: folio.context), original)
    }

    /// Answers back on the page's ids; answers for ids that were never sent are dropped.
    static func restore(_ answers: [AnswerItem], original: [String: String]) -> [AnswerItem] {
        answers.compactMap { answer in
            guard let id = original[answer.index] else { return nil }
            return AnswerItem(index: id, explanation: answer.explanation, content: answer.content)
        }
    }

    /// 「page_3（第 5 题）」 for logs.
    static func describe(_ alias: String, original: [String: String]) -> String {
        guard let id = original[alias] else { return alias }
        return "\(alias)（页面题号 \(id)）"
    }
}


/// 1.4.6 (56): 简答、论述、计算、翻译等文本题只保留可直接填入页面的答案正文。
/// 模型偶尔会在 content 开头加「此问题可以这样回答：」「回答如下：」等铺垫；
/// 这里只去掉这类独立的引导语，正文内容保持原样，客观题和填空题不动。
enum AnswerText {
    private static let patterns: [String] = [
        #"^(?:针对|对于|关于)?\s*(?:此问题|这个问题|这道题|本题|该题|题目)\s*[^。\n：:]{0,30}?(?:可以|可|应该|应|需要)?\s*[^。\n：:]{0,20}?(?:回答|作答|解答)\s*[：:]\s*"#,
        #"^(?:此问题|这个问题|这道题|本题|该题)\s*(?:的)?\s*(?:答案|解答|回答)\s*(?:是|为|如下)?\s*[：:，,]\s*"#,
        #"^(?:以下|下面|如下)\s*(?:是|为)?\s*(?:本题|该题|这道题|此问题)?\s*(?:的)?\s*(?:答案|解答|回答|作答)\s*[：:]\s*"#,
        #"^(?:回答|作答|解答|答案|参考答案)\s*(?:如下|是|为)?\s*[：:]\s*"#,
        #"^(?:可以)?\s*(?:这样|如下|按以下方式|按如下方式|从以下几个方面)?\s*(?:来)?\s*(?:回答|作答|解答)\s*[：:]\s*"#,
    ]

    static func sanitize(_ content: String, kind: String) -> String {
        guard AnswerCheck.kind(kind) == .other else { return content }
        let original = content.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = original
        var rounds = 0
        while rounds < 3 {
            var stripped = false
            for pattern in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
                let ns = text as NSString
                guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
                      match.range.location == 0, match.range.length > 0 else { continue }
                text = ns.substring(from: match.range.length).trimmingCharacters(in: .whitespacesAndNewlines)
                stripped = true
                break
            }
            guard stripped else { break }
            rounds += 1
        }
        return text.isEmpty ? original : text
    }
}

enum AnswerCheck {
    enum Kind { case single, multiple, judgment, blanks, other }

    /// Same order as injected/chaoxing/questions/extract.js `classifyQuestion`.
    static func kind(_ text: String) -> Kind {
        if text.contains("多选") { return .multiple }
        if text.contains("判断") { return .judgment }
        if text.contains("单选") { return .single }
        if text.contains("填空") || text.contains("分录") { return .blanks }
        return .other
    }

    /// Option labels as the page shows them: "A 北京" → "A", "B" → "B"; positional A, B, … when
    /// an option has no readable label.
    static func labels(_ options: [String]) -> [String] {
        options.enumerated().map { index, option in
            let text = option.trimmingCharacters(in: .whitespacesAndNewlines)
            var label = ""
            for character in text {
                if character.isASCII, character.isLetter || character.isNumber, label.count < 2 {
                    label.append(character)
                } else {
                    break
                }
            }
            let rest = text.dropFirst(label.count).first
            let separated = rest == nil || " .、．:：)）\t".contains(rest!)
            if !label.isEmpty, separated { return label.uppercased() }
            return String(UnicodeScalar(UInt8(65 + min(index, 25))))
        }
    }

    /// nil when the answer is acceptable, else why not (in plain Chinese, for the log).
    static func problem(_ data: QuestionData, _ answer: AnswerItem?) -> String? {
        guard let answer else { return "没有返回答案" }
        let content = answer.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if content.isEmpty { return "答案为空" }
        let labels = labels(data.options)
        switch kind(data.kind) {
        case .single, .judgment:
            let value = content.uppercased()
            if labels.isEmpty {
                return value.count == 1 && value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
                    ? nil : "答案「\(content)」不是单个选项标识"
            }
            return labels.contains(value) ? nil : "答案「\(content)」不是本题的一个选项（可选 \(labels.joined(separator: "/"))）"
        case .multiple:
            let separators = CharacterSet(charactersIn: " ,，、;；/|\t\n")
            let compact = content.uppercased().unicodeScalars.filter { !separators.contains($0) }
            let picked = compact.map { String($0) }
            if picked.isEmpty || !picked.allSatisfy({ $0.count == 1 && $0.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) } }) {
                return "多选答案「\(content)」含有选项以外的内容"
            }
            if Set(picked).count != picked.count { return "多选答案「\(content)」有重复选项" }
            if !labels.isEmpty {
                let invalid = picked.filter { !labels.contains($0) }
                if !invalid.isEmpty {
                    return "多选答案含本题没有的选项 \(invalid.joined())（可选 \(labels.joined())）"
                }
            }
            return nil
        case .blanks:
            let parts = content.split(separator: ";", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let count = data.blankCount, count > 0, parts.count != count {
                return "填空需要 \(count) 个答案，收到 \(parts.count) 个"
            }
            if parts.contains(where: { $0.isEmpty }) { return "填空答案里有空项" }
            return nil
        case .other:
            return nil
        }
    }

    struct Review {
        /// Accepted answers, in question order.
        var answers: [AnswerItem]
        /// Questions without an acceptable answer: (id, reason), in question order.
        var failed: [(id: String, reason: String)]
    }

    /// Checks one model reply against the questions it was asked (ids as sent). The first answer
    /// for an id counts; answers for ids that were not asked are ignored.
    static func review(_ answers: [AnswerItem], questions: [Question]) -> Review {
        var byID: [String: AnswerItem] = [:]
        for answer in answers {
            let id = answer.index.trimmingCharacters(in: .whitespacesAndNewlines)
            if byID[id] == nil {
                byID[id] = AnswerItem(index: id, explanation: answer.explanation, content: answer.content)
            }
        }
        var result = Review(answers: [], failed: [])
        for question in questions {
            let answer = byID[question.data.id].map {
                AnswerItem(index: $0.index, explanation: $0.explanation,
                           content: AnswerText.sanitize($0.content, kind: question.data.kind))
            }
            if let reason = problem(question.data, answer) {
                result.failed.append((question.data.id, reason))
            } else if let answer {
                result.answers.append(answer)
            }
        }
        return result
    }
}
