import Foundation

/// The hub's invented answers about everyone on the Community, for "How it's going" (`-NexusTestClients`, ClientsSample.hub): six people, four of
/// them in the sample client. Tomas had errors, Noah went quiet, Anton and Lena have no chat.
extension ClientsSample {
    static let mila = "k3j9x2ab"
    private struct Someone {
        var id: String
        var name: String
        var version: String
        var os: String
        /// minutes since they were last there, and days since their first
        var ago: Double
        var since: Double
        var mins: Double
        var errors: Double
        var top: [String]
        /// minutes on each of the days so many back
        var days: [(back: Int, mins: Double)]
    }
    private static let everybody = [
        Someone(id: mila, name: "Mila", version: "1.3.0", os: "macos", ago: 2, since: 60, mins: 372, errors: 0, top: ["planner", "today", "subject/study/learn"], days: [(8, 34), (5, 66), (2, 25), (1, 68), (0, 20)]),
        Someone(id: "in5s4q1d", name: "Ines Duarte", version: "1.4.0", os: "windows", ago: 40, since: 48, mins: 251, errors: 0, top: ["board", "planner"], days: [(12, 45), (6, 8), (3, 52), (0, 31)]),
        Someone(id: "to8m2r7c", name: "Tomas Berg", version: "1.3.0", os: "windows", ago: 130, since: 41, mins: 184, errors: 3, top: ["calendar"], days: [(9, 12), (7, 28), (4, 95), (1, 18)]),
        Someone(id: "an6t0n3e", name: "Anton Reis", version: "1.4.0", os: "windows", ago: 1500, since: 12, mins: 96, errors: 0, top: ["calendar", "mail"], days: [(11, 40), (1, 56)]),
        Someone(id: "le1n4h8f", name: "Lena Holm", version: "1.3.0", os: "macos", ago: 4400, since: 5, mins: 44, errors: 0, top: ["brain"], days: [(5, 14), (3, 30)]),
        Someone(id: "no2a9l5g", name: "Noah Lindqvist", version: "1.2.0", os: "windows", ago: 9 * 1440 + 60, since: 55, mins: 25, errors: 0, top: ["today"], days: [(9, 25)]),
    ]

    private static func o(_ pairs: (String, JSONValue)...) -> JSONValue { .object(pairs) }
    private static func s(_ t: String) -> JSONValue { .string(t) }
    private static func n(_ i: Double) -> JSONValue { .number(i) }
    private static func texts(_ t: [String]) -> JSONValue { .array(t.map { .string($0) }) }
    private static func counts(_ all: [(String, Double)]) -> JSONValue { .object(all.map { ($0.0, .number($0.1)) }) }
    private static func secs(_ now: Date, _ minutes: Double) -> JSONValue { .number((now.timeIntervalSince1970 - minutes * 60).rounded(.down)) }
    private static func day(_ now: Date, _ back: Int) -> String { Days.add(ClientActivity.iso(now, .current), -back) }

