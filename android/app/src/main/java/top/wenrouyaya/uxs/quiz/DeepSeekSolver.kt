package top.wenrouyaya.uxs.quiz

import top.wenrouyaya.uxs.core.DeepSeekFailure
import top.wenrouyaya.uxs.core.DeepSeekPromptText
import top.wenrouyaya.uxs.core.DeepSeekReply
import top.wenrouyaya.uxs.core.DeepSeekRouting
import top.wenrouyaya.uxs.core.GeneralConfig
import top.wenrouyaya.uxs.core.logInfo
import top.wenrouyaya.uxs.core.logWarn

/** One web request: the reply text, or why not (exactly one result; never throws). */
sealed class WebReply {
    data class Answer(val content: String) : WebReply()
    data class Failed(val failure: DeepSeekFailure) : WebReply()
}

/** The DeepSeek web page as the solver sees it (DeepSeekWeb in the app, a fake in tests). */
fun interface WebGenerator {
    suspend fun generate(text: String): WebReply
}

/**
 * Android 1.0 (4): answering through the DeepSeek web page (experimental, default off). Port of
 * ios/uXueScript/DeepSeek/DeepSeekSolver.swift with the Android rules (user 2026-12-23):
 * - the caller only gets here on a 章节测验 / 作业 page (DeepSeekRouting.usesWeb); 考试 → API;
 * - plain-text questions only, batched and prompted exactly like the API path (Batcher, PromptBuilder,
 *   page_N aliases), one batch at a time;
 * - questions with a picture or a formula (`[公式: …]`) go to the API (skipped + logged without a key);
 * - replies go through the answer self-check (one re-ask of failing questions);
 * - a failed web batch is answered through the API instead (when a key is configured), and so are the
 *   remaining batches of this solve; [onFailure] shows the hint. The model text is never logged.
 */
object DeepSeekSolver {
    data class Split(val text: Folio?, val api: Folio?, val apiIds: List<String>)

    private fun needsApi(question: Question): Boolean =
        question.images.isNotEmpty() || DeepSeekRouting.hasFormula(question.data.stem) ||
            question.data.options.any { DeepSeekRouting.hasFormula(it) }

    private fun passageNeedsApi(passage: Passage?): Boolean =
        passage != null && (passage.images.isNotEmpty() || DeepSeekRouting.hasFormula(passage.text))

    /** Text-only questions vs questions with a picture / formula (also in any ancestor material). */
    fun split(folio: Folio): Split {
        val apiIds = mutableListOf<String>()
        fun walk(entries: List<Entry>, inherited: Boolean, wantApi: Boolean): List<Entry> {
            val out = mutableListOf<Entry>()
            for (entry in entries) {
                when (entry) {
                    is Entry.Item -> {
                        val api = inherited || needsApi(entry.question)
                        if (api == wantApi) {
                            out.add(entry)
                            if (wantApi) apiIds.add(entry.question.data.id)
                        }
                    }
                    is Entry.Section -> {
                        val api = inherited || passageNeedsApi(entry.passage)
                        val children = walk(entry.entries, api, wantApi)
                        if (children.isNotEmpty()) out.add(entry.copy(entries = children))
                    }
                }
            }
            return out
        }
        val text = walk(folio.entries, inherited = false, wantApi = false)
        val api = walk(folio.entries, inherited = false, wantApi = true)
        return Split(
            if (text.isEmpty()) null else Folio(text, folio.font, folio.context),
            if (api.isEmpty()) null else Folio(api, folio.font, folio.context),
            apiIds,
        )
    }

    /** An API the image / formula questions and failed batches can use: a model and a key. */
    fun apiConfigured(snapshot: ProviderSnapshot): Boolean =
        snapshot.config.model.isNotBlank() && !snapshot.apiKey.isNullOrBlank()

    /** The prompt of one batch as one text (no pictures). */
    fun promptText(batch: Batch): String {
        val system = PromptBuilder.instructions(batch)
        val prompt = PromptBuilder.assemble(batch, emptyList(), system)
        val parts = prompt.parts.mapNotNull { (it as? PromptPart.Text)?.text }
        return DeepSeekPromptText.flatten(prompt.system, parts)
    }

    private class Outcome(val answers: List<AnswerItem>, val failure: DeepSeekFailure?, val error: String?)

    private suspend fun ask(web: WebGenerator, batch: Batch): Pair<List<AnswerItem>?, DeepSeekFailure?> {
        val text = try {
            promptText(batch)
        } catch (e: Exception) {
            return null to DeepSeekFailure.Adapter(Solver.describe(e).take(60))
        }
        return when (val reply = try { web.generate(text) } catch (_: Exception) { WebReply.Failed(DeepSeekFailure.Crashed) }) {
            is WebReply.Answer -> try {
                PromptBuilder.parseAnswerList(DeepSeekReply.jsonText(reply.content)) to null
            } catch (_: Exception) {
                logWarn("DeepSeek 网页版回答无法解析（${reply.content.length} 字）")
                null to DeepSeekFailure.BadAnswer
            }
            is WebReply.Failed -> null to reply.failure
        }
    }

