import Foundation

/// The rules of Time's Goals tab (the laptop's time/Goals.tsx): hours as they are typed, and the hours a paper suggests.
public enum TimeGoalRules {
    /// the most a day's goal may be, in minutes (the laptop's 16 hours), and a week's
    public static let mostADay = 16 * 60
    public static let mostAWeek = 100 * 60

    /// Hours typed as "5", "2.5", "2,5" or "5h", in minutes; nothing typed is 0, nil is not hours.
    public static func minutes(_ typed: String) -> Int? {
        var s = typed.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if s.lowercased().hasSuffix("h") { s = String(s.dropLast()).trimmingCharacters(in: .whitespaces) }
        if s.isEmpty { return 0 }
        guard s.allSatisfy({ ("0"..."9").contains($0) || $0 == "." }), let h = Double(s), h.isFinite, h <= 1000 else { return nil }
        return Int((h * 60).rounded())
    }

    /// Minutes as the box shows them: "2.5", "" for none.
    public static func hours(_ minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return "" }
        let tenths = Int((Double(minutes) / 6).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }

    /// A paper in the next three weeks, and the hours a week it suggests: more the nearer it is.
    public struct Exam: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let date: String
        public let hours: Int
    }

    public static func suggested(days: Int) -> Int? {
        guard (0...21).contains(days) else { return nil }
        return days <= 7 ? 8 : days <= 14 ? 5 : 3
    }

    /// From the backend's `exams`.
    public static func exams(_ v: JSONValue) -> [Exam] {
        (v["subjects"]?.array ?? []).compactMap { s in
            guard let id = s["id"]?.string, let e = s["exam"], let date = e["date"]?.string, let days = e["days"]?.number,
                  let hours = suggested(days: Int(days)) else { return nil }
            return Exam(id: id, name: s["name"]?.string ?? id, date: date, hours: hours)
        }
    }

    /// `habits/habits.yaml` with one habit's goal changed and every other character as it was (the backend's `habitSave` writes the
    /// file anew, and drops what it doesn't know); nil when the habit isn't in it. A habit is a line `  - {"id":…}`.
    public static func habitGoal(_ text: String, id: String, minutes: Int) -> String? {
        // (by scalars: "\r\n" is one Character, and a file from Windows would be one line)
        var lines = text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
        for (i, line) in lines.enumerated() {
            let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard l.hasPrefix("- "), let v = try? JSONValue.parse(String(l.dropFirst(2))), v["id"]?.string == id else { continue }
            var next = line
            if let r = line.range(of: #""goal"\s*:\s*-?[0-9][0-9.eE+-]*"#, options: .regularExpression) {
                next.replaceSubrange(r, with: "\"goal\":\(minutes)")
            } else if v["goal"] == nil, let r = line.range(of: "}", options: .backwards) {
                next.replaceSubrange(r, with: ",\"goal\":\(minutes)}")
            }
            // (written only when it reads back as asked)
            let l2 = next.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let back = try? JSONValue.parse(String(l2.dropFirst(2))), back["goal"]?.number == Double(minutes) else { return nil }
            lines[i] = next
            return lines.joined(separator: "\n")
        }
        return nil
    }
}

/// A tracked session's day and times while they are changed in place (Time › Sessions). What wasn't touched keeps its seconds.
public struct SessionTimes: Equatable {
    private let was: (start: Date, end: Date?)
    private let calendar: Calendar
    /// any time on the day it began
    public var day: Date
    /// minutes into the day; `to` means nothing while it runs
    public var from: Int
    public var to: Int
    private let first: (day: Date, from: Int, to: Int)

    public init(start: Date, end: Date?, calendar: Calendar? = nil) {
        was = (start, end)
        let calendar = calendar ?? Days.calendar
        self.calendar = calendar
        let a = Self.minute(start, calendar), b = end.map { Self.minute($0, calendar) } ?? 0
        day = start; from = a; to = b
        first = (start, a, b)
    }

    public static func == (a: SessionTimes, b: SessionTimes) -> Bool { a.start == b.start && a.end == b.end && a.from == b.from && a.to == b.to }

    static func minute(_ d: Date, _ c: Calendar) -> Int { c.component(.hour, from: d) * 60 + c.component(.minute, from: d) }
    private func at(_ minute: Int, _ day: Date) -> Date { calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day) ?? day }
    private var shift: Int { calendar.dateComponents([.day], from: calendar.startOfDay(for: first.day), to: calendar.startOfDay(for: day)).day ?? 0 }
    private func shifted(_ d: Date) -> Date { shift == 0 ? d : calendar.date(byAdding: .day, value: shift, to: d) ?? d }

    /// the two as a time picker takes and gives them
    public var fromDate: Date { get { at(from, day) } set { from = Self.minute(newValue, calendar) } }
    public var toDate: Date { get { at(to, day) } set { to = Self.minute(newValue, calendar) } }

    public var moved: Bool { shift != 0 || from != first.from || (was.end != nil && to != first.to) }
    public var start: Date { from == first.from ? shifted(was.start) : at(from, day) }

    /// An end earlier in the day than the start is the next day's.
    public var end: Date? {
        guard let old = was.end else { return nil }
        if to == first.to, from == first.from || old.timeIntervalSince(was.start) >= 86_400 { return shifted(old) }
        var e = at(to, day)
        if to == first.to { e = e.addingTimeInterval(TimeInterval(calendar.component(.second, from: old))) }
        if to < from { e = calendar.date(byAdding: .day, value: 1, to: e) ?? e }
        return e
    }

    /// It ends on another day than it began.
    public var overnight: Bool { end.map { !calendar.isDate($0, inSameDayAs: start) } ?? false }

    /// What is wrong with them, in words; nil when they can be saved.
    public func problem(now: Date = Date()) -> String? {
        if start > now { return "It can't start later than now." }
        guard let end else { return nil }
        if end <= start { return "The end has to be after the start." }
        return end > now.addingTimeInterval(60) ? "It can't end later than now." : nil
    }
}
