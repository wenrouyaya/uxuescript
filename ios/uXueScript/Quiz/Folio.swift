import Foundation

/// Port of src-tauri/src/core/quiz/{folio,payload}.rs. Decoded from the JSON the injected
/// `parseFolio()` sends with `solve_questions`.
struct QuestionImage: Equatable {
    var marker: String
    var url: String
}

struct QuestionData: Equatable {
    var id: String
    var kind: String
    var stem: String
    var options: [String]
    var blankCount: Int?
}

struct Question: Equatable {
    var data: QuestionData
    var images: [QuestionImage]
}

struct Passage: Equatable {
    var text: String
    var images: [QuestionImage]
}

final class FolioSection {
    var title: String
    var passage: Passage?
    var entries: [Entry]

    init(title: String, passage: Passage?, entries: [Entry]) {
        self.title = title
        self.passage = passage
        self.entries = entries
    }
}

enum Entry {
    case section(FolioSection)
    case question(Question)
}

struct FolioContext: Equatable {
    var course: String?
    var chapter: String?
    var title: String?

    /// `#[serde(skip_serializing_if = "Option::is_none")]` on every field.
    var json: JSON {
        var dict: [String: JSON] = [:]
        if let course { dict["course"] = .string(course) }
        if let chapter { dict["chapter"] = .string(chapter) }
        if let title { dict["title"] = .string(title) }
        return .object(dict)
    }
}

struct Folio {
    var entries: [Entry]
    var font: [UInt8]?
    var context: FolioContext

    /// 1.2 (32): number of leaf questions (sections counted through) — the Live Activity's 「实时题号」 total.
    var questionCount: Int { Self.count(entries) }

    private static func count(_ entries: [Entry]) -> Int {
        entries.reduce(0) { total, entry in
            switch entry {
            case .question: return total + 1
            case .section(let section): return total + count(section.entries)
            }
        }
    }
}

struct AnswerItem: Equatable {
    var index: String
    var explanation: String
    var content: String

    var json: JSON {
        .object(["index": .string(index), "explanation": .string(explanation), "content": .string(content)])
    }
}

struct QuizError: LocalizedError, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
    var description: String { message }
}

/// Decoding follows serde: missing required fields are errors, `#[serde(default)]` fields are optional.
enum FolioDecoder {
    static func decodeFolio(_ json: JSON) throws -> Folio {
        guard let object = json.objectValue else { throw QuizError("payload 必须是对象") }
        guard let entriesJSON = object["entries"]?.arrayValue else { throw QuizError("payload 缺少 entries") }
        let entries = try entriesJSON.map(decodeEntry)
        var font: [UInt8]? = nil
        if let fontJSON = object["font"], !fontJSON.isNull {
            guard let items = fontJSON.arrayValue else { throw QuizError("font 必须是字节数组") }
            var bytes = [UInt8]()
            bytes.reserveCapacity(items.count)
            for item in items {
                guard let value = item.intValue, value >= 0, value <= 255 else { throw QuizError("font 字节无效") }
                bytes.append(UInt8(value))
            }
            font = bytes
        }
        var context = FolioContext()
        if let ctx = object["context"]?.objectValue {
            context.course = ctx["course"]?.stringValue
            context.chapter = ctx["chapter"]?.stringValue
            context.title = ctx["title"]?.stringValue
        }
        return Folio(entries: entries, font: font, context: context)
    }

    static func decodeEntry(_ json: JSON) throws -> Entry {
        guard let type = json["type"]?.stringValue, let data = json["data"] else {
            throw QuizError("条目缺少 type 或 data")
        }
        switch type {
        case "question":
            return .question(try decodeQuestion(data))
        case "section":
            guard let title = data["title"]?.stringValue else { throw QuizError("篇缺少 title") }
            guard let entries = data["entries"]?.arrayValue else { throw QuizError("篇缺少 entries") }
            var passage: Passage? = nil
            if let p = data["passage"], !p.isNull {
                guard let text = p["text"]?.stringValue, let images = p["images"]?.arrayValue else {
                    throw QuizError("材料缺少 text 或 images")
                }
                passage = Passage(text: text, images: try images.map(decodeImage))
            }
            return .section(FolioSection(title: title, passage: passage, entries: try entries.map(decodeEntry)))
        default:
            throw QuizError("未知条目类型 \(type)")
        }
    }

    static func decodeQuestion(_ json: JSON) throws -> Question {
        guard let id = json["id"]?.stringValue,
              let kind = json["kind"]?.stringValue,
              let stem = json["stem"]?.stringValue,
              let optionsJSON = json["options"]?.arrayValue
        else { throw QuizError("题目缺少 id、kind、stem 或 options") }
        let options = try optionsJSON.map { item -> String in
            guard let text = item.stringValue else { throw QuizError("选项必须是字符串") }
            return text
        }
        var blankCount: Int? = nil
        if let blank = json["blank_count"], !blank.isNull {
            guard let value = blank.intValue, value >= 0 else { throw QuizError("blank_count 无效") }
            blankCount = value
        }
        let images = try (json["images"]?.arrayValue ?? []).map(decodeImage)
        return Question(data: QuestionData(id: id, kind: kind, stem: stem, options: options, blankCount: blankCount), images: images)
    }

    static func decodeImage(_ json: JSON) throws -> QuestionImage {
        guard let marker = json["marker"]?.stringValue, let url = json["url"]?.stringValue else {
            throw QuizError("图片缺少 marker 或 url")
        }
        return QuestionImage(marker: marker, url: url)
    }
}