    private suspend fun solveBatch(web: WebGenerator, batch: Batch, original: Map<String, String>): Outcome {
        val questions = batch.questions.map { it.question }
        fun list(failed: List<Pair<String, String>>) = failed.joinToString("；") { "${QuestionAliases.describe(it.first, original)}：${it.second}" }
        val (first, failure) = ask(web, batch)
        if (first == null) return Outcome(emptyList(), failure, failure?.logText)
        var review = AnswerCheck.review(first, questions)
        var laterFailure: DeepSeekFailure? = null
        if (review.failed.isNotEmpty()) {
            logWarn("答案自查未通过 ${review.failed.size} 题，重新询问一次：${list(review.failed)}")
            val failedIds = review.failed.map { it.first }.toSet()
            val retry = batch.copy(questions = batch.questions.filter { it.question.data.id in failedIds })
            val (again, againFailure) = ask(web, retry)
            if (again != null) {
                val checked = AnswerCheck.review(again, retry.questions.map { it.question })
                review = AnswerCheck.Review(review.answers + checked.answers, checked.failed)
            } else {
                logWarn("重新询问失败：${againFailure?.logText}")
                laterFailure = againFailure
            }
            if (review.failed.isNotEmpty()) logWarn("以下题目两次自查都未通过，已跳过不填：${list(review.failed)}")
        }
        if (review.answers.isEmpty()) return Outcome(emptyList(), laterFailure, "没有通过自查的答案：${list(review.failed)}")
        val order = questions.mapIndexed { i, q -> q.data.id to i }.toMap()
        return Outcome(review.answers.sortedBy { order[it.index] ?: 0 }, laterFailure, null)
    }

    /**
     * [api] answers a folio through the DeepSeek API (Solver.solveFolio in the app); it is only called
     * when [apiConfigured]. Returns answers with the page's own question ids.
     */
    suspend fun solveFolio(
        snapshot: ProviderSnapshot,
        folio: Folio,
        general: GeneralConfig,
        allowPartial: Boolean,
        web: WebGenerator,
        onFailure: (DeepSeekFailure, Boolean) -> Unit = { _, _ -> },
        api: suspend (Folio) -> List<AnswerItem> = { Solver.solveFolio(snapshot, it, general, allowPartial = true) },
    ): List<AnswerItem> {
        val (aliased, original) = QuestionAliases.apply(folio)
        val parts = split(aliased)
        val webBatches = parts.text?.let { Batcher.prepare(it, general.batchSize) } ?: emptyList()
        val apiReady = apiConfigured(snapshot)
        logInfo(
            "DeepSeek 网页版答题：文字题 ${webBatches.sumOf { it.questions.size }} 道（${webBatches.size} 批，逐批发送），" +
                "含图片或公式的题 ${parts.apiIds.size} 道" + when {
                    parts.apiIds.isEmpty() -> ""
                    apiReady -> "改用 API"
                    else -> "（未配置 API Key，跳过）"
                },
        )
        val answers = mutableListOf<AnswerItem>()
        val failures = mutableListOf<String>()
        // Questions (aliased ids) that go to the API: failed / unsent web batches.
        val fallbackIds = LinkedHashSet<String>()
        var stopped: DeepSeekFailure? = null
        for (batch in webBatches) {
            val first = original[batch.firstId] ?: batch.firstId
            val last = original[batch.lastId] ?: batch.lastId
            if (stopped != null) {
                batch.questions.forEach { fallbackIds.add(it.question.data.id) }
                continue
            }
            val outcome = solveBatch(web, batch, original)
            answers += outcome.answers
            val failure = outcome.failure
            if (failure != null) {
                stopped = failure
                logWarn("DeepSeek 网页版：题号 $first–$last ${failure.logText}，这一批和后面的批次${if (apiReady) "改用 API" else "无法改用 API（未配置 API Key）"}")
                onFailure(failure, apiReady)
                val answered = outcome.answers.map { it.index }.toSet()
                batch.questions.filter { it.question.data.id !in answered }.forEach { fallbackIds.add(it.question.data.id) }
            } else if (outcome.error != null) {
                failures.add("题号 $first–$last 求解失败，未提交答案: ${outcome.error}")
            }
        }
        val apiFolio = mergeForApi(aliased, parts, fallbackIds)
        if (apiFolio != null) {
            val count = apiFolio.questionCount
            if (apiReady) {
                logInfo("$count 道题改用 API 作答（含图片或公式，或网页版未能作答）")
                try {
                    answers += api(apiFolio)
                } catch (e: Exception) {
                    failures.add("$count 道题用 API 求解失败: ${Solver.describe(e)}")
                }
            } else {
                val ids = collectIds(apiFolio.entries).joinToString("、") { original[it] ?: it }
                logWarn("以下题目网页版不能作答（含图片或公式，或网页版出错），且 AI 设置里没有 API Key，已跳过不填：$ids")
                failures.add("$count 道题已跳过")
            }
        }
        if (failures.isNotEmpty()) {
            val message = "成功求解 ${answers.size} 题，失败或跳过 ${failures.size} 处。${failures.joinToString("；")}"
            if (!allowPartial || answers.isEmpty()) throw QuizError(message)
            logWarn(message)
        }
        return QuestionAliases.restore(answers, original)
    }

    private fun collectIds(entries: List<Entry>): List<String> = entries.flatMap {
        when (it) {
            is Entry.Item -> listOf(it.question.data.id)
            is Entry.Section -> collectIds(it.entries)
        }
    }

    /** The aliased folio filtered to the API questions (picture / formula + fallback), structure kept. */
    private fun mergeForApi(aliased: Folio, parts: Split, fallback: Set<String>): Folio? {
        val wanted = parts.apiIds.toSet() + fallback
        if (wanted.isEmpty()) return null
        fun walk(entries: List<Entry>): List<Entry> = entries.mapNotNull { entry ->
            when (entry) {
                is Entry.Item -> entry.takeIf { it.question.data.id in wanted }
                is Entry.Section -> walk(entry.entries).takeIf { it.isNotEmpty() }?.let { entry.copy(entries = it) }
            }
        }
        val entries = walk(aliased.entries)
        return if (entries.isEmpty()) null else Folio(entries, aliased.font, aliased.context)
    }
}
