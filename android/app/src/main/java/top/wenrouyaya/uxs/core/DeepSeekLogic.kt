package top.wenrouyaya.uxs.core

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// Android 1.0 (4): the experimental 「DeepSeek 网页版」 answering, pure logic (JVM unit-tested).
// Port of ios/uXueScript/DeepSeek/DeepSeekLogic.swift (iOS 1.2 Beta (27), itself ported from
// Nuwanda218/uxuescript feat/nuwanda-web-solver, GPL-3.0). Android differences (user 2026-12-23):
// questions with a formula (`[公式: …]` text) go to the API like picture questions, and a failed
// web batch falls back to the API instead of only being skipped.

/** 答题方式. Default API; stored in config.json (`solverMode`). */
enum class SolverMode(val raw: String, val title: String) {
    API("api", "API（默认）"),
    DEEPSEEK_WEB("deepseekWeb", "DeepSeek 网页版（实验）");

    companion object {
        /** Unknown / missing values are API (the default). */
        fun decode(raw: String?): SolverMode = entries.firstOrNull { it.raw == raw } ?: API
    }
}

object DeepSeekRouting {
    /** Only 章节测验 (course page) and 作业 may use the web page; 考试 and everything else → API. */
    fun usesWeb(mode: SolverMode, page: PageType?): Boolean =
        mode == SolverMode.DEEPSEEK_WEB && (page == PageType.COURSE || page == PageType.WORK)

    /** Why a solve that could have used the web page did not (for the log); null = it does. */
    fun apiReason(mode: SolverMode, page: PageType?): String? {
        if (mode != SolverMode.DEEPSEEK_WEB) return null
        return when (page) {
            PageType.EXAM -> "考试始终使用 API，不使用 DeepSeek 网页版"
            PageType.COURSE, PageType.WORK -> null
            else -> "当前页面不是章节测验或作业，使用 API"
        }
    }

    /** `[公式: LaTeX]` written by injected/chaoxing/questions/extract.js for formula pictures. */
    const val FORMULA_MARKER = "[公式:"

    fun hasFormula(text: String?): Boolean = text != null && text.contains(FORMULA_MARKER)
}

/** prompt.rs `text`: the system rules, then every text part, separated by a blank line; CR / CRLF → LF. */
object DeepSeekPromptText {
    fun flatten(system: String, texts: List<String>): String {
        val text = StringBuilder(system)
        for (part in texts) text.append("\n\n").append(part)
        return text.toString().replace("\r\n", "\n").replace("\r", "\n")
    }
}

/** The web reply is rendered markdown (usually a ```json fence). Returns the JSON text to parse. */
object DeepSeekReply {
    fun jsonText(content: String): String {
        var text = content.trim()
        if (text.startsWith("```")) {
            val newline = text.indexOf('\n')
            text = if (newline >= 0) text.substring(newline + 1) else ""
            val close = text.lastIndexOf("```")
            if (close >= 0) text = text.substring(0, close)
            text = text.trim()
        }
        if (text.startsWith("[") || text.startsWith("{")) return text
        val start = text.indexOfFirst { it == '[' || it == '{' }
        if (start < 0) return text
        val closing = if (text[start] == '[') ']' else '}'
        val end = text.lastIndexOf(closing)
        if (end <= start) return text
        return text.substring(start, end + 1)
    }
}

/**
 * The document controller's methods, called like the desktop `bridge_script` (contract.rs): only in
 * the top chat.deepseek.com document, every exception turned into a plain JSON answer. The script's
 * value is a JSON string (evaluateJavascript hands it back JSON-quoted).
 */
object DeepSeekBridge {
    const val ORIGIN = "https://chat.deepseek.com"

    fun wrap(operation: String): String = """
        (() => {
          try {
            if (window.top !== window || window.location.origin !== '$ORIGIN') return JSON.stringify({kind: 'target_skipped'});
            const controller = globalThis.__UXS_DEEPSEEK_B1__;
            if (!controller) return JSON.stringify({kind: 'bootstrap_missing'});
            return JSON.stringify($operation);
          } catch (error) { return JSON.stringify({kind: 'bridge_failed'}); }
        })()
    """.trimIndent()

    val snapshot: String get() = wrap("{kind: 'snapshot', snapshot: controller.snapshot()}")

    fun call(method: String, payload: JsonElement): String {
        val json = Js.sorted(payload)
        return when (method) {
            "ack", "cancel" -> wrap("{kind: 'confirmed', confirmed: controller.$method($json)}")
            else -> wrap("controller.$method($json)")
        }
    }

    fun bind(token: String): String = wrap("{kind: 'bound', bound: controller.bindDocument(${Js.literal(token)})}")

    val startAuthentication: String get() = wrap("{kind: 'auth_started', id: controller.startAuthenticationCheck()}")

