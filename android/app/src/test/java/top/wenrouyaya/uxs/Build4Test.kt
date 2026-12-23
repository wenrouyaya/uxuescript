package top.wenrouyaya.uxs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.wenrouyaya.uxs.core.AccountDailyStats
import top.wenrouyaya.uxs.core.AccountTab
import top.wenrouyaya.uxs.core.AppConfig
import top.wenrouyaya.uxs.core.ConfigCodec
import top.wenrouyaya.uxs.core.DailyStatsCodec
import top.wenrouyaya.uxs.core.FillProgress
import top.wenrouyaya.uxs.core.IntStepper
import top.wenrouyaya.uxs.core.OverviewItem
import top.wenrouyaya.uxs.core.OverviewKind
import top.wenrouyaya.uxs.core.OverviewSnapshot
import top.wenrouyaya.uxs.core.RunTally
import top.wenrouyaya.uxs.core.SolverMode
import top.wenrouyaya.uxs.core.StudyOverviewCodec
import top.wenrouyaya.uxs.core.StudyOverviewParse
import top.wenrouyaya.uxs.core.VideoText
import top.wenrouyaya.uxs.core.WaitTime
import java.util.TimeZone

/** Android 1.0 (4): stepper clamping, 今日学习, 学习总览 parsing, fill progress, run summary, config. */
class Build4Test {
    private val utc = TimeZone.getTimeZone("UTC")

    @Test
    fun waitTimeClampsParsesAndSteps() {
        assertEquals(0.0, WaitTime.clamp(-1.0), 0.0)
        assertEquals(0.0, WaitTime.clamp(Double.NaN), 0.0)
        assertEquals(10.0, WaitTime.clamp(99.0), 0.0)
        assertEquals(1.5, WaitTime.clamp(1.3), 0.0)
        assertEquals(1.0, WaitTime.clamp(1.2), 0.0)
        assertEquals(1.5, WaitTime.clamp(1.25), 0.0)
        assertNull(WaitTime.stored(0.0))
        assertNull(WaitTime.stored(0.2))
        assertEquals(0.5, WaitTime.stored(0.3)!!, 0.0)
        assertEquals(2.5, WaitTime.parse("2,5")!!, 0.0)
        assertEquals(3.0, WaitTime.parse("３")!!, 0.0)
        assertEquals(1.5, WaitTime.parse("1.5秒")!!, 0.0)
        assertEquals(10.0, WaitTime.parse("100")!!, 0.0)
        assertNull(WaitTime.parse(""))
        assertNull(WaitTime.parse("abc"))
        // −/+ by 0.5 inside 0…10; 0 is stored as null (不等待).
        assertEquals(1.5, WaitTime.step(1.0, up = true)!!, 0.0)
        assertEquals(0.5, WaitTime.step(1.0, up = false)!!, 0.0)
        assertNull(WaitTime.step(0.5, up = false))
        assertNull(WaitTime.step(null, up = false))
        assertEquals(0.5, WaitTime.step(null, up = true)!!, 0.0)
        assertEquals(10.0, WaitTime.step(10.0, up = true)!!, 0.0)
        assertEquals("不等待", WaitTime.label(null))
        assertEquals("1 秒", WaitTime.label(1.0))
        assertEquals("2.5 秒", WaitTime.label(2.5))
        assertEquals(listOf(0.0, 1.0, 2.0, 3.0, 5.0), WaitTime.presets)
    }

    @Test
    fun intStepperClamps() {
        assertEquals(10, IntStepper.clamp(null, 50, 10))
        assertEquals(10, IntStepper.clamp(0, 50, 10))
        assertEquals(50, IntStepper.clamp(500, 50, 10))
        assertEquals(7, IntStepper.clamp(7, 50, 10))
        assertEquals(1, IntStepper.step(1, false, 50))
        assertEquals(50, IntStepper.step(50, true, 50))
        assertEquals(6, IntStepper.step(5, true, 50))
        assertEquals(12, IntStepper.parse("１2"))
        assertNull(IntStepper.parse("1.5"))
        assertNull(IntStepper.parse(""))
        assertNull(IntStepper.parse("9999999"))
    }

    @Test
    fun dailyStatsCountAndRollOverMidnight() {
        val day1 = 1_766_448_000_000L // 2025-12-23 00:00 UTC
        var s = AccountDailyStats(AccountDailyStats.dayKey(day1, utc))
        assertEquals("2025-12-23", s.day)
        s = s.addStudy(day1 + 10_000, day1 + 40_000, utc)
        assertEquals(30.0, s.studySeconds, 0.001)
        // A gap longer than 60 s counts as 60 s.
        s = s.addStudy(day1 + 100_000, day1 + 1_000_000, utc)
        assertEquals(90.0, s.studySeconds, 0.001)
        s = s.addChapters(2, day1 + 1_000_000, utc).addQuestions(5, day1 + 1_000_000, utc)
        assertEquals(2, s.chapters)
        assertEquals(5, s.questions)
        s = s.withLast("课程甲", "1.1 绪论", 3, 10, day1)
        // Next day: counters reset, last position kept; only the part after midnight counts.
        val day2 = day1 + 86_400_000L
        val next = s.addStudy(day2 - 20_000, day2 + 30_000, utc)
        assertEquals("2025-12-24", next.day)
        assertEquals(30.0, next.studySeconds, 0.001)
        assertEquals(0, next.chapters)
        assertEquals("课程甲", next.last!!.course)
        assertEquals(0, AccountDailyStats.chapterDelta(3, 10, 2, 10))
        assertEquals(0, AccountDailyStats.chapterDelta(3, 10, 5, 12))
        assertEquals(2, AccountDailyStats.chapterDelta(3, 10, 5, 10))
        assertEquals("1 时 5 分", AccountDailyStats.durationText(3900.0))
        assertEquals("0 分", AccountDailyStats.durationText(-3.0))
        val decoded = DailyStatsCodec.decode(DailyStatsCodec.encode(mapOf("a" to s)))
        assertEquals(s, decoded["a"])
        assertTrue(DailyStatsCodec.decode("garbage").isEmpty())
        // Same course, empty chapter title keeps the old chapter.
        val kept = s.withLast("课程甲", "", 0, 0, day1)
        assertEquals("1.1 绪论", kept.last!!.chapter)
        assertEquals(10, kept.last!!.total)
    }

