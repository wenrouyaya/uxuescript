package top.wenrouyaya.uxs

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.BeforeClass
import org.junit.Test
import top.wenrouyaya.uxs.core.DeepSeekAuth
import top.wenrouyaya.uxs.core.DeepSeekBridge
import top.wenrouyaya.uxs.core.DeepSeekConfig
import top.wenrouyaya.uxs.core.DeepSeekFailure
import top.wenrouyaya.uxs.core.DeepSeekIdentity
import top.wenrouyaya.uxs.core.DeepSeekPoll
import top.wenrouyaya.uxs.core.DeepSeekPromptText
import top.wenrouyaya.uxs.core.DeepSeekReply
import top.wenrouyaya.uxs.core.DeepSeekRouting
import top.wenrouyaya.uxs.core.DeepSeekSnapshot
import top.wenrouyaya.uxs.core.DeepSeekStartAck
import top.wenrouyaya.uxs.core.DeepSeekStatusText
import top.wenrouyaya.uxs.core.GeneralConfig
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.PageType
import top.wenrouyaya.uxs.core.Resources
import top.wenrouyaya.uxs.core.SolverMode
import top.wenrouyaya.uxs.core.UrlClassifier
import top.wenrouyaya.uxs.quiz.AnswerCache
import top.wenrouyaya.uxs.quiz.AnswerItem
import top.wenrouyaya.uxs.quiz.DeepSeekSolver
import top.wenrouyaya.uxs.quiz.Entry
import top.wenrouyaya.uxs.quiz.Folio
import top.wenrouyaya.uxs.quiz.FolioDecoder
import top.wenrouyaya.uxs.quiz.ProviderSnapshot
import top.wenrouyaya.uxs.quiz.QuizError
import top.wenrouyaya.uxs.quiz.Solver
import top.wenrouyaya.uxs.quiz.WebGenerator
import top.wenrouyaya.uxs.quiz.WebReply
import java.io.File

/** Android 1.0 (4): DeepSeek 网页版 routing, protocol parsing and the web solver with API fallback. */
class DeepSeekTest {
    companion object {
        @BeforeClass
        @JvmStatic
        fun setUp() {
            val roots = listOf(File("src/main/assets/bundled"), File("android/app/src/main/assets/bundled"))
            val prompts = listOf(File("../../src-tauri/src/core/quiz/llm/prompts"), File("src-tauri/src/core/quiz/llm/prompts"))
            Resources.reader = { rel ->
                roots.map { File(it, rel) }.firstOrNull { it.exists() }?.readText()
                    ?: if (rel.startsWith("Prompts/")) prompts.map { File(it, rel.removePrefix("Prompts/")) }.firstOrNull { it.exists() }?.readText() else null
            }
        }

        private fun question(id: String, stem: String, images: String = "[]") =
            """{"type":"question","data":{"id":"$id","kind":"判断题","stem":"$stem","options":["A 对","B 错"],"images":$images}}"""

        private fun folio(vararg entries: String): Folio =
            FolioDecoder.decodeFolio(Js.parse("""{"entries":[${entries.joinToString(",")}],"font":null,"context":{"course":"课"}}"""))

        private val keyed = ProviderSnapshot(DeepSeekConfig(), "sk-test-1234567890")
        private val keyless = ProviderSnapshot(DeepSeekConfig(), null)
        private val aliasPattern = Regex("\"id\":\"(page_\\d+)\"")

        /** Answers every page_N id of the prompt with A (fenced like the web page renders it). */
        private fun answerAll(text: String): String {
            val ids = aliasPattern.findAll(text).map { it.groupValues[1] }.toList()
            val list = ids.joinToString(",") { """{"index":"$it","explanation":"e","content":"A"}""" }
            return "```json\n[$list]\n```"
        }

        private fun ids(folio: Folio): List<String> = folio.entries.flatMap {
            when (it) {
                is Entry.Item -> listOf(it.question.data.id)
                is Entry.Section -> ids(Folio(it.entries, null, folio.context))
            }
        }
    }