    fun readAuthentication(id: Int): String = wrap("{kind: 'auth', id: $id, authentication: controller.readAuthenticationCheck($id)}")

    /** The adapter as a document-start script, top chat.deepseek.com document only (desktop rule). */
    fun adapterScript(source: String): String =
        "if (window.top === window && window.location.origin === '$ORIGIN') {\n$source\n}"

    /** The bootstrap, evaluated after each page load. */
    fun bootstrapScript(source: String): String =
        "(() => { try { if (window.top === window && window.location.origin === '$ORIGIN') {\n$source\n} return 'ok'; } catch (e) { return 'failed'; } })()"
}

/** A JSON boolean (also 0 / 1). */
fun deepSeekFlag(json: JsonElement?): Boolean? {
    val p = json as? JsonPrimitive ?: return null
    if (p.isString) return null
    if (p.content == "true") return true
    if (p.content == "false") return false
    return when (json.longValue) {
        0L -> false
        1L -> true
        else -> null
    }
}

private fun parseObject(raw: String?): JsonElement? =
    if (raw == null) null else try { Js.parse(raw) as? JsonObject } catch (_: Exception) { null }

/** One request's identity (contract.rs `Identity`). */
data class DeepSeekIdentity(val documentToken: String, val bindingGeneration: Int, val requestId: String) {
    fun json(): JsonObject = Js.obj(
        "documentToken" to JsonPrimitive(documentToken),
        "bindingGeneration" to JsonPrimitive(bindingGeneration),
        "requestId" to JsonPrimitive(requestId),
    )

    fun envelope(text: String, timeoutMs: Int): JsonObject {
        val map = LinkedHashMap<String, JsonElement>(json())
        map["text"] = JsonPrimitive(text)
        map["options"] = Js.obj("timeoutMs" to JsonPrimitive(timeoutMs))
        return JsonObject(map)
    }

    companion object {
        fun from(json: JsonElement?): DeepSeekIdentity? {
            val token = json["documentToken"].stringValue ?: return null
            val generation = json["bindingGeneration"].intValue ?: return null
            val request = json["requestId"].stringValue ?: return null
            return DeepSeekIdentity(token, generation, request)
        }
    }
}

/** The parts of the bootstrap snapshot the host needs (schema 1). */
data class DeepSeekSnapshot(
    val generation: Int,
    val authenticationRevision: Int,
    val apiAvailable: Boolean,
    val phase: String,
    val pathBindable: Boolean,
    val sessionState: String,
    val errorCode: String?,
    val pageNotReadyTimedOut: Boolean,
) {
    val ready: Boolean get() = sessionState == "valid"

    companion object {
        fun parse(raw: String?): DeepSeekSnapshot? {
            val json = parseObject(raw) ?: return null
            if (json["kind"].stringValue != "snapshot") return null
            val s = json["snapshot"] ?: return null
            if (s["schemaVersion"].intValue != 1) return null
            val generation = s["generation"].intValue ?: return null
            val phase = s["phase"].stringValue ?: return null
            val state = s["sessionState"].stringValue ?: return null
            val snapshot = DeepSeekSnapshot(
                generation = generation,
                authenticationRevision = s["authenticationRevision"].intValue ?: 0,
                apiAvailable = deepSeekFlag(s["apiAvailable"]) ?: false,
                phase = phase,
                pathBindable = deepSeekFlag(s["pathBindable"]) ?: false,
                sessionState = state,
                errorCode = s["errorCode"].stringValue,
                pageNotReadyTimedOut = deepSeekFlag(s["pageNotReadyTimedOut"]) ?: false,
            )
            if (snapshot.ready && !(snapshot.apiAvailable && phase == "ready" && snapshot.pathBindable &&
                    s["initialization"].stringValue == "fulfilled" && deepSeekFlag(s["sessionPresent"]) == true)
            ) {
                return null
            }
            return snapshot
        }
    }
}

/** `start` answer (contract.rs `Ack`). */
sealed class DeepSeekStartAck {
    data class Accepted(val identity: DeepSeekIdentity) : DeepSeekStartAck()
    data class Rejected(val code: String) : DeepSeekStartAck()
    data object Invalid : DeepSeekStartAck()

    companion object {
        fun parse(raw: String?): DeepSeekStartAck {
            val json = parseObject(raw) ?: return Invalid
            return when (json["kind"].stringValue) {
                "accepted" -> DeepSeekIdentity.from(json)?.let { Accepted(it) } ?: Invalid
                "rejected" -> Rejected(json["code"].stringValue ?: "UNKNOWN")
                else -> Invalid
            }
        }
    }
}

