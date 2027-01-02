import Foundation

/// The mistake stack, as the laptop's backend answers it (nexus desktop/backend/src/mistakes.rs `mistakeStack`): each bank
/// question marked Hard or Review later, due ones first; Physics Paper 1's wrong answers, each with the day it comes back
/// (`redos`, Dec 22 2026: one Mistakes for every subject); and the mistakes a subject keeps on its own pages (Paper 1 redos,
/// Learn's checks to try again) as counts. Read for a subject's Study shelf, filtered to that subject here (a core from before
/// the laptop's subject filter answers every subject).
public enum MistakeStack {
    public struct Item: Identifiable, Equatable {
        /// "<subject>|<paper>#<q>"
        public var id: String
        public var ws: String
        public var paper: String
        /// the paper's name ("2023 May P2")
        public var title: String
        public var q: String
        /// hard, review or redo (a Paper 1 answer got wrong)
        public var kind: String
        public var why: String?
        public var at: String?
        public var due: Bool
        public var units: [String]
        /// a redo's day to come back
        public var back: String?
        /// a marked answer to a question outside the bank (RedPen): its key; `paper` and `q` are empty and `title` is its name
        public var marked: String?
        public init(id: String, ws: String, paper: String, title: String, q: String, kind: String = "hard", why: String? = nil, at: String? = nil,
                    due: Bool = false, units: [String] = [], back: String? = nil, marked: String? = nil) {
            self.id = id; self.ws = ws; self.paper = paper; self.title = title; self.q = q; self.kind = kind; self.why = why; self.at = at
            self.due = due; self.units = units; self.back = back; self.marked = marked
        }
        /// the row's first line: the question's number, or a marked answer's name
        public var name: String { marked == nil ? QuestionName.of(q) : title.isEmpty ? "Marked answer" : title }
    }

    /// The mistakes a subject keeps on its own page: a count and the laptop's words for them.
    public struct Group: Equatable {
        public var ws: String
        /// redo (the subject's own page's) or learn
        public var kind: String
        public var count: Int
        public var label: String
        public var sub: String
        public init(ws: String, count: Int, label: String, sub: String = "", kind: String = "redo") {
            self.ws = ws; self.count = count; self.label = label; self.sub = sub; self.kind = kind
        }
    }

    public struct Stack: Equatable {
        public var items: [Item]
        public var groups: [Group]
        /// Paper 1 answers got wrong, soonest back first; the due ones are counted in their group already
        public var redos: [Item]
        public init(items: [Item], groups: [Group], redos: [Item] = []) { self.items = items; self.groups = groups; self.redos = redos }
        public var redosDue: Int { redos.filter(\.due).count }
        public var redosLater: Int { redos.count - redosDue }
        /// the groups to list: a redo group whose questions are listed one by one isn't said twice
        public var ownPages: [Group] { redos.isEmpty ? groups : groups.filter { $0.kind != "redo" } }
        public var isEmpty: Bool { items.isEmpty && groups.isEmpty && redos.isEmpty }
        public var due: Int { items.filter(\.due).count }
        public var total: Int {
            var n = items.count + redosLater
            for g in groups { n += g.count }
            return n
        }
    }

    /// What `mistakeStack` answered; with `ws`, that subject's only.
    public static func read(_ v: JSONValue, ws: String? = nil) -> Stack {
        let items = rows(v["items"], ws: ws)
        var groups: [Group] = []
        for g in v["groups"]?.array ?? [] {
            guard let w = g["ws"]?["id"]?.string else { continue }
            if let ws, w != ws { continue }
            let n: Double = g["count"]?.number ?? 0
            guard n > 0 else { continue }
            groups.append(Group(ws: w, count: Int(n), label: g["label"]?.string ?? "", sub: g["sub"]?.string ?? "", kind: g["kind"]?.string ?? "redo"))
        }
        return Stack(items: items, groups: groups, redos: rows(v["redos"], ws: ws))
    }

    private static func rows(_ list: JSONValue?, ws: String?) -> [Item] {
        var items: [Item] = []
        for x in list?.array ?? [] {
            guard let id = x["id"]?.string, let w = x["ws"]?["id"]?.string, let paper = x["paper"]?.string, let q = x["q"]?.string else { continue }
            if let ws, w != ws { continue }
            var units: [String] = []
            for u in x["units"]?.array ?? [] { if let s = u.string { units.append(s) } }
            let why: String? = x["why"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            items.append(Item(id: id, ws: w, paper: paper, title: x["title"]?.string ?? paper, q: q, kind: x["kind"]?.string ?? "hard",
                              why: why, at: x["at"]?.string, due: x["due"]?.bool == true, units: units, back: x["back"]?.string, marked: x["marked"]?.string))
        }
        return items
    }

    /// The subject overview's Mistakes fact (the laptop's SubjectFacts.tsx): "5 mistakes to go back over · 2 due now".
    public static func fact(_ s: Stack) -> String {
        let n: Int = s.total
        var out = "\(n) mistake\(n == 1 ? "" : "s") to go back over"
        if s.due > 0 { out += " · \(s.due) due now" }
        return out
    }

    /// The shelf row's line: "5 to go through · 2 due", "Nothing to redo".
    public static func line(_ s: Stack) -> String {
        if s.isEmpty { return "Nothing to redo: the questions you mark Hard or Review later gather here" }
        var bits: [String] = []
        if !s.items.isEmpty { bits.append("\(s.items.count) question\(s.items.count == 1 ? "" : "s") to go through") }
        if s.due > 0 { bits.append("\(s.due) due") }
        for g in s.groups { bits.append("\(g.count) \(g.label)") }
        if s.redosLater > 0 { bits.append("\(s.redosLater) from Paper 1 later") }
        return bits.joined(separator: " · ")
    }

    /// A row's line under the question: "2023 May P2 · Hard · lost marks on units" with why, units and the day it was marked.
    /// A Paper 1 redo's: "Physics MCQ book · A.1 · answered Mon 7 Dec".
    public static func detail(_ i: Item) -> String {
        if i.kind == "redo" {
            var bits: [String] = [i.title]
            if !i.units.isEmpty { bits.append(i.units.joined(separator: ", ")) }
            if let at = i.at, !at.isEmpty { bits.append("answered \(Days.label(String(at.prefix(10))))") }
            return bits.joined(separator: " · ")
        }
        var bits: [String] = i.marked != nil ? ["Lost marks"] : [i.title, i.kind == "review" ? "Review later" : "Hard"]
        if !i.units.isEmpty { bits.append(i.units.joined(separator: ", ")) }
        if let w = i.why { bits.append(w) }
        if let at = i.at { bits.append("marked \(Days.label(at))") }
        return bits.joined(separator: " · ")
    }
}
