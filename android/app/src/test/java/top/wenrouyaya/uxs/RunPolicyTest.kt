package top.wenrouyaya.uxs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.wenrouyaya.uxs.core.AppConfig
import top.wenrouyaya.uxs.core.ConfigCodec
import top.wenrouyaya.uxs.core.ConfirmPolicy
import top.wenrouyaya.uxs.core.KeepAlivePolicy
import top.wenrouyaya.uxs.core.KeepAlivePolicy.Action
import top.wenrouyaya.uxs.core.OemSettings
import top.wenrouyaya.uxs.web.KeepAliveScript

class RunPolicyTest {
    @Test
    fun newDefaultsAreOn() {
        val c = AppConfig()
        assertTrue(c.general.skipCountdown)
        assertTrue(c.general.autoConfirm)
        assertTrue(c.options.autoSubmitWork)
        assertTrue(c.device.backgroundKeepAlive)
        assertTrue(c.options.reviewBeforeSubmit)
        assertFalse(c.options.autoSubmitExam)
        assertTrue(c.options.promptOnDetectedQuestions)
        assertFalse(c.options.answerOtherTasks)
        assertEquals(ConfigCodec.DEFAULTS_REVISION, c.defaultsRevision)
        val fresh = ConfigCodec.decode(null)
        assertTrue(fresh.general.autoConfirm && fresh.device.backgroundKeepAlive && fresh.options.autoSubmitWork && fresh.general.skipCountdown)
    }

    @Test
    fun buildOneConfigIsUpgradedOnceThenChoicesKept() {
        // Written by 1.0 (1): no defaultsRevision, the old OFF values saved.
        val b1 = """{"version":"2.6.0","options":{"autoSubmitWork":false,"muteWebview":false},"general":{"skipCountdown":false},"device":{"keepScreenOn":false}}"""
        val up = ConfigCodec.decode(b1)
        assertTrue(up.general.skipCountdown)
        assertTrue(up.general.autoConfirm)
        assertTrue(up.options.autoSubmitWork)
        assertTrue(up.device.backgroundKeepAlive)
        assertFalse(up.options.muteWebview) // unrelated choices are kept
        assertFalse(up.device.keepScreenOn)
        // The user turns them off in 1.0 (2): kept on the next load.
        val off = up.copy(
            general = up.general.copy(autoConfirm = false, skipCountdown = false),
            options = up.options.copy(autoSubmitWork = false),
            device = up.device.copy(backgroundKeepAlive = false),
        )
        val back = ConfigCodec.decode(ConfigCodec.encode(off))
        assertFalse(back.general.autoConfirm)
        assertFalse(back.general.skipCountdown)
        assertFalse(back.options.autoSubmitWork)
        assertFalse(back.device.backgroundKeepAlive)
    }

    @Test
    fun confirmsAreAcceptedExceptAnEnabledReview() {
        val on = AppConfig()
        assertTrue(ConfirmPolicy.autoAccept(on, "课程开始"))
        assertTrue(ConfirmPolicy.autoAccept(on, "考试开始"))
        assertTrue(ConfirmPolicy.autoAccept(on, null))
        // 「是否询问我提交」 on (default): its confirm is shown and never auto-accepted.
        assertFalse(ConfirmPolicy.autoAccept(on, ConfirmPolicy.REVIEW_TITLE))
        assertTrue(ConfirmPolicy.autoAccept(on, "课程开始"))
        // Android 1.0 (5): 考试提交与检测到题目的确认 always wait for the user, even with 自动确认 on.
        assertFalse(ConfirmPolicy.autoAccept(on, ConfirmPolicy.EXAM_SUBMIT_TITLE))
        assertFalse(ConfirmPolicy.autoAccept(on, ConfirmPolicy.DETECTED_TITLE))
        assertEquals("是否提交", ConfirmPolicy.EXAM_SUBMIT_TITLE)
        assertEquals("检测到题目", ConfirmPolicy.DETECTED_TITLE)
        val noReview = on.copy(options = on.options.copy(reviewBeforeSubmit = false))
        assertTrue(ConfirmPolicy.autoAccept(noReview, ConfirmPolicy.REVIEW_TITLE))
        assertFalse(ConfirmPolicy.autoAccept(noReview, ConfirmPolicy.EXAM_SUBMIT_TITLE))
        val manual = noReview.copy(general = on.general.copy(autoConfirm = false))
        assertFalse(ConfirmPolicy.autoAccept(manual, "课程开始"))
        assertEquals(0, ConfirmPolicy.readSeconds(5, skipCountdown = true))
        assertEquals(5, ConfirmPolicy.readSeconds(5, skipCountdown = false))
        assertEquals(0, ConfirmPolicy.readSeconds(-3, skipCountdown = false))
        assertTrue(ConfirmPolicy.autoAcceptPageDialog(on, running = true))
        assertFalse(ConfirmPolicy.autoAcceptPageDialog(on, running = false))
        assertFalse(ConfirmPolicy.autoAcceptPageDialog(manual, running = true))
    }

