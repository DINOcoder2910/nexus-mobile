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

    /// "HH:MM" as minutes from midnight; a time before `dayStart` o'clock is that night's (24 h later). nil when it isn't a time.
    public static func minutes(_ hm: String?, dayStart: Int = 0) -> Int? {
        dayOrderMinutes(hm: hm, dayStart: UInt32(max(0, dayStart))).map { Int($0) }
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
