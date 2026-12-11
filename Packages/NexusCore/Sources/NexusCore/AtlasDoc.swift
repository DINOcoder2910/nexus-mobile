import Foundation

/// The Nexus Atlas (nexus docs/data-format.md `atlas/`; the laptop's Ideas › Atlas, claude/Atlas.tsx): how Nexus fits together,
/// what needs attention, ways to make it better and what could come next, written each morning by the daily cloud run. The laptop
/// copies it into the data folder's `atlas/atlas.json`, so it reaches here through sync. Pure: the file's text in, the lists out.
public enum AtlasDoc {
    public static let file = "atlas/atlas.json"

    public struct Finding: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var sev: String
        public var area: String
        public var title: String
        public var why: String?
        public var place: String?
        public var status: String
        enum CodingKeys: String, CodingKey { case id, sev, area, title, why, status, place = "where" }
    }
    public struct Improvement: Codable, Hashable, Identifiable, Sendable {
        public var title: String
        public var kind: String
        public var why: String
        public var areas: [String]?
        public var size: String?
        public var status: String?
        /// a Roadmap row (status suggested), decided in Roadmap › Suggestions
        public var onRoadmap: Bool?
        public var id: String { title }
    }
    public struct Now: Codable, Hashable, Identifiable, Sendable {
        public var what: String
        public var who: String?
        public var state: String
        public var id: String { what }
    }
    public struct Big: Codable, Hashable, Sendable {
        public var title: String
        public var pitch: String
        public var size: String?
    }
    public struct Gap: Codable, Hashable, Sendable {
        public var gap: String
        public var seen: String?
        public var why: String?
        public var status: String?
    }
    public struct Missing: Codable, Hashable, Sendable {
        public var text: String
        public var status: String
    }
    public struct Connections: Codable, Hashable, Sendable {
        public var missing: [Missing]?
    }
    public struct Roadmap: Codable, Hashable, Sendable {
        public var now: [Now]?
        public var big: [Big]?
    }
    /// where a feature runs with the Duo shut (atlas.json `runs`, kept by the daily run): "ipad" alone, "g14", or "duo" only;
    /// `plan` says what moves ("move: …", "stay: …", "later: …")
    public struct Run: Codable, Hashable, Identifiable, Sendable {
        public var feature: String
        public var domain: String?
        /// "ipad", "g14" or "duo" (`where` in the file)
        public var place: String
        public var closed: String?
        public var plan: String?
        public var id: String { feature }
        enum CodingKeys: String, CodingKey { case feature, domain, place = "where", closed, plan }
    }
    public struct Doc: Codable, Hashable, Sendable {
        public var runs: [Run]?
        public var updated: String?
        public var summary: String?
        public var findings: [Finding]?
        public var improvements: [Improvement]?
        public var gaps: [Gap]?
        public var connections: Connections?
        public var roadmap: Roadmap?
    }
    /// one row of "What could come next": a feature, a gap or a missing link, with the words Add to Ideas writes
    public struct Next: Hashable, Identifiable, Sendable {
        public var title: String
        public var why: String?
        public var tag: String
        public var id: String { title }
    }

    /// the file's text as the Atlas (nil when it isn't one); unknown keys (the map, parity) are left out
    public static func parse(_ text: String) -> Doc? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Doc.self, from: data)
    }

    /// the three places in the laptop's order (AtlasMap.tsx `WHERE`): id, heading, what it means
    public static let places: [(id: String, label: String, sub: String)] = [
        ("ipad", "iPad and iPhone alone", "with only the G14 hub for sync"),
        ("g14", "On the G14", "works with the Duo shut"),
        ("duo", "Needs the Duo", "stops when the Duo is shut"),
    ]

    /// a run's plan as its kind ("move", "stay", "later") and words, or nil
    public static func runPlan(_ p: String?) -> (kind: String, text: String)? {
        guard let p, let colon = p.firstIndex(of: ":") else { return nil }
        let kind = p[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        guard ["move", "stay", "later"].contains(kind) else { return nil }
        return (kind, p[p.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }

    /// shipped, fixed, merged or done: out of the open lists
    public static func closed(_ status: String?) -> Bool {
        let s = (status ?? "").lowercased()
        return ["shipped", "fixed", "merged", "done"].contains { s.hasPrefix($0) }
    }

    /// the open findings, most serious first
    public static func open(_ d: Doc) -> [Finding] {
        let rank = ["high": 0, "medium": 1, "low": 2]
        return (d.findings ?? []).filter { !closed($0.status) }.enumerated()
            .sorted { (rank[$0.element.sev] ?? 3, $0.offset) < (rank[$1.element.sev] ?? 3, $1.offset) }.map(\.element)
    }
    public static func fixedCount(_ d: Doc) -> Int { (d.findings ?? []).filter { closed($0.status) }.count }

    /// the open improvements, of one kind ("" for all)
    public static func better(_ d: Doc, kind: String = "") -> [Improvement] {
        (d.improvements ?? []).filter { !closed($0.status) && (kind.isEmpty || $0.kind == kind) }
    }
    public static let kinds: [(id: String, label: String)] = [("", "All"), ("polish", "Polish"), ("rework", "Reworks"), ("merge", "Merges"), ("integration", "Integrations")]
    public static func kindLabel(_ k: String) -> String {
        let l = kinds.first { $0.id == k }?.label ?? k
        return l.hasSuffix("s") ? String(l.dropLast()) : l
    }

    /// The ways to make it better once they live on Roadmap (Dec 11 2026, his pick: one store for suggestions; laptop Atlas.tsx
    /// atlasBetter): the daily run files each as a row with status suggested and ref atlas-<kind>-<words>. When any such row
    /// exists, the open suggested ones replace the file's list; until then the file's list shows.
    public static func better(_ d: Doc, ideas: [Idea], kind: String = "") -> [Improvement] {
        // (AtlasDoc has its own nested Roadmap type: the module's Roadmap rows are NexusCore.Roadmap)
        func field(_ x: Idea, _ key: String) -> String { NexusCore.Roadmap.get(x, key) ?? "" }
        let rows: [Idea] = ideas.filter { field($0, "ref").hasPrefix("atlas-") }
        if rows.isEmpty { return better(d, kind: kind) }
        var out: [Improvement] = []
        for x in rows {
            guard field(x, "status") == "suggested", x.done == nil, x.sameAs == nil else { continue }
            let ref: String = field(x, "ref")
            let k: String = ["polish", "rework", "merge", "integration"].first { ref.hasPrefix("atlas-\($0)-") } ?? "polish"
            guard kind.isEmpty || k == kind else { continue }
            let why: String = field(x, "why").isEmpty ? (x.note ?? "") : field(x, "why")
            let title: String = x.title ?? x.text
            out.append(Improvement(title: title, kind: k, why: why, onRoadmap: true))
        }
        return out
    }

    /// what could come next: gaps and missing links (the Atlas's own roadmap list went Dec 11: what's being built is Roadmap's)
    public static func next(_ d: Doc) -> [Next] {
        (d.gaps ?? []).filter { !closed($0.status) }.map { Next(title: $0.gap, why: $0.why, tag: "gap") }
            + (d.connections?.missing ?? []).filter { !closed($0.status) }.map { Next(title: $0.text, why: nil, tag: "link") }
    }

    /// the idea Add to Ideas writes (the laptop's words: the title, then the reason)
    public static func ideaText(_ title: String, _ why: String?) -> String {
        guard let w = why?.trimmingCharacters(in: .whitespaces), !w.isEmpty else { return title }
        return "\(title). \(w)"
    }
    /// an idea already holds this title (its text or tidy title): the row says In Ideas
    public static func inIdeas(_ title: String, _ ideas: [Idea]) -> Bool {
        let t = title.lowercased()
        return ideas.contains { "\($0.text)\n\($0.title ?? "")".lowercased().contains(t) }
    }
}
