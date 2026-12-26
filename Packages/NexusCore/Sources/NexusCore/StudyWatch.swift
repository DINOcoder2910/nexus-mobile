import Foundation
import Yams

/// The study watch (nexus desktop backend `studyWatch`): tracked time on classes puts a mechanical watch together, a step every 25
/// minutes, 14 steps. How far it is is worked out from the time files each time; `study-watch.yaml` in the data folder's root only says
/// since when (`from`) and when earlier ones were finished. There is no such file until "Build another" writes it.
public struct StudyWatch: Equatable {
    public static let path = "study-watch.yaml"
    public static let steps = 14
    public static let stepSeconds: TimeInterval = 25 * 60
    /// The first watch starts here, at midnight where the device is.
    public static let firstDay = "2026-12-27"

    // MARK: the file

    public struct File: Equatable {
        /// as it is written: also the build's name, by which the page remembers what was last seen
        public var from: String
        /// when each earlier watch was finished
        public var finished: [String]
        public init(from: String = StudyWatch.firstDay, finished: [String] = []) { self.from = from; self.finished = finished }
        public var start: Date { StudyWatch.date(from) ?? StudyWatch.date(StudyWatch.firstDay)! }
    }

    /// The file as read; no file, an empty one or one without a readable `from` is the first watch.
    public static func read(_ text: String?) -> File {
        guard let text, let map = (try? Yams.compose(yaml: text))?.mapping else { return File() }
        var f = File(finished: (TaskFile.value(map, "finished")?.sequence.map { Array($0) } ?? []).compactMap { TaskFile.string($0) })
        if let s = TaskFile.string(TaskFile.value(map, "from")), date(s) != nil { f.from = s }
        return f
    }

    /// Another watch from `now` on: `from` is now and joins `finished`; every other line stays as it is.
    public static func another(_ text: String?, now: Date) -> String {
        let stamp = TimeLog.stamp(now), done = read(text).finished + [stamp]
        let from = "from: \(TimeLog.q(stamp))", list = "finished: [\(done.map { TimeLog.q($0) }.joined(separator: ", "))]"
        var out: [String] = [], inList = false, hasFrom = false
        let old = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        for l in old.isEmpty ? ["# The watch your studying builds (Nexus writes this file): tracked time since `from` counts."] : old.components(separatedBy: "\n") {
            if inList, l.hasPrefix(" ") || l.hasPrefix("-") { continue }
            inList = l.hasPrefix("finished:")
            if inList { continue }
            if l.hasPrefix("from:") {
                if !hasFrom { out.append(from) }
                hasFrom = true
            } else { out.append(l) }
        }
        if !hasFrom { out.append(from) }
        return (out + [list]).joined(separator: "\n") + "\n"
    }

    /// A stamp, or a day alone (its midnight here).
    static func date(_ s: String) -> Date? { TimeLog.date(s) ?? (Days.isIso(s) ? TimeLog.date(s + " 00:00") : nil) }

    // MARK: how far

    /// this build's name (`File.from`)
    public var from: String
    public var start: Date
    public var seconds: TimeInterval
    /// a timer that counts is running
    public var live: Bool

    /// What counts since `file.from`: sessions on a task of a class, or on a subject (`study:…`); a running one up to `now`.
    public init(_ file: File, entries: [TimeLog.Entry], in s: Snapshot, now: Date) {
        from = file.from
        start = file.start
        seconds = 0
        live = false
        for e in entries where Self.counts(e, in: s) {
            if start < now { seconds += TimeLog.overlap(e, start, now, now: now) }
            if e.running { live = true }
        }
        if start > now || finished { live = false }
    }

    public static func counts(_ e: TimeLog.Entry, in s: Snapshot) -> Bool {
        // (a timer on a project itself is `study:<project>` too, and doesn't count; only words does)
        if e.task.hasPrefix(TimeLog.studyPrefix) {
            guard let w = s.workstreams[String(e.task.dropFirst(TimeLog.studyPrefix.count))] else { return true }
            return w.kind == "class"
        }
        guard let w = s.tasks[e.task]?.workstream else { return false }
        return s.workstreams[w]?.kind == "class"
    }

    /// Steps done, with the part of the next one.
    public var n: Double { min(Double(Self.steps), seconds / Self.stepSeconds) }
    public var finished: Bool { n >= Double(Self.steps) }
    /// The step being built, from 1.
    public var step: Int { min(Self.steps, Int(n + 1e-6) + 1) }
}