    @Test
    fun studyOverviewParses() {
        val json = """{"channelList":[
            {"cpi":"77","content":{"id":123,"course":{"data":[{"id":"456","name":" 高等数学 "}]}}},
            {"content":{"id":124,"isretire":1,"course":{"data":[{"id":"457","name":"已结课"}]}}},
            {"content":{"id":"x","course":{"data":[{"id":"458","name":"坏 id"}]}}}
        ]}"""
        val courses = StudyOverviewParse.courses(json)
        assertEquals(1, courses.size)
        assertEquals("456", courses[0].courseId)
        assertEquals("123", courses[0].classId)
        assertEquals("77", courses[0].cpi)
        assertEquals("高等数学", courses[0].name)
        assertTrue(StudyOverviewParse.courses("<html>登录</html>").isEmpty())
        assertEquals(0.3, StudyOverviewParse.progress("已完成任务点: 12/40")!!, 0.0001)
        assertNull(StudyOverviewParse.progress("无"))
        val rows = """{"ok":true,"rows":[{"title":" 作业一 ","status":"未交","time":"剩余 2 天"},{"title":"作业二","status":"已完成","time":""},{"title":"","status":"未交"}]}"""
        val open = StudyOverviewParse.rows(rows, OverviewKind.HOMEWORK, "高等数学")!!
        assertEquals(1, open.size)
        assertEquals("作业一", open[0].name)
        assertEquals("剩余 2 天", open[0].deadline)
        assertNull(StudyOverviewParse.rows("""{"ok":false}""", OverviewKind.EXAM, "x"))
        assertTrue(StudyOverviewParse.examOpen("待做"))
        assertFalse(StudyOverviewParse.examOpen("已结束"))
        assertEquals("刚刚更新", StudyOverviewParse.updatedText(1000, 2000))
        assertEquals("2 小时前更新", StudyOverviewParse.updatedText(0, 2 * 3_600_000L))
        val snapshot = OverviewSnapshot(listOf(OverviewItem(OverviewKind.COURSE, "课", null, 0.5, null, "进行中")), 42, 1)
        assertEquals(snapshot, StudyOverviewCodec.decode(StudyOverviewCodec.encode(mapOf("a" to snapshot)))["a"])
    }

    @Test
    fun fillProgressAndRunSummary() {
        val line = """[uxs:fillProgress] {"type":"fillProgress","filled":12,"total":40,"webview":"third-party-a"}"""
        val p = FillProgress.parse(line, "third-party-a")!!
        assertEquals("已答 12 题 · 还差 28 题", p.text)
        assertNull(FillProgress.parse(line, "third-party-b"))
        assertNull(FillProgress.parse("其他日志", "third-party-a"))
        assertNull(FillProgress.parse("[uxs:fillProgress] 坏", null))
        assertEquals(40, FillProgress.parse(line.replace("12", "99"), null)!!.filled)
        assertEquals(p, FillProgress.merge(p, FillProgress(5, 40)))
        assertEquals(FillProgress(13, 40), FillProgress.merge(p, FillProgress(13, 40)))
        var tally = RunTally(chapters = 3, questions = 20)
        tally = tally.noting("章节处理失败，自动跳过该章节").noting("任务点超时，自动跳过").noting("普通错误")
        assertEquals(1, tally.skips)
        assertEquals(1, tally.stuck)
        assertEquals("已完成 · 用时 12 分 · 完成 3 章 · 自动答题 20 道 · 跳过 1 处 · 卡住跳过 1 处", tally.summary("已完成", 12 * 60_000L))
        assertEquals("约 5 分钟看完", VideoText.remaining(0, 600, 2.0))
        assertNull(VideoText.remaining(600, 600, 1.0))
        assertEquals("约 1 分钟看完", VideoText.remaining(590, 600, 1.0))
    }

    @Test
    fun configKeepsNotesModeAndOverviewAndDetectsDamage() {
        val c = AppConfig(tabs = listOf(AccountTab("a", "账号 1", "备注")), solverMode = SolverMode.DEEPSEEK_WEB, studyOverview = true)
        val back = ConfigCodec.decode(ConfigCodec.encode(c.copy(active = "a")))
        assertEquals("备注", back.tabs[0].note)
        assertEquals(SolverMode.DEEPSEEK_WEB, back.solverMode)
        assertTrue(back.studyOverview)
        val old = ConfigCodec.decode("""{"tabs":[{"id":"a","name":"账号 1"}],"active":"a","defaultsRevision":2}""")
        assertEquals("", old.tabs[0].note)
        assertEquals(SolverMode.API, old.solverMode)
        assertFalse(old.studyOverview)
        assertTrue(ConfigCodec.isDamaged("{not json"))
        assertTrue(ConfigCodec.isDamaged("[1,2]"))
        assertFalse(ConfigCodec.isDamaged(null))
        assertFalse(ConfigCodec.isDamaged("  "))
        assertFalse(ConfigCodec.isDamaged("{}"))
        val long = ConfigCodec.decode("""{"tabs":[{"id":"a","name":"x","note":"${"很".repeat(100)}"}]}""")
        assertEquals(AccountTab.NOTE_LIMIT, long.tabs[0].note.length)
    }
}
