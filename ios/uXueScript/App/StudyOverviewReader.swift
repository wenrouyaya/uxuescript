import Foundation
import WebKit

/// 1.2 Beta (30): local store of 「学习总览」 per account (Application Support, this device only).
@MainActor
final class StudyOverviewStore: ObservableObject {
    static let shared = StudyOverviewStore()

    @Published private(set) var snapshots: [UUID: StudyOverviewSnapshot] = [:]

    private init() {
        snapshots = Self.load()
    }

    private static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("uXueScript", isDirectory: true).appendingPathComponent("study-overview.json")
    }

    func snapshot(_ id: UUID) -> StudyOverviewSnapshot? { snapshots[id] }

    func set(_ snapshot: StudyOverviewSnapshot, for id: UUID) {
        snapshots[id] = snapshot
        save()
    }

    func clear() {
        snapshots = [:]
        if let url = Self.fileURL { try? FileManager.default.removeItem(at: url) }
    }

    private static func load() -> [UUID: StudyOverviewSnapshot] {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: StudyOverviewSnapshot].self, from: data) else { return [:] }
        var result: [UUID: StudyOverviewSnapshot] = [:]
        for (key, value) in decoded { if let id = UUID(uuidString: key) { result[id] = value } }
        return result
    }

    private func save() {
        guard let url = Self.fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoded = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.key.uuidString, $0.value) })
        if let data = try? JSONEncoder().encode(encoded) { try? data.write(to: url, options: .atomic) }
    }
}

/// 1.2 Beta (30): reads 「学习总览」 once per tap of 「刷新」 with its OWN hidden WKWebView (same idea as
/// DeepSeek/DeepSeekWeb.swift), created on demand and released afterwards. It shares the account's
/// website data store (`WKWebsiteDataStore(forIdentifier:)`, the account's cookies) but never touches
/// the course web view, its configuration, navigation or user agent. Every page is opened as a
/// top-level read-only load; every script is wrapped in try/catch and only reads list rows; each load
/// has a timeout and the whole read gives up on the first error (the previous result stays).
@MainActor
final class StudyOverviewReader: NSObject, WKNavigationDelegate {
    enum ReadError: Error { case timeout, loadFailed, notLoggedIn, nothingRead }

    private var webView: WKWebView?
    private var pendingLoad: ReadOnce<Bool>?

    static let pageTimeout: TimeInterval = 15
    static let pause: UInt64 = 500_000_000

