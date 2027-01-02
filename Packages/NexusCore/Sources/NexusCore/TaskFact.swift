import Foundation

/// The one fact a calm task row says (Dec 28 2026, the laptop's TaskLine.tsx `factOf` with its words): its deadline, else who it waits
/// on, else its day where the list doesn't say the day already. Under Waiting on the wait comes first, under Done the day it was ticked.
/// A longer repeat still waiting on a missed day says that day before all of them ("for 31 Jan").
public struct TaskFact: Equatable, Sendable {
    public enum Kind: String, Sendable { case done, missed, due, wait, plan }
    /// late, near (two days or less, or a week that passed), waiting, or quiet
    public enum Tone: Sendable { case quiet, near, late, wait }

    public let kind: Kind
    public let text: String
    public let tone: Tone

    public init(_ kind: Kind, _ text: String, _ tone: Tone = .quiet) {
        self.kind = kind
        self.text = text
        self.tone = tone
    }

    /// `byDay`: the list is under its days already. `waits`: the wait is what the list is about. `doneLens`: Tasks' Done.
    public static func of(_ t: NexusTask, today: String, byDay: Bool = false, waits: Bool = false, doneLens: Bool = false) -> TaskFact? {
        let ticked = doneLens ? t.doneOn.map { String($0.prefix(10)) } : nil
        if let ticked { return TaskFact(.done, "done " + (ticked == today ? "today" : Days.label(ticked))) }
        let wait = t.waitingOn.map { TaskFact(.wait, "waiting on \($0)", .wait) }
        if waits, let wait { return wait }
        if let missed = t.missedWords(today) { return TaskFact(.missed, missed, .near) }
        if let due = t.due, !t.isDone(on: today) {
            return TaskFact(.due, DaySays.due(due, today: today), Days.between(today, due) < 0 ? .late : Days.between(today, due) <= 2 ? .near : .quiet)
        }
        return wait ?? (byDay ? nil : plan(t, today: today))
    }

    /// the next day it is planned for ("tomorrow 4pm"), or its week or month
    static func plan(_ t: NexusTask, today: String) -> TaskFact? {
        guard !t.isDone(on: today) else { return nil }
        if let next = t.plannedDays.filter({ Days.isIso($0) && $0 >= today }).min() {
            return TaskFact(.plan, DaySays.name(next, today: today) + (t.time(on: next).flatMap(DaySays.clock).map { " " + $0 } ?? ""))
        }
        guard let some = t.sometime.flatMap({ Sometime.info($0, today: today) }) else { return nil }
        return TaskFact(.plan, some.label.lowercased(), some.state == "passed" ? .near : .quiet)
    }
}

/// A day and a deadline as every list says them (the laptop's dates.ts).
public enum DaySays {
    /// "today", "tomorrow", "Sun", or "Thu 26 Nov" further out
    public static func name(_ iso: String, today: String) -> String {
        let n = Days.between(today, iso)
        if n == 0 { return "today" }
        if n == 1 { return "tomorrow" }
        if n == -1 { return "yesterday" }
        return n > 1 && n < 7 ? Days.shortDay(iso) : Days.label(iso)
    }

    /// "due Sun", or "2 days late" once it has passed
    public static func due(_ iso: String, today: String) -> String {
        let n = Days.between(today, iso)
        return n < 0 ? "\(-n) day\(n == -1 ? "" : "s") late" : "due " + name(iso, today: today)
    }

    /// "16:30" as "4:30pm"
    static func clock(_ hm: String) -> String? {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return nil }
        let h = p[0] % 12 == 0 ? 12 : p[0] % 12
        return "\(h)" + (p[1] > 0 ? ":" + (p[1] < 10 ? "0" : "") + "\(p[1])" : "") + (p[0] < 12 ? "am" : "pm")
    }
}
