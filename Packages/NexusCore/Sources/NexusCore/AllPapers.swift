import Foundation

/// All papers (the laptop's AllPapers.tsx, backend across.rs `allPapers` through SharedBackend): every paper of every subject's
/// question bank in one list, the ones being worked on first, then each subject's in its bank's order, each with its progress,
/// its markscheme and its last timed sitting. A row opens the paper in its subject's bank. A core from before Dec 7 has no
/// `allPapers` (the screen's way in stays away there).
public enum AllPapers {
    public struct Paper: Identifiable, Hashable, Sendable {
        public var ws: String
        public var wsName: String
        /// the paper's path, as the bank names it (BankView's `paper`)
        public var path: String
        public var title: String
        public var markscheme: Bool
        public var questions: Int
        public var done: Int
        public var sorted: Bool
        public var working: Bool
        public var pinned: Bool
        /// "2026-12-05T…" or nil
        public var lastWritten: String?
        /// nil: never sat timed; false: a sitting going; true: sat timed
        public var satTimed: Bool?
        /// what it is, as the bank says it ("past", "sheet"…)
        public var kind: String
        /// how long its timed sitting took
        public var minutes: Double?
        public var id: String { ws + "|" + path }
        public init(ws: String, wsName: String, path: String, title: String, markscheme: Bool = false, questions: Int = 0, done: Int = 0,
                    sorted: Bool = false, working: Bool = false, pinned: Bool = false, lastWritten: String? = nil, satTimed: Bool? = nil,
                    kind: String = "", minutes: Double? = nil) {
            self.ws = ws; self.wsName = wsName; self.path = path; self.title = title; self.markscheme = markscheme
            self.questions = questions; self.done = done; self.sorted = sorted; self.working = working; self.pinned = pinned
            self.lastWritten = lastWritten; self.satTimed = satTimed
            self.kind = kind; self.minutes = minutes
        }
    }

    public struct Subject: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var count: Int
        public init(id: String, name: String, count: Int) { self.id = id; self.name = name; self.count = count }
    }

    public struct Listing: Equatable, Sendable {
        public var papers: [Paper]
        public var subjects: [Subject]
        public init(papers: [Paper], subjects: [Subject]) { self.papers = papers; self.subjects = subjects }
        /// the ones being worked on, in the backend's order (latest written first)
        public var working: [Paper] {
            var out: [Paper] = []
            for p in papers where p.working { out.append(p) }
            return out
        }
        /// one subject's papers not being worked on, in its bank's order
        public func rest(_ ws: String) -> [Paper] {
            var out: [Paper] = []
            for p in papers where !p.working && p.ws == ws { out.append(p) }
            return out
        }
    }

    public static func read(_ v: JSONValue) -> Listing {
        var papers: [Paper] = []
        for x in v["papers"]?.array ?? [] {
            guard let ws = x["ws"]?["id"]?.string, let path = x["path"]?.string else { continue }
            let title: String = x["title"]?.string ?? path
            let ms: Bool = present(x["markscheme"])
            var sat: Bool? = nil
            if let s = x["sitting"], present(s) {
                let d: String = s["done"]?.string ?? ""
                sat = !d.isEmpty
            }
            let q: Double = x["questions"]?.number ?? 0
            let done: Double = x["done"]?.number ?? 0
            papers.append(Paper(ws: ws, wsName: x["ws"]?["name"]?.string ?? ws, path: path, title: title, markscheme: ms,
                                questions: Int(q), done: Int(done), sorted: x["sorted"]?.bool == true, working: x["working"]?.bool == true,
                                pinned: x["pinned"]?.bool == true, lastWritten: x["lastWritten"]?.string, satTimed: sat,
                                kind: x["kind"]?.string ?? "", minutes: x["sitting"]?["minutes"]?.number))
        }
        var subjects: [Subject] = []
        for s in v["subjects"]?.array ?? [] {
            guard let id = s["ws"]?["id"]?.string else { continue }
            let n: Double = s["n"]?.number ?? 0
            subjects.append(Subject(id: id, name: s["ws"]?["name"]?.string ?? id, count: Int(n)))
        }
        return Listing(papers: papers, subjects: subjects)
    }

    /// a field that is there: not missing, null, false or empty
    static func present(_ v: JSONValue?) -> Bool {
        guard let v else { return false }
        switch v {
        case .null: return false
        case .bool(let b): return b
        case .string(let t): return !t.isEmpty
        default: return true
        }
    }

    /// "12 papers across 3 subjects", "1 paper"
    public static func lede(_ v: Listing) -> String {
        let n: Int = v.papers.count
        let head: String = n == 1 ? "1 paper" : "\(n) papers"
        return v.subjects.count > 1 ? "\(head) across \(v.subjects.count) subjects" : head
    }

    /// a row's line: "4 of 12 done · sat timed", "questions not sorted yet"
    public static func line(_ p: Paper) -> String {
        var out: String = p.sorted ? "\(p.done) of \(p.questions) done" : "questions not sorted yet"
        if let s = p.satTimed { out += s ? " · sat timed" : " · timed, going" }
        if p.markscheme { out += " · markscheme" }
        return out
    }
}
