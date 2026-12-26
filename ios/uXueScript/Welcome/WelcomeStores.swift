import Foundation
import SwiftUI
import QuartzCore

/// Single source of truth for which layer is in front (welcome / workspace) and the greeting of the
/// current welcome entry. Changing it never touches AppModel's sessions or the TabView selection.
@MainActor
final class LayerModel: ObservableObject {
    static let shared = LayerModel()

    @Published private(set) var state = LayerState()
    @Published private(set) var greetingLine = ""
    private var greetedEntry = -1
    private var launched = false
    /// App-entry intros the welcome view has already played (not published; the view re-renders
    /// through its own intro state when it changes). Survives the welcome view being unmounted.
    var playedIntro = 0

    var layer: AppLayer { state.layer }
    /// App entries to the welcome area (cold launch / back after the background rule); each one
    /// plays the welcome page's 「欢迎回来」 intro phase once.
    var introEntries: Int { state.introEntries }

    /// False while an app-entry 「欢迎回来」 intro is (about to be) on screen. Launch work that
    /// costs main-thread time (web preload, page pre-warm) waits for it (`whenIntroIdle`).
    private(set) var introIdle = true
    private var idleWaiters: [() -> Void] = []
    private var idleGeneration = 0

    private var enteredFromWelcomeAt: CFTimeInterval = -1

    /// The workspace was entered from the welcome area within the current update (pages use it
    /// to start their entrance just after the welcome's fade).
    var justEnteredFromWelcome: Bool {
        enteredFromWelcomeAt >= 0 && CACurrentMediaTime() - enteredFromWelcomeAt < 0.25
    }

    private init() {}

    func launch(running: Bool, showWelcomePage: Bool = true, showWelcomeIntro: Bool = true) {
        guard !launched else { return }
        launched = true
        state.launch(running: running, showWelcomePage: showWelcomePage, showWelcomeIntro: showWelcomeIntro)
        if state.introEntries > 0 { introBegan() }
        refreshGreeting()
    }

    /// Runs `action` once the intro has finished (at once when none is playing).
    func whenIntroIdle(_ action: @escaping () -> Void) {
        if introIdle {
            action()
        } else {
            idleWaiters.append(action)
        }
    }

