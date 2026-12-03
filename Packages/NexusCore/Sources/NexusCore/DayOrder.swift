import Foundation
import NexusRust

/// One order for a day's tasks: the laptop's, from the shared Rust core (nexus core/src/dayorder.rs; the shared cases in
/// Tests/NexusCoreTests/Fixtures/shared check both apps give the same answers):
///   1. tasks with a time that day, by time (a time before the day-start hour is that night's, after midnight, so it comes last);
///   2. then your own order for that day: the task ids as you dragged them in Today on the laptop, kept in the data folder's
///      `nexus-day-order.yaml` (one line a day, `2026-11-20: [zo03, zo01]`), so it syncs;
///   3. then by deadline, soonest first, none last;
///   4. then file order: the task file's path, then the task's place in it.
/// Never by name.
public enum DayOrder {
    public static let file = "nexus-day-order.yaml"
    /// A day older than this is dropped when the file is written.
    public static let keepDays = 14
    public static let header = "# Your own order of each day's tasks with no time, as you dragged them in Today: the task ids, one line a day.\n# Nexus writes this file on every device and drops a day older than two weeks.\n"

    /// What the order needs to know of one task on one day.
    public struct Facts {
        public var id: String
        /// The time it is planned at that day ("HH:MM"), or nil.
        public var time: String?
        public var due: String?
        /// The task file, relative to the data folder.
        public var file: String
        /// Its place in that file (any number that grows down the file).
        public var pos: Int
        public init(id: String, time: String?, due: String?, file: String, pos: Int) {
            self.id = id; self.time = time; self.due = due; self.file = file; self.pos = pos
        }
    }

    /// "HH:MM" as minutes from midnight; a time before `dayStart` o'clock is that night's (24 h later). nil when it isn't a time.
    public static func minutes(_ hm: String?, dayStart: Int = 0) -> Int? {
        dayOrderMinutes(hm: hm, dayStart: UInt32(max(0, dayStart))).map { Int($0) }
    }

    /// `items` in the day's order; `keys` is the day's dragged order (ids), `facts` what the order needs of each item.
    public static func sorted<T>(_ items: [T], keys: [String], dayStart: Int, facts: (T) -> Facts) -> [T] {
        if items.count < 2 { return items }
        let rows: [JSONValue] = items.map(facts).map { (f: Facts) -> JSONValue in
            var o: [(String, JSONValue)] = [("key", .string(f.id)), ("path", .string(f.file)), ("pos", .number(Double(f.pos)))]
            if let t = f.time { o.append(("time", .string(t))) }
            if let d = f.due { o.append(("due", .string(d))) }
            return .object(o)
        }
        let order = dayOrderSort(facts: JSONValue.array(rows).text, keys: keys, dayStart: UInt32(max(0, dayStart)))
        guard order.count == items.count else { return items }
        return order.map { items[Int($0)] }
    }

    static func days(_ v: JSONValue?) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for (d, ids) in v?.object ?? [] { out[d] = (ids.array ?? []).compactMap(\.string) }
        return out
    }
    static func json(_ days: [String: [String]]) -> String {
        JSONValue.object(days.keys.sorted().map { k -> (String, JSONValue) in (k, .array((days[k] ?? []).map { JSONValue.string($0) })) }).text
    }

    /// Each day's ids. A line that isn't a day and a list of ids is left out, and so is an id that isn't letters, digits, _ or -;
    /// a day listed twice: the last line wins; a day with no ids is not there.
    public static func parse(_ text: String?) -> [String: [String]] { days(RustCore.json(dayOrderParse(text: text))) }

    /// The file's text: the header, then the days in order from `today` - `keepDays` on, each with at least one id.
    public static func text(_ days: [String: [String]], today: String) -> String { dayOrderText(days: json(days), today: today) }

    /// `days` with `day` set to `keys` (ids only, each once; an empty list removes the day).
    public static func with(_ days: [String: [String]], day: String, keys: [String]) -> [String: [String]] {
        self.days(RustCore.json(dayOrderWith(days: json(days), day: day, keys: keys)))
    }
}
