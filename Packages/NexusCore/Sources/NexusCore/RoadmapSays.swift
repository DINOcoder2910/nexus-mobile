import Foundation

/// What a row of the Roadmap says beside its name, and what stands beside the list with nothing picked (Dec 28 2026; the laptop's
/// roadmap.ts rowNote, touchedAgo and askGroups, and AsksAside.tsx), in the laptop's words.
public struct RoadmapNote: Equatable, Sendable {
    public var text: String
    /// it asks him something
    public var asks = false
}

/// One row, read once: an ask's keys are YAML, too slow to read again for every row drawn.
public struct RoadmapSaid: Equatable, Sendable {
    public var title: String
    public var note: RoadmapNote?
    public var area: String?
    public var ago: String
    /// how its state is drawn: waiting, unclear, building, built, asked, later, parked, done
    public var mark: String
    public var isAsk: Bool
    /// what a press of the mark says it is ("Being built", "An idea")
    public var state: String
}

extension Roadmap {
    /// the days since anyone touched an ask that has gone quiet; 0 while it hasn't
    public static func staleDays(_ x: Idea, today: String) -> Int { stale(x, today: today) ? Days.between(lastTouch(x), today) : 0 }

    /// how long since it was last touched (a done one: since it was done), in the fewest letters: today, 4d, 3w, 5mo
    public static func touchedAgo(_ x: Idea, today: String) -> String {
        let t = x.done ?? lastTouch(x)
        guard TableRules.isDay(t), TableRules.isDay(today) else { return "" }
        let d = Days.between(t, today)
        if d <= 0 { return "today" }
        if d < 7 { return "\(d)d" }
        if d < 60 { return "\(d / 7)w" }
        return d < 700 ? "\(Int(Double(d) / 30.4))mo" : "\(d / 365)y"
    }

    /// a day as a sentence has it: today, yesterday, tomorrow, Friday (within the week), else "Fri 2 Jan" (dates.ts dayName)
    public static func dayName(_ iso: String, today: String) -> String {
        guard TableRules.isDay(iso) else { return iso }
        switch Days.between(today, iso) {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        case 2...6: return ["Sun": "Sunday", "Mon": "Monday", "Tue": "Tuesday", "Wed": "Wednesday", "Thu": "Thursday", "Fri": "Friday", "Sat": "Saturday"][String(Days.label(iso).prefix(3))] ?? Days.label(iso)
        default: return Days.label(iso)
        }
    }

    /// The one fact beside its name in the list: what it asks him, or that it went quiet, the day it comes back, its note.
    public static func rowNote(_ x: Idea, today: String) -> RoadmapNote? {
        if x.done != nil { return nil }
        if unclear(x) { return RoadmapNote(text: "Whose is it, Claude’s or yours?", asks: true) }
        if isAsk(x) {
            let st = status(x)
            if st == "waiting" { return RoadmapNote(text: get(x, "waits") ?? "Waits on you", asks: true) }
            if st == "later" {
                return standing(x, today: today) == "asked" ? RoadmapNote(text: "You said later. Still want it?", asks: true)
                    : RoadmapNote(text: "Back \(dayName(get(x, "due") ?? "", today: today))")
            }
            let d = staleDays(x, today: today)
            if d > 0 { return RoadmapNote(text: "No change in \(d) days") }
        }
        return x.note.flatMap { $0.isEmpty ? nil : RoadmapNote(text: $0) }
    }

    /// how its state is drawn (List.tsx Mark)
    public static func mark(_ x: Idea, today: String) -> String {
        if x.done != nil { return "done" }
        if unclear(x) { return "unclear" }
        if status(x) == "later" { return "later" }
        return isAsk(x) ? standing(x, today: today) : "asked"
    }

    public static func said(_ x: Idea, today: String) -> RoadmapSaid {
        let ask = isAsk(x)
        return RoadmapSaid(title: x.shownTitle, note: rowNote(x, today: today), area: x.screen ?? x.topic, ago: touchedAgo(x, today: today), mark: mark(x, today: today),
                           isAsk: ask, state: x.done != nil ? "Done" : ask ? word[standing(x, today: today)] ?? "" : "An idea")
    }

    /// a few quiet words beside a group's name
    public static func groupWords(_ at: String) -> String? {
        ["needs": "your answer, or one gone quiet", "building": "a thread is on each", "ship": "built, ships by itself",
         "asked": "asked for, no thread yet", "later": "each comes back on its day", "parked": "you set these aside",
         "new": "Claude sorts these"][at]
    }

    /// One line of "Where your asks stand": the list's own group, so a count here is the count there.
    public struct Stand: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var count: Int
        /// its first row, to go to
        public var first: String
    }
    public static func stand(_ rows: [RoadmapRow]) -> [Stand] {
        ["needs", "building", "ship", "asked", "later", "parked"].compactMap { at in
            let some = rows.filter { $0.at == at }
            guard let first = some.first else { return nil }
            return Stand(id: at, name: stands.first { $0.id == at }?.name ?? at, count: some.count, first: first.id)
        }
    }

    /// "21 open · 4 need you · 4 being built": countLine where there is room for a few words
    public static func shortLine(_ stand: [Stand]) -> String {
        func n(_ id: String) -> Int { stand.first { $0.id == id }?.count ?? 0 }
        var bits = ["\(stand.reduce(0) { $0 + $1.count }) open"]
        if n("needs") > 0 { bits.append(n("needs") == 1 ? "1 needs you" : "\(n("needs")) need you") }
        if n("building") > 0 { bits.append("\(n("building")) being built") }
        return bits.joined(separator: " · ")
    }

    /// what shipped in the last two weeks, newest first
    public static func shippedLately(_ items: [Idea], today: String, most: Int = 5) -> [Idea] {
        let since = Days.add(today, -14)
        let some = items.filter { ($0.done ?? "") >= since && status($0) == "shipped" }
        return Array(some.enumerated().sorted { ($1.element.done ?? "", $0.offset) < ($0.element.done ?? "", $1.offset) }.map(\.element).prefix(most))
    }

    /// Kept after going quiet: touched today, nothing else changed.
    public static func keep(_ items: [Idea], _ id: String, now: String) -> [Idea] { Ideas.change(items, id, now: now) { _ in true } }

    /// "By you · Wed 23 Dec · iPhone"
    public static func addedWords(_ x: Idea, today: String) -> String {
        let from = (x.from ?? "").lowercased()
        let device = from.contains("ipad") ? "iPad" : from.contains("phone") ? "iPhone" : from.contains("laptop") || from.contains("desktop") ? "laptop" : nil
        return [addedByClaude(x) ? "By Claude" : "By you", x.added.map { dayName($0, today: today) }, device].compactMap { $0 }.joined(separator: " · ")
    }
}
