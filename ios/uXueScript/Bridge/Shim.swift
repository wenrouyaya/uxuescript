import Foundation

/// JavaScript installed before the reused desktop scripts.
enum Shim {
    static let handlerName = "uxs"

    /// Main frame only, like Tauri's IPC init script. Recreates `window.__TAURI_INTERNALS__`
    /// with `invoke(cmd, args) -> Promise` and `metadata.currentWebview.label`, which is all
    /// injected/utils/backend.js and runtime/webview-log.js read. Calls go through a
    /// WKScriptMessageHandler; the native side answers with `__uxsBridgeReply(id, envelope)`.
    /// Errors reject with the plain message string, as Tauri command errors do.
    static func tauriBridge(label: String) -> String {
        let labelLiteral = JSON.string(label).serialized
        return """
        (function () {
          if (window.__TAURI_INTERNALS__) return;
          var handlers = window.webkit && window.webkit.messageHandlers;
          var port = handlers && handlers.\(handlerName);
          if (!port) return;
          var post = port.postMessage.bind(port);
          var pending = new Map();
          var nextId = 1;
          // Per-document prefix: a late reply for an old page can never resolve a new page's call.
          var token = Math.random().toString(36).slice(2) + Date.now().toString(36);
          Object.defineProperty(window, "__uxsBridgeReply", {
            value: function (id, envelope) {
              var entry = pending.get(id);
              if (!entry) return;
              pending.delete(id);
              if (envelope && Object.prototype.hasOwnProperty.call(envelope, "error")) entry.reject(envelope.error);
              else entry.resolve(envelope ? envelope.ok : null);
            },
            configurable: false,
            enumerable: false,
            writable: false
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
                post({ id: id, cmd: String(cmd), args: payload });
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
                currentWebview: Object.freeze({ label: \(labelLiteral) }),
                currentWindow: Object.freeze({ label: "main" })
              })
            }),
            configurable: false,
            enumerable: false,
            writable: false
          });
        })();
        """
    }

    /// All frames. Also adds `playsinline` before `play()` so iPhone keeps course videos inline.
    /// iOS ignores writes to HTMLMediaElement.volume (it is always 1), so the
    /// desktop "volume 0.0001" mute in course/chapter/tasks/media.js would do nothing.
    /// Keep a per-element virtual volume (so the page and media.js read back what they wrote,
    /// avoiding a volumechange loop) and map near-zero volume to `muted`.
    static let mediaVolumeAdapter = """
    (function () {
      try {
        var proto = window.HTMLMediaElement && HTMLMediaElement.prototype;
        if (!proto || proto.__uxsVolumeAdapter) return;
        var desc = Object.getOwnPropertyDescriptor(proto, "volume");
        if (!desc || !desc.get || !desc.set) return;
        var virtual = new WeakMap();
        var mutedByUs = new WeakSet();
        Object.defineProperty(proto, "volume", {
          configurable: true,
          enumerable: desc.enumerable,
          get: function () {
            return virtual.has(this) ? virtual.get(this) : desc.get.call(this);
          },
          set: function (value) {
            desc.set.call(this, value);
            var number = Number(value);
            virtual.set(this, number);
            if (number <= 0.01) {
              if (!this.muted) {
                mutedByUs.add(this);
                this.muted = true;
              }
            } else if (mutedByUs.has(this)) {
              mutedByUs.delete(this);
              this.muted = false;
            }
          }
        });
        // iPhone plays <video> fullscreen unless it carries playsinline; mark it before every play().
        var play = proto.play;
        proto.play = function () {
          try {
            if (this instanceof HTMLVideoElement && !this.hasAttribute("playsinline")) {
              this.setAttribute("playsinline", "");
              this.setAttribute("webkit-playsinline", "");
              this.playsInline = true;
            }
          } catch (error) {}
          return play.apply(this, arguments);
        };
        Object.defineProperty(proto, "__uxsVolumeAdapter", { value: true });
      } catch (error) {}
    })();
    """
}
