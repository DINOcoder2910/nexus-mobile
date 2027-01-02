import Foundation

/// Reading the second brain on the iPad and iPhone (ledger-27; the laptop's backend brain.rs `list`, `topics`, `topic`, keep the
/// two the same): the kept things in `brain/<day> <title>.md` (front matter, then the words), newest first, and the people and
/// topics they are linked to by name (`topics: [..]`), each with its page in `brain/topics/<Name>.md` when there is one (its own
/// notes, `aliases`, and `## Log`, dated lines newest first that any Claude writes back).
public extension Brain {
    static let topicsDir = "brain/topics"

    struct Item: Equatable, Sendable, Identifiable {
        public var id: String
        public var path: String
        public var title: String
        public var added: String
        public var from: String
        public var kind: String
        public var url: String?
        public var file: String?
        public var topics: [String]
        public var place: String?
        public var body: String
        /// Claude has given it its title and its people and topics (brain.rs `sorted`)
        public var isSorted: Bool = false
        /// the day it was kept (the first ten of `added`)
        public var day: String { String(added.prefix(10)) }
        /// the words in one line, cut (brain.rs summary's excerpt)
        public var excerpt: String { String(body.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(220)) }
    }

    struct Page: Equatable, Sendable {
        public var name: String
        public var kind: String
        public var aliases: [String]
        public var notes: String
        public var log: [LogLine]
        public var hasPage: Bool
        /// its tags ("Claude research": the research any Claude did, one page per topic)
        public var tags: [String] = []
        /// the day its own notes were last written (brain.rs `updated`), "" when unknown
        public var updated: String = ""
    }
    struct LogLine: Equatable, Sendable, Identifiable {
        public var day: String
        public var text: String
        public var id: String { day + " " + text }
    }
    struct TopicRow: Equatable, Sendable, Identifiable {
        public var name: String
        public var kind: String
        public var items: Int
        public var last: String
        public var hasPage: Bool
        public var tags: [String] = []
        public var updated: String = ""
        public var id: String { name.lowercased() }
    }
    struct TagCount: Equatable, Sendable, Identifiable {
        public var name: String
        public var pages: Int
        public var id: String { name.lowercased() }
    }
    /// notes older than this are stale (brain.rs STALE_DAYS): research goes out of date fast, so the page says to check what's new
    static let staleDays = 14

