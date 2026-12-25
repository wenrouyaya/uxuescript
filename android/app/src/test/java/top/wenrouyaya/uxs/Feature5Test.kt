package top.wenrouyaya.uxs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import top.wenrouyaya.uxs.core.AppConfig
import top.wenrouyaya.uxs.core.AppInfo
import top.wenrouyaya.uxs.core.ConfigCodec
import top.wenrouyaya.uxs.core.PageFlags

class Feature5Test {
    @Test
    fun versionAndNewDefaults() {
        assertEquals("1.0 Alpha 3", AppInfo.VERSION_NAME)
        assertEquals("2.6.1", AppInfo.CORE_VERSION)
        val o = AppConfig().options
        assertTrue(o.reviewBeforeSubmit)
        assertFalse(o.autoSubmitExam)
        assertTrue(o.promptOnDetectedQuestions)
        assertFalse(o.answerOtherTasks)
        val back = ConfigCodec.decode(ConfigCodec.encode(AppConfig().copy(options = o.copy(autoSubmitExam = true, answerOtherTasks = true, promptOnDetectedQuestions = false))))
        assertTrue(back.options.reviewBeforeSubmit)
        assertTrue(back.options.autoSubmitExam)
        assertFalse(back.options.promptOnDetectedQuestions)
        assertTrue(back.options.answerOtherTasks)
    }

    @Test
    fun revision2ConfigTurnsOnReviewOnceAndKeepsOtherChoices() {
        // Android 1.0 (4): user had turned 提交前复核 off and 作业自动提交 off; revision 2.
        val saved = """{"version":"2.6.0","defaultsRevision":2,"options":{"autoSubmitWork":false,"reviewBeforeSubmit":false,"autoDiscuss":true}}"""
        val loaded = ConfigCodec.decode(saved)
        assertTrue(loaded.options.reviewBeforeSubmit) // moved to ON once
        assertFalse(loaded.options.autoSubmitWork) // old 1.0 (2) choice stays OFF
        assertTrue(loaded.options.autoDiscuss)
        assertFalse(loaded.options.autoSubmitExam)
        assertTrue(loaded.options.promptOnDetectedQuestions)
        assertFalse(loaded.options.answerOtherTasks)
        // User turns it off again in 1.0 (5): kept on the next load.
        val off = loaded.copy(options = loaded.options.copy(reviewBeforeSubmit = false))
        val back = ConfigCodec.decode(ConfigCodec.encode(off))
        assertFalse(back.options.reviewBeforeSubmit)
        assertFalse(back.options.autoSubmitWork)
        assertTrue(back.options.promptOnDetectedQuestions)
    }

    @Test
    fun revision1StillGetsOnlyTheBuild2DefaultsAndBuild5Review() {
        val b1 = """{"version":"2.6.0","options":{"autoSubmitWork":false,"reviewBeforeSubmit":false,"autoDiscuss":true},"general":{"autoConfirm":false}}"""
        val loaded = ConfigCodec.decode(b1)
        assertTrue(loaded.options.autoSubmitWork)
        assertTrue(loaded.options.reviewBeforeSubmit)
        assertTrue(loaded.general.autoConfirm)
        assertFalse(loaded.options.autoSubmitExam)
        assertFalse(loaded.options.answerOtherTasks)
        assertTrue(loaded.options.autoDiscuss)
    }

    @Test
    fun pageFlagsScriptCarriesTheThreeSwitches() {
        assertEquals(
            "window.__uxsFlags = { answerOtherTasks: true, autoSubmitExam: false, promptOnDetectedQuestions: true };undefined;",
            PageFlags.script(answerOtherTasks = true, autoSubmitExam = false, promptOnDetectedQuestions = true),
        )
        assertEquals(
            "window.__uxsFlags = { answerOtherTasks: false, autoSubmitExam: true, promptOnDetectedQuestions: false };undefined;",
            PageFlags.script(false, true, false),
        )
    }
}