/** `read` answer (contract.rs `Poll`), checked against the identity. */
sealed class DeepSeekPoll {
    data object Pending : DeepSeekPoll()
    data class Completed(val content: String) : DeepSeekPoll()
    data class TerminalFailure(val code: String, val status: String, val notSent: Boolean) : DeepSeekPoll()
    data class Interrupted(val code: String) : DeepSeekPoll()
    data class Rejected(val code: String) : DeepSeekPoll()
    data object Invalid : DeepSeekPoll()

    companion object {
        fun parse(raw: String?, expected: DeepSeekIdentity): DeepSeekPoll {
            val json = parseObject(raw) ?: return Invalid
            val kind = json["kind"].stringValue ?: return Invalid
            if (kind == "rejected") return Rejected(json["code"].stringValue ?: "UNKNOWN")
            val identity = DeepSeekIdentity.from(json)
            if (identity != expected) return Invalid
            return when (kind) {
                "pending" -> Pending
                "interrupted" -> Interrupted(json["code"].stringValue ?: "REQUEST_INTERRUPTED")
                "terminal" -> {
                    val result = json["result"] ?: return Invalid
                    if (result["requestId"].stringValue != expected.requestId) return Invalid
                    val status = result["status"].stringValue ?: return Invalid
                    if (status == "completed") {
                        val content = result["content"].stringValue ?: return Invalid
                        return Completed(content)
                    }
                    if (status !in setOf("failed", "uncertain", "rejected")) return Invalid
                    val code = result.pointer("/error/code").stringValue ?: "UPSTREAM_ERROR"
                    val notSent = result.pointer("/error/delivery").stringValue == "not_sent"
                    TerminalFailure(code, status, notSent)
                }
                else -> Invalid
            }
        }

        /** `ack` / `cancel` answer. */
        fun confirmed(raw: String?): Boolean {
            val json = parseObject(raw) ?: return false
            return json["kind"].stringValue == "confirmed" && deepSeekFlag(json["confirmed"]) == true
        }
    }
}

/** Login check answer (authentication.js `Authentication`). */
enum class DeepSeekAuth(val raw: String) {
    CHECKING("checking"), AUTHENTICATED("authenticated"), UNAUTHENTICATED("unauthenticated"), UNKNOWN("unknown");

    companion object {
        fun parse(raw: String?, id: Int): DeepSeekAuth? {
            val json = parseObject(raw) ?: return null
            if (json["kind"].stringValue != "auth" || json["id"].intValue != id) return null
            val status = json.pointer("/authentication/status").stringValue ?: return null
            return entries.firstOrNull { it.raw == status }
        }

        fun startedId(raw: String?): Int? {
            val json = parseObject(raw) ?: return null
            if (json["kind"].stringValue != "auth_started") return null
            return json["id"].intValue
        }
    }
}

/** Why one web request did not give an answer. */
sealed class DeepSeekFailure(val logText: String) {
    data object NotLoggedIn : DeepSeekFailure("未登录")
    data object NoConversation : DeepSeekFailure("没有打开对话")
    data class PageNotReady(val detail: String) : DeepSeekFailure("页面未就绪（$detail）")
    data object Busy : DeepSeekFailure("正忙")
    data object Timeout : DeepSeekFailure("超时")
    data object PageChanged : DeepSeekFailure("页面已变化")
    data object Quarantined : DeepSeekFailure("上次结果不确定，已暂停")
    data class Adapter(val code: String) : DeepSeekFailure("适配器失败 $code")
    data object BadAnswer : DeepSeekFailure("回答格式无法解析")
    data object Crashed : DeepSeekFailure("网页版出错")

    /** The batch may have reached DeepSeek without us seeing the result: pause the web version. */
    val quarantines: Boolean get() = this == Timeout || this == PageChanged

    /** Native hint (用户 / 本软件 wording). [apiUsed]: the batch was answered through the API instead. */
    fun hint(apiUsed: Boolean): String {
        val tail = if (apiUsed) "这批题已改用 API 作答。" else "这批题已跳过（AI 设置里没有可用的 API Key）。"
        val what = when (this) {
            NotLoggedIn -> "DeepSeek 网页版还没有登录，请在 AI 设置 › 答题方式 里打开 DeepSeek 页面登录一次。"
            NoConversation -> "DeepSeek 网页版还没有打开对话，请在 DeepSeek 页面里随便发一句话开一个对话。"
            is PageNotReady -> "DeepSeek 页面还没准备好（$detail），可以在 DeepSeek 页面里重新载入。"
            Busy -> "DeepSeek 网页版正在回答另一批题，等了太久仍未轮到。"
            Timeout -> "DeepSeek 网页版 90 秒内没有回答完。为免重复提问，本软件暂停使用网页版，请打开 DeepSeek 页面看一眼再点「重新载入」。"
            PageChanged -> "DeepSeek 页面在答题途中变了（切换了对话或页面刷新），网页版已暂停，请确认后点「重新载入」。"
            Quarantined -> "上一批题在 DeepSeek 网页版的结果不确定，为免重复提问已暂停网页版，请打开 DeepSeek 页面确认后点「重新载入」。"
            is Adapter -> "DeepSeek 网页版没能完成这批题（${describe(code)}），DeepSeek 改版或触发验证时可能出现这种情况。"
            BadAnswer -> "DeepSeek 网页版的回答不是本软件能读懂的答案格式。"
            Crashed -> "DeepSeek 网页版出现错误。"
        }
        return what + tail
    }

