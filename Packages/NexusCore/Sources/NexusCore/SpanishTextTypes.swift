import Foundation

/// Spanish › Text types (the laptop's desktop/backend/src/texttypes.rs): a guide for each IB ab initio text type, one markdown file each
/// in `study/spanish/text-types/` of the subject's folder (the laptop writes its own the first time; then they are the user's files).
/// A guide: front matter (title, english, group, register, matches), then `## Structure` (numbered), `## Rules` (bullets),
/// `## Vocabulary` and `## Sentence stems` (### groups of `- Spanish · English [skill id]`), `## Exemplar` (`> the task`, the text,
/// `### Why it works`). Any other `##` section is kept as it is.
public enum SpanishTextTypes {
    public static let dir = Spanish.dir + "/text-types"
    /// the laptop's order of its own guides
    public static let order = SpanishRules.facts.saidAll("typeOrder")
    public static let groups: [(id: String, title: String)] = SpanishRules.pairs("typeGroups").map { (id: $0.0, title: $0.1) } + [(id: "other", title: "Your own")]

    public struct Item: Equatable, Sendable, Hashable {
        public var es: String, en: String, skill: String
        public init(es: String, en: String, skill: String) { self.es = es; self.en = en; self.skill = skill }
    }
    public struct Group: Equatable, Sendable, Hashable { public var title: String; public var items: [Item] }
    public struct Section: Equatable, Sendable, Hashable { public var title: String; public var text: String }
    public struct Guide: Equatable, Sendable, Identifiable, Hashable {
        public var id: String { slug }
        public var slug = "", title = "", english = "", group = "other", register = "", path = ""
        public var matches: [String] = []
        public var structure: [String] = [], rules: [String] = []
        public var vocab: [Group] = [], stems: [Group] = []
        public var task = "", exemplar = "", notes: [String] = []
        public var more: [Section] = []
    }

    /// `Spanish · English [skill.id]`: the tag only when it names a skill
    public static func item(_ line: String) -> Item { Item(SpanishRules.ask("guideItem", ["line": .string(line)])) }

    /// one guide file read into its parts
    public static func parse(slug: String, text: String) -> Guide {
        let v = SpanishRules.ask("parseGuide", ["slug": .string(slug), "text": .string(text)]), e = v["exemplar"] ?? .null
        func groups(_ k: String) -> [Group] { v.rows(k).map { Group(title: $0.said("title"), items: $0.rows("items").map(Item.init)) } }
        return Guide(slug: slug, title: v.said("title"), english: v.said("english"), group: v.said("group"), register: v.said("register"), matches: v.saidAll("matches"),
                     structure: v.saidAll("structure"), rules: v.saidAll("rules"), vocab: groups("vocab"), stems: groups("stems"),
                     task: e.said("prompt"), exemplar: e.said("text"), notes: e.saidAll("notes"), more: v.rows("more").map { Section(title: $0.said("title"), text: $0.said("text")) })
    }

    /// the guides in the order the laptop lists them: its own first, then the user's by name
    public static func sorted(_ gs: [Guide]) -> [Guide] {
        gs.sorted { a, b in
            let x = order.firstIndex(of: a.slug) ?? Int.max, y = order.firstIndex(of: b.slug) ?? Int.max
            return x != y ? x < y : a.slug < b.slug
        }
    }
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split(separator: " ").joined(separator: " ") }
    /// the guides a prompt's text types point at (a prompt offering "correo electrónico" gets both emails)
    public static func guidesFor(_ types: [String], _ guides: [Guide]) -> [Guide] {
        let want = Set(types.map(fold))
        return guides.filter { g in g.matches.contains { want.contains(fold($0)) } }
    }
    /// a guide's conventions for the examiner, as the laptop gives them (texttypes.rs conventions)
    public static func conventions(_ g: Guide) -> String {
        SpanishRules.text("conventions", ["guide": .object([("title", .string(g.title)), ("english", .string(g.english)), ("register", .string(g.register)), ("structure", .texts(g.structure)), ("rules", .texts(g.rules))])])
    }
    /// the whole guide as text, for the tutor on the iPhone and iPad (it cannot open files): the exemplar left out unless asked for
    public static func forTutor(_ g: Guide, exemplar: Bool = false) -> String {
        var l = [conventions(g)]
        for (name, gs) in [("Sentence stems", g.stems), ("Vocabulary", g.vocab)] where !gs.isEmpty {
            l.append(name + ":")
            for x in gs { l.append("  " + x.title + ": " + x.items.map { $0.es + ($0.en.isEmpty ? "" : " (\($0.en))") + ($0.skill.isEmpty ? "" : " [\($0.skill)]") }.joined(separator: "; ")) }
        }
        if exemplar, !g.exemplar.isEmpty { l.append("Exemplar (task: \(g.task)):\n" + g.exemplar) }
        return l.joined(separator: "\n")
    }
    /// the first message of a practice chat about one text type (the guide itself goes with the chat's memory: SpanishChat.guide)
    public static func practise(_ g: Guide) -> String {
        let en = g.english.lowercased()
        let a = en.first.map { "aeiou".contains($0) } == true ? "an" : "a"
        return "I want to practise writing \(a) \(en) (\(g.title)). If one of my teacher's prompts offers this text type, use that; otherwise give me a short task like Paper 1's. Then check what I write against my guide's structure and rules."
    }
    /// the guide for the tutor's memory, under its own heading
    public static func tutorSection(_ g: Guide) -> String {
        "## The student's guide for this text type (\(dir)/\(g.slug).md; hold them to its structure and rules, keep the exemplar back unless they ask, and a stem tagged with a skill not taught yet is a set phrase)\n" + forTutor(g)
    }
    /// the guide a message talks about (the first whose `matches` it names as whole words), so a chat that starts "help me with my blog" gets the blog's guide
    public static func mentioned(_ text: String, _ guides: [Guide]) -> Guide? {
        let said = " " + plain(text) + " "
        return guides.first { g in g.matches.contains { m in let f = plain(m); return !f.isEmpty && said.contains(" " + f + " ") } }
    }
    static func plain(_ s: String) -> String { fold(String(s.map { $0.isLetter || $0.isNumber ? $0 : " " })) }
}

extension SpanishTextTypes.Item {
    init(_ v: JSONValue) { self.init(es: v.said("es"), en: v.said("en"), skill: v.said("skill")) }
}