    /// The front matter (`key: value` lines between two `---`; `[a, b]` a list) and the words under it (brain.rs split_front).
    static func front(_ text: String) -> (values: [String: [String]], body: String) {
        var m: [String: [String]] = [:]
        var t = text
        if t.hasPrefix("\u{feff}") { t.removeFirst() }
        t = t.replacingOccurrences(of: "\r\n", with: "\n")
        guard t.hasPrefix("---\n") else { return (m, t) }
        let rest = t.dropFirst(4)
        guard let end = rest.range(of: "\n---") else { return (m, t) }
        for line in rest[rest.startIndex..<end.lowerBound].split(separator: "\n") {
            // (an indented line or a "- " row is part of the value above it: a date's own `kind:` is not the page's)
            if line.hasPrefix(" ") || line.hasPrefix("\t") || line.hasPrefix("- ") { continue }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[line.startIndex..<colon].trimmingCharacters(in: .whitespaces)
            let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if k.isEmpty { continue }
            if v.hasPrefix("["), v.hasSuffix("]") {
                m[k] = v.dropFirst().dropLast().split(separator: ",").map { unquote($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
            } else { m[k] = [unquote(v)] }
        }
        let body = rest[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (m, body)
    }
    static func unquote(_ v: String) -> String {
        guard v.count >= 2, v.hasPrefix("\""), v.hasSuffix("\"") else { return v }
        return String(v.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"")
    }

    /// One kept thing from its file (`path` in the data folder).
    static func parseItem(path: String, text: String) -> Item {
        let (m, body) = front(text)
        func one(_ k: String) -> String? { let v = (m[k]?.first ?? "").trimmingCharacters(in: .whitespaces); return v.isEmpty ? nil : v }
        let name: String = (path as NSString).lastPathComponent
        let stem: String = name.hasSuffix(".md") ? String(name.dropLast(3)) : name
        let dated: Bool = stem.count > 11 && Days.isIso(String(stem.prefix(10)))
        let fallback: String = dated ? String(stem.dropFirst(11)) : stem
        return Item(id: one("id") ?? path, path: path, title: one("title") ?? fallback, added: one("added") ?? "", from: one("from") ?? "",
                    kind: one("kind") ?? "note", url: one("url"), file: one("file"), topics: m["topics"] ?? [], place: one("place"), body: body, isSorted: one("sorted") == "true")
    }

    /// Newest first: by `added`, then by path (brain.rs items).
    static func sorted(_ items: [Item]) -> [Item] {
        items.sorted { a, b in a.added != b.added ? a.added > b.added : a.path > b.path }
    }

    /// A topic page from its file (`name`: the file's name without .md).
    static func parsePage(name: String, text: String) -> Page {
        let (m, body) = front(text)
        let (notes, log) = splitLog(body)
        let k: String = m["kind"]?.first ?? ""
        let kind: String = k.isEmpty ? "topic" : k
        return Page(name: name, kind: kind, aliases: m["aliases"] ?? [], notes: notes, log: log, hasPage: true, tags: m["tags"] ?? [], updated: m["updated"]?.first ?? "")
    }

    /// The page's own notes and its log apart (brain.rs split_log).
    static func splitLog(_ body: String) -> (String, [LogLine]) {
        var notes = body
        var log = ""
        if let r = body.range(of: "\n## Log") { notes = String(body[..<r.lowerBound]); log = String(body[r.upperBound...]) }
        else if body.hasPrefix("## Log") { notes = ""; log = String(body.dropFirst(6)) }
        let kept = notes.split(separator: "\n", omittingEmptySubsequences: false).filter { !$0.hasPrefix("# ") }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        var lines: [LogLine] = []
        for l in log.split(separator: "\n") where l.hasPrefix("- ") {
            let s = String(l.dropFirst(2))
            if let r = s.range(of: ": "), s.distance(from: s.startIndex, to: r.lowerBound) == 10, s.dropFirst(4).first == "-" {
                lines.append(LogLine(day: String(s[..<r.lowerBound]), text: String(s[r.upperBound...])))
            } else { lines.append(LogLine(day: "", text: s)) }
        }
        return (kept, lines)
    }

    /// The name an item's topic means: a page whose name or alias it is, else itself.
    static func canonical(_ t: String, pages: [Page]) -> String {
        let low = t.lowercased()
        for p in pages where p.name.lowercased() == low || p.aliases.contains(where: { $0.lowercased() == low }) { return p.name }
        return t
    }

    /// Every page and every name items are linked to, most recent first (brain.rs topics).
    static func topicRows(items: [Item], pages: [Page]) -> [TopicRow] {
        var rows: [TopicRow] = pages.map { TopicRow(name: $0.name, kind: $0.kind, items: 0, last: max($0.log.first?.day ?? "", $0.updated), hasPage: true, tags: $0.tags, updated: $0.updated) }
        for x in items {
            for t in x.topics {
                let name = canonical(t, pages: pages)
                if let i = rows.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
                    rows[i].items += 1
                    if x.day > rows[i].last { rows[i].last = x.day }
                } else { rows.append(TopicRow(name: name, kind: "topic", items: 1, last: x.day, hasPage: false)) }
            }
        }
        return rows.sorted { a, b in a.last != b.last ? a.last > b.last : a.name.lowercased() < b.name.lowercased() }
    }

    /// Every tag on a page with how many pages carry it, most used first (brain.rs topics_tagged `tags`).
    static func tagCounts(_ pages: [Page]) -> [TagCount] {
        var out: [TagCount] = []
        for t in pages.flatMap(\.tags) {
            if let i = out.firstIndex(where: { $0.name.lowercased() == t.lowercased() }) { out[i].pages += 1 } else { out.append(TagCount(name: t, pages: 1)) }
        }
        return out.sorted { a, b in a.pages != b.pages ? a.pages > b.pages : a.name.lowercased() < b.name.lowercased() }
    }

    /// Notes written more than two weeks before `today`.
    static func isStale(_ updated: String, today: String) -> Bool {
        !updated.isEmpty && Days.isIso(today) && updated < Days.add(today, -staleDays)
    }

    /// "as of 21 Nov · check what's new": how old a page's notes are ("" when it doesn't say).
    static func asOf(_ updated: String, today: String) -> String {
        if updated.isEmpty { return "" }
        let when = updated == today ? "today" : Days.label(updated)
        return "as of " + when + (isStale(updated, today: today) ? " · check what's new" : "")
    }

    /// A topic's page (empty when it has none yet) and the items linked to it by its name or an alias (brain.rs topic).
    static func page(_ name: String, items: [Item], pages: [Page]) -> (page: Page, items: [Item]) {
        let low = name.lowercased()
        let p = pages.first { $0.name.lowercased() == low || $0.aliases.contains(where: { $0.lowercased() == low }) }
            ?? Page(name: name, kind: "topic", aliases: [], notes: "", log: [], hasPage: false)
        let names = Set([p.name.lowercased()] + p.aliases.map { $0.lowercased() })
        return (p, sorted(items.filter { $0.topics.contains(where: { names.contains($0.lowercased()) }) }))
    }

    /// The items whose title, words, topics or link hold every word of `q` (case and accents aside).
    static func found(_ items: [Item], _ q: String) -> [Item] {
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = q.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
        if words.isEmpty { return items }
        return items.filter { x in
            let hay = fold([x.title, x.body, x.topics.joined(separator: " "), x.url ?? ""].joined(separator: " "))
            return words.allSatisfy { hay.contains($0) }
        }
    }

    /// `found`, best match first, as the laptop's Brain find orders them (brain.rs `found_score`, Dec 16): each word scores 6 in
    /// the title, 4 in a topic, 2 in the link and 1 in the words; newest first among equals.
    static func best(_ items: [Item], _ q: String) -> [Item] {
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = q.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
        let score = { (x: Item) -> Int in
            let t = fold(x.title), tp = fold(x.topics.joined(separator: " ")), u = fold(x.url ?? "")
            return words.reduce(0) { n, w in n + (t.contains(w) ? 6 : tp.contains(w) ? 4 : u.contains(w) ? 2 : 1) }
        }
        let f = found(items, q).map { ($0, score($0)) }
        return f.sorted { a, b in a.1 != b.1 ? a.1 > b.1 : (a.0.added != b.0.added ? a.0.added > b.0.added : a.0.path > b.0.path) }.map { $0.0 }
    }

    /// The people and topics whose name (or an alias) holds every word of `q`: shown above what was kept when finding (Dec 16).
    static func pagesFound(items: [Item], pages: [Page], _ q: String) -> [TopicRow] {
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = q.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
        if words.isEmpty { return [] }
        return topicRows(items: items, pages: pages).filter { r in
            let names = [r.name] + (pages.first { $0.name.lowercased() == r.name.lowercased() }?.aliases ?? [])
            return names.contains { n in words.allSatisfy { fold(n).contains($0) } }
        }
    }

    // MARK: the Research library's sources in the Brain (Dec 22 2026; the laptop's brain/Sources.tsx)

    /// The sources whose title, authors, year, journal, tags, notes or what they are for hold every word of `q`, newest first.
    static func sourcesFound(_ papers: [LibraryPaper], _ q: String) -> [LibraryPaper] {
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = q.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
        let newest = papers.enumerated().sorted { a, b in a.element.added != b.element.added ? a.element.added > b.element.added : a.offset < b.offset }.map(\.element)
        if words.isEmpty { return newest }
        return newest.filter { p in
            let hay = fold([p.title, p.authors.joined(separator: " "), p.year, p.journal, p.forWhat, p.tags.joined(separator: " "), p.notes].joined(separator: " "))
            return words.allSatisfy { hay.contains($0) }
        }
    }

    /// The days anything was kept or added to the library, newest first; "" (no day) last.
    static func days(_ items: [Item], _ papers: [LibraryPaper]) -> [String] {
        Set(items.map(\.day) + papers.map(\.day)).sorted(by: >)
    }

    /// The heading a day stands under in the list (the laptop's byWhen): Today, Yesterday, This week, then its month.
    static func heading(_ day: String, today: String) -> String {
        guard Days.isIso(day) else { return "Earlier" }
        if day == today { return "Today" }
        if day == Days.add(today, -1) { return "Yesterday" }
        if day >= Days.add(today, -6) { return "This week" }
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        let month = months[max(0, min(11, (Int(day.dropFirst(5).prefix(2)) ?? 1) - 1))]
        return day.prefix(4) == today.prefix(4) ? month : "\(month) \(day.prefix(4))"
    }

    struct When: Equatable, Sendable, Identifiable {
        public var head: String, days: [String]
        public var id: String { head }
    }

    /// Those headings in turn, each with its days (`days`: newest first).
    static func byWhen(_ days: [String], today: String) -> [When] {
        var out: [When] = []
        for d in days {
            let head = heading(d, today: today)
            if out.last?.head == head { out[out.count - 1].days.append(d) } else { out.append(When(head: head, days: [d])) }
        }
        return out
    }

    /// What a page says under its name: "12 things kept, last one today".
    static func keptLine(_ items: [Item], today: String) -> String {
        guard let last = items.map(\.day).max() else { return "Nothing kept yet" }
        let n = items.count == 1 ? "1 thing kept" : "\(items.count) things kept"
        if last.isEmpty { return n }
        return "\(n), last one \(last == today ? "today" : last == Days.add(today, -1) ? "yesterday" : Days.label(last))"
    }

    /// A source's second line: "Research · to read · Chemistry IA · #IA".
    static func sourceLine(_ p: LibraryPaper) -> String {
        var bits: [String] = ["Research", p.read]
        if !p.forWhat.isEmpty { bits.append(p.forWhat) }
        bits += p.tags.map { "#" + $0 }
        return bits.joined(separator: " · ")
    }
}
