import Foundation

/// The mistake stack, as the laptop's backend answers it (nexus desktop/backend/src/mistakes.rs `mistakeStack`): each bank
/// question marked Hard or Review later, due ones first, and the mistakes a subject keeps on its own pages (Paper 1 redos,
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
        /// hard or review
        public var kind: String
        public var why: String?
        public var at: String?
        public var due: Bool
        public var units: [String]
        public init(id: String, ws: String, paper: String, title: String, q: String, kind: String = "hard", why: String? = nil, at: String? = nil,
                    due: Bool = false, units: [String] = []) {
            self.id = id; self.ws = ws; self.paper = paper; self.title = title; self.q = q; self.kind = kind; self.why = why; self.at = at
            self.due = due; self.units = units
        }
    }

    /// The mistakes a subject keeps on its own page: a count and the laptop's words for them.
    public struct Group: Equatable {
        public var ws: String
        public var count: Int
        public var label: String
        public var sub: String
        public init(ws: String, count: Int, label: String, sub: String = "") { self.ws = ws; self.count = count; self.label = label; self.sub = sub }
    }

    public struct Stack: Equatable {
        public var items: [Item]
        public var groups: [Group]
        public init(items: [Item], groups: [Group]) { self.items = items; self.groups = groups }
        public var due: Int { items.filter(\.due).count }
        public var total: Int {
            var n = items.count
            for g in groups { n += g.count }
            return n
        }
    }

    /// What `mistakeStack` answered; with `ws`, that subject's only.
    public static func read(_ v: JSONValue, ws: String? = nil) -> Stack {
        var items: [Item] = []
        for x in v["items"]?.array ?? [] {
            guard let id = x["id"]?.string, let w = x["ws"]?["id"]?.string, let paper = x["paper"]?.string, let q = x["q"]?.string else { continue }
            if let ws, w != ws { continue }
            var units: [String] = []
            for u in x["units"]?.array ?? [] { if let s = u.string { units.append(s) } }
            let why: String? = x["why"]?.string.flatMap { $0.isEmpty ? nil : $0 }
            items.append(Item(id: id, ws: w, paper: paper, title: x["title"]?.string ?? paper, q: q, kind: x["kind"]?.string ?? "hard",
                              why: why, at: x["at"]?.string, due: x["due"]?.bool == true, units: units))
        }
        var groups: [Group] = []
        for g in v["groups"]?.array ?? [] {
            guard let w = g["ws"]?["id"]?.string else { continue }
            if let ws, w != ws { continue }
            let n: Double = g["count"]?.number ?? 0
            guard n > 0 else { continue }
            groups.append(Group(ws: w, count: Int(n), label: g["label"]?.string ?? "", sub: g["sub"]?.string ?? ""))
        }
        return Stack(items: items, groups: groups)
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
        if s.items.isEmpty && s.groups.isEmpty { return "Nothing to redo: the questions you mark Hard or Review later gather here" }
        var out = "\(s.items.count) question\(s.items.count == 1 ? "" : "s") to go through"
        if s.due > 0 { out += " · \(s.due) due" }
        for g in s.groups { out += " · \(g.count) \(g.label)" }
        return out
    }

    /// A row's line under the question: "2023 May P2 · Hard · lost marks on units" with why, units and the day it was marked.
    public static func detail(_ i: Item) -> String {
        var bits: [String] = [i.title, i.kind == "review" ? "Review later" : "Hard"]
        if !i.units.isEmpty { bits.append(i.units.joined(separator: ", ")) }
        if let w = i.why { bits.append(w) }
        if let at = i.at { bits.append("marked \(Days.label(at))") }
        return bits.joined(separator: " · ")
    }
}
