import Foundation

/// Times, places and actions in words, for what Activity shows, as the laptop says them (nexus desktop/src/community/words.ts). Always their
/// clock: minutes into their day.
enum ActivityWords {
    typealias Span = ClientActivity.Span
    typealias Moment = ClientActivity.Moment

    static func half(_ minute: Int) -> String { (minute / 60) % 24 < 12 ? "AM" : "PM" }
    private static func at(_ m: Int) -> String {
        let h = (m / 60) % 12, rest = m % 60
        return "\(h == 0 ? 12 : h):\(rest < 10 ? "0" : "")\(rest)"
    }
    /// "4:05 to 4:47 PM", "11:50 AM to 12:20 PM", "4:05 PM" for a moment
    static func clock(_ s: Span) -> String {
        if s.from == s.to { return moment(s.to) }
        return half(s.from) == half(s.to) ? "\(at(s.from)) to \(moment(s.to))" : "\(moment(s.from)) to \(moment(s.to))"
    }
    /// "4:20 PM"
    static func moment(_ m: Int) -> String { "\(at(m)) \(half(m))" }
    /// "4 PM"
    static func hour(_ h: Int) -> String { "\(h % 12 == 0 ? 12 : h % 12) \(half(h * 60))" }
    /// "1h 5m", "under 1m"
    static func time(_ minutes: Double) -> String { ClientCourse.spent(Int(minutes.rounded()) * 60) }
    /// "1 hour 5 minutes"
    static func minutes(_ n: Double) -> String {
        let all = Int(n.rounded()), h = all / 60, m = all % 60
        var parts: [String] = []
        if h > 0 { parts.append(h == 1 ? "1 hour" : "\(h) hours") }
        if m > 0 { parts.append(m == 1 ? "1 minute" : "\(m) minutes") }
        return parts.isEmpty ? "under a minute" : parts.joined(separator: " ")
    }

    static func day(_ day: String, _ today: String) -> String { day == today ? "today" : day == Days.add(today, -1) ? "yesterday" : Days.label(day) }
    /// "23 Dec"
    static func date(_ day: String) -> String { String(Days.label(day).dropFirst(4)) }
    /// "yesterday, 4:20 PM", the day alone when the time isn't known
    static func when(_ m: Moment, _ today: String) -> String { day(m.day, today) + (m.minute.map { ", " + moment($0) } ?? "") }

    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    /// "Tuesday 23 December"
    static func long(_ day: String) -> String {
        guard let (_, m, d) = Days.parts(day), (1...12).contains(m) else { return day }
        return "\(weekdays[Days.weekday(day)]) \(d) \(months[m - 1])"
    }
    /// "Tuesday 23 December, 43 minutes, 4:05 to 4:47 PM"
    static func spoken(_ day: String, _ d: ClientActivity.Day?) -> String {
        guard let d else { return "\(long(day)), nothing" }
        let times: [String] = d.spans.isEmpty ? ["time of day not recorded"] : d.spans.map(clock)
        return ([long(day), minutes(d.minutes)] + times).joined(separator: ", ")
    }

    static func upper(_ t: String) -> String { t.prefix(1).uppercased() + t.dropFirst() }
    /// "Today, Inbox and Planner"
    static func listed(_ l: [String]) -> String {
        guard l.count > 1, let last = l.last else { return l.first ?? "" }
        return l.dropLast().joined(separator: ", ") + " and " + last
    }

    // MARK: places and actions

    /// "planner" -> "Planner", "settings/look" -> "Settings", "subject/study/learn" -> "A class, Study"; a course's own screen has its name
    static func screen(_ key: String) -> String {
        let parts = key.split(separator: "/").map { String($0) }
        guard let first = parts.first else { return "Nexus" }
        if first == "subject" { return parts.count > 1 ? "A class, " + spaced(parts[1]) : "A class" }
        return ClientCourse.names[first] ?? spaced(first)
    }

