import Foundation

/// Economics by the Cambridge coursebook's chapters, not the IB's unit numbers: which chapter an item of a unit is in, and the pick
/// the Economics page filters by (nexus desktop/src/screens/study/econChapters.ts, the same rules). The names are EconBooks.names.
public enum EconChapters {
    /// the IB units each chapter covers
    public static let units: [Int: [String]] = [
        1: ["1.1", "1.2"], 2: ["2.1", "2.2", "2.3", "2.4"], 3: ["2.5"], 4: ["2.6"], 5: ["2.7"], 6: ["2.7", "2.8", "2.9"], 7: ["2.10"],
        8: ["3.1"], 9: ["3.2"], 10: ["3.3"], 11: ["3.3"], 12: ["3.4", "2.11"], 13: ["3.5", "3.6", "3.7"],
        14: ["4.1", "4.2"], 15: ["4.3", "4.4"], 16: ["4.5", "4.6"], 17: ["4.5", "4.6"], 18: ["4.7", "4.8"], 19: ["4.9"], 20: ["4.10"],
    ]

    /// The course in its three parts. A pick is one number: 0 everything, a chapter's own number, or a part as minus its number.
    public struct Part: Identifiable, Hashable, Sendable {
        public let number: Int
        public let id: String
        public let name: String
        public let from: Int
        public let to: Int
        public var pick: Int { -number }
        public var chapters: [Int] { Array(from...to) }
    }
    public static let parts: [Part] = [
        Part(number: 1, id: "micro", name: "Introduction and micro", from: 1, to: 7),
        Part(number: 2, id: "macro", name: "Macro", from: 8, to: 13),
        Part(number: 3, id: "global", name: "Global economy", from: 14, to: 20),
    ]

    public static func part(of pick: Int) -> Part? {
        parts.first { pick < 0 ? $0.number == -pick : pick >= $0.from && pick <= $0.to }
    }

    /// Whether a chapter is in the pick.
    public static func picks(_ pick: Int, _ chapter: Int) -> Bool {
        if pick > 0 { return chapter == pick }
        if pick < 0 { return part(of: pick) == part(of: chapter) }
        return true
    }

    /// The pick in words: "Ch 10", "Macro", "" for everything.
    public static func name(pick: Int) -> String { pick > 0 ? "Ch \(pick)" : part(of: pick)?.name ?? "" }

    private static let growth = "growth|debt|deficit|surplus|sustainab|productiv|capital|potential output|ppc|production possibilit|credit rating|technolog|austerity|natural resource"
    /// what of externalities (2.7) is in Ch 6; the rest, with common pool resources, is Ch 5
    private static let gainToOthers = #"positive|\bmerit|others gain"#
    private static let harm = "demerit|negative"
    /// what the coursebook keeps for Ch 17 of the exchange rate and balance of payments units (HL)
    private static let paymentsHL = "marshall|j-curve|persistent|expenditure.(switch|reduc)|fixed (one|exchange rates? (and|or|with|against|compared))|current account (deficit|surplus)|deficits|surplus"

    private static func has(_ words: String, _ pattern: String) -> Bool {
        words.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The chapters an item of an IB unit belongs to. With its words, a 2.7 item goes to Ch 5 or 6, a 3.3 one to Ch 10 or 11, a 4.5 or
    /// 4.6 one to Ch 16 or 17.
    public static func chapters(unit: String, words: String = "") -> [Int] {
        if !words.isEmpty {
            switch unit {
            case "3.3": return [has(words, growth) ? 11 : 10]
            case "2.7": return [has(words, gainToOthers) && !has(words, harm) ? 6 : 5]
            case "4.5", "4.6": return [has(words, paymentsHL) ? 17 : 16]
            default: break
            }
        }
        return units.filter { $0.value.contains(unit) }.map(\.key).sorted()
    }

    /// Whether an item is in the pick.
    public static func has(pick: Int, unit: String, words: String = "") -> Bool {
        pick == 0 || chapters(unit: unit, words: words).contains { picks(pick, $0) }
    }

    /// "Ch 10" or "Ch 10-11".
    public static func short(_ chapters: [Int]) -> String {
        guard let first = chapters.first, let last = chapters.last else { return "" }
        return first == last ? "Ch \(first)" : "Ch \(first)-\(last)"
    }

    /// A unit as he knows it: "Ch 10 · Unemployment and inflation", "Ch 13 · Monetary policy" (the unit's own title when a chapter has
    /// several units, or several chapters one unit).
    public static func label(unit: String, title: String = "", words: String = "") -> String {
        let chs = chapters(unit: unit, words: words)
        guard let first = chs.first else { return title.isEmpty ? unit : "\(unit) \(title)" }
        let own = EconBooks.names[first] ?? ""
        let one = chs.count == 1 && units[first]?.count == 1
        return "\(short(chs)) · \(one || title.isEmpty ? own : title)"
    }

    /// Unit numbers in the course's order: "2.2" before "2.10" (as text it is the other way round).
    public static func before(_ a: String, _ b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? Int.max }
        let y = b.split(separator: ".").map { Int($0) ?? Int.max }
        return x == y ? a < b : x.lexicographicallyPrecedes(y)
    }

    /// Items under one heading: a unit's, or the part of a unit that is in one chapter.
    public struct Group<Item>: Identifiable {
        public let chapter: Int
        public let unit: String
        public let label: String
        public var items: [Item]
        public var id: String { "\(chapter) \(unit)" }
    }

    /// The items in the pick under their headings, by chapter, then unit number; what has no chapter comes last.
    public static func groups<Item>(_ items: [Item], pick: Int = 0, titles: [String: String] = [:],
                                    unit: (Item) -> String, words: (Item) -> String) -> [Group<Item>] {
        var out: [Group<Item>] = []
        var at: [String: Int] = [:]
        for item in items {
            let u = unit(item), w = words(item)
            guard has(pick: pick, unit: u, words: w) else { continue }
            let chapter = chapters(unit: u, words: w).first ?? Int.max
            let key = "\(chapter) \(u)"
            if let i = at[key] { out[i].items.append(item); continue }
            at[key] = out.count
            out.append(Group(chapter: chapter, unit: u, label: label(unit: u, title: titles[u] ?? "", words: w), items: [item]))
        }
        return out.sorted { $0.chapter == $1.chapter ? before($0.unit, $1.unit) : $0.chapter < $1.chapter }
    }
}