    /// `GET /v2/community`
    static func everyone(now: Date) -> JSONValue {
        let people: [JSONValue] = everybody.map { p in
            let days: [(String, JSONValue)] = p.days.map { (day(now, $0.back), o(("mins", n($0.mins)), ("times", .array([])))) }
            return o(("install", s(p.id)), ("sender", s("s-" + p.id.prefix(3))), ("name", s(p.name)), ("version", s(p.version)), ("os", s(p.os)), ("email", .null),
                     ("first", secs(now, p.since * 1440)), ("last", secs(now, p.ago)), ("lastActive", secs(now, p.ago)), ("quiet", .bool(p.ago > 7 * 1440)),
                     ("mins30", n(p.mins)), ("errors30", n(p.errors)), ("top", texts(p.top)), ("days14", .object(days)))
        }
        let each: [Double] = [2, 3, 3, 1, 4, 5, 4, 3, 5, 6, 2, 3, 3, 1, 4, 5, 4, 3, 5, 6, 2, 3, 3, 1, 4, 5, 4, 3, 4, 3]
        let active: [JSONValue] = each.enumerated().map { i, k in o(("day", s(day(now, each.count - 1 - i))), ("people", n(k))) }
        func screen(_ mins: Double) -> JSONValue { o(("opens", n((mins / 6).rounded())), ("mins", n(mins))) }
        return o(("people", .array(people)),
                 ("totals", counts([("people", 6), ("active7", 5), ("new7", 1), ("quiet", 1), ("builders", 1), ("errors30", 3), ("crashes30", 0), ("startMs", 1240), ("pulse", 4.5)])),
                 ("screens", o(("planner", screen(310)), ("today", screen(216)), ("calendar", screen(171)), ("board", screen(92)), ("subject/study/learn", screen(64)), ("subject/study/cards", screen(20)), ("settings/look", screen(12)))),
                 ("actions", counts([("tick", 148), ("taskAdd", 96), ("cardGrade", 61), ("capture", 22), ("claudeTurn", 14)])),
                 ("ai", counts([("requests", 34), ("errors", 1)])), ("slow", counts([("board", 3), ("calendar", 1)])),
                 ("versions", counts([("1.3.0", 3), ("1.4.0", 2), ("1.2.0", 1)])), ("setup", counts([("guide", 6), ("task", 5), ("class", 4), ("cal", 2), ("build", 1)])),
                 ("errorsByVersion", counts([("1.3.0", 3), ("1.4.0", 0)])), ("activeByDay", .array(active)))
    }

    static func profile(_ who: String, now: Date) -> JSONValue {
        guard let p = everybody.first(where: { $0.id == who }) else { return .null }
        let mac = p.os == "macos"
        let handle = p.name.split(separator: " ").first.map { $0.lowercased() } ?? "someone"
        return o(("name", s(p.name)), ("sender", s("s-" + p.id.prefix(3))), ("tz", s(TimeZone.current.identifier)), ("version", s(p.version)), ("os", s(p.os)),
                 ("osVersion", s(mac ? "macOS 15.3" : "Windows 11")), ("installed", s(day(now, Int(p.since)))), ("last", secs(now, p.ago)), ("lastActive", secs(now, p.ago)),
                 ("account", o(("email", s(handle + "@example.com")), ("username", s(handle)), ("checked", .bool(true)))),
                 ("device", o(("screen", s(mac ? "1512x982@2" : "1920x1080@1")), ("memGb", n(16)), ("diskFreeGb", n(41.5)))), ("ai", s("claude")), ("startMs", n(1240)),
                 ("modules", o(("planner", .bool(true)), ("calendar", .bool(true)), ("mail", .bool(false)))), ("setup", texts(["guide", "task", "class"])),
                 ("sharing", o(("usage", .bool(true)), ("building", .bool(who == "in5s4q1d")))))
    }

    /// `GET /v2/community/person` for anyone but Mila
    static func other(_ who: String, now: Date) -> JSONValue {
        guard let p = everybody.first(where: { $0.id == who }) else { return .object([]) }
        let first = p.top.first ?? "today", second = p.top.count > 1 ? p.top[1] : "today"
        let days: [(String, JSONValue)] = p.days.map { d in
            let a = (d.mins * 0.6).rounded()
            let screens = o((first, o(("opens", n(2)), ("mins", n(a)))), (second == first ? "settings" : second, o(("opens", n(1)), ("mins", n(d.mins - a)))))
            return (day(now, d.back), o(("mins", n(d.mins)), ("screens", screens)))
        }
        func failed(_ back: Int, _ place: String, _ message: String) -> JSONValue {
            o(("at", s(day(now, back) + "T18:42:10Z")), ("version", s(p.version)), ("where", s(place)), ("message", s(message)))
        }
        let errors: [JSONValue] = p.errors == 0 ? [] : [failed(9, "calendar", "The week couldn't be drawn"), failed(7, "calendar", "The week couldn't be drawn"), failed(4, "planner", "No task with that id")]
        return o(("profile", profile(who, now: now)), ("days", .object(days)), ("errors", .array(errors)))
    }
}
