import Foundation

/// Port of src-tauri/src/core/url.rs: classifies Chaoxing URLs by subdomain and path.
enum PageType: String {
    case course = "Course"
    case work = "Work"
    case exam = "Exam"
    case courseOverview = "CourseOverview"
    case login = "Login"
    case mainSpace = "MainSpace"
    case other = "Other"
    case unknown = "Unknown"
}

enum URLClassifier {
    private static let examPaths: Set<String> = [
        "/exam-ans/exam/test/reVersionTestStartNew",
        "/mooc-ans/exam/test/reVersionTestStartNew",
        "/exam-ans/mooc2/exam/preview",
        "/mooc-ans/mooc2/exam/preview",
    ]

    static func classify(_ url: URL?) -> PageType {
        guard let url else { return .unknown }
        let host = (url.host ?? "").lowercased()
        if host == "cldisk.com" || host.hasSuffix(".cldisk.com") { return .other }
        if host != "chaoxing.com" && !host.hasSuffix(".chaoxing.com") { return .unknown }

        let sub = host.split(separator: ".", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        // URL.path decodes percent escapes; the Rust url crate keeps them, so use the raw path.
        let path = rawPath(url)
        if examPaths.contains(path) { return .exam }
        if path == "/mooc-ans/mooc2/work/dowork" { return .work }
        if sub == "i" { return .mainSpace }
        if sub == "mooc1" && path.hasPrefix("/mycourse/") { return .course }
        if sub == "mooc2-ans" { return .courseOverview }
        if sub == "passport2" && path.hasPrefix("/login") { return .login }
        return .other
    }

    static func rawPath(_ url: URL) -> String {
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            let path = components.percentEncodedPath
            return path.isEmpty ? "/" : path
        }
        return url.path.isEmpty ? "/" : url.path
    }
}
