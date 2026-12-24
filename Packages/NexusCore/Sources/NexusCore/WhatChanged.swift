import Foundation

/// What changed, at the top of Home's Needs you (the laptop's `desktop/src/screens/Away.tsx`): what came in, what Claude changed, what
/// is new in Nexus and what Claude is building, since he last looked. The first two are the backend's `sinceYesterday`, the other two
/// the Roadmap asks that moved (`ideas`, an ask's status and `edited`). Got it marks everything shown as seen, on this device: by name
/// for the first two (they carry a day, not always a time), by time for the asks. Every field may be missing (an older core).
public enum WhatChanged {
    /// With nothing seen yet: the last 16 hours (one night); never more than three days back.
    static let first: TimeInterval = 16 * 3600, most: TimeInterval = 3 * 86400
    /// A group shows this many, the rest one tap away.
    public static let cap = 3

    public enum Kind: String, CaseIterable, Sendable {
        case came, changed, shipped, building
        public var title: String {
            switch self {
            case .came: return "Came in"
            case .changed: return "Claude changed"
            case .shipped: return "New in Nexus"
            case .building: return "Claude is building"
            }
        }
        /// its rest is in the Roadmap, not opened in place
        public var roadmap: Bool { self == .shipped || self == .building }
    }

    /// Where a line goes.
    public enum Target: Equatable, Sendable { case task(String), mail(String), place(String), claude, roadmap }

    public struct Line: Equatable, Identifiable, Sendable {
        /// what "seen" is kept by
        public var id: String
        /// who, said first and bold ("Ms Kirby"), or nothing
        public var who: String
        public var text: String
        public var to: Target
        /// an ask: when it moved
        public var moved: Date?
        public init(id: String, who: String = "", text: String, to: Target, moved: Date? = nil) {
            self.id = id; self.who = who; self.text = text; self.to = to; self.moved = moved
        }
    }

    public struct Group: Equatable, Identifiable, Sendable {
        public var kind: Kind
        public var lines: [Line]
        public var id: String { kind.rawValue }
        public init(kind: Kind, lines: [Line]) { self.kind = kind; self.lines = lines }
    }

    // MARK: seen

    public struct Seen: Equatable, Sendable {
        public var at: Date
        public var ids: [String]
        public init(at: Date, ids: [String]) { self.at = at; self.ids = ids }

        /// What is kept on the device, as it counts now.
        public static func start(at: Date?, ids: [String], now: Date) -> Seen {
            Seen(at: max(at ?? now.addingTimeInterval(-WhatChanged.first), now.addingTimeInterval(-WhatChanged.most)), ids: ids)
        }

        /// Got it: everything shown is seen, the newest 200 names kept.
        public func after(_ groups: [Group], now: Date) -> Seen {
            let shown = groups.flatMap { g in g.kind.roadmap ? [] : g.lines.map(\.id) }
            var had = Set<String>()
            let all = (shown + ids).filter { had.insert($0).inserted }
            return Seen(at: now, ids: Array(all.prefix(200)))
        }
    }

    // MARK: reading

    /// Everything the two answers hold, whether seen or not (`shown` leaves the seen out).
    public static func read(since: JSONValue?, ideas: JSONValue?) -> [Group] {
        var came: [Line] = []
        for r in since?["replied"]?.array ?? [] {
            let id = r["id"]?.string ?? "", title = r["title"]?.string ?? "", from = r["from"]?.string ?? ""
            if id.isEmpty && title.isEmpty { continue }
            came.append(Line(id: "reply:\(id):\(from)", who: from, text: from.isEmpty ? "A reply about \(title)" : " replied about \(title)", to: target(r["open"], task: id)))
        }
        for t in since?["came"]?.array ?? [] {
            guard let id = t["id"]?.string, let title = t["title"]?.string else { continue }
            came.append(Line(id: "came:" + id, text: title, to: .task(id)))
        }
        var changed: [Line] = []
        for d in since?["duet"]?.array ?? [] {
            guard let words = d["words"]?.string, !words.isEmpty else { continue }
            changed.append(Line(id: "duet:\(d["t"]?.string ?? ""):\(words)", text: words, to: .claude))
        }
        let when = Stamp()
        var shipped: [Line] = [], building: [Line] = []
        for x in ideas?["ideas"]?.array ?? [] {
            let status = x["status"]?.string
            guard status == "shipped" || status == "building", let id = x["id"]?.string, let at = when.date(x["edited"]?.string) else { continue }
            let title = x["title"]?.string ?? ""
            let line = Line(id: "ask:" + id, text: title.isEmpty ? x["text"]?.string ?? "" : title, to: .roadmap, moved: at)
            if status == "shipped" { shipped.append(line) } else { building.append(line) }
        }
        return [Group(kind: .came, lines: unique(came)), Group(kind: .changed, lines: unique(changed)),
                Group(kind: .shipped, lines: unique(shipped)), Group(kind: .building, lines: unique(building))]
    }

    /// What is new since `seen`: the groups with something in them.
    public static func shown(_ all: [Group], seen: Seen) -> [Group] {
        let ids = Set(seen.ids)
        return all.compactMap { g in
            let lines = g.lines.filter { l in
                if let at = l.moved { return at > seen.at }
                return !ids.contains(l.id)
            }
            return lines.isEmpty ? nil : Group(kind: g.kind, lines: lines)
        }
    }

    /// A reply is among them, so Needs you leaves its own row for it out.
    public static func replied(_ groups: [Group]) -> Bool {
        groups.contains { $0.kind == .came && $0.lines.contains { $0.id.hasPrefix("reply:") } }
    }

    /// Lines are told apart by id on screen, so one said twice is said once.
    private static func unique(_ lines: [Line]) -> [Line] {
        var had = Set<String>()
        return lines.filter { had.insert($0.id).inserted }
    }

    /// Where the reply is: its mail in the Gmail (a school one, `school:<id>`, opens Mail), its place, else the task that waits.
    private static func target(_ open: JSONValue?, task: String) -> Target {
        guard let place = open?["place"]?.string else { return .task(task) }
        let at = open?["at"]?.string ?? ""
        if place == "mail", !at.isEmpty, !at.hasPrefix("school:") { return .mail(at) }
        return .place(place)
    }

    /// An ask's `edited`: "2026-12-22T10:00:00Z", with or without parts of a second, or a day alone.
    private struct Stamp {
        let whole = ISO8601DateFormatter(), parts = ISO8601DateFormatter(), day = ISO8601DateFormatter()
        init() {
            parts.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            day.formatOptions = [.withFullDate]
        }
        func date(_ s: String?) -> Date? {
            guard let s else { return nil }
            return whole.date(from: s) ?? parts.date(from: s) ?? (s.count == 10 ? day.date(from: s) : nil)
        }
    }
}
