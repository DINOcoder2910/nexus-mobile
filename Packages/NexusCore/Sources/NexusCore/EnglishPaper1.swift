import Foundation

/// English Paper 1 on the iPhone and iPad, read as the laptop writes it (nexus desktop/backend/src/englishtypes.rs and englishp1.rs):
/// - the text type guides, one markdown file each in `study/english/text-types/` (front matter title, group, matches; then
///   `## In short`, `## Look for` with `###` groups of bullets, `## Questions to ask`, `## Terms` as `term · what · effect`, and
///   any other sections), and the guide that fits a text's kind
/// - the Paper 1 texts in `practice.yaml` (paper: 1), with their pictures, source and guiding question
/// - the plans Claude checked, in `study/english/plans/`
public enum EnglishP1 {
    public static let typesDir = English.dir + "/text-types"
    public static let practice = English.dir + "/practice.yaml"
    public static let plans = English.dir + "/plans"
    public static let annotations = English.dir + "/annotations"
    /// the guides' groups, in the laptop's order ("other" is his own)
    public static let groups: [(id: String, title: String)] = [("method", "The approach"), ("persuade", "Texts that persuade"), ("inform", "Texts that inform"),
        ("personal", "Personal texts"), ("visual", "Visual texts"), ("literary", "Literary texts"), ("other", "Your own")]
    /// the laptop's own guides, in its order (his own come after, by name)
    public static let order = ["approach", "advertisement", "opinion-column", "speech", "appeal", "news-article", "interview", "review", "guide", "blog",
        "letter", "travel-writing", "memoir", "social-media", "infographic", "cartoon", "photograph", "website", "leaflet", "poem", "prose-fiction", "drama"]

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

    static func bullet(_ l: String) -> String? {
        let t = l.trimmingCharacters(in: .whitespaces)
        for p in ["- ", "* "] where t.hasPrefix(p) { return String(t.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
        return nil
    }

    static func term(_ l: String) -> Term? {
        let parts = l.components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let t = parts.first, !t.isEmpty else { return nil }
        return Term(term: t, what: parts.count > 1 ? parts[1] : "", effect: parts.count > 2 ? parts[2...].joined(separator: " · ") : "")
    }

    public static func parse(slug: String, text raw: String) -> Guide {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        if text.hasPrefix("\u{feff}") { text.removeFirst() }
        var fm: YValue?
        var body = text
        if let parts = English.frontMatter(text) { fm = parts.0; body = parts.1 }
        var secs: [(String, String)] = []
        for l in body.components(separatedBy: "\n") {
            if l.hasPrefix("## ") { secs.append((String(l.dropFirst(3)).trimmingCharacters(in: .whitespaces), "")) }
            else if !secs.isEmpty { secs[secs.count - 1].1 += l + "\n" }
        }
        func sec(_ name: String) -> String { secs.first { $0.0.lowercased() == name.lowercased() }?.1 ?? "" }
        var look: [LookGroup] = []
        for l in sec("Look for").components(separatedBy: "\n") {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("### ") { look.append(LookGroup(title: String(t.dropFirst(4)).trimmingCharacters(in: .whitespaces), items: [])) }
            else if let b = bullet(l) {
                if look.isEmpty { look.append(LookGroup(title: "", items: [])) }
                look[look.count - 1].items.append(b)
            }
        }
        let title = fm?["title"]?.str ?? ""
        let group = fm?["group"]?.str ?? ""
        let read: Set<String> = ["look for", "questions to ask", "terms"]
        return Guide(slug: slug, title: title.isEmpty ? slug.replacingOccurrences(of: "-", with: " ") : title,
                     group: groups.contains { $0.id == group && $0.id != "other" } ? group : "other",
                     matches: fm?["matches"]?.strings ?? [],
                     look: look.filter { !$0.items.isEmpty },
                     questions: sec("Questions to ask").components(separatedBy: "\n").compactMap(bullet),
                     terms: sec("Terms").components(separatedBy: "\n").compactMap(bullet).compactMap(term),
                     sections: secs.filter { !read.contains($0.0.lowercased()) && !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                        .map { Section(title: $0.0, text: $0.1.trimmingCharacters(in: .whitespacesAndNewlines)) })
    }

    /// in the laptop's order, then his own by name
    public static func sorted(_ gs: [Guide]) -> [Guide] {
        func rank(_ g: Guide) -> Int { order.firstIndex(of: g.slug) ?? Int.max }
        return gs.sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.slug < $1.slug }
    }

    static func fold(_ s: String) -> String {
        s.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "&") }.joined(separator: " ")
    }

