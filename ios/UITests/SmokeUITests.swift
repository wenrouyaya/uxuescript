import XCTest

/// SIMULATOR SMOKE ONLY (branch ios-smoke-b29, never shipped): real taps through the system on the
/// 课程 web page, re-tapping the 「课程」 tab (cover back), 「进入课程」, swipes for 「滑动收纳底栏」, 设置.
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
        let bar = app.tabBars.firstMatch
        let course = bar.buttons["课程"]
        note("\(tag): tabBar exists=\(bar.exists) frame=\(bar.exists ? "\(bar.frame)" : "-") 课程 exists=\(course.exists) hittable=\(course.exists && course.isHittable) state=\(app.state.rawValue) cover=\(app.buttons["进入课程"].exists)")
    }

    func testSmoke() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchEnvironment["UXS_SMOKE"] = "ui"
        app.launch()
        sleep(16)
        tabInfo("t1 cover")
        shot("u01-cover")

        // 「进入课程」 (real tap) hides the cover.
        let enter = app.buttons["进入课程"]
        note("进入课程 exists=\(enter.waitForExistence(timeout: 10))")
        if enter.exists { enter.tap() }
        sleep(3)
        tabInfo("t2 entered")
        shot("u02-web")

        // Real taps on the 课程 web page (the b8–b13 crash path).
        for (i, p) in [(0.5, 0.3), (0.5, 0.5), (0.3, 0.65), (0.7, 0.4), (0.5, 0.2)].enumerated() {
            app.coordinate(withNormalizedOffset: CGVector(dx: p.0, dy: p.1)).tap()
            usleep(800_000)
            note("web tap \(i + 1) state=\(app.state.rawValue)")
        }
        sleep(2)
        tabInfo("t3 after web taps")
        shot("u03-after-taps")

        // F8: re-tap the selected 「课程」 tab while idle → cover back.
        let courseTab = app.tabBars.buttons["课程"]
        if courseTab.exists { courseTab.tap() } else { note("课程 tab button not found") }
        sleep(2)
        tabInfo("t4 re-tap 课程")
        shot("u04-retap-cover")
        if app.buttons["进入课程"].exists { app.buttons["进入课程"].tap() }
        sleep(2)
        tabInfo("t5 进入课程 again")
        shot("u05-web-again")

        // E7: scroll the course web page down (swipe up) and look at the tab bar.
        for _ in 0..<3 {
            app.swipeUp()
            usleep(700_000)
        }
        sleep(2)
        tabInfo("t6 web swiped up x3")
        shot("u06-web-scrolled")
        app.swipeDown()
        sleep(2)
        tabInfo("t7 web swiped down")
        shot("u07-web-back")

        // 设置: native page, tab bar minimize there, the new toggles.
        if app.tabBars.buttons["设置"].exists { app.tabBars.buttons["设置"].tap() } else { note("设置 tab not found") }
        sleep(3)
        tabInfo("t8 settings")
        shot("u08-settings-top")
        app.swipeUp()
        sleep(2)
        tabInfo("t9 settings swiped up")
        shot("u09-settings-scrolled")
        note("toggle 无任务点标记的测验也作答 exists=\(app.switches["无任务点标记的测验也作答"].exists) value=\(app.switches["无任务点标记的测验也作答"].exists ? String(describing: app.switches["无任务点标记的测验也作答"].value) : "-")")
        app.swipeUp()
        sleep(2)
        shot("u10-settings-more")
        note("toggle 滑动收纳底栏 exists=\(app.switches["滑动收纳底栏"].exists) value=\(app.switches["滑动收纳底栏"].exists ? String(describing: app.switches["滑动收纳底栏"].value) : "-")")
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        sleep(2)

        // Back to 课程 from another tab (not a re-tap): page as left; then re-tap → cover.
        if app.tabBars.buttons["课程"].exists { app.tabBars.buttons["课程"].tap() }
        sleep(2)
        tabInfo("t10 课程 from 设置")
        shot("u11-course-from-settings")
        if app.tabBars.buttons["课程"].exists { app.tabBars.buttons["课程"].tap() }
        sleep(2)
        tabInfo("t11 re-tap 课程 again")
        shot("u12-retap2")
        // More real taps on the web page after all that.
        if app.buttons["进入课程"].exists { app.buttons["进入课程"].tap() }
        sleep(2)
        for p in [(0.5, 0.35), (0.4, 0.55), (0.6, 0.25)] {
            app.coordinate(withNormalizedOffset: CGVector(dx: p.0, dy: p.1)).tap()
            usleep(800_000)
        }
        sleep(2)
        tabInfo("t12 final")
        shot("u13-final")
        XCTAssertEqual(app.state, .runningForeground, "app still running after real taps")
    }
}
