import Foundation
import NexusRust

/// Study › Memorize: spaced repetition with FSRS (FSRS-5 with its published default weights), by the shared Rust core (nexus
/// core/src/study/fsrs.rs, the laptop's studyfsrs.js), so the same inputs give the same card on every device and a deck can be
/// reviewed on the laptop, the iPad and the iPhone in turn (StudyTests checks it against what the laptop's own code gives:
/// StudyGolden.swift).
///
/// Times are milliseconds since 1970 (as the laptop counts them), passed in, never read from the clock here. Days are Nexus days:
/// a day starts at `Days.dayStartHour` (04:00), in `FSRS.timeZone` (handed to the core), so a card due in 3 days is due from the
/// start of that day; learning steps (minutes) stay on the clock.
public enum FSRS {
    public static let minute: Int64 = 60_000
    public static let day: Int64 = 86_400_000

    /// The time zone days are counted in (the device's; tests set it).
    public static var timeZone = TimeZone.current

    public struct Grade: Identifiable, Hashable, Sendable {
        public let g: Int
        public let label: String
        public var id: Int { g }
    }
    public static let grades = [Grade(g: 1, label: "Again"), Grade(g: 2, label: "Hard"), Grade(g: 3, label: "Good"), Grade(g: 4, label: "Easy")]

    static var hour: UInt32 { UInt32(max(0, Days.dayStartHour)) }

    // MARK: days

    /// The start of the Nexus day that `ms` falls in.
    public static func dayStartOf(_ ms: Int64) -> Int64 { RustCore.useZone(timeZone); return fsrsDayStartOf(ms: ms, dayStart: hour) }

    /// The start of the Nexus day `days` after the one `now` falls in.
    public static func dueOnDay(_ now: Int64, _ days: Int) -> Int64 {
        RustCore.useZone(timeZone); return fsrsDueOnDay(nowMs: now, days: Int64(days), dayStart: hour)
    }

    public static func daysBetween(_ a: Int64, _ b: Int64) -> Int {
        RustCore.useZone(timeZone); return Int(fsrsDaysBetween(aMs: a, bMs: b, dayStart: hour))
    }

    // MARK: a review

    static func json(_ c: SRSCard) -> JSONValue {
        .object([("state", .string(c.state.rawValue)), ("due", .number(Double(c.due))), ("s", .number(c.s)), ("d", .number(c.d)),
                 ("reps", .number(Double(c.reps))), ("lapses", .number(Double(c.lapses))), ("last", .number(Double(c.last)))])
    }

    /// The card after grade g at time now; the same inputs always give the same card. (The log is the caller's.)
    public static func review(_ card: SRSCard, _ grade: Int, _ now: Int64) -> SRSCard {
        let v = RustCore.review(card: json(card), grade: grade, now: now, dayStart: Days.dayStartHour)
        var out = card
        out.state = v["state"]?.string.flatMap(SRSCard.Phase.init(rawValue:)) ?? card.state
        out.due = Int64(v["due"]?.number ?? Double(card.due))
        out.s = v["s"]?.number ?? card.s
        out.d = v["d"]?.number ?? card.d
        out.reps = Int(v["reps"]?.number ?? Double(card.reps))
        out.lapses = Int(v["lapses"]?.number ?? Double(card.lapses))
        out.last = Int64(v["last"]?.number ?? Double(card.last))
        return out
    }

    public struct Preview: Hashable, Sendable {
        public let grade: Grade
        public let due: Int64
        /// "10 min", "3 days".
        public let inText: String
    }

    /// What each grade would do now.
    public static func preview(_ card: SRSCard, _ now: Int64) -> [Preview] {
        let v = RustCore.preview(card: json(card), now: now, dayStart: Days.dayStartHour).array ?? []
        return grades.map { x in
            let p = v.first { Int($0["g"]?.number ?? 0) == x.g }
            return Preview(grade: x, due: Int64(p?["due"]?.number ?? 0), inText: p?["in"]?.string ?? "")
        }
    }

    /// How long until `due`: minutes and hours today, else whole days.
    public static func untilWords(_ due: Int64, _ now: Int64) -> String {
        RustCore.useZone(timeZone); return fsrsUntilWords(dueMs: due, nowMs: now, dayStart: hour)
    }

    // MARK: a deck's counts and a session's queue

    public struct Counts: Equatable, Sendable {
        public var due = 0, new = 0, learning = 0, known = 0, total = 0
        public init(due: Int = 0, new: Int = 0, learning: Int = 0, known: Int = 0, total: Int = 0) {
            self.due = due; self.new = new; self.learning = learning; self.known = known; self.total = total
        }
    }

