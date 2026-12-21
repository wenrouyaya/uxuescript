import Foundation

/// Build 25 (item 10, user-approved one-off exception to "web scripts unchanged"): a SEPARATE small
/// user script for course pages whose content is cut off and cannot be scrolled — 学习通's desktop
/// layout locks some containers / iframe documents to the viewport height with `overflow: hidden`.
/// It runs in every frame, and each frame only fixes ITSELF (no cross-frame access): an element (or
/// the frame's html / body) whose computed `overflow-y` is hidden / clip while its content is taller
/// than its box gets `overflow-y: auto`. Media containers (video / canvas / object / embed), small
/// boxes and fixed overlays are left alone. A few passes after load and on resize, nothing else; no
/// bridge calls, no network, no page logic touched. Every pass is wrapped in try/catch and runs once
/// per document. Off with 设置 › 课程 › 「网页可滚动修复」 (applies to course pages created afterwards).
/// The existing injected scripts, WebStage, the WKWebView configuration, navigation and UA are unchanged.
enum ScrollFix {
    static let source = #"""
(function () {
  try {
    if (window.__uxsScrollFix) return;
    window.__uxsScrollFix = true;
  } catch (e) { return; }
  var MIN_BOX = 160, SLACK = 24, MAX_FIX = 60, fixed = 0;
  var locked = function (v) { return v === "hidden" || v === "clip"; };
  var hasMedia = function (el) {
    try { return !!el.querySelector("video,canvas,object,embed,audio"); } catch (e) { return true; }
  };
  var fixRoot = function () {
    try {
      var doc = document.documentElement, body = document.body;
      if (!doc || !body) return;
      var view = window.innerHeight || doc.clientHeight;
      var tall = Math.max(doc.scrollHeight, body.scrollHeight) > view + SLACK;
      if (!tall) return;
      var cd = getComputedStyle(doc), cb = getComputedStyle(body);
      if (locked(cd.overflowY) && !doc.hasAttribute("data-uxs-scrollfix")) {
        doc.style.setProperty("overflow-y", "auto", "important");
        doc.setAttribute("data-uxs-scrollfix", "1");
      }
      if (locked(cb.overflowY) && !body.hasAttribute("data-uxs-scrollfix")) {
        body.style.setProperty("overflow-y", "auto", "important");
        body.setAttribute("data-uxs-scrollfix", "1");
      }
    } catch (e) {}
  };
  var fixBoxes = function () {
    try {
      var body = document.body;
      if (!body) return;
      var all = body.getElementsByTagName("*");
      var n = Math.min(all.length, 6000);
      for (var i = 0; i < n && fixed < MAX_FIX; i++) {
        var el = all[i];
        try {
          if (el.hasAttribute("data-uxs-scrollfix")) continue;
          var tag = el.tagName;
          if (tag === "IFRAME" || tag === "VIDEO" || tag === "CANVAS" || tag === "SVG" || tag === "svg" || tag === "IMG") continue;
          var h = el.clientHeight;
          if (h < MIN_BOX || el.scrollHeight <= h + SLACK) continue;
          var cs = getComputedStyle(el);
          if (!locked(cs.overflowY) || cs.position === "fixed" || cs.display === "none" || cs.visibility === "hidden") continue;
          if (hasMedia(el)) continue;
          el.style.setProperty("overflow-y", "auto", "important");
          el.style.setProperty("-webkit-overflow-scrolling", "touch");
          el.setAttribute("data-uxs-scrollfix", "1");
          fixed++;
        } catch (e) {}
      }
    } catch (e) {}
  };
  var pass = function () {
    try { fixRoot(); fixBoxes(); } catch (e) {}
  };
  var schedule = function () {
    try {
      [500, 1500, 3000, 6000, 12000].forEach(function (ms) { setTimeout(pass, ms); });
    } catch (e) {}
  };
  try {
    if (document.readyState === "loading") {
      document.addEventListener("DOMContentLoaded", schedule, { once: true });
    } else {
      schedule();
    }
    window.addEventListener("load", function () { setTimeout(pass, 300); }, { once: true });
    var timer = null;
    window.addEventListener("resize", function () {
      try {
        if (timer) clearTimeout(timer);
        timer = setTimeout(pass, 600);
      } catch (e) {}
    });
  } catch (e) {}
})();
"""#
}
