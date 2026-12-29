package top.wenrouyaya.uxs.quiz

import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import top.wenrouyaya.uxs.core.DeepSeekConfig
import top.wenrouyaya.uxs.core.GeneralConfig
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.logDebug
import top.wenrouyaya.uxs.core.logInfo
import top.wenrouyaya.uxs.core.logWarn
import top.wenrouyaya.uxs.core.objectValue
import top.wenrouyaya.uxs.core.pointer
import top.wenrouyaya.uxs.core.stringValue
import java.io.IOException

/** What one solve uses: the DeepSeek settings and the key (from EncryptedSharedPreferences). */
data class ProviderSnapshot(val config: DeepSeekConfig, val apiKey: String?)

/** Android 1.0 Alpha 4: live callbacks for the AI thinking panel (all optional). */
class SolveObserver(
    val stream: Boolean = true,
    val detailedReasoning: Boolean = true,
    val onStarted: (questions: Int, batches: Int) -> Unit = { _, _ -> },
    val onBatchFinished: (answered: Int, failed: Boolean) -> Unit = { _, _ -> },
    val onReasoning: (source: String, delta: String) -> Unit = { _, _ -> },
    val onContentStarted: (source: String) -> Unit = {},
    val onBatchAnswers: (source: String, answers: List<AnswerItem>) -> Unit = { _, _ -> },
)

/**
 * Port of ios/uXueScript/Quiz/Solver.swift, DeepSeek API only (OpenAI-compatible Chat Completions,
 * llm/protocol/chat.rs). Batching, self-check, one re-ask, answer cache and the 429 pool are kept.
 */
object Solver {
    private const val PROVIDER_NAME = DeepSeekConfig.NAME

    fun hint(status: Int, code: String?): String = when {
        status == 429 && (code == "insufficient_quota" || code == "quota_exceeded") -> "账户额度不足，请检查服务商的额度和账单。"
        status == 400 && code == "context_length_exceeded" -> "请求内容超过模型长度限制，请减少每批题数或更换模型。"
        status == 400 || status == 422 -> "服务商拒绝了请求，请查看服务端错误信息并检查请求内容与模型配置。"
        status == 401 -> "身份验证失败，请检查 API Key。"
        status == 402 -> "账户余额不足，请检查 DeepSeek 账户余额。"
        status == 403 -> "服务商拒绝访问，请检查账户权限、API Key 和模型权限。"
        status == 404 -> "未找到请求的接口或模型，请检查接口地址和模型名称。"
        status == 408 || status == 504 -> "服务处理超时，请稍后重试。"
        status == 413 -> "请求内容过大，请减少每批题数后重试。"
        status == 429 -> "请求受到限制，请稍后重试，并检查账户额度和请求频率。"
        status in 500..599 -> "模型服务暂时无法处理请求，请稍后重试。"
        else -> "模型服务返回错误，请检查服务商的错误信息和接口配置。"
    }

    private fun check(result: HttpResult, snapshot: ProviderSnapshot) {
        if (result.status in 200..299) return
        var body = result.text
        val code = try { Js.parse(body).pointer("/error/code").stringValue } catch (_: Exception) { null }
        var advice = hint(result.status, code)
        val sentKey = !snapshot.apiKey.isNullOrBlank()
        if (!sentKey && (result.status == 401 || result.status == 403)) advice = "未发送 API Key：请先在 AI 设置中填写并保存。"
        snapshot.apiKey?.takeIf { it.isNotEmpty() }?.let { body = body.replace(it, "[已隐藏 API Key]") }
        throw QuizError("$PROVIDER_NAME API 请求失败（HTTP ${result.status}）：$advice 服务端响应：$body")
    }

    /** Request body of protocol/chat.rs: model + messages, then extra_body keys, json_object hint. */
    fun chatBody(snapshot: ProviderSnapshot, model: String, prompt: Prompt): JsonObject {
        val body = LinkedHashMap<String, JsonElement>()
        body["model"] = JsonPrimitive(model)
        val userContent = prompt.parts.map { part ->
            when (part) {
                is PromptPart.Text -> Js.obj("type" to JsonPrimitive("text"), "text" to JsonPrimitive(part.text))
                is PromptPart.Image -> Js.obj("type" to JsonPrimitive("image_url"), "image_url" to Js.obj("url" to JsonPrimitive(part.image.dataUrl)))
            }
        }
        val extra = snapshot.config.extraBody.objectValue
        body["messages"] = JsonArray(listOf(
            Js.obj("role" to JsonPrimitive("system"), "content" to JsonPrimitive(prompt.system)),
            Js.obj("role" to JsonPrimitive("user"), "content" to JsonArray(userContent)),
        ))
        extra?.forEach { (k, v) -> body[k] = v }
        val jsonObjectMode = body["response_format"]?.get("type").stringValue == "json_object"
        if (jsonObjectMode) {
            val systemText = "${prompt.system}\n本次使用 JSON 对象模式：将输出数组放在 answers 字段中，只返回 {\"answers\": [...]} 对象。"
            val messages = body["messages"] as? JsonArray
            val first = messages?.firstOrNull() as? JsonObject
            if (messages != null && first != null) {
                val patched = LinkedHashMap(first)
                patched["content"] = JsonPrimitive(systemText)
                body["messages"] = JsonArray(listOf(JsonObject(patched)) + messages.drop(1))
            }
        }
        return JsonObject(body)
    }

