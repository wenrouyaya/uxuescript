import Foundation

// 1.2 (35): the Live Activity follows the real run state (App/LiveRunState.swift) and the 「后台中断提示」
// progress rules (Shared/LiveStage.swift LivePause).

var passed = 0
var failed = 0
func expect(_ condition: Bool, _ name: String) {
    if condition { passed += 1 } else { failed += 1; print("FAIL: \(name)") }
}

let t0 = Date(timeIntervalSince1970: 1_000_000)
func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

func sig(reported: Bool = true, course: Bool = false, solving: Bool = false, prompt: Bool = false, loading: Bool = false, manual: Bool = false) -> LiveAccountSignals {
    LiveAccountSignals(reported: reported, courseExecuting: course, solving: solving, promptOpen: prompt, loading: loading, manualActive: manual)
}

// MARK: running()
do {
    expect(!LiveRunRules.running(sig(reported: false, course: true), lastSignal: t0, stoppedAt: nil, now: t0), "not reported → not running")
    expect(LiveRunRules.running(sig(course: true), lastSignal: t0, stoppedAt: nil, now: at(10_000)), "course executing runs however quiet")
    expect(LiveRunRules.running(sig(prompt: true), lastSignal: t0, stoppedAt: nil, now: at(10_000)), "open prompt = waiting, runs")
    expect(LiveRunRules.running(sig(solving: true), lastSignal: t0, stoppedAt: nil, now: at(10_000)), "AI in flight runs")
    expect(LiveRunRules.running(sig(loading: true), lastSignal: t0, stoppedAt: nil, now: at(10_000)), "page loading runs")
    expect(LiveRunRules.running(sig(manual: true), lastSignal: t0, stoppedAt: nil, now: at(10_000)), "manual answer runs however quiet")
    expect(LiveRunRules.running(sig(), lastSignal: t0, stoppedAt: nil, now: at(89)), "leftover state runs while fresh")
    expect(!LiveRunRules.running(sig(), lastSignal: t0, stoppedAt: nil, now: at(90)), "leftover state stops after 90 s quiet")
    expect(!LiveRunRules.running(sig(course: true), lastSignal: t0, stoppedAt: t0, now: at(1)), "after stop: old 执行中 ignored")
    expect(!LiveRunRules.running(sig(solving: true), lastSignal: at(1), stoppedAt: t0, now: at(1)), "after stop: AI leftover ignored")
    expect(!LiveRunRules.running(sig(prompt: true), lastSignal: at(1), stoppedAt: t0, now: at(1)), "after stop: prompt ignored")
}

// MARK: canStart()
do {
    expect(LiveRunRules.canStart(sig(course: true)), "course start starts a run")
    expect(LiveRunRules.canStart(sig(solving: true)), "作业 / 考试 solve starts a run")
    expect(LiveRunRules.canStart(sig(prompt: true)), "start confirm starts a run")
    expect(LiveRunRules.canStart(sig(manual: true)), "manual 识别本页题目并作答 starts a run")
    expect(!LiveRunRules.canStart(sig()), "leftover state alone never starts a run")
    expect(!LiveRunRules.canStart(sig(loading: true)), "a page load alone never starts a run")
    expect(!LiveRunRules.canStart(sig(reported: false, course: true)), "unreported never starts")
}

// MARK: shouldEnd() / grace
do {
    expect(!LiveRunRules.shouldEnd(idleSince: t0, stopped: false, now: at(7.9), immediate: false), "idle < 8 s keeps the run")
    expect(LiveRunRules.shouldEnd(idleSince: t0, stopped: false, now: at(8), immediate: false), "idle 8 s ends")
    expect(!LiveRunRules.shouldEnd(idleSince: t0, stopped: true, now: at(1.9), immediate: false), "stopped < 2 s keeps")
    expect(LiveRunRules.shouldEnd(idleSince: t0, stopped: true, now: at(2), immediate: false), "stopped 2 s ends")
    expect(LiveRunRules.shouldEnd(idleSince: t0, stopped: false, now: t0, immediate: true), "entering background ends idle at once")
    expect(LiveRunRules.endGrace < 15, "ends before the 15 s keep-alive idle-off suspends the app")
    expect(LiveRunRules.reconcileInterval <= 2, "re-checked every ≤ 2 s")
}