    private static let actions: [String: String] = [
        "tick": "Tasks ticked", "taskAdd": "Tasks added", "taskEdit": "Tasks changed", "capture": "Things captured", "parseLine": "Lines typed in a quick add",
        "newFile": "Files made", "claudeTurn": "Questions to Claude", "tutorTurn": "Questions to the tutor", "recordingBegin": "Recordings started",
        "cardGrade": "Cards reviewed", "learnDone": "Lessons finished", "boardNew": "Boards made", "boardEdit": "Changes on boards", "msgSend": "Messages sent",
        "ideaAdd": "Ideas added", "capturePhoto": "Photos captured", "packAdd": "Features added", "stickySave": "Notes stuck up",
    ]
    /// what Nexus runs by itself while they work (saving as they type, keeping a copy, setting up): never something they did
    static let itself: Set<String> = ["webKeysSet", "boardTextSave", "historyKeep", "claudeChatSave"]
    /// The laptop counts commands by their name: the common ones in words, the rest as they are, spaced ("habitLog" -> "Habit log").
    static func action(_ key: String) -> String { actions[key] ?? spaced(key) }

    /// "3 tasks ticked", "1 task ticked", "Habit log 9 times"
    static func did(_ key: String, _ n: Int) -> String {
        guard let name = actions[key] else { return n == 1 ? spaced(key) : "\(spaced(key)) \(n) times" }
        var words = name.split(separator: " ").map { String($0) }
        words[0] = words[0].lowercased()
        if n == 1, words[0].hasSuffix("s") { words[0].removeLast() }
        return "\(n) " + words.joined(separator: " ")
    }

    static func spaced(_ key: String) -> String {
        var out = ""
        for c in key {
            if c == "-" || c == "_" || c == "." || c == ":" { out.append(" ") }
            else if c.isUppercase, let last = out.last, last != " ", !last.isUppercase { out.append(" " + c.lowercased()) }
            else { out.append(c) }
        }
        return upper(out)
    }

    /// Names as a list has them: capitals don't count.
    static func before(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() ? a < b : a.lowercased() < b.lowercased() }
}

extension Array {
    /// In order, those that are equal as they were.
    func steady(_ before: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { a, b in before(a.element, b.element) || (!before(b.element, a.element) && a.offset < b.offset) }.map(\.element)
    }
}

extension ClientActivity {
    /// A moment on their clock; no `minute` when only the day is known.
    public struct Moment: Equatable, Sendable {
        public var day: String
        public var minute: Int?
        public init(day: String, minute: Int?) { self.day = day; self.minute = minute }

        /// One that says its zone is put on their clock, one without is on it already; nil when it is no moment.
        init?(_ iso: String?, _ zone: TimeZone) {
            guard let iso, ClientActivity.isDay(String(iso.prefix(10))) else { return nil }
            let rest = iso.dropFirst(10)
            if rest.hasSuffix("Z") || rest.contains("+") || rest.contains("-"), let d = Clients.date(iso) {
                var c = Calendar(identifier: .gregorian)
                c.timeZone = zone
                let p = c.dateComponents([.hour, .minute], from: d)
                self.init(day: ClientActivity.iso(d, zone), minute: (p.hour ?? 0) * 60 + (p.minute ?? 0))
            } else {
                self.init(day: String(iso.prefix(10)), minute: ClientActivity.clock(String(rest.dropFirst().prefix(5))))
            }
        }

        /// Earlier is less; on one day a time comes before none.
        static func first(_ all: [Moment?]) -> Moment? {
            all.compactMap { $0 }.min { a, b in a.day == b.day ? (a.minute ?? 1441) < (b.minute ?? 1441) : a.day < b.day }
        }
        /// On one day a time wins from the day alone here too.
        static func last(_ all: [Moment?]) -> Moment? {
            all.compactMap { $0 }.max { a, b in a.day == b.day ? (a.minute ?? -1) < (b.minute ?? -1) : a.day < b.day }
        }
    }
}
