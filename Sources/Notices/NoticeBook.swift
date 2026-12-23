import Foundation
import UserNotifications
import NexusCore

/// What this device told him (Dec 23 2026), in the app's own support folder: each device sends its own notifications, so the list is
/// this one's alone and never goes to the data folder or a sync. Written where a notification is handed to iOS (ReminderCenter,
/// TimerCheckIn, Live help). One queue off the main thread does all of it, in the order it was asked; the app's start waits for none of it.
final class NoticeBook: @unchecked Sendable {
    static let shared = NoticeBook()
    static let changed = Notification.Name("nexus.notices.changed")

    private let queue = DispatchQueue(label: "nexus.notices", qos: .utility)
    /// touched on `queue` only
    private var kept: NoticeLog?

    static func ms(_ d: Date = Date()) -> Double { d.timeIntervalSince1970 * 1000 }

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("notices", isDirectory: true)
    }
    private static var file: URL { folder.appendingPathComponent(NoticeSeed.on ? "test.json" : "told.json") }

    /// nil: the file is there but can't be read yet (the device hasn't been unlocked since it started), so nothing is written over it
    private func load() -> NoticeLog? {
        if let kept { return kept }
        guard FileManager.default.fileExists(atPath: Self.file.path) else { return NoticeLog() }
        guard let d = try? Data(contentsOf: Self.file) else { return nil }
        return (try? JSONDecoder().decode(NoticeLog.self, from: d)) ?? NoticeLog()
    }

    private func edit(_ now: Double, _ work: (inout NoticeLog) -> Void) {
        guard let before = load() else { return }
        var log: NoticeLog = before
        work(&log)
        log.trim(now)
        kept = log
        guard log != before else { return }
        var dir: URL = Self.folder
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        if let d = try? JSONEncoder().encode(log) { try? d.write(to: Self.file, options: .atomic) }
        DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil) }
    }

    // MARK: what is handed to iOS (a test's seeded list is left as it is)

    /// `source`'s notices still to come are now these
    func plan(_ next: [NoticeEntry], source: String) {
        guard !NoticeSeed.on else { return }
        let now: Double = Self.ms()
        queue.async { self.edit(now) { $0.plan(next, source: source, now: now) } }
    }

    /// one that was sent at once
    func told(_ n: NoticeEntry) {
        guard !NoticeSeed.on else { return }
        let now: Double = Self.ms()
        queue.async { self.edit(now) { $0.add(n) } }
    }

    /// Done or Snooze pressed on the notification itself (`again`: when the snoozed one comes)
    func pressed(_ request: UNNotificationRequest, _ word: String, again: Date? = nil) {
        guard !NoticeSeed.on else { return }
        let now: Double = Self.ms()
        let c = request.content
        let task: String? = c.userInfo["task"] as? String
        // one from before this list was kept
        let made = NoticeEntry(nid: request.identifier, at: now, kind: c.threadIdentifier, title: c.title, body: c.body, tasks: task.map { [$0] } ?? [])
        queue.async {
            self.edit(now) { log in
                let n: NoticeEntry? = log.latest(nid: request.identifier, now: now)
                if let n { log.act(n.id, word) }
                if let again { log.add((n ?? made).again(at: Self.ms(again))) }
            }
        }
    }

    /// everything asked so far is on disk (before iOS suspends the app)
    func written() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in queue.async { c.resume() } }
    }

    // MARK: the screen

    func came(_ now: Double) async -> [NoticeEntry] {
        await withCheckedContinuation { c in queue.async { c.resume(returning: self.load()?.came(now) ?? []) } }
    }

    func act(_ id: String, _ word: String, again: NoticeEntry? = nil) {
        queue.async {
            self.edit(Self.ms()) { log in
                log.act(id, word)
                if let again { log.add(again) }
            }
        }
    }

    func clear(_ now: Double) async -> [NoticeEntry] {
        await withCheckedContinuation { c in
            queue.async {
                var gone: [NoticeEntry] = []
                self.edit(now) { gone = $0.clear(now) }
                c.resume(returning: gone)
            }
        }
    }

    func restore(_ list: [NoticeEntry]) {
        let now: Double = Self.ms()
        queue.async { self.edit(now) { log in for n in list { log.add(n) } } }
    }

    /// a test's own list (NoticeSeed)
    func seed(_ list: [NoticeEntry]) {
        queue.async {
            self.kept = NoticeLog(entries: list)
            DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil) }
        }
    }
}
