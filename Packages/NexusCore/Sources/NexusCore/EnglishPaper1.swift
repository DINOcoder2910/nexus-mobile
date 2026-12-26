import Foundation

/// English Paper 1 on the iPhone and iPad, read as the laptop writes it (nexus desktop/backend/src/englishtypes.rs and englishp1.rs):
/// - the text type guides, one markdown file each in `study/english/text-types/` (front matter title, group, matches; then
///   `## In short`, `## Look for` with `###` groups of bullets, `## Questions to ask`, `## Terms` as `term · what · effect`, and
///   any other sections), and the guide that fits a text's kind
/// - the Paper 1 texts in `practice.yaml` (paper: 1), with their pictures, source and guiding question
/// - the plans Claude checked, in `study/english/plans/`
/// The laptop's own rules read them (SharedRules.english); the search, the order of the lists and what a text without a title is called are Swift's.
public enum EnglishP1 {
    public static let typesDir = English.dir + "/text-types"
    public static let practice = English.dir + "/practice.yaml"
    public static let plans = English.dir + "/plans"
    public static let annotations = English.dir + "/annotations"
    /// the guides' groups, in the laptop's order ("other" is his own)
    public static let groups: [(id: String, title: String)] = English.facts.rows("typeGroups").compactMap { g in g.array.flatMap { $0.count == 2 ? (id: $0[0].asText, title: $0[1].asText) : nil } } + [("other", "Your own")]
    /// the laptop's own guides, in its order (his own come after, by name)
    public static let order = English.facts.saidAll("typeOrder")

    // MARK: the guides

    public struct Term: Equatable, Sendable, Hashable {
        public var term, what, effect: String
        /// the guides it is in (the list of every term)
        public var guides: [String] = []
        public var group = ""
        public init(term: String, what: String, effect: String) { self.term = term; self.what = what; self.effect = effect }
    }
    public struct LookGroup: Equatable, Sendable, Hashable { public var title: String; public var items: [String] }
    public struct Section: Equatable, Sendable, Hashable { public var title: String; public var text: String }
    public struct Guide: Equatable, Sendable, Identifiable, Hashable {
        public var slug, title, group: String
        public var matches: [String]
        public var look: [LookGroup]
        public var questions: [String]
        public var terms: [Term]
        public var sections: [Section]
        public var path = ""
        public var id: String { slug }
        /// its first sentence (a list's subtitle)
        public var lede: String {
            let t = sections.first?.text ?? ""
            if let r = t.range(of: ". ") { return String(t[..<r.lowerBound]) + "." }
            return t
        }
    }

    private static func term(_ t: JSONValue) -> Term { Term(term: t.said("term"), what: t.said("what"), effect: t.said("effect")) }

    public static func parse(slug: String, text: String) -> Guide {
        let g = English.rules.ask("guide", ["slug": .string(slug), "text": .string(text)])
        return Guide(slug: slug, title: g.said("title"), group: g.said("group"), matches: g.saidAll("matches"),
                     look: g.rows("look").map { LookGroup(title: $0.said("title"), items: $0.saidAll("items")) }, questions: g.saidAll("questions"),
                     terms: g.rows("terms").map(term), sections: g.rows("sections").map { Section(title: $0.said("title"), text: $0.said("text")) })
    }

