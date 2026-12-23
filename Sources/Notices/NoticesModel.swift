import SwiftUI
import UserNotifications
import NexusCore

/// What Notifications shows: this device's own list (NoticeBook, read off the main thread), sorted by NexusCore's NoticeGroups, and
/// what its buttons do.
@MainActor
@Observable
final class NoticesModel {
    private(set) var list: [NoticeEntry] = []
    private(set) var needs: [NoticeEntry] = []
    private(set) var groups: [NoticeGroups.Group] = []
    /// read once: before that the page doesn't say that nothing came
    private(set) var loaded = false
    private(set) var now: Double = NoticeBook.ms(NoticeSeed.now)
    /// came since he last looked here: a dot while he is on the page
    private(set) var fresh: Set<String> = []
    /// picked on the day line: its row is shown and tinted for a moment
    var picked: String?
    @ObservationIgnored private var looked = false

    private static let seenKey = "notices.seen"

    var cameToday: Int {
        let today: String = NoticeGroups.dayOf(now)
        return list.filter { NoticeGroups.dayOf($0.at) == today }.count
    }

    func load(_ store: NexusStore, mode: String?) async {
        let at: Double = NoticeBook.ms(NoticeSeed.now)
        let came: [NoticeEntry] = await NoticeBook.shared.came(at)
        if !looked {
            looked = true
            let seen: Double = UserDefaults.standard.double(forKey: Self.seenKey)
            if seen > 0 { fresh = Set(came.filter { $0.at > seen }.map(\.id)) }
            UserDefaults.standard.set(at, forKey: Self.seenKey)
        }
        now = at
        list = came.map { Self.undone($0, store, at) }
        sort(store, mode: mode)
        loaded = true
    }

    func sort(_ store: NexusStore, mode: String?) {
        let r = NoticeGroups.catchUp(list, now: now, modeOn: mode) { Self.isDone($0, store) }
        needs = r.needs
        groups = r.groups
    }

    /// ticked on the notice's own day, or today
    private static func isDone(_ n: NoticeEntry, _ store: NexusStore) -> Bool {
        guard let id = n.task, let t = store.task(id) else { return false }
        return t.isDone(on: NoticeGroups.dayOf(n.at)) || t.isDone(on: store.today)
    }

    /// Done, then Undo: today's notice asks again.
    private static func undone(_ n: NoticeEntry, _ store: NexusStore, _ now: Double) -> NoticeEntry {
        guard n.acted == "Done", let id = n.task, store.task(id) != nil, !isDone(n, store),
              NoticeGroups.dayOf(n.at) == NoticeGroups.dayOf(now) else { return n }
        var back = n
        back.acted = nil
        return back
    }

    // MARK: the buttons

    func done(_ n: NoticeEntry, _ store: NexusStore) {
        guard let id = n.task, let t = store.task(id) else {
            store.toast = .init(message: "That task isn't in Nexus any more.")
            NoticeBook.shared.act(n.id, "Dismissed")
            return
        }
        if !t.isDone(on: store.today) { store.toggleDone(t) }
        NoticeBook.shared.act(n.id, "Done")
        takeDown(n)
    }

    func snooze(_ n: NoticeEntry, _ store: NexusStore) async {
        do {
            let again: NoticeEntry = try await ReminderCenter.snooze(n)
            NoticeBook.shared.act(n.id, "Snoozed 10 min", again: again)
            takeDown(n)
            store.toast = .init(message: "Comes again at \(NoticeGroups.timeOf(again.at))")
        } catch {
            store.toast = .init(message: "Couldn't snooze it: \(error.localizedDescription)")
        }
    }

    func dismiss(_ n: NoticeEntry) {
        NoticeBook.shared.act(n.id, "Dismissed")
        takeDown(n)
    }

    func clear(_ store: NexusStore) async {
        let gone: [NoticeEntry] = await NoticeBook.shared.clear(now)
        guard !gone.isEmpty else { return }
        store.toast = .init(message: "Cleared \(gone.count) notification\(gone.count == 1 ? "" : "s")",
                            action: .init(label: "Undo", testId: "toast-undo-action") { NoticeBook.shared.restore(gone) })
    }

    /// Answered here, so it leaves iOS's Notification Centre too.
    private func takeDown(_ n: NoticeEntry) {
        guard !NoticeSeed.on else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [n.nid])
    }
}
