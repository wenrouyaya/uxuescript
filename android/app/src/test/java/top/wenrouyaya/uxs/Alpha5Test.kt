package top.wenrouyaya.uxs

import top.wenrouyaya.uxs.core.PageInjectionGate
import top.wenrouyaya.uxs.web.PromptRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class Alpha5Test {
    @Test
    fun pageInjectionGateAllowsOncePerDocumentGeneration() {
        val gate = PageInjectionGate()
        assertTrue(gate.shouldInject(1))
        assertFalse(gate.shouldInject(1))
        assertFalse(gate.shouldInject(1))
        assertTrue(gate.shouldInject(2))
        assertFalse(gate.shouldInject(2))
    }

    @Test
    fun pageInjectionGateResetsForNewDocumentWithoutGeneration() {
        val gate = PageInjectionGate()
        assertTrue(gate.shouldInject(1))
        gate.reset()
        assertTrue(gate.shouldInject(1))
    }

    @Test
    fun duplicateConfirmRequestsMergeIntoSamePrompt() {
        val answers = mutableListOf<Boolean>()
        val first = PromptRequest("课程开始", "课程开始", 0, "Yes", "No") { answers.add(it) }
        assertTrue(first.merge("课程开始", "课程开始") { answers.add(it) })
        assertFalse(first.merge("是否提交", "课程开始") { answers.add(it) })
        first.finish(true)
        assertEquals(listOf(true, true), answers)
        assertFalse(first.isOpen)
    }
}
