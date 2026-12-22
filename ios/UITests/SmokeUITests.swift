import XCTest

/// SIMULATOR SMOKE ONLY (branch ios-smoke-b30, never shipped): real taps on the 课程 web page,
/// 进入课程 / re-tap 课程 → cover, the new 1.2 Beta (30) switches and their defaults, fast scrolls on the
/// native pages (弹性滚动 / 列表瀑布 / 标签页模糊), 学习总览 opens (switch turned on by a real tap).
final class SmokeUITests: XCTestCase {
    let out = ProcessInfo.processInfo.environment["SMOKE_OUT"] ?? NSTemporaryDirectory()
    var app: XCUIApplication!

    func note(_ s: String) {
        let line = "UI \(String(format: "%.1f", ProcessInfo.processInfo.systemUptime)) \(s)\n"
        print(line, terminator: "")
        let url = URL(fileURLWithPath: out).appendingPathComponent("ui.txt")
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: url) }
    }

    func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        try? s.pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func tabInfo(_ tag: String) {
        note("\(tag): state=\(app.state.rawValue) cover=\(app.buttons["进入课程"].exists) 课程tab=\(app.tabBars.buttons["课程"].exists)")
    }

    func value(_ e: XCUIElement) -> String { e.exists ? String(describing: e.value ?? "nil") : "-" }

    /// Scrolls the current page until `e` is hittable (≤ 10 swipes), then back counts are logged.
    @discardableResult
    func reveal(_ e: XCUIElement, up: Bool = true) -> Bool {
        var n = 0
        while e.exists && !e.isHittable && n < 10 {
            if up { app.swipeUp() } else { app.swipeDown() }
            usleep(500_000)
            n += 1
        }
        return e.exists && e.isHittable
    }

    func testSmoke() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchEnvironment["UXS_SMOKE"] = "ui"
        app.launch()
        sleep(16)
        tabInfo("t1 cover")
        shot("u01-cover")
        note("学习总览 toolbar button before switch exists=\(app.buttons["学习总览"].exists)")

        let enter = app.buttons["进入课程"]
        note("进入课程 exists=\(enter.waitForExistence(timeout: 10))")
        if enter.exists { enter.tap() }
        sleep(3)
        tabInfo("t2 entered")
        shot("u02-web")
        for (i, p) in [(0.5, 0.3), (0.5, 0.5), (0.3, 0.65), (0.7, 0.4), (0.5, 0.2)].enumerated() {
            app.coordinate(withNormalizedOffset: CGVector(dx: p.0, dy: p.1)).tap()
            usleep(800_000)
            note("web tap \(i + 1) state=\(app.state.rawValue)")
        }
        sleep(2)
        shot("u03-after-taps")
        let courseTab = app.tabBars.buttons["课程"]
        if courseTab.exists { courseTab.tap() }
        sleep(2)
        tabInfo("t4 re-tap 课程")
        shot("u04-retap-cover")
        if app.buttons["进入课程"].exists { app.buttons["进入课程"].tap() }
        sleep(2)
        tabInfo("t5 进入课程 again")

        // 设置: the new switches and their defaults; fast scrolls (弹性滚动).
        app.tabBars.buttons["设置"].tap()
        sleep(3)
        shot("u05-settings-top")
        let expected: [(String, String)] = [
            ("学习总览", "0"), ("灵动文字动画", "1"), ("数字滚动", "1"), ("数字递增", "1"), ("图标动效", "1"), ("触感反馈", "1"),
            ("液态玻璃运行按钮", "1"), ("进度环动画", "1"), ("弹性滚动", "1"), ("卡片放大进入", "1"), ("按压回弹", "1"),
            ("标签页模糊过渡", "1"), ("完成庆祝", "1"), ("运行中光晕", "1"), ("列表瀑布入场", "1"), ("封面流动背景", "1"),
            ("封面视差", "0"), ("提示模糊弹入", "1"), ("视频进度", "1"), ("分阶段图标", "1"), ("完成后自动收起", "1"),
        ]
        var wrong: [String] = []
        for (title, want) in expected {
            let sw = app.switches[title]
            let got = value(sw)
            note("switch \(title) exists=\(sw.exists) value=\(got) expected=\(want)")
            if got != want { wrong.append(title) }
        }
        note("switch defaults wrong=\(wrong)")
        note("运行完成通知 exists=\(app.switches["运行完成通知"].exists) (must be false)")
        let picker = app.buttons.containing(NSPredicate(format: "label CONTAINS '回到前台时显示欢迎'")).firstMatch
        note("回到前台时显示欢迎 exists=\(picker.exists) label=\(picker.exists ? picker.label : "-")")
        for _ in 0..<3 { app.swipeUp(velocity: .fast); usleep(300_000) }
        sleep(1)
        shot("u06-settings-fast-scrolled")
        for _ in 0..<2 { app.swipeDown(velocity: .fast); usleep(300_000) }
        sleep(1)
        note("after fast scrolls state=\(app.state.rawValue)")

        // Turn 学习总览 on by a real tap.
        let overview = app.switches["学习总览"]
        for _ in 0..<6 where !(overview.exists && overview.isHittable) { app.swipeDown(); usleep(400_000) }
        reveal(overview)
        if overview.exists && overview.isHittable {
            // The switch sits at the row's trailing edge.
            overview.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        sleep(1)
        note("学习总览 after tap value=\(value(overview))")
        shot("u07-overview-on")

        // 使用说明 (zoom transition) opens and closes.
        let guide = app.buttons["使用说明"]
        reveal(guide)
        if guide.exists && guide.isHittable {
            guide.tap()
            sleep(2)
            note("使用说明 nav=\(app.navigationBars["使用说明"].exists)")
            shot("u08-guide")
            app.swipeUp(velocity: .fast)
            sleep(1)
            if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap() }
            sleep(2)
        } else {
            note("使用说明 not hittable")
        }

        // AI 设置: 本地答案缓存 default on.
        app.tabBars.buttons["AI 设置"].tap()
        sleep(3)
        let cache = app.switches["本地答案缓存"]
        reveal(cache)
        note("本地答案缓存 exists=\(cache.exists) value=\(value(cache)) expected=1; 清空 exists=\(app.buttons["清空答案缓存"].exists)")
        shot("u09-ai-cache")

        // Other native tabs (tab blur) then 课程 → 学习总览.
        app.tabBars.buttons["进度"].tap()
        sleep(2)
        shot("u10-progress")
        app.tabBars.buttons["日志"].tap()
        sleep(2)
        app.tabBars.buttons["课程"].tap()
        sleep(2)
        tabInfo("t11 课程 from 日志")
        if app.buttons["进入课程"].exists { app.buttons["进入课程"].tap(); sleep(2) }
        let button = app.buttons["学习总览"]
        note("学习总览 toolbar button exists=\(button.waitForExistence(timeout: 5)) hittable=\(button.exists && button.isHittable)")
        if button.exists && button.isHittable {
            button.tap()
            sleep(3)
            note("学习总览 sheet nav=\(app.navigationBars["学习总览"].exists) 刷新=\(app.buttons["刷新"].exists) segments=\(app.segmentedControls.firstMatch.exists)")
            shot("u11-overview")
            if app.segmentedControls.buttons["作业"].exists { app.segmentedControls.buttons["作业"].tap(); usleep(600_000) }
            if app.segmentedControls.buttons["考试"].exists { app.segmentedControls.buttons["考试"].tap(); usleep(600_000) }
            shot("u12-overview-exam")
            if app.buttons["完成"].exists { app.buttons["完成"].tap() }
            sleep(2)
        }
        // Re-tap 课程 → cover, more web taps.
        if app.tabBars.buttons["课程"].exists { app.tabBars.buttons["课程"].tap() }
        sleep(2)
        tabInfo("t12 re-tap 课程")
        shot("u13-cover-again")
        if app.buttons["进入课程"].exists { app.buttons["进入课程"].tap() }
        sleep(2)
        for p in [(0.5, 0.35), (0.4, 0.55), (0.6, 0.25)] {
            app.coordinate(withNormalizedOffset: CGVector(dx: p.0, dy: p.1)).tap()
            usleep(800_000)
        }
        sleep(2)
        tabInfo("t14 final")
        shot("u14-final")
        XCTAssertEqual(app.state, .runningForeground, "app still running after real taps")
    }
}