// MARK: tracker state machine
do {
    // Course run finishes without an explicit outcome: idle → ends after the grace.
    var t = LiveAccountTracker(now: t0)
    expect(t.observe(sig(course: true), key: "a", now: t0) == .running, "running")
    expect(t.observe(sig(reported: false), key: "b", now: at(1)) == .idle, "idle within grace")
    expect(t.idleSince == at(1), "idle since recorded")
    expect(t.observe(sig(reported: false), key: "b", now: at(5)) == .idle, "still within grace")
    expect(t.observe(sig(reported: false), key: "b", now: at(9)) == .end(stopped: false), "ends after 8 s")
    // Running again within the grace clears idle.
    var r = LiveAccountTracker(now: t0)
    _ = r.observe(sig(reported: false), key: "x", now: at(1))
    expect(r.observe(sig(course: true), key: "y", now: at(3)) == .running && r.idleSince == nil, "back to running clears idle")
    // Stuck leftover (return trip never came back): ends 90 s after the last change + grace.
    var l = LiveAccountTracker(now: t0)
    expect(l.observe(sig(), key: "k", now: t0) == .running, "leftover fresh runs")
    expect(l.observe(sig(), key: "k", now: at(60)) == .running, "unchanged 60 s still runs")
    expect(l.observe(sig(), key: "k", now: at(91)) == .idle, "quiet 90 s → idle")
    expect(l.observe(sig(), key: "k", now: at(99)) == .end(stopped: false), "→ ends after the grace (never 执行中 forever)")
    // A change keeps the leftover alive.
    var c = LiveAccountTracker(now: t0)
    _ = c.observe(sig(), key: "1", now: t0)
    expect(c.observe(sig(), key: "2", now: at(80)) == .running, "change refreshes")
    expect(c.observe(sig(), key: "2", now: at(160)) == .running, "80 s after the change still runs")
    // Manual stop: old document still 执行中 + AI in flight → ends ~2 s later as stopped.
    var s = LiveAccountTracker(now: t0)
    _ = s.observe(sig(course: true), key: "run", now: t0)
    s.markStopped(at: at(10))
    expect(s.observe(sig(course: true, solving: true), key: "run", now: at(10.5)) == .idle, "stop: old page still 执行中 → idle")
    expect(s.observe(sig(solving: true), key: "loaded", now: at(11)) == .idle, "stop: AI leftover → idle")
    expect(s.observe(sig(solving: true), key: "loaded", now: at(12.6)) == .end(stopped: true), "stop ends ~2 s later as 已停止")
    // Stop, page reloaded (执行中 gone), user starts again → fresh run.
    var f = LiveAccountTracker(now: t0)
    _ = f.observe(sig(course: true), key: "a", now: t0)
    f.markStopped(at: at(1))
    _ = f.observe(sig(course: true), key: "a", now: at(1.2))
    expect(f.stoppedAt != nil, "old 执行中 right after the stop is not a fresh start")
    _ = f.observe(sig(reported: false), key: "b", now: at(1.5))
    expect(f.observe(sig(course: true), key: "c", now: at(5)) == .running && f.stoppedAt == nil, "执行中 after the reset = fresh start")
    // A new solve after a stop (作业 page asked again) = fresh start.
    var n = LiveAccountTracker(now: t0)
    n.markStopped(at: t0)
    n.freshStart(at: at(3))
    expect(n.observe(sig(solving: true), key: "z", now: at(3)) == .running, "fresh solve after stop runs")
    // Entering the background with an idle account ends at once.
    var b = LiveAccountTracker(now: t0)
    _ = b.observe(sig(course: true), key: "a", now: t0)
    expect(b.observe(sig(reported: false), key: "b", now: at(1), immediate: true) == .end(stopped: false), "background: idle ends at once")
    // Explicit end then no change → idle (waitForIdle handled by the controller).
    var w = LiveAccountTracker(now: t0)
    expect(w.observe(sig(reported: false), key: "q", now: t0) == .idle, "never-running account idles")
}

// MARK: dismissal / orphans / signature
do {
    expect(LiveRunRules.dismissal(.completed, quickEnd: true) == 0, "completed + 自动收起 → immediate (after its 3 s)")
    expect(LiveRunRules.dismissal(.stopped, quickEnd: true) <= 5, "已停止 gone within 5 s")
    expect(LiveRunRules.dismissal(.interrupted, quickEnd: false) <= 5, "已中断 gone within 5 s")
    expect(LiveRunRules.dismissal(.failed, quickEnd: true) <= 5, "失败 gone within 5 s")
    expect(LiveRunRules.dismissal(.completed, quickEnd: false) == 240, "自动收起 off keeps 已完成 as chosen")
    expect(LiveRunRules.orphans(["a", "b", "c"], owned: "b") == ["a", "c"], "orphans = all but the owned")
    expect(LiveRunRules.orphans(["a", "b"], owned: nil) == ["a", "b"], "no run → every activity is an orphan")
    expect(LiveRunRules.orphans([], owned: "a").isEmpty, "none")
    let base = LiveRunRules.signature(running: true, kind: "课程", step: "第 1 个 · 视频", chapterTitle: "1.1", chapterDone: 1, chapterTotal: 9,
                                      waiting: false, url: "u", signals: sig(course: true))
    let same = LiveRunRules.signature(running: true, kind: "课程", step: "第 1 个 · 视频", chapterTitle: "1.1", chapterDone: 1, chapterTotal: 9,
                                      waiting: false, url: "u", signals: sig(course: true))
    let step = LiveRunRules.signature(running: true, kind: "课程", step: "第 2 个 · 视频", chapterTitle: "1.1", chapterDone: 1, chapterTotal: 9,
                                      waiting: false, url: "u", signals: sig(course: true))
    let url = LiveRunRules.signature(running: true, kind: "课程", step: "第 1 个 · 视频", chapterTitle: "1.1", chapterDone: 1, chapterTotal: 9,
                                     waiting: false, url: "v", signals: sig(course: true))
    expect(base == same, "same state same signature")
    expect(base != step && base != url, "step / page change is a signal")
}