    /// An intro is pending / playing. A safety net ends the wait if the welcome page never reports
    /// its end (e.g. it was never drawn).
    func introBegan() {
        introIdle = false
        idleGeneration += 1
        let generation = idleGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + IntroTiming.total(reduceMotion: false) + 2.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, generation == self.idleGeneration else { return }
                self.introFinished()
            }
        }
    }

    /// The welcome page's intro has dissolved (or was skipped / the welcome was left).
    func introFinished() {
        guard !introIdle else { return }
        introIdle = true
        idleGeneration += 1
        let waiters = idleWaiters
        idleWaiters = []
        waiters.forEach { $0() }
    }

    /// 1.7 Beta: select 进度 silently while the welcome page still covers the workspace, so the
    /// page is built in its hidden start state and waits for `enterWorkspace()` to reveal it after
    /// the welcome has collapsed into the island.
    func prepareWorkspaceFromWelcome() {
        guard state.layer == .welcome, AppModel.shared.selectedTab != .progress else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { AppModel.shared.selectedTab = .progress }
    }

    /// A tab switch for 「进去看看」 is committed; the cross-fade starts on the next frames (build 17).
    private var enterPending = false

    /// 「进去看看」/「回去看看」. Coming from the welcome area always opens the 进度 tab.
    ///
    /// Build 17 (transition hitch): build 16 switched the tab (course → 进度) in the SAME update as
    /// the first frame of the cross-fade. That switch is the expensive part of the tap: the 进度 page
    /// is built on its first visit, the 课程 tab's web stage leaves the tab, and the `selectedTab`
    /// publish re-evaluates every view observing AppModel — so the fade's first frame missed its
    /// deadline (the frozen frame at the start of the animation). Now the tab switch is committed
    /// first, while the welcome still covers everything (nothing moves, so the cost is invisible),
    /// and the cross-fade starts `LayerTiming.tabSwitchLead` later (≈ 2 frames). When 进度 is
    /// already selected the fade starts at once. Launch work waiting for the intro is released only
    /// after the fade (never inside the tap).
    func enterWorkspace() {
        guard !enterPending else { return }
        if state.layer == .welcome, AppModel.shared.selectedTab != .progress {
            enterPending = true
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { AppModel.shared.selectedTab = .progress }
            DispatchQueue.main.asyncAfter(deadline: .now() + LayerTiming.tabSwitchLead) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.enterPending = false
                    self.startEnterFade()
                }
            }
        } else {
            startEnterFade()
        }
    }

    private func startEnterFade() {
        var next = state
        let fromWelcome = next.enterWorkspace()
        if fromWelcome { enteredFromWelcomeAt = CACurrentMediaTime() }
        // Short ease-out: the welcome (clock, greeting) is mostly gone before the page's cards
        // come in, so nothing ghosts over 进度 (build 11's 0.55 s spring left the clock visible).
        withAnimation(Motion.toWorkspace) { state = next }
        guard !introIdle else { return }
        let generation = idleGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + LayerTiming.toWorkspace + 0.05) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, generation == self.idleGeneration else { return }
                self.introFinished()
            }
        }
    }

    func showWelcome() {
        withAnimation(Motion.toWelcome) { state.showWelcome() }
        refreshGreeting()
    }

    func didEnterBackground() {
        state.didEnterBackground(at: Date())
    }

    func didBecomeActive(running: Bool, threshold: TimeInterval? = LayerState.welcomeAfterBackground,
                         showIntro: Bool = true) {
        let before = state.introEntries
        state.didBecomeActive(at: Date(), running: running, threshold: threshold, showIntro: showIntro)
        if state.introEntries > before { introBegan() }
        refreshGreeting()
    }

    /// The line for each entry to the welcome area. 1.2 Beta (28): picked at random from the pool of
    /// the time slot (+ weekday / weekend, today's progress, any-time lines) on every launch / entry,
    /// never the last shown line and none of the last few (GreetingHistory in UserDefaults). Picked
    /// once per entry, so it never flickers while shown. Progress comes from the local daily-stats
    /// file only (no AppModel).
    private func refreshGreeting() {
        guard state.layer == .welcome, greetedEntry != state.welcomeEntries else { return }
        greetedEntry = state.welcomeEntries
        let now = Date()
        let context = GreetingContext(date: now, progress: DailyStatsStore.shared.greetingProgress(now: now))
        var history = GreetingHistory.load()
        var rng = SystemRandomNumberGenerator()
        let line = GreetingPicker.pick(for: context, history: history, using: &rng)
        history.record(line)
        history.save()
        if greetingLine != line { greetingLine = line }
    }
}

/// Today's per-account statistics for the welcome card, persisted locally
/// (Application Support/uXueScript/daily-stats.json). Fed only by the app's own events.
@MainActor
final class DailyStatsStore: ObservableObject {
    static let shared = DailyStatsStore()

    @Published private(set) var stats: [UUID: AccountDailyStats] = [:]
    private var saveTask: Task<Void, Never>?

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("uXueScript", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("daily-stats.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode([String: AccountDailyStats].self, from: data) {
            for (key, value) in decoded {
                if let id = UUID(uuidString: key) { stats[id] = value }
            }
        }
    }

    /// Build 18 greeting: anything studied today on any account (≥ 1 min, a chapter or a question).
    func greetingProgress(now: Date = Date()) -> GreetingProgress {
        let studied = stats.values.contains { value in
            let today = value.current(at: now)
            return today.studySeconds >= 60 || today.chapters > 0 || today.questions > 0
        }
        return studied ? .studied : .nothing
    }

