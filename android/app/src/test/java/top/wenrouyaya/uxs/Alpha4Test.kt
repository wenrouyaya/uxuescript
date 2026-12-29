package top.wenrouyaya.uxs

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.wenrouyaya.uxs.core.AiTrace
import top.wenrouyaya.uxs.core.AiTraceUpdate
import top.wenrouyaya.uxs.core.ConfigCodec
import top.wenrouyaya.uxs.core.FillProgress
import top.wenrouyaya.uxs.quiz.HttpRequest
import top.wenrouyaya.uxs.quiz.HttpResult
import top.wenrouyaya.uxs.quiz.HttpTransport
import top.wenrouyaya.uxs.quiz.RequestPool
import top.wenrouyaya.uxs.quiz.StreamingTransport
import top.wenrouyaya.uxs.quiz.UrlConnectionTransport

class Alpha4Test {
    @Test fun aiTraceStartsAndTracksBatches() {
        val start = AiTraceUpdate.start("章节测验", 10, 2, manual = false, pageGeneration = 3, now = 1000L)
        assertTrue(start.active)
        assertEquals("章节测验", start.scope)
        assertEquals(2, start.batchesTotal)
        assertEquals(3, start.pageGeneration)
        val thinking = AiTraceUpdate.reasoning(start, "第 1 批", "先看单调性")
        assertEquals("先看单调性", thinking.reasoning)
        assertEquals("第 1 批", thinking.source)
        val done = AiTraceUpdate.batchDone(thinking, 5, false)
        assertEquals(1, done.batchesDone)
        assertEquals(5, done.filled)
        assertEquals("填写答案", done.stage)
        val finished = AiTraceUpdate.finish(done, "完成", "10 条")
        assertFalse(finished.active)
        assertEquals("完成", finished.stage)
    }

    @Test fun aiReasoningIsBounded() {
        var text = ""
        repeat(3000) { text = AiTrace.appendReasoning(text, "0123456789") }
        assertEquals(AiTrace.REASONING_LIMIT, text.length)
        assertTrue(text.endsWith("0123456789"))
    }

    @Test fun generalAiFlagsDefaultOnAndRoundTrip() {
        val config = ConfigCodec.decode("""{}""")
        assertTrue(config.general.autoSolveStatus)
        assertTrue(config.general.autoSolveReasoning)
        assertTrue(config.general.detailedReasoning)
        val changed = config.copy(general = config.general.copy(autoSolveStatus = false, autoSolveReasoning = false, detailedReasoning = false))
        val back = ConfigCodec.decode(ConfigCodec.encode(changed))
        assertFalse(back.general.autoSolveStatus)
        assertFalse(back.general.autoSolveReasoning)
        assertFalse(back.general.detailedReasoning)
    }

    @Test fun autoFillProgressParsesPageScriptMessage() {
        val progress = FillProgress.parse("""[uxs:autoFill] {"type":"autoFill","label":"a","current":1,"total":5,"filled":3,"answered":3,"level":3,"title":"章节测验"}""", "a")
        assertNotNull(progress)
        assertEquals(3, progress!!.filled)
        assertEquals(5, progress.total)
    }

    private class FakeTransport : HttpTransport, StreamingTransport {
        val sent = mutableListOf<HttpRequest>()
        override suspend fun send(request: HttpRequest): HttpResult {
            sent += request
            return HttpResult(200, "{}".toByteArray(), emptyMap())
        }
        override suspend fun stream(request: HttpRequest, onLine: (String) -> Unit): HttpResult {
            sent += request
            onLine("data: one")
            onLine("data: two")
            onLine("")
            return HttpResult(200, ByteArray(0), emptyMap())
        }
    }

    @Test fun requestPoolForwardsStreamingLines() = runTest {
        val fake = FakeTransport()
        val pool = RequestPool(3, fake)
        val lines = mutableListOf<String>()
        val result = pool.sendStreaming({ HttpRequest("https://example.test/chat", "{}".toByteArray(), emptyMap()) }) { lines += it }
        assertEquals(200, result.status)
        assertEquals(listOf("data: one", "data: two", ""), lines)
        assertEquals(1, fake.sent.size)
    }

    @Test fun streamingTransportIsAvailableOnProductionTransport() {
        assertTrue(StreamingTransport::class.java.isInstance(UrlConnectionTransport))
        assertTrue(HttpTransport::class.java.isInstance(UrlConnectionTransport))
    }
}