    companion object {
        fun describe(code: String): String = when (code) {
            "NOT_AUTHENTICATED" -> "未登录或没有打开对话"
            "COMPOSER_NOT_EMPTY" -> "输入框里还有文字"
            "PAGE_NOT_READY" -> "页面未加载完成"
            "BUSY" -> "页面正在生成回答"
            "SESSION_MISMATCH", "PAGE_NAVIGATED", "BINDING_CHANGED" -> "对话已切换"
            "SEND_FAILED", "SEND_UNCERTAIN" -> "发送失败"
            "RESPONSE_TIMEOUT" -> "回答超时"
            "RESPONSE_INTERRUPTED" -> "回答被中断"
            "CAPABILITY_UNAVAILABLE" -> "页面控件找不到了"
            "API_MISSING" -> "适配脚本没有加载"
            else -> code
        }

        fun notReady(snapshot: DeepSeekSnapshot?, auth: DeepSeekAuth?): DeepSeekFailure {
            if (auth == DeepSeekAuth.UNAUTHENTICATED) return NotLoggedIn
            if (snapshot == null) return PageNotReady("适配脚本没有响应")
            if (!snapshot.apiAvailable) return PageNotReady(describe("API_MISSING"))
            if (!snapshot.pathBindable) return if (auth == DeepSeekAuth.AUTHENTICATED) NoConversation else NotLoggedIn
            snapshot.errorCode?.let { return PageNotReady(describe(it)) }
            return PageNotReady("正在载入对话")
        }

        fun fromCode(code: String): DeepSeekFailure = when (code) {
            "NOT_AUTHENTICATED" -> NotLoggedIn
            "BUSY" -> Busy
            "QUARANTINED" -> Quarantined
            "RESPONSE_TIMEOUT", "HOST_TIMEOUT" -> Timeout
            "BINDING_CHANGED", "DOCUMENT_DESTROYED", "PAGE_NAVIGATED", "SESSION_MISMATCH", "DOCUMENT_MISMATCH", "BINDING_NOT_READY" -> PageChanged
            else -> Adapter(code)
        }
    }
}

/** What AI 设置 / the DeepSeek page header say about the login and conversation. */
object DeepSeekStatusText {
    fun line(auth: DeepSeekAuth?, snapshot: DeepSeekSnapshot?, loaded: Boolean, paused: Boolean): String {
        if (!loaded) return "正在打开 DeepSeek…"
        if (paused) return "已暂停：上一批题的结果不确定，确认页面后点「重新载入」"
        return when (auth) {
            DeepSeekAuth.UNAUTHENTICATED -> "还没有登录：请在下方页面用手机号或密码登录"
            DeepSeekAuth.AUTHENTICATED -> when {
                snapshot == null -> "已登录，正在准备对话…"
                snapshot.ready -> "已登录，对话已就绪，可以答题"
                !snapshot.pathBindable -> "已登录：请在下方随便发一句话开一个对话"
                snapshot.errorCode != null -> "已登录，但页面暂时不能答题：${DeepSeekFailure.describe(snapshot.errorCode)}"
                else -> "已登录，正在准备对话…"
            }
            DeepSeekAuth.UNKNOWN -> "暂时无法确认登录状态，可以点「重新载入」再试"
            DeepSeekAuth.CHECKING, null -> "正在检查登录状态…"
        }
    }

    private val chatId = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")

    /** `/a/chat/s/<uuid>`: the conversation the answers go to (remembered on the device). */
    fun isChatPath(path: String?): Boolean {
        val parts = (path ?: return false).split("/").filter { it.isNotEmpty() }
        return parts.size == 4 && parts[0] == "a" && parts[1] == "chat" && parts[2] == "s" && chatId.matches(parts[3])
    }
}

/** Texts of the DeepSeek web feature (settings footer, page note, 使用说明). */
object DeepSeekWebText {
    const val FOOTER = "网页版为实验性功能，默认关闭，风险由用户自行承担；只发文字题，带图片或公式的题和考试始终使用 API；出错时改用 API。"
    const val LOGIN_NOTE = "建议用手机号验证码或密码登录；「退出登录」会清除登录状态并切回 API。"
    const val TIMEOUT_MS = 90_000
    const val HOST_GRACE_MS = 5_000L
    const val QUEUE_WAIT_MS = 120_000L
}
