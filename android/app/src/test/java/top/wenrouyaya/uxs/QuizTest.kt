package top.wenrouyaya.uxs

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.BeforeClass
import org.junit.Test
import top.wenrouyaya.uxs.core.DeepSeekConfig
import top.wenrouyaya.uxs.core.GeneralConfig
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.Resources
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.stringValue
import top.wenrouyaya.uxs.quiz.AnswerCache
import top.wenrouyaya.uxs.quiz.AnswerCheck
import top.wenrouyaya.uxs.quiz.AnswerItem
import top.wenrouyaya.uxs.quiz.Batcher
import top.wenrouyaya.uxs.quiz.FolioDecoder
import top.wenrouyaya.uxs.quiz.HttpResult
import top.wenrouyaya.uxs.quiz.ImageDownloader
import top.wenrouyaya.uxs.quiz.ProviderSnapshot
import top.wenrouyaya.uxs.quiz.QuestionData
import top.wenrouyaya.uxs.quiz.QuizError
import top.wenrouyaya.uxs.quiz.Solver
import java.io.File

class QuizTest {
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

        private val payload = """
            {"entries":[
              {"type":"question","data":{"id":"1","kind":"单选题","stem":"1+1=?","options":["A 1","B 2","C 3"],"images":[]}},
              {"type":"section","data":{"title":"阅读","passage":{"text":"材料","images":[]},"entries":[
                 {"type":"question","data":{"id":"2","kind":"判断题","stem":"对吗","options":["A 对","B 错"]}},
                 {"type":"question","data":{"id":"3","kind":"填空题","stem":"__ 和 __","options":[],"blank_count":2}}
              ]}}
            ],"font":null,"context":{"course":"课","chapter":"1.1 绪论"}}
        """.trimIndent()
    }

    @Test
    fun decodesFolioAndBatches() {
        val folio = FolioDecoder.decodeFolio(Js.parse(payload))
        assertEquals(3, folio.questionCount)
        assertEquals("1.1 绪论", folio.context.chapter)
        val batches = Batcher.prepare(folio, 5)
        assertEquals(2, batches.size)
        assertEquals(1, batches[1].materials.size)
        assertEquals("p.2", batches[1].materials[0].id)
        assertEquals(listOf("p.2"), batches[1].questions[0].passages)
        try {
            FolioDecoder.decodeFolio(Js.parse("""{"entries":[{"type":"question","data":{"id":"1"}}]}"""))
            fail()
        } catch (e: QuizError) {
            assertTrue(e.message!!.contains("题目缺少"))
        }
    }

    @Test
    fun answerCheck() {
        val single = QuestionData("1", "单选题", "x", listOf("A 北京", "B 上海"), null)
        assertNull(AnswerCheck.problem(single, AnswerItem("1", "", "b")))
        assertTrue(AnswerCheck.problem(single, AnswerItem("1", "", "C"))!!.contains("不是本题的一个选项"))
        val multi = QuestionData("2", "多选题", "x", listOf("A", "B", "C"), null)
        assertNull(AnswerCheck.problem(multi, AnswerItem("2", "", "A,C")))
        assertTrue(AnswerCheck.problem(multi, AnswerItem("2", "", "AA"))!!.contains("重复"))
        val blank = QuestionData("3", "填空题", "x", emptyList(), 2)
        assertNull(AnswerCheck.problem(blank, AnswerItem("3", "", "a; b")))
        assertTrue(AnswerCheck.problem(blank, AnswerItem("3", "", "a"))!!.contains("需要 2 个"))
        assertEquals(listOf("A", "B", "C"), AnswerCheck.labels(listOf("北京", "上海", "广州")))
    }

    @Test
    fun answerCacheKeysIgnoreWhitespaceAndSkipImages() {
        val folio = FolioDecoder.decodeFolio(Js.parse(payload))
        val store = HashMap<String, String>()
        val first = AnswerCache.split(folio) { store[it] }
        assertEquals(3, first.remainingQuestions)
        first.keys.forEach { (id, key) -> store[key] = "ans$id" }
        val second = AnswerCache.split(folio) { store[it] }
        assertEquals(0, second.remainingQuestions)
        assertEquals(3, second.hits.size)
    }

    @Test
    fun sniffsImages() {
        assertEquals("image/png", ImageDownloader.sniff(byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0)))
        assertEquals("image/jpeg", ImageDownloader.sniff(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte())))
        assertNull(ImageDownloader.sniff(byteArrayOf(1, 2, 3)))
        assertEquals(listOf("application/octet-stream", "image/jpeg"), ImageDownloader.declared("application/octet-stream, image/jpg;charset=UTF-8"))
    }

    @Test
    fun solverSendsChatCompletionAndMapsAliasesBack() = runBlocking {
        val folio = FolioDecoder.decodeFolio(Js.parse(payload))
        val bodies = mutableListOf<String>()
        val snapshot = ProviderSnapshot(DeepSeekConfig(extraBody = Js.parse("""{"response_format":{"type":"json_object"}}""")), "sk-test-1234567890")
        val answers = Solver.solveFolio(snapshot, folio, GeneralConfig(concurrency = 1, batchSize = 5), allowPartial = false) { request ->
            val body = String(request.body)
            bodies.add(body)
            assertEquals("Bearer sk-test-1234567890", request.headers["Authorization"])
            val reply = if (body.contains("page_1")) """{"answers":[{"index":"page_1","explanation":"e","content":"B"}]}"""
            else """{"answers":[{"index":"page_2","explanation":"e","content":"A"},{"index":"page_3","explanation":"e","content":"x;y"}]}"""
            val content = Js.literal(reply)
            HttpResult(200, """{"choices":[{"message":{"content":$content}}]}""".toByteArray(), emptyMap())
        }
        assertEquals(listOf("1", "2", "3"), answers.map { it.index }.sorted())
        assertEquals("B", answers.first { it.index == "1" }.content)
        assertTrue(bodies.all { Js.parse(it)["model"].stringValue == "deepseek-flash" })
        assertTrue(bodies[0].contains("JSON 对象模式"))
    }

    @Test
    fun solverReportsHttpErrorsWithoutKey() = runBlocking {
        val folio = FolioDecoder.decodeFolio(Js.parse(payload))
        val snapshot = ProviderSnapshot(DeepSeekConfig(), "sk-secret-abcdefghij")
        try {
            Solver.solveFolio(snapshot, folio, GeneralConfig(), allowPartial = false) {
                HttpResult(401, """{"error":{"message":"bad key sk-secret-abcdefghij"}}""".toByteArray(), emptyMap())
            }
            fail()
        } catch (e: QuizError) {
            assertTrue(e.message!!.contains("HTTP 401"))
            assertTrue(!e.message!!.contains("sk-secret-abcdefghij"))
        }
    }
}
