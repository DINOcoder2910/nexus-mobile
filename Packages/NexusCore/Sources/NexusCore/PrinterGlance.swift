import Foundation

/// The print beside the day (Dec 24 2026, the Second screen's card): the one running, or the last one that ended until it is closed
/// or old. Read from the laptop's own files: `printer/now.json` (the last report) and `printer/prints/<YYYY-MM>.yaml` (each print
/// that ended, one a line as JSON). now.json's time isn't when a print ended: the laptop writes it again whenever it starts.
extension Printer {
    /// a print that ended while the laptop watched
    public struct Ended: Equatable {
        public var name: String
        /// local time to the minute, "2026-12-24T16:40"
        public var end: String
        public var failed: Bool
        public var min: Int?
        /// what closing it remembers
        public var key: String { "\(end) \(name)" }
    }

    public enum Glance: Equatable { case running(Now), ended(Ended) }

    /// how long a finished print stays; a failed one stays until it is closed, but one from days ago is no news (a device that
    /// opens this for the first time would start with it)
    public static let finishedMinutes = 30, failedMinutes = 3 * 24 * 60

    /// the last report, from the data folder
    public static func now(root: URL) -> Now? {
        (try? Data(contentsOf: root.appendingPathComponent("printer/now.json"))).flatMap { now(String(decoding: $0, as: UTF8.self)) }
    }

    /// the last print a month's file has
    public static func lastEnded(_ text: String) -> Ended? {
        for line in text.split(whereSeparator: \.isNewline).reversed() {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("- {"), let v = try? JSONValue.parse(String(t.dropFirst(2))), let end = v["end"]?.string, let result = v["result"]?.string else { continue }
            return Ended(name: v["name"]?.string ?? "A print", end: end, failed: result == "failed", min: v["min"]?.number.map { Int($0) })
        }
        return nil
    }

    /// the last print that ended, from this month's file or the one before it (`today` "2026-12-24")
    public static func lastEnded(root: URL, today: String) -> Ended? {
        let month = String(today.prefix(7))
        let before = String(Days.add("\(month)-01", -1).prefix(7))
        for m in [month, before] {
            guard let d = try? Data(contentsOf: root.appendingPathComponent("printer/prints/\(m).yaml")) else { continue }
            if let e = lastEnded(String(decoding: d, as: UTF8.self)) { return e }
        }
        return nil
    }

    /// Whether a busy report is too old to go by. The laptop writes one when the percent changes, so a long print's come far apart:
    /// three times what a percent of it takes, at least 30 minutes; a paused print sends nothing until it goes on, so half a day.
    public static func stale(_ n: Now, at: Date) -> Bool {
        guard let told = TimeLog.date(n.at) else { return true }
        var minutes = 30.0
        if n.state == "PAUSE" {
            minutes = 12 * 60
        } else if let left = n.left, let p = n.percent, p < 100 {
            minutes = Swift.max(30, 3 * Double(left) / Double(100 - p))
        }
        return at.timeIntervalSince(told) > minutes * 60
    }

    /// The card to show at `at`, if any. `closed`: the key of the ended print he closed.
    public static func glance(_ n: Now?, ended: Ended?, closed: String, at: Date) -> Glance? {
        if let n, n.busy, n.at >= (ended?.end ?? "") {
            // the print on now is the news, not the one before it, even when the laptop has stopped telling
            return stale(n, at: at) ? nil : .running(n)
        }
        guard let ended, ended.key != closed else { return nil }
        let stays = ended.failed ? failedMinutes : finishedMinutes
        guard let end = TimeLog.date(ended.end), at.timeIntervalSince(end) < Double(stays) * 60 else { return nil }
        return .ended(ended)
    }
}