    /** Reasoning fields seen in the wild: DeepSeek / GLM / Qwen / OpenRouter. */
    private fun reasoningText(delta: JsonObject, detailed: Boolean): String {
        val out = StringBuilder()
        for (key in listOf("reasoning_content", "reasoning", "thinking")) {
            val text = delta[key].stringValue
            if (!text.isNullOrEmpty()) out.append(text)
        }
        if (detailed) {
            val details = delta["reasoning_details"] as? JsonArray
            details?.forEach { item ->
                val obj = item as? JsonObject ?: return@forEach
                val text = obj["text"].stringValue ?: obj["summary"].stringValue
                if (!text.isNullOrEmpty()) out.append(text)
            }
        }
        return out.toString()
    }

    private fun chatHeaders(snapshot: ProviderSnapshot): HashMap<String, String> {
        val headers = HashMap<String, String>()
        val key = snapshot.apiKey
        if (!key.isNullOrBlank()) headers["Authorization"] = "Bearer $key"
        return headers
    }

    private fun chatUrl(snapshot: ProviderSnapshot): String {
        val url = snapshot.config.baseUrl.trim()
        if (!url.startsWith("https://") && !url.startsWith("http://")) throw QuizError("builder error: 无效的接口地址 $url")
        return url
    }

    private suspend fun solveChat(
        snapshot: ProviderSnapshot,
        model: String,
        prompt: Prompt,
        pool: RequestPool,
    ): List<AnswerItem> {
        val url = chatUrl(snapshot)
        val headers = chatHeaders(snapshot)
        val payload = Js.sorted(chatBody(snapshot, model, prompt)).toByteArray(Charsets.UTF_8)
        val result = pool.send { HttpRequest(url, payload, headers) }
        check(result, snapshot)
        val json = try { Js.parse(result.text) } catch (e: Exception) { throw QuizError("error decoding response body: ${e.message}") }
        val content = (json.pointer("/choices/0/message/content") ?: json.pointer("/message/content")).stringValue
            ?: throw QuizError("无法从 $PROVIDER_NAME 响应提取文本。原始响应: $json")
        return PromptBuilder.parseAnswerList(content)
    }

    /**
     * 1.0 Alpha 4: streaming Chat Completions (SSE). Reasoning deltas go to the AI thinking panel;
     * answer JSON is assembled from `delta.content` and parsed exactly like the normal response.
     */
    private suspend fun solveChatStreaming(
        snapshot: ProviderSnapshot,
        model: String,
        prompt: Prompt,
        pool: RequestPool,
        observer: SolveObserver,
        source: String,
    ): List<AnswerItem> {
        val url = chatUrl(snapshot)
        val headers = chatHeaders(snapshot)
        val body = LinkedHashMap(chatBody(snapshot, model, prompt))
        body["stream"] = JsonPrimitive(true)
        val payload = Js.sorted(JsonObject(body)).toByteArray(Charsets.UTF_8)
        val content = StringBuilder()
        var contentStarted = false
        val result = pool.sendStreaming({ HttpRequest(url, payload, headers) }) { line ->
            val trimmed = line.trim()
            if (!trimmed.startsWith("data:")) return@sendStreaming
            val data = trimmed.removePrefix("data:").trim()
            if (data.isEmpty() || data == "[DONE]") return@sendStreaming
            val json = try { Js.parse(data) } catch (_: Exception) { return@sendStreaming }
            val delta = json.pointer("/choices/0/delta") as? JsonObject ?: return@sendStreaming
            val reason = reasoningText(delta, observer.detailedReasoning)
            if (reason.isNotEmpty()) observer.onReasoning(source, reason)
            val piece = delta["content"].stringValue
            if (!piece.isNullOrEmpty()) {
                if (!contentStarted) {
                    contentStarted = true
                    observer.onContentStarted(source)
                }
                content.append(piece)
            }
        }
        check(result, snapshot)
        if (content.isEmpty()) throw IOException("流式响应没有返回答案内容")
        return PromptBuilder.parseAnswerList(content.toString())
    }

