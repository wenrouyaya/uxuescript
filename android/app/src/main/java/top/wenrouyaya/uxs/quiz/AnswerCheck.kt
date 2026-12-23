package top.wenrouyaya.uxs.quiz

/** Port of ios/uXueScript/Quiz/AnswerCheck.swift (page-local aliases + per-question self-check). */
object QuestionAliases {
    const val PREFIX = "page_"

    fun apply(folio: Folio): Pair<Folio, Map<String, String>> {
        val original = LinkedHashMap<String, String>()
        var next = 0
        fun walk(entries: List<Entry>): List<Entry> = entries.map { entry ->
            when (entry) {
                is Entry.Item -> {
                    next += 1
                    val alias = "$PREFIX$next"
                    original[alias] = entry.question.data.id
                    Entry.Item(entry.question.copy(data = entry.question.data.copy(id = alias)))
                }
                is Entry.Section -> entry.copy(entries = walk(entry.entries))
            }
        }
        return Folio(walk(folio.entries), folio.font, folio.context) to original
    }

    fun restore(answers: List<AnswerItem>, original: Map<String, String>): List<AnswerItem> =
        answers.mapNotNull { a -> original[a.index]?.let { AnswerItem(it, a.explanation, a.content) } }

    fun describe(alias: String, original: Map<String, String>): String =
        original[alias]?.let { "$alias（页面题号 $it）" } ?: alias
}

object AnswerCheck {
    enum class Kind { SINGLE, MULTIPLE, JUDGMENT, BLANKS, OTHER }

    fun kind(text: String): Kind = when {
        text.contains("多选") -> Kind.MULTIPLE
        text.contains("判断") -> Kind.JUDGMENT
        text.contains("单选") -> Kind.SINGLE
        text.contains("填空") || text.contains("分录") -> Kind.BLANKS
        else -> Kind.OTHER
    }

    private fun isAsciiAlnum(c: Char) = c.code < 128 && c.isLetterOrDigit()

    fun labels(options: List<String>): List<String> = options.mapIndexed { index, option ->
        val text = option.trim()
        val label = StringBuilder()
        for (c in text) {
            if (isAsciiAlnum(c) && label.length < 2) label.append(c) else break
        }
        val rest = text.getOrNull(label.length)
        val separated = rest == null || " .、．:：)）\t".contains(rest)
        if (label.isNotEmpty() && separated) label.toString().uppercase() else ('A' + minOf(index, 25)).toString()
    }

    fun problem(data: QuestionData, answer: AnswerItem?): String? {
        if (answer == null) return "没有返回答案"
        val content = answer.content.trim()
        if (content.isEmpty()) return "答案为空"
        val labels = labels(data.options)
        return when (kind(data.kind)) {
            Kind.SINGLE, Kind.JUDGMENT -> {
                val value = content.uppercase()
                if (labels.isEmpty()) {
                    if (value.length == 1 && value.all(::isAsciiAlnum)) null else "答案「$content」不是单个选项标识"
                } else if (labels.contains(value)) null
                else "答案「$content」不是本题的一个选项（可选 ${labels.joinToString("/")}）"
            }
            Kind.MULTIPLE -> {
                val separators = " ,，、;；/|\t\n"
                val picked = content.uppercase().filter { !separators.contains(it) }.map { it.toString() }
                if (picked.isEmpty() || !picked.all { s -> s.length == 1 && isAsciiAlnum(s[0]) }) {
                    "多选答案「$content」含有选项以外的内容"
                } else if (picked.toSet().size != picked.size) {
                    "多选答案「$content」有重复选项"
                } else if (labels.isNotEmpty() && picked.any { it !in labels }) {
                    "多选答案含本题没有的选项 ${picked.filter { it !in labels }.joinToString("")}（可选 ${labels.joinToString("")}）"
                } else null
            }
            Kind.BLANKS -> {
                val parts = content.split(";").map { it.trim() }
                val count = data.blankCount
                if (count != null && count > 0 && parts.size != count) "填空需要 $count 个答案，收到 ${parts.size} 个"
                else if (parts.any { it.isEmpty() }) "填空答案里有空项"
                else null
            }
            Kind.OTHER -> null
        }
    }

    data class Review(val answers: List<AnswerItem>, val failed: List<Pair<String, String>>)

    fun review(answers: List<AnswerItem>, questions: List<Question>): Review {
        val byId = LinkedHashMap<String, AnswerItem>()
        for (a in answers) {
            val id = a.index.trim()
            if (!byId.containsKey(id)) byId[id] = AnswerItem(id, a.explanation, a.content)
        }
        val ok = mutableListOf<AnswerItem>()
        val failed = mutableListOf<Pair<String, String>>()
        for (q in questions) {
            val answer = byId[q.data.id]
            val reason = problem(q.data, answer)
            if (reason != null) failed.add(q.data.id to reason) else if (answer != null) ok.add(answer)
        }
        return Review(ok, failed)
    }
}
