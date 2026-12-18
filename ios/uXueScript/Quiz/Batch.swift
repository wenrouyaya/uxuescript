import Foundation

/// Port of src-tauri/src/core/quiz/llm/batch.rs.
struct ScopedQuestion {
    var question: Question
    var passages: [String]
}

struct Material {
    var id: String
    var title: String
    var text: String
    var images: [QuestionImage]

    /// `MaterialData` serialized through serde_json::Value (sorted keys: id, text, title).
    var json: JSON {
        .object(["id": .string(id), "title": .string(title), "text": .string(text)])
    }
}

struct Batch {
    var context: FolioContext
    var materials: [Material]
    var questions: [ScopedQuestion]

    var firstID: String { questions.first?.question.data.id ?? "" }
    var lastID: String { questions.last?.question.data.id ?? "" }
}

enum Batcher {
    private struct Leaf {
        var question: Question
        var passages: [(id: String, section: FolioSection)]
    }

    /// Depth-first collection in entry order. `path` is the structural path (`p`, `p.2`, `p.2.1`);
    /// sections take a position whether or not they carry a passage; only sections with a passage
    /// join the ancestor chain, and every leaf keeps its own snapshot of that chain.
    private static func collect(_ entries: [Entry], path: String, passages: [(id: String, section: FolioSection)], leaves: inout [Leaf]) {
        for (index, entry) in entries.enumerated() {
            switch entry {
            case .question(let question):
                leaves.append(Leaf(question: question, passages: passages))
            case .section(let section):
                let id = "\(path).\(index + 1)"
                var ancestors = passages
                if section.passage != nil {
                    ancestors.append((id: id, section: section))
                }
                collect(section.entries, path: id, passages: ancestors, leaves: &leaves)
            }
        }
    }

    private static func validate(_ leaves: [Leaf]) throws {
        if leaves.isEmpty { throw QuizError("接收到空的题目列表") }
        var ids = Set<String>()
        for leaf in leaves {
            let data = leaf.question.data
            if !ids.insert(data.id).inserted {
                throw QuizError("题号 \(data.id) 重复")
            }
            if data.kind.contains("填空") || data.kind.contains("分录") {
                if (data.blankCount ?? 0) < 1 {
                    throw QuizError("\(data.kind) \(data.id) 缺少有效空数")
                }
            }
        }
    }

    private static func samePassages(_ left: Leaf, _ right: Leaf) -> Bool {
        guard left.passages.count == right.passages.count else { return false }
        for (l, r) in zip(left.passages, right.passages) where l.id != r.id {
            return false
        }
        return true
    }

    private static func assemble(_ leaves: ArraySlice<Leaf>, context: FolioContext) -> Batch {
        var materials: [Material] = []
        if let first = leaves.first {
            for (id, section) in first.passages {
                guard let passage = section.passage else { continue }
                materials.append(Material(id: id, title: section.title, text: passage.text, images: passage.images))
            }
        }
        let questions = leaves.map { ScopedQuestion(question: $0.question, passages: $0.passages.map { $0.id }) }
        return Batch(context: context, materials: materials, questions: questions)
    }

    /// Consecutive questions with the same material chain are grouped, then each group is split
    /// by `size`; every batch carries its full ancestor materials.
    static func prepare(_ folio: Folio, size: Int) throws -> [Batch] {
        var leaves: [Leaf] = []
        collect(folio.entries, path: "p", passages: [], leaves: &leaves)
        try validate(leaves)
        let chunkSize = max(1, size)

        var batches: [Batch] = []
        var groupStart = 0
        while groupStart < leaves.count {
            var groupEnd = groupStart + 1
            // `chunk_by` compares neighbours.
            while groupEnd < leaves.count && samePassages(leaves[groupEnd - 1], leaves[groupEnd]) {
                groupEnd += 1
            }
            var chunkStart = groupStart
            while chunkStart < groupEnd {
                let chunkEnd = min(chunkStart + chunkSize, groupEnd)
                batches.append(assemble(leaves[chunkStart..<chunkEnd], context: folio.context))
                chunkStart = chunkEnd
            }
            groupStart = groupEnd
        }
        return batches
    }
}
