import Foundation

/// The quote bank as rows of the one table (Dec 26 2026; the laptop's English.tsx, page "english-quotes"). The column ids, the choices'
/// ids and the views are the laptop's: a saved view names them (views/english-quotes.json). Its "Your copy" (and the view of quotes not
/// found in it) isn't here: only the laptop looks each quote up in the book.
extension English {
    /// in the order of the books, and of each book
    public static func inOrder(_ quotes: [Quote], _ works: [Work]) -> [Quote] {
        let at = Dictionary(works.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
        let keyed = quotes.enumerated().map { (q: $0.element, key: [at[$0.element.work] ?? works.count, partNumber($0.element.place) ?? 0, $0.offset]) }
        return keyed.sorted { $0.key.lexicographicallyPrecedes($1.key) }.map(\.q)
    }

    /// who is in it, and who says it
    static func people(_ q: Quote) -> [String] { q.characters + (q.speaker.isEmpty || q.characters.contains(q.speaker) ? [] : [q.speaker]) }

    /// `quotes` in the books' order: the parts stand in the order they come, the themes and characters as the books' own lists have them.
    public static func columns(_ quotes: [Quote], _ works: [Work]) -> [DataColumn<Quote>] {
        typealias C = DataColumn<Quote>
        func options(_ l: [String]) -> [TableOption] {
            var seen = Set<String>()
            return l.filter { !$0.isEmpty && seen.insert($0).inserted }.map { TableOption($0, $0) }
        }
        func short(_ w: Work) -> String { w.title.hasPrefix("The ") ? String(w.title.dropFirst(4)) : w.title }
        let books: [TableOption] = works.map { TableOption($0.id, short($0)) }
        let parts = options(quotes.map(\.place))
        let themes = options(works.flatMap(\.themes) + quotes.flatMap(\.themes))
        let characters = options(works.flatMap(\.characters) + quotes.flatMap(people))
        let techniques = options(quotes.flatMap(\.techniques))
        return [
            C("text", "Quote", .text, width: 420) { .text($0.text) },
            C("work", "Work", .choice, options: books, width: 130) { .text($0.work) },
            C("part", "Part", .choice, options: parts, none: "No part", width: 120) { .text($0.place) },
            C("themes", "Themes", .many, options: themes, none: "No theme", width: 170) { .many($0.themes) },
            C("characters", "Characters", .many, options: characters, none: "No character", width: 150) { .many(people($0)) },
            C("learn", "Learn it", .yesno, width: 90) { .bool($0.learn) },
            C("note", "Your reading", .text, width: 240) { .text($0.note) },
            C("techniques", "Techniques", .many, options: techniques, none: "No technique", hide: true, width: 160) { .many($0.techniques) },
            C("speaker", "Who says it", .text, hide: true, width: 130) { .text($0.speaker) },
            C("page", "Page", .text, hide: true, width: 90) { .text($0.page.isEmpty ? nil : "p. \($0.page)") },
            C("added", "Added", .date, hide: true, width: 120) { .text($0.added.map { String($0.prefix(10)) }) },
        ]
    }

    public static var views: [TablePageLook] {
        let learn = TableFilter(rules: [.one(TableCondition(col: "learn", op: "checked"))])
        return [
            (id: "all", name: "In order", look: TableLook(), empty: nil),
            (id: "theme", name: "By theme", look: TableLook(group: [TableGroup("themes")]), empty: nil),
            (id: "learning", name: "Learning", look: TableLook(filter: learn), empty: "No quote is marked to learn."),
        ]
    }

    /// The map's square as the table's filter: its work, and its theme or character.
    public static func rules(_ f: Filter) -> TableFilter {
        let some = [("work", f.work), ("themes", f.theme), ("characters", f.character)].filter { !$0.1.isEmpty }
        return TableFilter(rules: some.map { .one(TableCondition(col: $0.0, op: "any", v: .list([.text($0.1)]))) })
    }
}
