import XCTest

/// SIMULATOR SMOKE ONLY (branch ios-smoke-b31, never shipped): real taps on the 课程 web page,
/// re-tap 课程 → cover, 设置 root → every sub-page opens (icons animate while scrolling / on a tap),
/// 「全部动画」 off → sub-switches greyed with their values kept → on again, 学习总览 switch on → the
/// 进度 tab shows the 学习总览 card → tap opens it.
final class SmokeUITests: XCTestCase {
    let out = ProcessInfo.processInfo.environment["SMOKE_OUT"] ?? NSTemporaryDirectory()
    var app: XCUIApplication!
    var failures: [String] = []

    func note(_ s: String) {
        let line = "UI \(String(format: "%.1f", ProcessInfo.processInfo.systemUptime)) \(s)\n"
        print(line, terminator: "")
        let url = URL(fileURLWithPath: out).appendingPathComponent("ui.txt")
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? Data(line.utf8).write(to: url) }
    }

    func check(_ ok: Bool, _ what: String) {
        note("CHECK \(ok ? "PASS" : "FAIL") \(what)")
        if !ok { failures.append(what) }
    }

    func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        try? s.pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func value(_ e: XCUIElement) -> String { e.exists ? String(describing: e.value ?? "nil") : "-" }

    @discardableResult
    func reveal(_ e: XCUIElement) -> Bool {
        var n = 0
        while !(e.exists && e.isHittable) && n < 8 {
            app.swipeUp()
            usleep(500_000)
            n += 1
        }
        return e.exists && e.isHittable
    }

    func tapSwitch(_ e: XCUIElement) {
        // The switch sits at the row's trailing edge.
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        usleep(800_000)
    }

    func back() {
        let b = app.navigationBars.buttons.firstMatch
        if b.exists { b.tap() }
        sleep(1)
    }

    func testSmoke() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchEnvironment["UXS_SMOKE"] = "ui"
        app.launch()
        sleep(16)
        shot("u01-cover")
        let enter = app.buttons["进入课程"]
        check(enter.waitForExistence(timeout: 10), "cover shows 进入课程")
        if enter.exists { enter.tap() }
        sleep(3)
        check(!app.buttons["进入课程"].exists, "进入课程 hides the cover")
        // 课程 tap works (real touches on the web page).
        for (i, p) in [(0.5, 0.3), (0.5, 0.5), (0.3, 0.65), (0.7, 0.4), (0.5, 0.2)].enumerated() {
            app.coordinate(withNormalizedOffset: CGVector(dx: p.0, dy: p.1)).tap()
            usleep(800_000)
            note("web tap \(i + 1) state=\(app.state.rawValue)")
        }
        check(app.state == .runningForeground, "课程 web taps: app alive")
        shot("u02-web")
        // Repeat-tap 课程 → cover.
        app.tabBars.buttons["课程"].tap()
        sleep(2)
        check(app.buttons["进入课程"].exists, "re-tap 课程 returns to the cover")
        shot("u03-retap-cover")
        if app.buttons["进入课程"].exists { app.buttons["进入课程"].tap() }
        sleep(2)

        // 设置 root: 8 rows, each sub-page opens.
        app.tabBars.buttons["设置"].tap()
        sleep(3)
        shot("u04-settings-root")
        let pages: [(String, String)] = [("account", "账号"), ("run", "运行"), ("ai", "AI"), ("motion", "动画"),
                                         ("liveActivity", "实时活动"), ("welcome", "欢迎区与外观"), ("privacy", "隐私与数据"), ("about", "关于")]
        for (id, title) in pages {
            let row = app.buttons["settings.\(id)"]
            if !(row.exists && row.isHittable) { reveal(row) }
            check(row.exists, "root row \(title) exists")
            guard row.exists else { continue }
            row.tap()
            sleep(2)
            check(app.navigationBars[title].exists, "sub-page \(title) opens")
            // Icons animate as rows scroll into view; a fast scroll and a badge tap must not crash.
            app.swipeUp(velocity: .fast)
            usleep(700_000)
            app.swipeDown(velocity: .fast)
            usleep(700_000)
            shot("u05-page-\(id)")
            check(app.state == .runningForeground, "\(title): alive after scrolling (icons animating)")
            back()
            check(app.navigationBars["设置"].exists, "back to 设置 from \(title)")
        }

        // 动画: 「全部动画」 master.
        app.buttons["settings.motion"].tap()
        sleep(2)
        let master = app.switches["全部动画"]
        let lively = app.switches["灵动文字动画"]
        check(value(master) == "1", "全部动画 default on (\(value(master)))")
        let livelyBefore = value(lively)
        check(livelyBefore == "1", "灵动文字动画 default on (\(livelyBefore))")
        tapSwitch(master)
        sleep(1)
        check(value(master) == "0", "全部动画 turned off (\(value(master)))")
        check(lively.exists && !lively.isEnabled, "sub-switch greyed while master off (enabled=\(lively.exists ? lively.isEnabled : true))")
        check(value(lively) == livelyBefore, "sub-switch keeps its value (\(value(lively)))")
        shot("u06-master-off")
        tapSwitch(master)
        sleep(1)
        check(value(master) == "1", "全部动画 back on (\(value(master)))")
        check(lively.isEnabled && value(lively) == livelyBefore, "sub-switch restored (\(value(lively)))")
        let iconMotion = app.switches["图标动效"]
        if !(iconMotion.exists && iconMotion.isHittable) { reveal(iconMotion) }
        check(value(iconMotion) == "1", "图标动效 default on (\(value(iconMotion)))")
        back()

        // 运行: turn 学习总览 on (real tap).
        app.buttons["settings.run"].tap()
        sleep(2)
        let overview = app.switches["学习总览"]
        reveal(overview)
        check(value(overview) == "0", "学习总览 default off (\(value(overview)))")
        if overview.exists && overview.isHittable { tapSwitch(overview) }
        check(value(overview) == "1", "学习总览 switched on (\(value(overview)))")
        shot("u07-overview-on")
        back()

        // 实时活动: 实时题号 default on.
        app.buttons["settings.liveActivity"].tap()
        sleep(2)
        check(value(app.switches["实时题号"]) == "1", "实时题号 default on")
        back()

        // 进度 tab → 学习总览 card → opens.
        app.tabBars.buttons["进度"].tap()
        sleep(3)
        let entry = app.buttons["studyOverviewEntry"]
        check(entry.waitForExistence(timeout: 5), "进度 shows the 学习总览 card")
        shot("u08-progress-overview")
        if entry.exists {
            entry.tap()
            sleep(3)
            check(app.navigationBars["学习总览"].exists, "学习总览 opens from 进度")
            shot("u09-overview")
            if app.buttons["完成"].exists { app.buttons["完成"].tap() }
            sleep(2)
        }
        check(!app.buttons["学习总览"].exists || app.tabBars.buttons["进度"].isSelected, "no 学习总览 in the 课程 toolbar")

        // 课程 again: re-tap → cover, more web taps.
        app.tabBars.buttons["课程"].tap()
        sleep(2)
        if !app.buttons["进入课程"].exists { app.tabBars.buttons["课程"].tap(); sleep(2) }
        check(app.buttons["进入课程"].exists, "cover again")
        app.buttons["进入课程"].tap()
        sleep(2)
        check(!app.buttons["学习总览"].exists, "课程 toolbar has no 学习总览 button")
        for p in [(0.5, 0.35), (0.4, 0.55), (0.6, 0.25)] {
            app.coordinate(withNormalizedOffset: CGVector(dx: p.0, dy: p.1)).tap()
            usleep(800_000)
        }
        sleep(2)
        shot("u10-final")
        check(app.state == .runningForeground, "app still running at the end")
        note("FAILURES \(failures.count): \(failures)")
        XCTAssertTrue(failures.isEmpty, "smoke checks failed: \(failures)")
    }
}
