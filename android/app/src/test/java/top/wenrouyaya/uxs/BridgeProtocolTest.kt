package top.wenrouyaya.uxs

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import top.wenrouyaya.uxs.bridge.BridgeProtocol
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.boolValue
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.intValue
import top.wenrouyaya.uxs.core.stringValue

class BridgeProtocolTest {
    @Test
    fun parsesMessageWithStringifiedArgs() {
        val raw = """{"id":"tok:1","cmd":"send_status","args":"{\"status\":{\"kind\":\"chapter\",\"payload\":{\"index\":2,\"total\":9}}}"}"""
        val message = BridgeProtocol.parse(raw)!!
        assertEquals("tok:1", message.id)
        assertEquals("send_status", message.cmd)
        assertEquals("chapter", message.args["status"]["kind"].stringValue)
        assertEquals(9, message.args["status"]["payload"]["total"].intValue)
    }

    @Test
    fun nullArgsAndPluginCommand() {
        val message = BridgeProtocol.parse("""{"id":"a:2","cmd":"options","args":"null"}""")!!
        assertEquals("options", message.cmd)
        assertTrue(message.args is JsonNull)
        val log = BridgeProtocol.parse("""{"id":"a:3","cmd":"plugin:log|log","args":"{\"level\":4,\"message\":\"hi\"}"}""")!!
        assertEquals(4, log.args["level"].intValue)
    }

    @Test
    fun rejectsGarbage() {
        assertNull(BridgeProtocol.parse(null))
        assertNull(BridgeProtocol.parse(""))
        assertNull(BridgeProtocol.parse("not json"))
        assertNull(BridgeProtocol.parse("""{"id":"x"}"""))
        // Malformed args become null instead of failing the call.
        assertTrue(BridgeProtocol.parse("""{"id":"x","cmd":"confirm","args":"{oops"}""")!!.args is JsonNull)
    }

    @Test
    fun replyScriptEscapesIdAndCarriesEnvelope() {
        val ok = BridgeProtocol.replyScript("t\"1:5", BridgeProtocol.okEnvelope(JsonPrimitive(true)))!!
        assertEquals("window.__uxsBridgeReply && window.__uxsBridgeReply(\"t\\\"1:5\", {\"ok\":true});undefined;", ok)
        val error = BridgeProtocol.replyScript("a:1", BridgeProtocol.errorEnvelope("command x not found"))!!
        assertTrue(error.contains("{\"error\":\"command x not found\"}"))
        assertNull(BridgeProtocol.replyScript("", BridgeProtocol.okEnvelope(JsonNull)))
    }

    @Test
    fun envelopeRoundTrip() {
        val env = Js.parse(Js.sorted(BridgeProtocol.okEnvelope(Js.obj("b" to JsonPrimitive(false), "a" to JsonPrimitive(1)))))
        assertEquals(false, env["ok"]["b"].boolValue)
        assertEquals("{\"ok\":{\"a\":1,\"b\":false}}", Js.sorted(env))
    }

    @Test
    fun bridgeScriptIsMainFrameOnlyAndCarriesLabel() {
        val script = BridgeProtocol.tauriBridge("third-party-abc")
        assertTrue(script.contains("if (window !== window.top) return;"))
        assertTrue(script.contains("\"third-party-abc\""))
        assertTrue(script.contains("window.uxsAndroid"))
        assertTrue(BridgeProtocol.entryOnce("core", "main();").startsWith("if (!window.__uxsEntry)"))
    }
}