    func today(_ id: UUID, now: Date = Date()) -> AccountDailyStats {
        (stats[id] ?? AccountDailyStats(day: AccountDailyStats.dayKey(now))).current(at: now)
    }

    private func update(_ id: UUID, now: Date = Date(), _ change: (inout AccountDailyStats) -> Void) {
        var value = stats[id] ?? AccountDailyStats(day: AccountDailyStats.dayKey(now))
        value.roll(to: now)
        change(&value)
        guard value != stats[id] else { return }
        stats[id] = value
        scheduleSave()
    }

    func addStudy(_ id: UUID, from start: Date, to end: Date) {
        update(id, now: end) { $0.addStudy(from: start, to: end) }
    }

    func addChapters(_ id: UUID, _ count: Int) {
        guard count > 0 else { return }
        update(id) { $0.addChapters(count, at: Date()) }
    }

    func addQuestions(_ id: UUID, _ count: Int) {
        guard count > 0 else { return }
        update(id) { $0.addQuestions(count, at: Date()) }
    }

    func setLast(_ id: UUID, course: String?, chapter: ChapterProgress) {
        let course = course?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !course.isEmpty || !chapter.title.isEmpty || chapter.total > 0 else { return }
        update(id) { stats in
            let old = stats.last
            let sameCourse = course.isEmpty || old?.course == course
            stats.last = LastPosition(
                course: course.isEmpty ? (old?.course ?? "") : course,
                chapter: chapter.title.isEmpty && sameCourse ? (old?.chapter ?? "") : chapter.title,
                completed: chapter.total > 0 ? chapter.completed : (sameCourse ? old?.completed ?? 0 : 0),
                total: chapter.total > 0 ? chapter.total : (sameCourse ? old?.total ?? 0 : 0),
                updatedAt: Date())
        }
    }

    func remove(_ id: UUID) {
        guard stats.removeValue(forKey: id) != nil else { return }
        scheduleSave()
    }

    func removeAll() {
        stats = [:]
        saveNow()
    }

    private func scheduleSave() {
        guard saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self else { return }
            self.saveTask = nil
            self.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        let encoded = Dictionary(uniqueKeysWithValues: stats.map { ($0.key.uuidString, $0.value) })
        do {
            let data = try JSONEncoder().encode(encoded)
            try data.write(to: Self.fileURL, options: .atomic)
        } catch {
            logWarn("今日统计保存失败: \(error.localizedDescription)")
        }
    }
}

/// Build 25: shows the forced 《免责声明与隐私政策》 read (DisclaimerConsent) once the launch intro is
/// over. `pending` is read once at init from UserDefaults; `arm()` is called by RootView after the
/// 「欢迎回来」 intro (LayerModel.whenIntroIdle), so the gate never blocks AppModel.bootstrap, the
/// launch order or the web preload — it only covers the screen until the user agrees.
final class DisclaimerGate: ObservableObject {
    static let shared = DisclaimerGate()

    /// The gate is on screen.
    @Published private(set) var showing = false
    private var pending: Bool
    private var armed = false

    private init() {
        pending = DisclaimerConsent.needsForcedRead(DisclaimerConsent.read())
    }

    /// Called once the launch intro has finished (or at once when none plays).
    func arm() {
        guard !armed else { return }
        armed = true
        if pending && !showing { showing = true }
    }

    /// 「我已阅读并同意」 after the countdown: 1 is saved before the gate goes away.
    func agree() {
        DisclaimerConsent.markSeen()
        pending = false
        if showing { withAnimation(.smooth(duration: 0.3)) { showing = false } }
        logInfo("用户已阅读并同意《免责声明与隐私政策》")
    }

    /// 恢复出厂设置: back to 0, and the gate comes up again (as after a fresh install).
    func resetForFactory() {
        DisclaimerConsent.reset()
        pending = true
        if armed && !showing { showing = true }
    }
}