    /// The guide for a text's kind ("an advert for…", "Opinion column", "poem"): the one whose name for it is the kind itself, else
    /// the longest name found in the kind as whole words (the laptop's `guide_for`).
    public static func guideFor(_ kind: String, _ guides: [Guide]) -> Guide? {
        let k = fold(kind)
        guard !k.isEmpty else { return nil }
        func names(_ g: Guide) -> [String] { g.matches.map(fold) + [fold(g.title)] }
        if let g = guides.first(where: { names($0).contains(k) }) { return g }
        let padded = " \(k) "
        var best: (Int, Guide)?
        for g in guides {
            for m in names(g) where !m.isEmpty && padded.contains(" \(m) ") {
                if best == nil || m.count > best!.0 { best = (m.count, g) }
            }
        }
        return best?.1
    }

    /// Every term once, with the guides it is in, in the guides' order.
    public static func allTerms(_ guides: [Guide]) -> [Term] {
        var out: [Term] = []
        for g in guides {
            for t in g.terms {
                if let i = out.firstIndex(where: { $0.term.lowercased() == t.term.lowercased() }) { out[i].guides.append(g.title) }
                else { var x = t; x.guides = [g.title]; x.group = g.group; out.append(x) }
            }
        }
        return out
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

    /// practice.yaml's Paper 1 texts, newest first. Throws a message in words when the file doesn't parse.
    public static func parseTexts(_ yaml: String) throws -> [Text] {
        let v = try YValue.parse(yaml)
        let ts: [Text] = (v["tasks"]?.list ?? []).compactMap { t in
            guard Int(t["paper"]?.number ?? 0) == 1 else { return nil }
            let passage = (t["passage"]?.str ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let images = t["images"]?.strings ?? []
            guard !passage.isEmpty || !images.isEmpty else { return nil }
            let lit: Bool = { if case .bool(true)? = t["literary"] { return true }; return false }()
            let title = t["title"]?.str ?? ""
            return Text(id: t["id"]?.str ?? "", title: title.isEmpty ? String(passage.prefix(50)) : title, kind: t["kind"]?.str ?? "",
                        passage: passage, guiding: t["guiding"]?.str ?? "", source: t["source"]?.str ?? "", url: t["url"]?.str ?? "",
                        added: t["added"]?.str ?? "", literary: lit, images: images)
        }
        return ts.enumerated().sorted { $0.element.added != $1.element.added ? $0.element.added > $1.element.added : $0.offset > $1.offset }.map(\.element)
    }

    /// A Paper 2 question in practice.yaml (`paper: 2`, its words in `text`).
    public struct Question: Equatable, Sendable, Identifiable, Hashable {
        public var id, text, added: String
    }

    /// practice.yaml's Paper 2 questions, newest first (none when the file doesn't parse).
    public static func parseQuestions(_ yaml: String) -> [Question] {
        guard let v = try? YValue.parse(yaml) else { return [] }
        let qs: [Question] = (v["tasks"]?.list ?? []).compactMap { t in
            guard Int(t["paper"]?.number ?? 0) == 2 else { return nil }
            let text = (t["text"]?.str ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, let id = t["id"]?.str, !id.isEmpty else { return nil }
            return Question(id: id, text: text, added: t["added"]?.str ?? "")
        }
        return qs.enumerated().sorted { $0.element.added != $1.element.added ? $0.element.added > $1.element.added : $0.offset > $1.offset }.map(\.element)
    }

    /// The board a text is annotated on: `<text id> <title>.board` under annotations/ (the laptop's name; the title made safe).
    public static func boardName(_ t: Text) -> String {
        let safe = t.title.map { "/\\:*?\"<>|".contains($0) ? " " : $0 }
        let name = String(safe).split(separator: " ").joined(separator: " ")
        return "\(t.id) \(String(name.prefix(60)).trimmingCharacters(in: .whitespaces)).board"
    }

    /// An annotation board already made for the text, by laptop or iPad: a name in annotations/ that starts with its id.
    public static func boardFor(_ t: Text, names: [String]) -> String? {
        names.filter { $0.hasPrefix(t.id + " ") && $0.lowercased().hasSuffix(".board") }.sorted().first
    }

    /// The text as a board's text block: the title, the guiding question, then the paragraphs.
    public static func boardText(_ t: Text) -> String {
        var l = ["**\(t.title)**"]
        if !t.guiding.isEmpty { l.append("*\(t.guiding)*") }
        l += t.passage.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return l.joined(separator: "\n\n")
    }

    // MARK: the plans Claude checked

    public struct Plan: Equatable, Sendable, Identifiable, Hashable {
        public var path, task, written, verdict: String
        public var minutes: Int?
        public var body: String
        public var id: String { path }
        public var title: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    }

    public static func parsePlan(_ text: String, path: String) -> Plan? {
        guard let parts = English.frontMatter(text) else { return nil }
        let fm = parts.0
        return Plan(path: path, task: fm["task"]?.str ?? "", written: fm["written"]?.str ?? "", verdict: fm["verdict"]?.str ?? "",
                    minutes: fm["minutes"]?.number.map { Int($0) }, body: parts.1.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