    @Test
    fun routingUsesWebOnlyForQuizAndWorkWhenOn() {
        assertTrue(DeepSeekRouting.usesWeb(SolverMode.DEEPSEEK_WEB, PageType.COURSE))
        assertTrue(DeepSeekRouting.usesWeb(SolverMode.DEEPSEEK_WEB, PageType.WORK))
        assertFalse(DeepSeekRouting.usesWeb(SolverMode.DEEPSEEK_WEB, PageType.EXAM))
        assertFalse(DeepSeekRouting.usesWeb(SolverMode.DEEPSEEK_WEB, PageType.OTHER))
        assertFalse(DeepSeekRouting.usesWeb(SolverMode.DEEPSEEK_WEB, null))
        for (page in PageType.entries) assertFalse(DeepSeekRouting.usesWeb(SolverMode.API, page))
        // Real 学习通 addresses.
        val exam = UrlClassifier.classify("https://mooc1.chaoxing.com/exam-ans/exam/test/reVersionTestStartNew?courseId=1")
        assertEquals(PageType.EXAM, exam)
        assertFalse(DeepSeekRouting.usesWeb(SolverMode.DEEPSEEK_WEB, exam))
        assertTrue(DeepSeekRouting.apiReason(SolverMode.DEEPSEEK_WEB, exam)!!.contains("考试"))
        val work = UrlClassifier.classify("https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork?courseId=1")
        assertTrue(DeepSeekRouting.usesWeb(SolverMode.DEEPSEEK_WEB, work))
        assertNull(DeepSeekRouting.apiReason(SolverMode.API, exam))
        // Default and unknown stored values are API.
        assertEquals(SolverMode.API, SolverMode.decode(null))
        assertEquals(SolverMode.API, SolverMode.decode("weird"))
        assertEquals(SolverMode.DEEPSEEK_WEB, SolverMode.decode("deepseekWeb"))
    }

    @Test
    fun splitSendsPicturesAndFormulasToApi() {
        val f = folio(
            question("1", "纯文字"),
            question("2", "看图", """[{"marker":"图片1","url":"https://p.ananas.chaoxing.com/x.png"}]"""),
            question("3", "求 [公式: x^2] 的导数"),
            """{"type":"section","data":{"title":"材料","passage":{"text":"[公式: a+b]","images":[]},"entries":[${question("4", "材料题")}]}}""",
            """{"type":"section","data":{"title":"材料2","passage":{"text":"文字材料","images":[]},"entries":[${question("5", "文字材料题")}]}}""",
        )
        val split = DeepSeekSolver.split(f)
        assertEquals(listOf("1", "5"), ids(split.text!!))
        assertEquals(listOf("2", "3", "4"), split.apiIds)
        assertEquals(listOf("2", "3", "4"), ids(split.api!!))
        val textOnly = DeepSeekSolver.split(folio(question("1", "a")))
        assertNull(textOnly.api)
    }

    @Test
    fun promptReplyAndBridge() {
        assertEquals("sys\n\na\n\nb\nc", DeepSeekPromptText.flatten("sys", listOf("a", "b\r\nc")))
        assertEquals("[1]", DeepSeekReply.jsonText("```json\n[1]\n```"))
        assertEquals("{\"a\":1}", DeepSeekReply.jsonText("好的，答案如下：{\"a\":1} 希望有帮助"))
        assertEquals("[{}]", DeepSeekReply.jsonText("  [{}]  "))
        assertTrue(DeepSeekBridge.snapshot.contains("https://chat.deepseek.com"))
        assertTrue(DeepSeekBridge.bind("t\"x").contains("bindDocument(\"t\\\"x\")"))
        val identity = DeepSeekIdentity("doc", 2, "req")
        val start = DeepSeekBridge.call("start", identity.envelope("题目", 90_000))
        assertTrue(start.contains("controller.start({"))
        assertTrue(start.contains("\"timeoutMs\":90000"))
        assertTrue(DeepSeekBridge.call("ack", identity.json()).contains("kind: 'confirmed'"))
        assertTrue(DeepSeekBridge.adapterScript("X").startsWith("if (window.top === window"))
    }