    func read(accountID: UUID) async -> Result<StudyOverviewSnapshot, ReadError> {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: accountID)
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768), configuration: configuration)
        view.customUserAgent = AppInfo.desktopUserAgent
        view.navigationDelegate = self
        webView = view
        defer {
            view.stopLoading()
            view.navigationDelegate = nil
            webView = nil
        }
        logInfo("[学习总览] 开始读取（单独的隐藏网页，不影响课程页）")
        guard await load("https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&rss=1"),
              let text = await evaluate("document.body ? document.body.innerText : ''") else {
            return .failure(.loadFailed)
        }
        let courses = StudyOverviewParse.courses(json: text)
        guard !courses.isEmpty else {
            return .failure(text.contains("channelList") ? .nothingRead : .notLoggedIn)
        }
        var items: [StudyOverviewItem] = []
        var skipped = 0
        for course in courses {
            try? await Task.sleep(nanoseconds: Self.pause)
            let middle = "https://mooc1.chaoxing.com/visit/stucoursemiddle?courseid=\(course.courseId)&clazzid=\(course.classId)&vc=1&cpi=\(course.cpi)&ismooc2=1&v=2"
            guard await load(middle), let raw = await evaluate(Self.middleScript),
                  let tokens = Self.object(raw), tokens["ok"] as? Bool == true else {
                skipped += 1
                continue
            }
            let progress = StudyOverviewParse.progress(tokens["text"] as? String ?? "")
            items.append(StudyOverviewItem(kind: .course, name: course.name, course: nil, progress: progress, deadline: nil,
                                           status: progress.map { $0 >= 1 ? "已完成" : "进行中" } ?? "进度未读到"))
            let workEnc = tokens["workEnc"] as? String ?? ""
            let examEnc = tokens["examEnc"] as? String ?? ""
            if !workEnc.isEmpty {
                try? await Task.sleep(nanoseconds: Self.pause)
                let url = "https://mooc1.chaoxing.com/mooc-ans/mooc2/work/list?courseId=\(course.courseId)&classId=\(course.classId)&cpi=\(course.cpi)&ut=s&enc=\(Self.query(workEnc))"
                if await load(url), let rows = await evaluate(Self.workScript),
                   let parsed = StudyOverviewParse.rows(json: rows, kind: .homework, course: course.name) {
                    items += parsed
                } else {
                    skipped += 1
                }
            }
            if !examEnc.isEmpty {
                try? await Task.sleep(nanoseconds: Self.pause)
                let url = "https://mooc1.chaoxing.com/exam-ans/mooc2/exam/exam-list?courseid=\(course.courseId)&clazzid=\(course.classId)&cpi=\(course.cpi)&ut=s&enc=\(Self.query(examEnc))"
                if await load(url), let rows = await evaluate(Self.examScript),
                   let parsed = StudyOverviewParse.rows(json: rows, kind: .exam, course: course.name) {
                    items += parsed
                } else {
                    skipped += 1
                }
            }
        }
        let courseItems = items.filter { $0.kind == .course }
        guard !courseItems.isEmpty else { return .failure(.nothingRead) }
        // 未完成: courses not at 100 %, plus the open homework / exams.
        let open = items.filter { $0.kind != .course || ($0.progress ?? 0) < 1 }
        logInfo("[学习总览] 读取完成：课程 \(courseItems.count) 门，未完成作业 \(open.filter { $0.kind == .homework }.count) 项、考试 \(open.filter { $0.kind == .exam }.count) 项\(skipped > 0 ? "，\(skipped) 个列表未读到" : "")")
        return .success(StudyOverviewSnapshot(items: open, updatedAt: Date(), skippedCourses: skipped))
    }

    // MARK: Read-only scripts (try/catch; list rows only — never names / 学号 / phone)

    /// Hidden inputs workEnc / examEnc of the course page + the 「已完成任务点 N/M」 text only.
    private static let middleScript = """
    (function () { try {
      function v(id) { var el = document.getElementById(id); return el && el.value ? String(el.value) : ""; }
      var m = (document.body ? document.body.innerText : "").match(/已完成任务点[:：]?\\s*\\d+\\s*\\/\\s*\\d+/);
      return JSON.stringify({ ok: true, workEnc: v("workEnc"), examEnc: v("examEnc"), text: m ? m[0] : "" });
    } catch (e) { return JSON.stringify({ ok: false }); } })()
    """

    private static let workScript = """
    (function () { try {
      var rows = [];
      document.querySelectorAll('li[onclick*="goTask"]').forEach(function (li) {
        var label = li.getAttribute("aria-label") || "";
        var parts = label.split(" ; ");
        var title = parts[0] || (li.querySelector(".overHidden2, .fl") || {}).textContent || "";
        var status = parts.length > 1 ? parts[parts.length - 1] : ((li.querySelector(".status") || {}).textContent || "");
        var time = (li.querySelector(".time, .toTime, .fr") || {}).textContent || "";
        rows.push({ title: String(title), status: String(status), time: String(time) });
      });
      return JSON.stringify({ ok: true, rows: rows });
    } catch (e) { return JSON.stringify({ ok: false }); } })()
    """

    private static let examScript = """
    (function () { try {
      var rows = [];
      document.querySelectorAll("li").forEach(function (li) {
        var t = li.querySelector(".right-content .overHidden2");
        if (!t) return;
        var s = li.querySelector(".right-content .status");
        var time = li.querySelector(".time, .span_tip");
        rows.push({ title: t.textContent || "", status: s ? s.textContent || "" : "", time: time ? time.textContent || "" : "" });
      });
      return JSON.stringify({ ok: true, rows: rows });
    } catch (e) { return JSON.stringify({ ok: false }); } })()
    """

    private static func query(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    private static func object(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    // MARK: Loading (resume-once boxes, like DeepSeekWeb)

    private func load(_ address: String) async -> Bool {
        guard let webView, let url = URL(string: address) else { return false }
        finishLoad(false)
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let once = ReadOnce(continuation)
            MainActor.assumeIsolated {
                self.pendingLoad = once
                _ = webView.load(URLRequest(url: url))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.pageTimeout) {
                MainActor.assumeIsolated {
                    guard self.pendingLoad === once else { return }
                    self.webView?.stopLoading()
                    self.finishLoad(false)
                }
            }
        }
    }

    private func finishLoad(_ ok: Bool) {
        let once = pendingLoad
        pendingLoad = nil
        once?.resume(ok)
    }

    private func evaluate(_ script: String) async -> String? {
        guard let webView else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let once = ReadOnce(continuation)
            MainActor.assumeIsolated {
                webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                    switch result {
                    case .success(let value): once.resume(value as? String)
                    case .failure: once.resume(nil)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { once.resume(nil) }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        finishLoad(true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        finishLoad(false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView else { return }
        finishLoad(false)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        // Web pages only: no app links / other URL schemes are ever opened from here.
        return scheme == "https" || scheme == "http" || scheme == "about" ? .allow : .cancel
    }
}

private final class ReadOnce<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
