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
    /// avoiding a volumechange loop). Near-zero volume: while the page keep-alive is on, the element
    /// plays unmuted through a Web Audio gain of 0.01 (`__uxsKA.attenuate`); otherwise, or when
    /// routing fails, it is muted as before.
    static let mediaVolumeAdapter = """
    (function () {
      try {
        var proto = window.HTMLMediaElement && HTMLMediaElement.prototype;
        if (!proto || proto.__uxsVolumeAdapter) return;
        var desc = Object.getOwnPropertyDescriptor(proto, "volume");
        if (!desc || !desc.get || !desc.set) return;
        var virtual = new WeakMap();
        var mutedByUs = new WeakSet();
        var attenuated = new WeakSet();
        function ka() {
          return window.__uxsKA || null;
        }
        // Near-zero volume: with the background keep-alive on, play unmuted through Web Audio at 1%
        // (a muted or silent page is what iOS suspends); otherwise, or if routing fails, mute.
        function apply(el, number) {
          var keepAlive = ka();
          if (number <= 0.01) {
            if (keepAlive && keepAlive.enabled() && keepAlive.attenuate(el, keepAlive.level)) {
              attenuated.add(el);
              if (mutedByUs.has(el)) {
                mutedByUs.delete(el);
                el.muted = false;
              }
              return;
            }
            if (attenuated.has(el) && keepAlive) keepAlive.attenuate(el, 0);
            if (!el.muted) {
              mutedByUs.add(el);
              el.muted = true;
            }
          } else {
            if (attenuated.has(el) && keepAlive) keepAlive.attenuate(el, Math.min(1, number));
            if (mutedByUs.has(el)) {
              mutedByUs.delete(el);
              el.muted = false;
            }
          }
        }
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
            apply(this, number);
          }
        });
        Object.defineProperty(window, "__uxsMediaQuiet", {
          value: Object.freeze({
            reapply: function () {
              var nodes = document.querySelectorAll("video,audio");
              for (var i = 0; i < nodes.length; i++) {
                if (virtual.has(nodes[i])) apply(nodes[i], virtual.get(nodes[i]));
              }
            }
          }),
          configurable: false, enumerable: false, writable: false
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

    static let keepAliveHandlerName = "uxsKeepAlive"

    /// All frames, before the media adapter. Page-level background keep-alive (iOS suspends the
    /// WebContent process of a page that is not playing audio once the app is backgrounded):
    /// `__uxsKA.set({enabled, heartbeat})` from native starts an inaudible 20 Hz oscillator
    /// (gain 1e-5) in the main frame, resumes it on statechange / visibilitychange / gestures, and
    /// sends a heartbeat every 10 s to the `uxsKeepAlive` handler. Subframes follow the main
    /// frame's state (same-origin course iframes) and own the Web Audio context their media is
    /// routed through. Main frame posts `hello` at document start so native re-sends the state
    /// after every navigation.
    static let pageKeepAlive = """
    (function () {
      try {
        if (window.__uxsKA) return;
        var isTop = window === window.top;
        var AC = window.AudioContext || window.webkitAudioContext;
        var LEVEL = 0.01;
        var visDesc = Object.getOwnPropertyDescriptor(Document.prototype, "visibilityState");
        var handlers = isTop && window.webkit && window.webkit.messageHandlers;
        var port = (handlers && handlers.uxsKeepAlive) || null;
        var state = { enabled: false, heartbeat: false };
        var osc = null;
        var mediaCtx = null;
        var routed = new WeakMap();
        var timer = null;
        var lastTick = 0;
        var seq = 0;
        var sessionType = null;
        var sessionDesc = null;
        var audioSession = null;

        function post(message) {
          if (isTop) {
            if (port) try { port.postMessage(message); } catch (error) {}
          } else {
            var top = topKA();
            if (top) top.post(message);
          }
        }
        function topKA() {
          try { return window.top.__uxsKA || null; } catch (error) { return null; }
        }
        function enabled() {
          if (isTop) return state.enabled;
          var top = topKA();
          return !!(top && top.enabled());
        }
        // Read the real value: course.js replaces document.visibilityState with "visible".
        function visibility() {
          try { return visDesc && visDesc.get ? visDesc.get.call(document) : String(document.visibilityState); } catch (error) { return "unknown"; }
        }
        function resume(ctx) {
          if (!ctx || ctx.state === "running" || ctx.state === "closed") return;
          try {
            var result = ctx.resume();
            if (result && result.catch) result.catch(function () {});
          } catch (error) {}
        }
        function watch(ctx, name) {
          var last = ctx.state;
          ctx.addEventListener("statechange", function () {
            var now = ctx.state;
            if (now === last) return;
            if (name === "keepalive" || now !== "running") post({ type: "ctx", name: name, from: last, to: now });
            last = now;
            if (enabled() && now !== "running" && now !== "closed") {
              setTimeout(function () { if (enabled()) resume(ctx); }, 250);
            }
          });
        }
        // Inaudible 20 Hz tone (gain 1e-5): keeps WebKit treating the page as playing audio.
        function startOsc() {
          if (!AC || !isTop) return;
          if (osc && osc.ctx.state !== "closed") { resume(osc.ctx); return; }
          try {
            var ctx = new AC();
            var node = ctx.createOscillator();
            node.type = "sine";
            node.frequency.value = 20;
            var gain = ctx.createGain();
            gain.gain.value = 0.00001;
            node.connect(gain);
            gain.connect(ctx.destination);
            node.start();
            osc = { ctx: ctx, node: node };
            watch(ctx, "keepalive");
            resume(ctx);
            post({ type: "osc", on: true, state: ctx.state });
          } catch (error) {
            osc = null;
            post({ type: "error", where: "AudioContext", message: String(error) });
          }
        }
        function stopOsc() {
          if (!osc) return;
          var current = osc;
          osc = null;
          try { current.node.stop(); } catch (error) {}
          try { current.ctx.close(); } catch (error) {}
          post({ type: "osc", on: false });
        }
        function eachFrame(win, fn, depth) {
          if (depth > 5) return;
          for (var i = 0; i < win.frames.length; i++) {
            try {
              var child = win.frames[i];
              var ka = child.__uxsKA;
              if (ka) fn(ka);
              eachFrame(child, fn, depth + 1);
            } catch (error) {}
          }
        }
        function kickLocal() {
          if (!enabled()) return;
          if (isTop) startOsc();
          resume(mediaCtx);
        }
        function kick() {
          kickLocal();
          if (isTop) eachFrame(window, function (ka) { ka.kickLocal(); }, 0);
        }
        function applySessionType() {
          if (!audioSession || !sessionDesc || sessionType === null) return;
          try {
            var wanted = sessionType === "ambient" && enabled() ? "auto" : sessionType;
            if (sessionDesc.get.call(audioSession) !== wanted) sessionDesc.set.call(audioSession, wanted);
          } catch (error) {}
        }
        function refreshLocal() {
          applySessionType();
          var adapter = window.__uxsMediaQuiet;
          if (adapter) adapter.reapply();
          kickLocal();
        }
        // Course media plays unmuted through Web Audio at LEVEL (iOS ignores element.volume).
        function attenuate(el, level) {
          if (!AC) return false;
          var entry = routed.get(el);
          if (entry) {
            entry.gain.gain.value = level;
            resume(mediaCtx);
            return true;
          }
          if (!enabled()) return false;
          try {
            if (!mediaCtx || mediaCtx.state === "closed") {
              mediaCtx = new AC();
              watch(mediaCtx, "media");
            }
            var source = mediaCtx.createMediaElementSource(el);
            var gain = mediaCtx.createGain();
            gain.gain.value = level;
            source.connect(gain);
            gain.connect(mediaCtx.destination);
            routed.set(el, { gain: gain });
            resume(mediaCtx);
            post({ type: "media", routed: true, frame: isTop ? "top" : "sub" });
            return true;
          } catch (error) {
            post({ type: "error", where: "媒体音量", message: String(error) });
            return false;
          }
        }
        function mediaSummary() {
          var list = [];
          function collect(win, depth) {
            if (depth > 5) return;
            try {
              var nodes = win.document.querySelectorAll("video,audio");
              for (var i = 0; i < nodes.length; i++) {
                var el = nodes[i];
                list.push({ paused: !!el.paused, t: Math.round(el.currentTime || 0), d: isFinite(el.duration) ? Math.round(el.duration) : 0, muted: !!el.muted, rate: el.playbackRate });
              }
            } catch (error) {}
            try { for (var j = 0; j < win.frames.length; j++) collect(win.frames[j], depth + 1); } catch (error) {}
          }
          collect(window, 0);
          var playing = list.filter(function (item) { return !item.paused; });
          return { count: list.length, playing: playing.length, first: playing[0] || list[0] || null };
        }
        function beat() {
          var now = Date.now();
          var gap = lastTick ? now - lastTick : 0;
          lastTick = now;
          seq += 1;
          kick();
          var type = null;
          try { type = audioSession ? sessionDesc ? sessionDesc.get.call(audioSession) : audioSession.type : null; } catch (error) {}
          post({
            type: "beat", seq: seq, t: now, gap: gap, ka: state.enabled,
            ctx: osc ? osc.ctx.state : (state.enabled ? "none" : "off"),
            media: mediaCtx ? mediaCtx.state : null,
            vis: visibility(), session: type, video: mediaSummary()
          });
        }
        function set(next) {
          var wasEnabled = state.enabled;
          state.enabled = !!(next && next.enabled);
          state.heartbeat = !!(next && next.heartbeat);
          if (state.enabled) startOsc(); else stopOsc();
          if (wasEnabled !== state.enabled) {
            refreshLocal();
            eachFrame(window, function (ka) { ka.refreshLocal(); }, 0);
          }
          if (state.heartbeat && !timer) {
            lastTick = 0;
            timer = setInterval(beat, 10000);
            beat();
          } else if (!state.heartbeat && timer) {
            clearInterval(timer);
            timer = null;
          }
        }

        // course.js / classroom-mute.js set navigator.audioSession.type = "ambient" (desktop AirPods
        // routing). On iOS an ambient session is not allowed to play in the background, so while the
        // keep-alive is on it stays "auto"; the page still reads back what it wrote.
        try {
          audioSession = navigator.audioSession || null;
          var owner = audioSession && Object.getPrototypeOf(audioSession);
          sessionDesc = owner ? Object.getOwnPropertyDescriptor(owner, "type") : null;
          if (sessionDesc && sessionDesc.get && sessionDesc.set) {
            Object.defineProperty(audioSession, "type", {
              configurable: true,
              enumerable: true,
              get: function () { return sessionType !== null ? sessionType : sessionDesc.get.call(audioSession); },
              set: function (value) {
                sessionType = String(value);
                applySessionType();
                if (sessionType === "ambient" && enabled()) post({ type: "session", from: "ambient", to: "auto" });
              }
            });
          } else {
            sessionDesc = null;
          }
        } catch (error) {
          sessionDesc = null;
        }

        Object.defineProperty(window, "__uxsKA", {
          value: Object.freeze({
            set: set,
            kick: kick,
            kickLocal: kickLocal,
            refreshLocal: refreshLocal,
            enabled: enabled,
            attenuate: attenuate,
            post: post,
            level: LEVEL
          }),
          configurable: false, enumerable: false, writable: false
        });

        // Registered at document start, before course.js's focus spoofing swallows visibilitychange
        // in the capture phase on window.
        window.addEventListener("visibilitychange", function () {
          kickLocal();
          if (isTop) {
            eachFrame(window, function (ka) { ka.kickLocal(); }, 0);
            if (state.heartbeat) post({ type: "vis", vis: visibility() });
          }
        }, true);
        ["touchend", "click", "keydown"].forEach(function (name) {
          window.addEventListener(name, function () { kickLocal(); }, true);
        });
        window.addEventListener("pageshow", function () { kickLocal(); }, true);
        if (isTop) post({ type: "hello" });
      } catch (error) {}
    })();
    """

    static func pageKeepAliveCommand(enabled: Bool, heartbeat: Bool) -> String {
        "window.__uxsKA && window.__uxsKA.set({ enabled: \(enabled), heartbeat: \(heartbeat) });undefined;"
    }

    static let pageKeepAliveKick = "window.__uxsKA && window.__uxsKA.kick();undefined;"
}
