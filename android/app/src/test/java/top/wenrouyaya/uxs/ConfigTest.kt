package top.wenrouyaya.uxs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.wenrouyaya.uxs.core.AppConfig
import top.wenrouyaya.uxs.core.ConfigCodec
import top.wenrouyaya.uxs.core.CourseOptionStops
import top.wenrouyaya.uxs.core.OptionsConfig

class ConfigTest {
    @Test
    fun speedSnapsToStops() {
        assertEquals(0, CourseOptionStops.speedIndex(null))
        assertEquals(1, CourseOptionStops.speedIndex(0.5))
        assertEquals(2, CourseOptionStops.speedIndex(1.4))
        assertEquals(3, CourseOptionStops.speedIndex(16.0))
        assertEquals(2.0, CourseOptionStops.clampedSpeed(3.0)!!, 0.0)
        assertNull(CourseOptionStops.clampedSpeed(Double.NaN))
        assertEquals("1.5×", CourseOptionStops.speedLabel(2))
        assertEquals("不调整", CourseOptionStops.speedLabel(0))
    }

    @Test
    fun waitClampsToZeroTen() {
        assertEquals(20, CourseOptionStops.waitMaxIndex)
        assertEquals(0, CourseOptionStops.waitIndex(null))
        assertEquals(0, CourseOptionStops.waitIndex(-3.0))
        assertEquals(2, CourseOptionStops.waitIndex(1.0))
        assertEquals(20, CourseOptionStops.waitIndex(99.0))
        assertEquals(10.0, CourseOptionStops.clampedWait(42.0)!!, 0.0)
        assertNull(CourseOptionStops.clampedWait(0.0))
        assertNull(CourseOptionStops.wait(0))
        assertEquals(10.0, CourseOptionStops.wait(99)!!, 0.0)
        assertEquals("不等待", CourseOptionStops.waitLabel(0))
        assertEquals("2.5 秒", CourseOptionStops.waitLabel(5))
        assertEquals(10, CourseOptionStops.clampedConcurrency(0))
        assertEquals(50, CourseOptionStops.clampedConcurrency(500))
        assertEquals(5, CourseOptionStops.clampedBatch(-1))
    }

    @Test
    fun codecRoundTripAndClampOnLoad() {
        val config = AppConfig(options = OptionsConfig(lockSpeed = 1.5, switchingCd = 3.0, autoSubmitWork = true))
        val back = ConfigCodec.decode(ConfigCodec.encode(config))
        assertEquals(config.options, back.options)
        assertEquals(config.tabs, back.tabs)
        assertEquals(config.active, back.active)
        val hostile = """{"version":"2.6.0","options":{"lockSpeed":7,"switchingCd":60},"general":{"concurrency":0,"batchSize":999},"tabs":[{"id":"a","name":"x"},{"id":"a","name":"dup"}],"active":"zzz"}"""
        val loaded = ConfigCodec.decode(hostile)
        assertEquals(2.0, loaded.options.lockSpeed!!, 0.0)
        assertEquals(10.0, loaded.options.switchingCd!!, 0.0)
        assertEquals(10, loaded.general.concurrency)
        assertEquals(50, loaded.general.batchSize)
        assertEquals(1, loaded.tabs.size)
        assertEquals("a", loaded.active)
    }

    @Test
    fun missingSwitchingCdKeepsDefaultButNullMeansOff() {
        assertEquals(1.0, ConfigCodec.decode("""{"options":{}}""").options.switchingCd!!, 0.0)
        assertNull(ConfigCodec.decode("""{"options":{"switchingCd":null}}""").options.switchingCd)
        assertTrue(ConfigCodec.decode("garbage").tabs.isNotEmpty())
    }

    @Test
    fun presetFromProvidersJson() {
        val preset = ConfigCodec.preset("""{"deepseek":{"baseUrl":"https://api.deepseek.com/chat/completions","models":["m1","m2"],"chosenModel":1,"extraBody":{"response_format":{"type":"json_object"}}}}""")
        assertEquals("m2", preset.model)
        assertEquals(listOf("m1", "m2"), preset.models)
        assertTrue(preset.extraBody.toString().contains("json_object"))
    }
}
