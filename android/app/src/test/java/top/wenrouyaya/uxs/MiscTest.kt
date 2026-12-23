package top.wenrouyaya.uxs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import top.wenrouyaya.uxs.core.PageType
import top.wenrouyaya.uxs.core.Privacy
import top.wenrouyaya.uxs.core.UrlClassifier
import top.wenrouyaya.uxs.web.ChapterCatalog
import top.wenrouyaya.uxs.web.ChapterTracker

class MiscTest {
    @Test
    fun classifiesChaoxingUrls() {
        assertEquals(PageType.COURSE, UrlClassifier.classify("https://mooc1.chaoxing.com/mycourse/studentstudy?courseId=1"))
        assertEquals(PageType.WORK, UrlClassifier.classify("https://mooc1.chaoxing.com/mooc-ans/mooc2/work/dowork?x=1"))
        assertEquals(PageType.EXAM, UrlClassifier.classify("https://mooc1.chaoxing.com/exam-ans/mooc2/exam/preview"))
        assertEquals(PageType.MAIN_SPACE, UrlClassifier.classify("https://i.chaoxing.com/"))
        assertEquals(PageType.LOGIN, UrlClassifier.classify("https://passport2.chaoxing.com/login?x"))
        assertEquals(PageType.OTHER, UrlClassifier.classify("https://s1.cldisk.com/a.png"))
        assertEquals(PageType.UNKNOWN, UrlClassifier.classify("https://evil.com/chaoxing.com"))
        assertEquals(PageType.UNKNOWN, UrlClassifier.classify("https://chaoxing.com.evil.com/"))
        assertEquals("42", UrlClassifier.queryItem("https://mooc1.chaoxing.com/mycourse/x?a=1&courseId=42", "courseId"))
    }

    @Test
    fun redactsPersonalNumbers() {
        val text = Privacy.redact("用户 13812345678 学号 2021123456 证件 11010519491231002X url https://x.chaoxing.com/a?uname=张三&courseId=123456789")
        assertFalse(text.contains("13812345678"))
        assertFalse(text.contains("2021123456"))
        assertFalse(text.contains("11010519491231002X"))
        assertFalse(text.contains("张三"))
        assertTrue(text.contains("courseId=123456789"))
    }

    @Test
    fun chapterTracker() {
        val t = ChapterTracker()
        assertTrue(t.applyEvent("1.1  绪论", 0, 2, 10, now = 0))
        assertEquals("1.1 绪论", t.chapter.title)
        assertTrue(t.applyCatalog(ChapterCatalog("绪论", 3, 4, 10), now = 1000))
        assertEquals(4, t.chapter.completed)
        assertEquals(3, t.chapter.position)
        assertFalse(t.applyCatalog(ChapterCatalog("绪论", 3, 1, 10), now = 2000))
        assertEquals(4, t.finalChapter().completed)
        assertEquals(ChapterCatalog("x", null, 1, 2), ChapterCatalog.parse("""{"total":2,"completed":1,"position":-1,"title":" x "}"""))
    }
}
