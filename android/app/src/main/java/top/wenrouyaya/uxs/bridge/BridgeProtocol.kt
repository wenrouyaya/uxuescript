package top.wenrouyaya.uxs.bridge

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import top.wenrouyaya.uxs.core.Js
import top.wenrouyaya.uxs.core.get
import top.wenrouyaya.uxs.core.stringValue

/**
 * The page → native message protocol of ios/uXueScript/Bridge/Shim.swift, unchanged:
 * the page posts `{id, cmd, args}` where `args` is itself a JSON string (`JSON.stringify(args)`),
 * and native answers with `window.__uxsBridgeReply(id, {ok: value})` or `{error: "message"}`.
 * On Android the post goes through `addJavascriptInterface` (`uxsAndroid.postMessage(json)`).
 */
data class BridgeMessage(val id: String, val cmd: String, val args: JsonElement)

object BridgeProtocol {
    const val INTERFACE_NAME = "uxsAndroid"

    /** Parses one posted message; null when it is not a bridge call (no `cmd`). */
    fun parse(raw: String?): BridgeMessage? {
        if (raw.isNullOrEmpty()) return null
        val body = try { Js.parse(raw) } catch (_: Exception) { return null }
        val cmd = body["cmd"].stringValue ?: return null
        val id = body["id"].stringValue ?: ""
        val argsText = body["args"].stringValue
        val args = if (argsText != null) {
            try { Js.parse(argsText) } catch (_: Exception) { JsonNull }
        } else JsonNull
        return BridgeMessage(id, cmd, args)
    }

    fun okEnvelope(value: JsonElement): JsonElement = Js.obj("ok" to value)

    fun errorEnvelope(message: String): JsonElement = Js.obj("error" to JsonPrimitive(message))

    /** JavaScript that resolves / rejects the page's pending promise (main frame). */
    fun replyScript(id: String, envelope: JsonElement): String? {
        if (id.isEmpty()) return null
        return "window.__uxsBridgeReply && window.__uxsBridgeReply(${Js.literal(id)}, ${Js.sorted(envelope)});undefined;"
    }

    /**
     * Main frame only, like Tauri's IPC init script and Shim.tauriBridge on iOS. Recreates
     * `window.__TAURI_INTERNALS__` with `invoke(cmd, args) -> Promise` and
     * `metadata.currentWebview.label`, which is all injected/utils/backend.js and
     * runtime/webview-log.js read. The interface reference is captured once and the global is
     * removed from this window so page code cannot reach it by name afterwards.
     */
    fun tauriBridge(label: String): String = """
(function () {
  if (window !== window.top) return;
  if (window.__TAURI_INTERNALS__) return;
  var port = window.$INTERFACE_NAME;
  if (!port || typeof port.postMessage !== "function") return;
  var send = function (text) { port.postMessage(text); };
  try { delete window.$INTERFACE_NAME; } catch (e) {}
  var pending = new Map();
  var nextId = 1;
  var token = Math.random().toString(36).slice(2) + Date.now().toString(36);
  Object.defineProperty(window, "__uxsBridgeReply", {
    value: function (id, envelope) {
      var entry = pending.get(id);
      if (!entry) return;
      pending.delete(id);
      if (envelope && Object.prototype.hasOwnProperty.call(envelope, "error")) entry.reject(envelope.error);
      else entry.resolve(envelope ? envelope.ok : null);
    },
    configurable: false, enumerable: false, writable: false
  });
  function invoke(cmd, args) {
    return new Promise(function (resolve, reject) {
      var id = token + ":" + nextId++;
      pending.set(id, { resolve: resolve, reject: reject });
      var payload;
      try {
        payload = JSON.stringify(args === undefined ? null : args);
      } catch (error) {
        pending.delete(id);
        reject(String(error));
        return;
      }
      try {
        send(JSON.stringify({ id: id, cmd: String(cmd), args: payload }));
      } catch (error) {
        pending.delete(id);
        reject(String(error));
      }
    });
  }
  Object.defineProperty(window, "__TAURI_INTERNALS__", {
    value: Object.freeze({
      invoke: invoke,
      metadata: Object.freeze({
        currentWebview: Object.freeze({ label: ${Js.literal(label)} }),
        currentWindow: Object.freeze({ label: "main" })
      })
    }),
    configurable: false, enumerable: false, writable: false
  });
})();
""".trimStart()

    /** Wraps a main-frame-only bundle (webview-log.js) for a document-start script that runs in all frames. */
    fun mainFrameOnly(source: String): String = "if (window === window.top) {\n$source\n}\n"

    /** Runs a page entry (core / work / exam / click-auto-login) once per document. */
    fun entryOnce(name: String, source: String): String =
        "if (!window.__uxsEntry) { window.__uxsEntry = ${Js.literal(name)};\n$source\n}\n;undefined;"

    /** Video / audio position of the course page (same-origin frames), for the 进度 page. */
    const val MEDIA_PROBE = """
(function () {
  try {
    var list = [];
    function collect(win, depth) {
      if (depth > 5) return;
      try {
        var nodes = win.document.querySelectorAll("video,audio");
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          list.push({ paused: !!el.paused, t: Math.round(el.currentTime || 0), d: isFinite(el.duration) ? Math.round(el.duration) : 0, rate: el.playbackRate || 1 });
        }
      } catch (e) {}
      try { for (var j = 0; j < win.frames.length; j++) collect(win.frames[j], depth + 1); } catch (e) {}
    }
    collect(window, 0);
    var playing = list.filter(function (x) { return !x.paused; });
    var first = playing[0] || list[0] || null;
    return JSON.stringify({ count: list.length, playing: playing.length, first: first });
  } catch (e) { return null; }
})();
"""
}