    private suspend fun requestAnswers(
        snapshot: ProviderSnapshot,
        model: String,
        batch: Batch,
        prompt: Prompt,
        pool: RequestPool,
        observer: SolveObserver? = null,
        source: String = "",
        streaming: Boolean = false,
    ): List<AnswerItem> {
        val maxRetries = 2
        var attempt = 0
        while (true) {
            try {
                if (streaming && observer != null) {
                    try {
                        return solveChatStreaming(snapshot, model, prompt, pool, observer, source)
                    } catch (e: AnswerError) {
                        throw e
                    } catch (e: Exception) {
                        logWarn("流式请求失败，改用普通请求重试：${describe(e)}")
                    }
                }
                return solveChat(snapshot, model, prompt, pool)
            } catch (e: AnswerError) {
                if (attempt >= maxRetries) throw e
                logWarn("题号 ${batch.firstId}–${batch.lastId} 的批次${e.message}，重试 ${attempt + 1}/$maxRetries")
                attempt += 1
            }
        }
    }

    class BatchAnswers(val answers: List<AnswerItem>, val imageSkipped: Int)

    private suspend fun solveBatch(
        snapshot: ProviderSnapshot,
        model: String,
        batch: Batch,
        pool: RequestPool,
        original: Map<String, String>,
        observer: SolveObserver? = null,
        source: String = "",
        streaming: Boolean = false,
    ): BatchAnswers {
        fun list(failed: List<Pair<String, String>>) = failed.joinToString("；") { "${QuestionAliases.describe(it.first, original)}：${it.second}" }
        val prepared = PromptBuilder.prepare(batch)
        if (prepared.skipped.isNotEmpty()) logWarn("以下题目的图片无法读取，已跳过不填（同批其他题照常作答）：${list(prepared.skipped)}")
        val prompt = prepared.prompt ?: return BatchAnswers(emptyList(), prepared.skipped.size)
        val work = prepared.batch
        val questions = work.questions.map { it.question }
        var review = AnswerCheck.review(requestAnswers(snapshot, model, work, prompt, pool, observer, source, streaming), questions)
        var imageSkipped = prepared.skipped.size
        if (review.failed.isNotEmpty()) {
            logWarn("答案自查未通过 ${review.failed.size} 题，重新询问一次：${list(review.failed)}")
            val failedIds = review.failed.map { it.first }.toSet()
            val retry = work.copy(questions = work.questions.filter { it.question.data.id in failedIds })
            try {
                val again = PromptBuilder.prepare(retry)
                if (again.skipped.isNotEmpty()) {
                    logWarn("重新询问时以下题目的图片无法读取，已跳过不填：${list(again.skipped)}")
                    imageSkipped += again.skipped.size
                }
                val retryPrompt = again.prompt
                review = if (retryPrompt != null) {
                    val checked = AnswerCheck.review(
                        requestAnswers(snapshot, model, again.batch, retryPrompt, pool, observer, source.ifEmpty { "复问" } + " · 复问", streaming),
                        again.batch.questions.map { it.question },
                    )
                    AnswerCheck.Review(review.answers + checked.answers, checked.failed + again.skipped)
                } else {
                    AnswerCheck.Review(review.answers, again.skipped)
                }
            } catch (e: Exception) {
                logWarn("重新询问失败：${describe(e)}")
            }
            if (review.failed.isNotEmpty()) logWarn("以下题目两次自查都未通过，已跳过不填：${list(review.failed)}")
        }
        if (review.answers.isEmpty()) throw QuizError("没有通过自查的答案：${list(review.failed)}")
        val order = questions.mapIndexed { i, q -> q.data.id to i }.toMap()
        return BatchAnswers(review.answers.sortedBy { order[it.index] ?: 0 }, imageSkipped)
    }

    fun describe(error: Throwable): String = when (error) {
        is QuizError -> error.message ?: "未知错误"
        is IOException -> "error sending request: ${error.message ?: error.javaClass.simpleName}"
        else -> error.message ?: error.javaClass.simpleName
    }