    /// in the laptop's order, then his own by name
    public static func sorted(_ gs: [Guide]) -> [Guide] {
        func rank(_ g: Guide) -> Int { order.firstIndex(of: g.slug) ?? Int.max }
        return gs.sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.slug + ".md" < $1.slug + ".md" }
    }

    /// The guide for a text's kind ("an advert for…", "Opinion column", "poem"): the one whose name for it is the kind itself, else
    /// the longest name found in the kind as whole words (the laptop's `guide_for`).
    public static func guideFor(_ kind: String, _ guides: [Guide]) -> Guide? {
        let gs = guides.map { JSONValue.object([("slug", .string($0.slug)), ("title", .string($0.title)), ("matches", .texts($0.matches))]) }
        guard let slug = English.rules.ask("guideFor", ["kind": .string(kind), "guides": .array(gs)]).string else { return nil }
        return guides.first { $0.slug == slug }
    }

    /// Every term once, with the guides it is in, in the guides' order.
    public static func allTerms(_ guides: [Guide]) -> [Term] {
        let gs = guides.map { g -> JSONValue in
            .object([("slug", .string(g.slug)), ("title", .string(g.title)), ("group", .string(g.group)),
                     ("terms", .array(g.terms.map { .words(["term": $0.term, "what": $0.what, "effect": $0.effect]) }))])
        }
        return (English.rules.ask("terms", ["guides": .array(gs)]).array ?? []).map { t in
            var x = term(t)
            x.guides = t.saidAll("in"); x.group = t.said("group")
            return x
        }
    }

    public static func find(_ terms: [Term], _ words: String) -> [Term] {
        let k = words.trimmingCharacters(in: .whitespaces).lowercased()
        guard !k.isEmpty else { return terms }
        return terms.filter { t in ([t.term, t.what, t.effect] + t.guides).contains { $0.lowercased().contains(k) } }
    }

    // MARK: the texts

    public struct Text: Equatable, Sendable, Identifiable, Hashable {
        public var id, title, kind, passage, guiding, source, url, added: String
        public var literary: Bool
        /// its pictures, from the data folder's root
        public var images: [String]
    }

    /// practice.yaml's Paper 1 texts, the last added first. Throws a message in words when the file doesn't parse.
    public static func parseTexts(_ yaml: String) throws -> [Text] {
        try English.list(yaml, "tasks", "practice.yaml").reversed().compactMap { t in
            guard t["paper"]?.number == 1 else { return nil }
            let passage = t.said("passage").trimmed, images = t.saidAll("images"), title = t.said("title").trimmed
            guard !passage.isEmpty || !images.isEmpty else { return nil }
            return Text(id: t.said("id").trimmed, title: title.isEmpty ? unnamed(passage) : title, kind: t.said("kind").trimmed, passage: passage, guiding: t.said("guiding").trimmed,
                        source: t.said("source").trimmed, url: t.said("url").trimmed, added: t.said("added").trimmed, literary: t["literary"]?.bool == true, images: images)
        }
    }
    /// what a text without a title is called in the lists
    static func unnamed(_ passage: String) -> String { String(passage.prefix(50)) }

    /// A Paper 2 question in practice.yaml (`paper: 2`, its words in `text`).
    public struct Question: Equatable, Sendable, Identifiable, Hashable {
        public var id, text, added: String
    }

    /// practice.yaml's Paper 2 questions, the last added first (none when the file doesn't parse).
    public static func parseQuestions(_ yaml: String) -> [Question] {
        ((try? English.list(yaml, "tasks", "practice.yaml")) ?? []).reversed().compactMap { t in
            let text = t.said("text").trimmed, id = t.said("id").trimmed
            guard t["paper"]?.number == 2, !text.isEmpty, !id.isEmpty else { return nil }
            return Question(id: id, text: text, added: t.said("added").trimmed)
        }
    }

    /// The board a text is annotated on: `<text id> <title>.board` under annotations/, the name the laptop looks for.
    public static func boardName(_ t: Text) -> String { English.rules.text("nameOfBoard", ["task": task(t)]) }
    /// a text as practice.yaml has it (one shown by its first words has no title there)
    private static func task(_ t: Text) -> JSONValue {
        .words(["id": t.id, "title": t.title == unnamed(t.passage) ? "" : t.title, "kind": t.kind, "passage": t.passage, "guiding": t.guiding])
    }

    /// An annotation board already made for the text, by laptop or iPad: a name in annotations/ that starts with its id.
    public static func boardFor(_ t: Text, names: [String]) -> String? {
        names.filter { $0.hasPrefix(t.id + " ") && $0.lowercased().hasSuffix(".board") }.sorted().first
    }

    /// The text as a board's text block, as the laptop makes it: the title and kind, the guiding question, then the paragraphs.
    public static func boardText(_ t: Text) -> String { English.rules.text("textOfBoard", ["task": task(t)]) }

    // MARK: the plans Claude checked

    public struct Plan: Equatable, Sendable, Identifiable, Hashable {
        public var path, task, written, verdict: String
        public var minutes: Int?
        public var body: String
        public var id: String { path }
        public var title: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    }

    public static func parsePlan(_ text: String, path: String) -> Plan? {
        let p = English.rules.ask("plan", ["text": .string(text)])
        guard p.object != nil else { return nil }
        return Plan(path: path, task: p.said("task"), written: p.said("written"), verdict: p.said("verdict"), minutes: p.int("minutes"), body: p.said("body"))
    }
}
