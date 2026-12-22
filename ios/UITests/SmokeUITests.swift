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

    /// The tab bar may be minimised (「滑动收纳底栏」) after scrolling: scroll back up / tap it to restore.
    func tab(_ name: String) {
        var n = 0
        while !app.tabBars.buttons[name].exists && n < 4 {
            app.swipeDown()
            usleep(600_000)
            if !app.tabBars.buttons[name].exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.95)).tap()
                usleep(800_000)
            }
            n += 1
        }
        note("tab \(name) exists=\(app.tabBars.buttons[name].exists) after \(n) restores")
        if app.tabBars.buttons[name].exists { app.tabBars.buttons[name].tap() }
    }

    func back() {
        let b = app.navigationBars.buttons.firstMatch
        if b.exists { b.tap() }
        sleep(1)
    }

    /// 1.2 (31, user IMG_0351): the confirm card hugs its content; a long message caps at 75 %.
    func testConfirmCardSize() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchEnvironment["UXS_SMOKE"] = "confirm"
        app.launch()
        let card = app.descendants(matching: .any)["confirmCard"]
        check(card.waitForExistence(timeout: 70), "confirm card shown")
        sleep(2)
        // The short card has no title (「uXueScript」); the long one is 「长说明」.
        let firstTitle = app.descendants(matching: .any)["confirmCard.title"].label
        note("first card title=\(firstTitle)")
        check(firstTitle == "uXueScript", "first card is the short one (title \(firstTitle))")
        shot("c01-confirm-short")
        let screen = app.windows.firstMatch.frame
        let title = app.descendants(matching: .any)["confirmCard.title"]
        let message = app.descendants(matching: .any)["confirmCard.message"]
        let cancel = app.buttons["取消"]
        let ok = app.buttons["开始"]
        let c = card.frame, m = message.frame, b = cancel.frame, t = title.frame
        note("CARD short screen=\(screen) card=\(c) title=\(t) message=\(m) cancel=\(b) start=\(ok.frame)")
        let gap = b.minY - m.maxY
        let content = t.height + m.height + b.height + 14 * 2 + 20 * 2
        check(c.height <= screen.height * 0.75 + 1, "short card ≤ 75 % (\(Int(c.height)) of \(Int(screen.height)))")
        check(gap >= 0 && gap <= 30, "buttons right below the text (gap \(Int(gap)) pt)")
        check(abs(c.height - content) <= 24, "card height = content (\(Int(c.height)) vs \(Int(content)))")
        check(b.height >= 40 && b.height <= 56, "button height ~50 pt (\(Int(b.height)))")
        check(abs(c.midY - screen.midY) <= 40, "card centred (\(Int(c.midY)) vs \(Int(screen.midY)))")
        if cancel.exists { cancel.tap() }
        sleep(5)
        check(card.waitForExistence(timeout: 10), "long confirm card shown")
        sleep(2)
        shot("c02-confirm-long")
        let c2 = card.frame, b2 = app.buttons["取消"].frame
        note("CARD long card=\(c2) cancel=\(b2)")
        check(c2.height <= screen.height * 0.75 + 1 && c2.height >= screen.height * 0.5, "long card capped at 75 % (\(Int(c2.height)))")
        check(app.buttons["取消"].isHittable && b2.maxY <= c2.maxY, "long card buttons visible")
        if app.buttons["取消"].exists { app.buttons["取消"].tap() }
        sleep(1)
        note("FAILURES confirm \(failures.count): \(failures)")
        XCTAssertTrue(failures.isEmpty, "confirm card checks failed: \(failures)")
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
        tab("设置")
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
        tab("进度")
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

        // 课程 again: re-tap → cover, more web taps.
        tab("课程")
        sleep(2)
        if !app.buttons["进入课程"].exists { tab("课程"); sleep(2) }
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