// MARK: 后台中断提示 progress rules
do {
    let v1 = LiveVideo(position: 100, duration: 900, rate: 1.5, paused: false, at: t0)
    var v2 = v1
    v2.at = at(20)
    expect(!LivePause.beatIsProgress(old: v1, new: v2), "a beat with the same position is not progress (34 counted it)")
    var v3 = v1
    v3.position = 130
    expect(LivePause.beatIsProgress(old: v1, new: v3), "moving video is progress")
    expect(!LivePause.beatIsProgress(old: v1, new: nil), "beat without video is not progress")
    expect(LivePause.beatIsProgress(old: nil, new: v1), "first playing video is progress")
    var paused = v1
    paused.paused = true
    expect(!LivePause.beatIsProgress(old: nil, new: paused), "first paused video is not progress")
    expect(LivePause.videoMark(v1) == LivePause.videoMark(v2), "timestamp alone does not change the mark")
    expect(LivePause.videoMark(v1) != LivePause.videoMark(v3), "position changes the mark")
    expect(LivePause.willSuspend(backgroundTimeRemaining: 28), "finite background time → will be suspended")
    expect(!LivePause.willSuspend(backgroundTimeRemaining: .greatestFiniteMagnitude), "audio keep-alive → not suspended")
    expect(!LivePause.willSuspend(backgroundTimeRemaining: .infinity), "infinite → not suspended")
    expect(LivePause.backgroundCheck < LivePause.stallAfter, "background stall check well under the stall time")
    expect(LivePause.stalled(inBackground: true, lastProgress: t0, now: at(45), requestInFlight: false), "stalled 45 s")
    expect(!LivePause.stalled(inBackground: false, lastProgress: t0, now: at(450), requestInFlight: false), "foreground never paused")
    expect(LivePause.staleDate(now: t0, enabled: true, finished: false) == at(45), "staleDate on every running update")
    expect(LivePause.staleDate(now: t0, enabled: true, finished: true) == nil, "final state never stale")
    expect(LivePause.shows(enabled: true, finished: false, isStale: true, reported: false), "stale running → 已暂停")
    expect(LivePause.shows(enabled: true, finished: false, isStale: false, reported: true), "app-reported → 已暂停")
    expect(!LivePause.shows(enabled: false, finished: false, isStale: true, reported: true), "switch off → never")
    expect(!LivePause.shows(enabled: true, finished: true, isStale: true, reported: true), "finished → never")
    expect(LivePause.line == "已暂停 · 回到 uXueScript 继续", "paused line wording")
}

// MARK: 1.2 (35) 「混音播放（实验）」 policy — switch off = nothing happens (1.2 (34) behaviour)
do {
    for running in [false, true] {
        expect(!MixPlaybackPolicy.active(enabled: false, running: running), "switch off → never active (running \(running))")
        expect(MixPlaybackPolicy.transition(wasActive: false, nowActive: MixPlaybackPolicy.active(enabled: false, running: running)) == .none,
               "switch off → no transition, nothing touched (running \(running))")
        expect(!MixPlaybackPolicy.needsReassert(active: MixPlaybackPolicy.active(enabled: false, running: running),
                                                category: "AVAudioSessionCategorySoloAmbient", mixesWithOthers: false),
               "switch off → never re-asserts the session (running \(running))")
    }
    expect(MixPlaybackPolicy.active(enabled: true, running: true) && !MixPlaybackPolicy.active(enabled: true, running: false), "on only while running")
    expect(MixPlaybackPolicy.transition(wasActive: false, nowActive: true) == .activate, "start")
    expect(MixPlaybackPolicy.transition(wasActive: true, nowActive: false) == .deactivate, "stop")
    expect(MixPlaybackPolicy.transition(wasActive: true, nowActive: true) == .none, "no repeat")
    expect(MixPlaybackPolicy.needsReassert(active: true, category: "AVAudioSessionCategoryPlayback", mixesWithOthers: false), "lost mix → re-assert")
    expect(MixPlaybackPolicy.needsReassert(active: true, category: "AVAudioSessionCategoryAmbient", mixesWithOthers: true), "other category → re-assert")
    expect(!MixPlaybackPolicy.needsReassert(active: true, category: "AVAudioSessionCategoryPlayback", mixesWithOthers: true), "already mixing → nothing")
    var limiter = MixPlaybackPolicy.Limiter()
    expect(limiter.allow(at: t0), "first re-assert")
    expect(!limiter.allow(at: at(0.5)), "< 1 s apart refused (no tight loop)")
    var allowed = 1
    for i in 1...9 where limiter.allow(at: at(Double(i) * 1.05)) { allowed += 1 }
    expect(allowed == MixPlaybackPolicy.maxInWindow, "at most \(MixPlaybackPolicy.maxInWindow) per 10 s (\(allowed) within 9.5 s)")
    expect(limiter.allow(at: at(60)), "allowed again later")
    expect(MixPlaybackPolicy.checkInterval >= 5, "periodic check is not a tight loop")
}