    /// what decides where each of these cards stands
    static func heads(_ ids: [String], _ states: [String: SRSCard]) -> [StudyHead?] {
        ids.map { id in states[id].map { StudyHead(state: $0.state.core, due: $0.due) } }
    }

    /// Due now, new (never seen), learning, and known (in review and not due).
    public static func counts(_ cardIds: [String], _ states: [String: SRSCard], _ now: Int64) -> Counts {
        if cardIds.isEmpty { return Counts() }
        let c = studyCounts(cards: heads(cardIds, states), nowMs: now)
        return Counts(due: Int(c.due), new: Int(c.new), learning: Int(c.learning), known: Int(c.known), total: Int(c.total))
    }

    /// The session's first queue: the due cards (most overdue first), then up to `newLimit` new cards in deck order.
    public static func sessionQueue(_ cardIds: [String], _ states: [String: SRSCard], _ now: Int64, newLimit: Int = 20, all: Bool = false) -> [String] {
        studyQueue(ids: cardIds, states: heads(cardIds, states), nowMs: now, newLimit: UInt32(clamping: newLimit), all: all)
    }

    /// The cards due at or before `until` that are not in the queue and still learning (coming back within the session), soonest first.
    public static func comingBack(_ cardIds: [String], _ states: [String: SRSCard], _ until: Int64, _ queued: [String]) -> [String] {
        studyComingBack(ids: cardIds, states: heads(cardIds, states), untilMs: until, queued: queued)
    }

    /// The card (nil: never seen) after grade g at time now, with the grade in its log: what a session keeps.
    static func graded(_ card: SRSCard?, _ grade: Int, _ now: Int64, mode: String) -> SRSCard {
        RustCore.useZone(timeZone)
        return SRSCard(studyGraded(card: card?.core, grade: UInt8(max(1, min(4, grade))), nowMs: now, mode: mode, dayStart: hour))
    }
}

/// One card's schedule in one direction (a line of study/review.yaml).
public struct SRSCard: Equatable, Sendable {
    public enum Phase: String, Sendable {
        case new, learning, review, relearning
        var core: StudyPhase { switch self { case .new: return .new; case .learning: return .learning; case .review: return .review; case .relearning: return .relearning } }
        init(_ p: StudyPhase) { switch p { case .new: self = .new; case .learning: self = .learning; case .review: self = .review; case .relearning: self = .relearning } }
    }
    public var state: Phase = .new
    /// Milliseconds; 0 for none.
    public var due: Int64 = 0
    /// Stability (days).
    public var s: Double = 0
    /// Difficulty (1-10).
    public var d: Double = 0
    public var reps = 0
    public var lapses = 0
    public var last: Int64 = 0
    /// The grades, oldest first: (time, grade 1-4, mode: flip, type, mcq).
    public var log: [LogEntry] = []

    public struct LogEntry: Equatable, Sendable {
        public var at: Int64
        public var grade: Int
        public var mode: String
        public init(at: Int64, grade: Int, mode: String) { self.at = at; self.grade = grade; self.mode = mode }
    }

    public init(state: Phase = .new, due: Int64 = 0, s: Double = 0, d: Double = 0, reps: Int = 0, lapses: Int = 0, last: Int64 = 0, log: [LogEntry] = []) {
        self.state = state; self.due = due; self.s = s; self.d = d; self.reps = reps; self.lapses = lapses; self.last = last; self.log = log
    }
}

// MARK: to the core and back

extension SRSCard {
    /// A count as the file has it (a hand-written 2.5 or 1e300 is cut to what an Int holds).
    private static func whole(_ x: Double) -> Int { x.isNaN ? 0 : Int(max(-1e15, min(1e15, x))) }
    init(_ c: StudyCardState) {
        self.init(state: Phase(c.state), due: c.due, s: c.s, d: c.d, reps: Self.whole(c.reps), lapses: Self.whole(c.lapses), last: c.last,
                  log: c.log.map { LogEntry(at: $0.at, grade: Self.whole($0.grade), mode: $0.mode) })
    }
    var core: StudyCardState {
        StudyCardState(state: state.core, due: due, s: s, d: d, reps: Double(reps), lapses: Double(lapses), last: last,
                       log: log.map { StudyGraded(at: $0.at, grade: Double($0.grade), mode: $0.mode) })
    }
}