    @Test
    fun parsesSnapshotStartPollAndAuth() {
        val ready = """{"kind":"snapshot","snapshot":{"schemaVersion":1,"generation":3,"authenticationRevision":1,"apiAvailable":true,"phase":"ready","pathBindable":true,"sessionState":"valid","initialization":"fulfilled","sessionPresent":true}}"""
        val snap = DeepSeekSnapshot.parse(ready)!!
        assertTrue(snap.ready)
        assertEquals(3, snap.generation)
        // "valid" without the consistent fields is refused.
        assertNull(DeepSeekSnapshot.parse(ready.replace("\"sessionPresent\":true", "\"sessionPresent\":false")))
        assertNull(DeepSeekSnapshot.parse("""{"kind":"bootstrap_missing"}"""))
        assertNull(DeepSeekSnapshot.parse("not json"))
        assertNull(DeepSeekSnapshot.parse(null))

        val id = DeepSeekIdentity("doc", 3, "r1")
        val accepted = DeepSeekStartAck.parse("""{"kind":"accepted","documentToken":"doc","bindingGeneration":3,"requestId":"r1"}""")
        assertEquals(DeepSeekStartAck.Accepted(id), accepted)
        assertEquals(DeepSeekStartAck.Rejected("BUSY"), DeepSeekStartAck.parse("""{"kind":"rejected","code":"BUSY"}"""))
        assertEquals(DeepSeekStartAck.Invalid, DeepSeekStartAck.parse("{}"))

        val base = """"documentToken":"doc","bindingGeneration":3,"requestId":"r1""""
        assertEquals(DeepSeekPoll.Pending, DeepSeekPoll.parse("""{"kind":"pending",$base}""", id))
        assertEquals(DeepSeekPoll.Completed("[]"), DeepSeekPoll.parse("""{"kind":"terminal",$base,"result":{"requestId":"r1","status":"completed","content":"[]"}}""", id))
        assertEquals(
            DeepSeekPoll.TerminalFailure("RESPONSE_TIMEOUT", "uncertain", false),
            DeepSeekPoll.parse("""{"kind":"terminal",$base,"result":{"requestId":"r1","status":"uncertain","error":{"code":"RESPONSE_TIMEOUT"}}}""", id),
        )
        // Another request's answer is never taken.
        assertEquals(DeepSeekPoll.Invalid, DeepSeekPoll.parse("""{"kind":"pending","documentToken":"doc","bindingGeneration":3,"requestId":"r2"}""", id))
        assertTrue(DeepSeekPoll.confirmed("""{"kind":"confirmed","confirmed":true}"""))
        assertFalse(DeepSeekPoll.confirmed("""{"kind":"confirmed","confirmed":false}"""))

        assertEquals(7, DeepSeekAuth.startedId("""{"kind":"auth_started","id":7}"""))
        assertEquals(DeepSeekAuth.AUTHENTICATED, DeepSeekAuth.parse("""{"kind":"auth","id":7,"authentication":{"status":"authenticated"}}""", 7))
        assertNull(DeepSeekAuth.parse("""{"kind":"auth","id":8,"authentication":{"status":"authenticated"}}""", 7))
    }

    @Test
    fun failuresAndStatusText() {
        assertEquals(DeepSeekFailure.Timeout, DeepSeekFailure.fromCode("RESPONSE_TIMEOUT"))
        assertEquals(DeepSeekFailure.PageChanged, DeepSeekFailure.fromCode("PAGE_NAVIGATED"))
        assertEquals(DeepSeekFailure.NotLoggedIn, DeepSeekFailure.fromCode("NOT_AUTHENTICATED"))
        assertEquals(DeepSeekFailure.Adapter("X"), DeepSeekFailure.fromCode("X"))
        assertTrue(DeepSeekFailure.Timeout.quarantines)
        assertFalse(DeepSeekFailure.Busy.quarantines)
        assertTrue(DeepSeekFailure.Timeout.hint(true).contains("改用 API"))
        assertTrue(DeepSeekFailure.Timeout.hint(false).contains("已跳过"))
        for (f in listOf(DeepSeekFailure.NotLoggedIn, DeepSeekFailure.BadAnswer, DeepSeekFailure.Crashed, DeepSeekFailure.Quarantined)) {
            assertFalse(f.hint(true).contains("你"))
        }
        assertEquals(DeepSeekFailure.NotLoggedIn, DeepSeekFailure.notReady(null, DeepSeekAuth.UNAUTHENTICATED))
        assertTrue(DeepSeekStatusText.line(null, null, loaded = false, paused = false).contains("正在打开"))
        assertTrue(DeepSeekStatusText.line(DeepSeekAuth.AUTHENTICATED, null, loaded = true, paused = true).startsWith("已暂停"))
        assertTrue(DeepSeekStatusText.isChatPath("/a/chat/s/0123abcd-0000-4000-8000-0123456789ab"))
        assertFalse(DeepSeekStatusText.isChatPath("/a/chat/s/abc"))
        assertFalse(DeepSeekStatusText.isChatPath(null))
    }

    @Test
    fun textQuestionsGoToTheWebPage() = runBlocking {
        val f = folio(question("11", "一"), question("12", "二"))
        val sent = mutableListOf<String>()
        var apiCalls = 0
        val answers = DeepSeekSolver.solveFolio(keyed, f, GeneralConfig(batchSize = 5), false, web = { text ->
            sent.add(text)
            WebReply.Answer(answerAll(text))
        }, api = {
            apiCalls++
            emptyList()
        })
        assertEquals(1, sent.size)
        assertEquals(0, apiCalls)
        assertEquals(listOf("11", "12"), answers.map { it.index })
        assertTrue(sent[0].contains("page_1") && !sent[0].contains("\"11\""))
    }

