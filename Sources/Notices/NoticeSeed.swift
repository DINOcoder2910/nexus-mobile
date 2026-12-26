import Foundation
import NexusCore

/// `-NexusTestNotices many` (or `empty`, `refused`): a made list of what this device told him, read as if it were ten to six in the
/// evening, whatever the simulator's clock says (UITests/NoticesLookTests). It is a list of its own: nothing is asked of iOS and the
/// app's real notices aren't written into it.
enum NoticeSeed {
    static let argument = "-NexusTestNotices"
    static let which: String? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: argument), i + 1 < a.count else { return nil }
        return a[i + 1]
    }()
    static var on: Bool { which != nil }

    /// the clock Notifications reads
    static var now: Date { on ? (Calendar.current.date(bySettingHour: 17, minute: 50, second: 0, of: Date()) ?? Date()) : Date() }

    @MainActor
    static func run(_ store: NexusStore) {
        guard on else { return }
        if !store.snapshot.isDataFolder { store.makeSample() }
        guard which == "many" else { NoticeBook.shared.seed([]); return }
        let day: String = Days.iso(now)
        let open: [NexusTask] = store.snapshot.order.compactMap { store.snapshot.tasks[$0] }.filter { $0.hasId && !$0.isDone(on: day) }
        func at(_ h: Int, _ m: Int, back: Int = 0) -> Double {
            let d: Date = Calendar.current.date(byAdding: .day, value: -back, to: now) ?? now
            return NoticeBook.ms(Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: d) ?? d)
        }
        func about(_ i: Int, _ kind: String, _ t: Double, _ body: String, _ id: String) -> NoticeEntry {
            let task: NexusTask? = i < open.count ? open[i] : nil
            return NoticeEntry(nid: id, at: t, kind: kind, title: task?.text ?? "Redox worksheet", body: body, tasks: task.map { [$0.id] } ?? [], source: "seed")
        }
        func one(_ kind: String, _ t: Double, _ title: String, _ body: String, held: String? = nil, acted: String? = nil) -> NoticeEntry {
            NoticeEntry(nid: "seed-\(kind)", at: t, kind: kind, title: title, body: body, held: held, source: "seed", acted: acted)
        }
        var list: [NoticeEntry] = []
        // needs you
        list.append(one("event", at(17, 46), "Spanish oral practice", "Starts at 17:56 (in 10 min)"))
        list.append(about(0, "remind", at(17, 30), "You asked to be reminded at 17:30", "seed-rm"))
        list.append(about(1, "deadline", at(16, 20), "Due today", "seed-dl"))
        // today
        list.append(one("sweep", at(17, 10), "Evening sweep: nothing needs you", "A quiet afternoon."))
        list.append(one("claude", at(15, 40), "Claude filed two pages in Chemistry", "From your Inbox", held: "Study"))
        list.append(one("timer", at(15, 5), "Still studying?", "Your timer on Redox worksheet is still running.", held: "Study"))
        list.append(one("event", at(14, 20), "Physics lab", "Starts at 14:30 (in 10 min)", held: "Study"))
        list.append(one("claude", at(12, 15), "Claude added 3 deadlines", "From the term's calendar"))
        list.append(one("plan", at(10, 50), "Biology reading", "Starts at 11:00 (in 10 min)", acted: "Done"))
        list.append(one("event", at(8, 20), "Form time", "Starts at 8:30 (in 10 min)"))
        list.append(one("sweep", at(8, 5), "Morning sweep: 2 things need you", "Two replies are waiting."))
        // before
        list.append(one("deadline", at(8, 30, back: 1), "3 things are due today", "Econ commentary, Physics lab write-up, Maths paper 1"))
        list.append(one("remind", at(19, 0, back: 1), "Pack the lab coat", "You asked to be reminded at 19:00", acted: "Snoozed 10 min"))
        list.append(one("nexus", at(9, 0, back: 3), "Nexus stops in 2 days", "Put it on again from the laptop."))
        NoticeBook.shared.seed(list)
    }
}