// MARK: 1.2 (35) 「视频实时进度」 mapping
do {
    let json = #"{"p":false,"t":192.4,"d":940,"r":1.5}"#
    let v = LiveVideo.parseProbe(json, at: t0)
    expect(v != nil && v!.position == 192.4 && v!.duration == 940 && v!.rate == 1.5 && !v!.paused, "probe JSON → video")
    expect(LiveVideo.parseProbe(nil, at: t0) == nil && LiveVideo.parseProbe("null", at: t0) == nil, "no video → nil")
    expect(LiveVideo.parseProbe(#"{"p":true,"t":3,"d":0,"r":1}"#, at: t0) == nil, "no duration (not loaded) → nil")
    expect(LiveVideo.parseProbe(#"{"p":true,"t":9999,"d":60,"r":0}"#, at: t0)?.position == 60, "position clamped, rate 0 → 1")
    expect(LiveVideo.parseProbe(#"{"p":true,"t":9999,"d":60,"r":0}"#, at: t0)?.rate == 1, "rate 0 → 1")
    expect(LiveVideo.parseProbe("garbage", at: t0) == nil, "garbage → nil")
    let playing = LiveVideo(position: 100, duration: 900, rate: 2, paused: false, at: t0)
    expect(abs(playing.estimatedPosition(at: at(10)) - 120) < 1e-9, "estimate advances at the rate between readings")
    expect(playing.estimatedPosition(at: at(10_000)) == 900, "estimate clamped at the end")
    expect(playing.estimatedPosition(at: at(-5)) == 100, "no going back")
    var paused = playing
    paused.paused = true
    expect(paused.estimatedPosition(at: at(30)) == 100, "paused freezes")
    expect(playing.progressText(at: at(10)) == "视频 02:00 / 15:00", "「视频 mm:ss / mm:ss」 (\(playing.progressText(at: at(10))))")
    expect(LiveVideo(position: 3725, duration: 7200, rate: 1, paused: true, at: t0).progressText(at: t0) == "视频 1:02:05 / 2:00:00", "hours")
    expect(abs(playing.fraction(at: at(10)) - 120.0 / 900) < 1e-9, "fraction estimated")
    expect(playing.endsAt == at(400), "ends at (900−100)/2 s")
    expect(paused.endsAt == nil, "paused: no end")
    expect(LiveVideo.needsPush(shown: nil, new: playing), "first reading pushed")
    var later = playing
    later.at = at(2)
    later.position = 104
    expect(!LiveVideo.needsPush(shown: playing, new: later), "on-estimate reading 2 s later not pushed")
    later.at = at(5)
    later.position = 110
    expect(LiveVideo.needsPush(shown: playing, new: later), "at a 倍速 re-pushed every 5 s (position text)")
    var oneX = LiveVideo(position: 100, duration: 900, rate: 1, paused: false, at: t0)
    var oneLater = oneX
    oneLater.at = at(30)
    oneLater.position = 130
    expect(!LiveVideo.needsPush(shown: oneX, new: oneLater), "1×: the timer text runs by itself, no push")
    oneLater.position = 110
    expect(LiveVideo.needsPush(shown: oneX, new: oneLater), "drift ≥ 2 s pushed")
    oneX.paused = true
    expect(LiveVideo.needsPush(shown: oneX, new: oneLater), "play state change pushed")
    expect(LiveVideo.needsPush(shown: oneX, new: nil), "video gone pushed")
    expect(LiveVideo.newer(playing, later) == later && LiveVideo.newer(later, playing) == later, "newer reading wins")
    expect(LiveVideo.probeScript.contains("currentTime") && !LiveVideo.probeScript.contains("currentTime=")
           && !LiveVideo.probeScript.contains(".play(") && !LiveVideo.probeScript.contains(".pause("), "probe only reads")
}

print("LiveRunState tests: \(passed)/\(passed + failed) passed")
if failed > 0 { exit(1) }