    @Test
    fun pictureAndFormulaQuestionsGoToTheApi() = runBlocking {
        val f = folio(
            question("1", "文字"),
            question("2", "看图", """[{"marker":"图片1","url":"https://p.ananas.chaoxing.com/x.png"}]"""),
            question("3", "[公式: \\\\frac{1}{2}] 对吗"),
        )
        val webTexts = mutableListOf<String>()
        val apiIds = mutableListOf<String>()
        val answers = DeepSeekSolver.solveFolio(keyed, f, GeneralConfig(batchSize = 5), false, web = { text ->
            webTexts.add(text)
            WebReply.Answer(answerAll(text))
        }, api = { apiFolio ->
            val list = ids(apiFolio)
            apiIds.addAll(list)
            list.map { AnswerItem(it, "api", "B") }
        })
        assertEquals(1, webTexts.size)
        // (The shared system prompt explains 「[公式: …]」 markers itself; no formula question is sent.)
        assertFalse(webTexts[0].contains("frac"))
        assertFalse(webTexts[0].contains("看图"))
        assertEquals(listOf("page_2", "page_3"), apiIds)
        assertEquals(setOf("1", "2", "3"), answers.map { it.index }.toSet())
        assertEquals("B", answers.first { it.index == "3" }.content)
    }

    @Test
    fun timeoutFallsBackToTheApiForThisAndLaterBatches() = runBlocking {
        val f = folio(question("1", "一"), question("2", "二"), question("3", "三"))
        var webCalls = 0
        val failures = mutableListOf<Pair<DeepSeekFailure, Boolean>>()
        val apiIds = mutableListOf<String>()
        val answers = DeepSeekSolver.solveFolio(keyed, f, GeneralConfig(batchSize = 1), false, web = { text ->
            webCalls++
            if (webCalls == 1) WebReply.Answer(answerAll(text)) else WebReply.Failed(DeepSeekFailure.Timeout)
        }, onFailure = { failure, api -> failures.add(failure to api) }, api = { apiFolio ->
            val list = ids(apiFolio)
            apiIds.addAll(list)
            list.map { AnswerItem(it, "api", "A") }
        })
        // Batch 1 answered on the web, batch 2 timed out → batches 2 and 3 through the API (not sent to the web).
        assertEquals(2, webCalls)
        assertEquals(listOf(DeepSeekFailure.Timeout to true), failures)
        assertEquals(listOf("page_2", "page_3"), apiIds)
        assertEquals(listOf("1", "2", "3"), answers.map { it.index }.sorted())
    }

    @Test
    fun crashingWebPageFallsBackToo() = runBlocking {
        val f = folio(question("1", "一"))
        val answers = DeepSeekSolver.solveFolio(keyed, f, GeneralConfig(), false, web = { throw IllegalStateException("boom") }, api = { apiFolio ->
            ids(apiFolio).map { AnswerItem(it, "api", "A") }
        })
        assertEquals(listOf("1"), answers.map { it.index })
        // An unreadable reply is a failure as well.
        val bad = DeepSeekSolver.solveFolio(keyed, f, GeneralConfig(), false, web = { WebReply.Answer("我不知道") }, api = { apiFolio ->
            ids(apiFolio).map { AnswerItem(it, "api", "A") }
        })
        assertEquals("api", bad.single().explanation)
    }

    @Test
    fun withoutApiKeyAFailedBatchIsSkipped() = runBlocking {
        val f = folio(question("1", "一"))
        var apiCalls = 0
        val failures = mutableListOf<Boolean>()
        try {
            DeepSeekSolver.solveFolio(keyless, f, GeneralConfig(), false, web = { WebReply.Failed(DeepSeekFailure.NotLoggedIn) },
                onFailure = { _, api -> failures.add(api) }, api = {
                    apiCalls++
                    emptyList()
                })
            fail()
        } catch (e: QuizError) {
            assertTrue(e.message!!.contains("跳过"))
        }
        assertEquals(0, apiCalls)
        assertEquals(listOf(false), failures)
    }

    @Test
    fun solverRoutesThroughTheWebOnlyWhenGiven() = runBlocking {
        val f = folio(question("1", "一"))
        val cache = AnswerCache(null).also { it.enabled = false }
        var webCalls = 0
        val web = WebGenerator { text ->
            webCalls++
            WebReply.Answer(answerAll(text))
        }
        val answers = Solver.solve(keyed, f, GeneralConfig(), false, cache = cache, web = web)
        assertEquals(1, webCalls)
        assertNotNull(answers.singleOrNull { it.index == "1" })
    }
}
