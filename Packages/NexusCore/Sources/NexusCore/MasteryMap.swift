import Foundation

/// A subject's mastery map as the shared backend gives it (nexus desktop/backend/src/mastery.rs `studyMastery`, the laptop's
/// Study › Mastery, desktop/src/screens/study/masterymap.ts): one row per unit of the syllabus joining its class status, Learn's
/// lessons and checks, the bank's questions, its cards, when it was last practised and how solid it is overall. A unit that felt
/// hard in a paper sat in the last 30 days ("How did it go?") carries `felt` and counts as weak.
public struct MasteryMap: Equatable, Sendable {
    public struct Unit: Identifiable, Equatable, Sendable {
        public var code: String
        public var title: String
        public var status: String
        public var score: Double?
        public var level: String
        public var lessonsDone: Int, lessons: Int, checksOk: Int, checks: Int
        /// the next lesson to learn (id, title)
        public var nextLesson: String?
        public var nextLessonTitle: String
        public var questions: Int, questionsDone: Int, hard: Int, review: Int
        public var cards: Int, cardsSeen: Int
        public var held: Double?
        public var days: Int?
        /// the subject's own marked practice on it (Paper 1, practice papers): questions tried, the share right
        public var papersTried: Int
        public var papersRight: Double?
        /// felt hard in this paper on this day
        public var feltPaper: String?
        public var feltDate: String?
        public var id: String { code }

        /// questions not tried yet (the row's "N to try")
        public var toTry: Int { max(0, questions - questionsDone - hard - review) }
    }

    public var id: String
    public var name: String
    public var units: [Unit]
    public var nowLabel: String
    public var nowWhy: String
    /// the weakest units a Paper 1 drill asks from (Physics' 1A questions), empty for a subject without one
    public var drill: [String]

    public init(_ v: JSONValue) {
        func int(_ x: JSONValue?) -> Int { Int(x?.number ?? 0) }
        id = v["id"]?.string ?? ""
        name = v["name"]?.string ?? ""
        nowLabel = v["now"]?["label"]?.string ?? ""
        nowWhy = v["now"]?["why"]?.string ?? ""
        drill = (v["drill"]?["units"]?.array ?? []).compactMap(\.string)
        units = (v["units"]?.array ?? []).map { u in
            let l = u["learn"], b = u["bank"], c = u["cards"], f = u["felt"], p = u["practice"]
            let next = l?["next"]?["id"]?.string
            return Unit(code: u["code"]?.string ?? "", title: u["title"]?.string ?? "", status: u["status"]?.string ?? "",
                        score: u["score"]?.number, level: u["level"]?.string ?? "none",
                        lessonsDone: int(l?["done"]), lessons: int(l?["total"]), checksOk: int(l?["ok"]), checks: int(l?["of"]),
                        nextLesson: next, nextLessonTitle: l?["next"]?["title"]?.string ?? "",
                        questions: int(b?["questions"]), questionsDone: int(b?["done"]), hard: int(b?["hard"]), review: int(b?["review"]),
                        cards: int(c?["count"]), cardsSeen: int(c?["seen"]), held: c?["held"]?.number,
                        days: u["days"]?.number.map { Int($0) },
                        papersTried: int(p?["tried"]), papersRight: p?["right"]?.number,
                        feltPaper: f?["paper"]?.string, feltDate: f?["date"]?.string)
        }
    }

    /// units done (or partly) in class, and how many of them are strong: the page's lede
    public var taught: [Unit] { units.filter { $0.status == "done" || $0.status == "partial" } }

    public static let levelWord: [String: String] = ["none": "not started", "weak": "shaky", "ok": "getting there", "strong": "strong"]
    public static let statusWord: [String: String] = ["done": "Done in class", "partial": "Partly in class", "not-yet": "Not yet in class"]

    /// "today", "yesterday", "4 days ago", "never"
    public static func ago(_ days: Int?) -> String {
        guard let d = days else { return "never" }
        return d <= 0 ? "today" : d == 1 ? "yesterday" : "\(d) days ago"
    }

    /// how the unit went in Paper 1 or practice papers: "papers 60%", nil when none was tried
    public static func papersWords(_ u: Unit) -> String? {
        guard u.papersTried > 0 else { return nil }
        guard let r = u.papersRight else { return "papers \(u.papersTried) tried" }
        return "papers \(Int((r * 100).rounded()))%"
    }

    /// the felt-hard mark's words: "Felt hard in Paper 2 on 2026-12-05: it counts as weak for a month"
    public static func feltWords(_ u: Unit) -> String? {
        guard let paper = u.feltPaper else { return nil }
        let on = (u.feltDate ?? "").isEmpty ? "" : " on \(u.feltDate ?? "")"
        return "Felt hard in \(paper.isEmpty ? "a paper" : paper)\(on): it counts as weak for a month"
    }
}