    suspend fun solveFolio(
        snapshot: ProviderSnapshot,
        folio: Folio,
        general: GeneralConfig,
        allowPartial: Boolean,
        observer: SolveObserver? = null,
        transport: HttpTransport = UrlConnectionTransport,
    ): List<AnswerItem> {
        val model = snapshot.config.model.trim()
        if (model.isEmpty()) throw QuizError("未为提供商 [$PROVIDER_NAME] 选择有效模型")
        val (aliased, original) = QuestionAliases.apply(folio)
        val batches = Batcher.prepare(aliased, general.batchSize)
        val questionCount = batches.sumOf { it.questions.size }
        logDebug("将使用 [$PROVIDER_NAME] 提供商模型 [$model] 进行推理 (题目总数: $questionCount, 分组大小: ${general.batchSize}, 最大并发: ${general.concurrency})")
        observer?.onStarted?.invoke(questionCount, batches.size)
        val pool = RequestPool(general.concurrency, transport)
        val streaming = observer?.stream == true
        val results: List<Result<BatchAnswers>> = coroutineScope {
            batches.mapIndexed { index, batch ->
                async {
                    val source = "第 ${index + 1} 批"
                    try {
                        val solved = solveBatch(snapshot, model, batch, pool, original, observer, source, streaming)
                        observer?.onBatchAnswers?.invoke(source, solved.answers)
                        Result.success(solved)
                    } catch (e: Exception) {
                        val first = original[batch.firstId] ?: batch.firstId
                        val last = original[batch.lastId] ?: batch.lastId
                        Result.failure(QuizError("题号 $first–$last 求解失败，未提交答案: ${describe(e)}"))
                    }
                }
            }.mapIndexed { index, deferred ->
                val result = deferred.await()
                observer?.onBatchFinished?.invoke(result.getOrNull()?.answers?.size ?: 0, result.isFailure)
                result
            }
        }
        val answers = mutableListOf<AnswerItem>()
        val failures = mutableListOf<String>()
        var imageSkipped = 0
        for (r in results) {
            r.fold({ answers += it.answers; imageSkipped += it.imageSkipped }, { failures += describe(it) })
        }
        if (answers.isEmpty() && failures.isEmpty() && imageSkipped > 0) throw QuizError("$imageSkipped 题的图片都无法读取，没有可作答的题目")
        if (imageSkipped > 0) logWarn("成功求解 ${answers.size} 题，$imageSkipped 题因图片无法读取已跳过（未填写）")
        if (failures.isNotEmpty()) {
            val message = "成功求解 ${answers.size} 题，失败 ${failures.size} 批。${failures.joinToString("；")}"
            if (!allowPartial || answers.isEmpty()) throw QuizError(message)
            logWarn(message)
        }
        return QuestionAliases.restore(answers, original)
    }

    /** quiz.rs `solve`: decrypt with the font table, local answer cache, then the model. */
    /**
     * [web]: non-null when this solve goes to the DeepSeek web page (Android 1.0 (4), 答题方式 =
     * DeepSeek 网页版 on a 章节测验 / 作业 page); [onWebFailure] shows the fallback hint.
     */
    suspend fun solve(
        snapshot: ProviderSnapshot,
        folio: Folio,
        general: GeneralConfig,
        allowPartial: Boolean,
        cache: AnswerCache = AnswerCache.shared,
        web: WebGenerator? = null,
        observer: SolveObserver? = null,
        onWebFailure: (top.wenrouyaya.uxs.core.DeepSeekFailure, Boolean) -> Unit = { _, _ -> },
    ): List<AnswerItem> {
        val decrypted = FontMapper.decrypt(folio)
        if (decrypted.entries.isEmpty()) throw QuizError("题目解析失败")
        var work = decrypted
        var cached: List<AnswerItem> = emptyList()
        var keys: Map<String, String> = emptyMap()
        if (cache.enabled) {
            val split = cache.split(decrypted)
            cached = split.hits
            keys = split.keys
            if (cached.isNotEmpty()) {
                logInfo("[答案缓存] 本机缓存命中 ${cached.size} 题，这些题不再询问模型")
                if (split.remainingQuestions == 0) return cached
                work = split.remaining
            }
        }
        val answers = if (web != null) {
            observer?.onStarted?.invoke(work.questionCount, 1)
            DeepSeekSolver.solveFolio(snapshot, work, general, allowPartial, web, onWebFailure).also {
                observer?.onBatchFinished?.invoke(it.size, false)
            }
        } else {
            solveFolio(snapshot, work, general, allowPartial, observer = observer)
        }
        if (cache.enabled) {
            val saved = cache.store(answers, keys)
            if (saved > 0) logDebug("[答案缓存] 已在本机保存 $saved 题的答案")
        }
        return cached + answers
    }

    /** quiz.rs `check_model`: a fixed short-answer probe (测试连接). */
    suspend fun checkModel(snapshot: ProviderSnapshot, general: GeneralConfig, transport: HttpTransport = UrlConnectionTransport) {
        val probe = Folio(listOf(Entry.Item(Question(QuestionData("1", "简答题", "天空为什么是蓝色的？请用一句话回答。", emptyList(), null), emptyList()))), null, FolioContext())
        solveFolio(snapshot, probe, general, false, transport = transport)
    }
}
