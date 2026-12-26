import Foundation

/// The pages he was on, as this device keeps them (Dec 23 2026; Sources/Web/BrowserHistory.swift stores them, on this device only),
/// and how the Browser's library lays any of its lists out: by day, a site's pages of one day together.
public enum WebHistory {
    public struct Visit: Codable, Equatable, Sendable, Identifiable {
        public var url: String
        public var title: String
        /// when he was last on it that day (ms)
        public var at: Int64
        public var id: String { "\(at)|\(url)" }
        public init(url: String, title: String, at: Int64) { self.url = url; self.title = title; self.at = at }
    }
    /// the most pages kept, the oldest going first
    public static let most = 1500

    /// A page he is on, first in the list (newest first). The same page again on the same day moves up instead of showing twice; only
    /// pages of the web are kept.
    public static func saw(_ list: [Visit], url: String, title: String, at: Int64, most: Int = most) -> [Visit] {
        let low = url.lowercased()
        guard low.hasPrefix("http://") || low.hasPrefix("https://") else { return list }
        let key = WebCarry.pageKey(url), day = WebCarry.day(at)
        var out = list
        var named = title
        // (newest first, so a day's pages end where an older day begins)
        if let i = out.firstIndex(where: { WebCarry.pageKey($0.url) == key }), WebCarry.day(out[i].at) == day {
            if named.isEmpty { named = out[i].title }
            out.remove(at: i)
        }
        out.insert(Visit(url: url, title: named, at: at), at: 0)
        return Array(out.prefix(most))
    }

    /// Put back what was taken out (Undo), among what came since.
    public static func restored(_ list: [Visit], _ gone: [Visit], most: Int = most) -> [Visit] {
        let have = Set(list.map(\.id))
        return Array((list + gone.filter { !have.contains($0.id) }).sorted { $0.at > $1.at }.prefix(most))
    }

    /// every word he typed is somewhere in the texts
    public static func matches(_ query: String, _ texts: [String]) -> Bool {
        let hay = texts.joined(separator: " ")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { hay.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    public struct Group<T> {
        /// what gathers them (a site, or a page)
        public var key: String
        public var items: [T]
    }
    public struct Day<T> {
        /// "" when the time isn't known
        public var day: String
        public var label: String
        public var groups: [Group<T>]
        public var count: Int { groups.reduce(0) { $0 + $1.items.count } }
    }

    /// The items by day, newest day first; within a day those with one key together, where the newest of them is.
    public static func days<T>(_ items: [T], today: String, at: (T) -> Int64, key: (T) -> String) -> [Day<T>] {
        var out: [Day<T>] = []
        for x in items.sorted(by: { at($0) > at($1) }) {
            let ms = at(x), d = ms > 0 ? WebCarry.day(ms) : "", k = key(x)
            if out.last?.day != d { out.append(Day(day: d, label: dayLabel(d, today: today), groups: [])) }
            let n = out.count - 1
            if let g = out[n].groups.firstIndex(where: { $0.key == k }) { out[n].groups[g].items.append(x) } else { out[n].groups.append(Group(key: k, items: [x])) }
        }
        return out
    }

    /// "Today", "Yesterday", "Mon 14 Dec"
    public static func dayLabel(_ day: String, today: String) -> String {
        if day.isEmpty { return "Earlier" }
        switch Days.between(day, today) {
        case 0: return "Today"
        case 1: return "Yesterday"
        default: return Days.label(day)
        }
    }
}