    @Test
    fun keepAliveStartsWithARunAndStopsAfterGrace() {
        val g = KeepAlivePolicy.GRACE_MS
        assertEquals(Action.START, KeepAlivePolicy.decide(enabled = true, running = true, serviceOn = false, idleSinceMs = null, nowMs = 0))
        assertEquals(Action.NONE, KeepAlivePolicy.decide(true, true, true, null, 0))
        assertEquals(Action.NONE, KeepAlivePolicy.decide(false, true, false, null, 0))
        assertEquals(Action.NONE, KeepAlivePolicy.decide(true, false, false, 0, 99 * g))
        // A short gap (page reload between two steps) keeps the service.
        assertEquals(Action.NONE, KeepAlivePolicy.decide(true, false, true, 1000, 1000 + g - 1))
        assertEquals(Action.STOP, KeepAlivePolicy.decide(true, false, true, 1000, 1000 + g))
        // Setting turned off: at once.
        assertEquals(Action.STOP, KeepAlivePolicy.decide(false, true, true, null, 0))
        assertEquals(Action.STOP, KeepAlivePolicy.decide(true, false, true, null, 0))
        assertEquals(g - 500, KeepAlivePolicy.recheckIn(true, false, true, 0, 500))
        assertNull(KeepAlivePolicy.recheckIn(true, true, true, null, 500))
        assertNull(KeepAlivePolicy.recheckIn(true, false, false, 0, 500))
    }

    @Test
    fun notificationTextAndOemOrder() {
        assertEquals("账号 1 · 运行中", KeepAlivePolicy.notificationText(listOf("账号 1 · 运行中")))
        assertTrue(KeepAlivePolicy.notificationText(listOf("a", "b")).startsWith("2 个账号运行中"))
        assertTrue(KeepAlivePolicy.notificationText(emptyList()).isNotEmpty())
        assertEquals("com.miui.securitycenter", OemSettings.candidates("Xiaomi", "Redmi").first().pkg)
        assertEquals("com.coloros.safecenter", OemSettings.candidates("OPPO", "OPPO").first().pkg)
        assertEquals("com.vivo.permissionmanager", OemSettings.candidates("vivo", "vivo").first().pkg)
        assertEquals("com.huawei.systemmanager", OemSettings.candidates("HONOR", "HONOR").first().pkg)
        assertEquals("com.samsung.android.lool", OemSettings.candidates("samsung", "samsung").first().pkg)
        val generic = OemSettings.candidates("Google", "google")
        assertEquals(generic.size, generic.distinct().size)
        assertEquals(OemSettings.candidates(null, null).size, generic.size)
    }

    @Test
    fun keepAliveScriptIsGuarded() {
        val on = KeepAliveScript.command(true)
        assertTrue(on.endsWith("(true)"))
        assertTrue(on.contains("try{") && on.contains("catch(e)"))
        assertTrue(KeepAliveScript.command(false).endsWith("(false)"))
        assertTrue(on.contains("gain.value=0.0001"))
    }
}
