import SwiftUI
import UserNotifications
import BackgroundTasks
import NexusCore

/// Reminders on this device: the notices NexusCore's `Reminders` works out (the laptop's rules) are handed to iOS ahead of time,
/// so they come while the app is closed. They are worked out again whenever the folder, the calendars or the settings change,
/// and when iOS wakes the app in the background (a sync cycle first, so a change made on the laptop gets here).
/// Never the same thing twice here (Dec 2026): a deadline digest that came is remembered by its keys (`shown`), so the next
/// day's digest leaves it out; only this center's own notices are replaced (others, like Live help's, are left alone). A
/// reminder or a planned time has Done and Snooze 10 min on it.
@MainActor
@Observable
final class ReminderCenter {
    static let refreshId = "app.nexus.mobile.refresh"

    var settings: ReminderSettings {
        didSet {
            guard settings != oldValue else { return }
            if let d = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(d, forKey: "reminders") }
            if settings.on && allowed == .notDetermined { requestAccess() }
            reschedule()
        }
    }
    private(set) var allowed: UNAuthorizationStatus = .notDetermined

    @ObservationIgnored weak var store: NexusStore?
    @ObservationIgnored weak var calendar: CalendarStore?
    @ObservationIgnored private var lastKey = ""
    @ObservationIgnored private let delegate = NoticeDelegate()
    /// the notices this center schedules (their ids start so): the only ones it removes
    nonisolated static let prefixes = ["dl:", "pl:", "ev:", "rm:"]
    static let category = "nexus.task"
    /// keys of digests that came on this device, with the day they came (kept 21 days, as the laptop's notified.json)
    @ObservationIgnored private var shown: [String: String] = (UserDefaults.standard.dictionary(forKey: "reminders.shown") as? [String: String]) ?? [:]
    /// the digests handed to iOS: their keys and when they come; once that time has passed they count as shown
    @ObservationIgnored private var pending: [String: Double] = (UserDefaults.standard.dictionary(forKey: "reminders.pending") as? [String: Double]) ?? [:]

    init() {
        if let d = UserDefaults.standard.data(forKey: "reminders"), let s = try? JSONDecoder().decode(ReminderSettings.self, from: d) {
            settings = s
        } else {
            settings = ReminderSettings()
        }
        // a tapped notice opens its task in the window in front (an event's: the Calendar); Done ticks it, Snooze tells it again
        delegate.onTap = { id in WindowRouter.shared.openTask = id }
        delegate.onCalendar = { WindowRouter.shared.link = URL(string: "nexus://calendar") }
        delegate.onDone = { [weak self] id in
            guard let store = self?.store, let t = store.task(id), !t.isDone(on: store.today) else { return }
            store.toggleDone(t)
        }
        UNUserNotificationCenter.current().delegate = delegate
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [
            UNNotificationAction(identifier: NoticeDelegate.done, title: "Done", options: []),
            UNNotificationAction(identifier: NoticeDelegate.snooze, title: "Snooze 10 min", options: []),
        ], intentIdentifiers: [], options: [])])
    }

    func attach(_ store: NexusStore, _ calendar: CalendarStore) {
        self.store = store
        self.calendar = calendar
        Task { await refreshStatus() }
    }

    func refreshStatus() async {
        allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if allowed == .notDetermined && settings.on && store?.snapshot.isDataFolder == true { requestAccess() }
        reschedule()
    }

    func requestAccess() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            lastKey = ""
            reschedule()
        }
    }

    /// Works the notices out again and gives iOS the new list (only when it changed).
    func reschedule() {
        guard let store else { return }
        let center = UNUserNotificationCenter.current()
        guard settings.on, store.snapshot.isDataFolder, allowed == .authorized || allowed == .provisional || allowed == .ephemeral else {
            if !lastKey.isEmpty || !settings.on { Self.removeOurs(center); lastKey = "" }
            return
        }
        let now = Date()
        // calendar days and the clock here (the app's day starts at 04:00, but a notice is for a time on the clock)
        let today = Days.iso(now)
        let c = Calendar.current
        let nowMinute = c.component(.hour, from: now) * 60 + c.component(.minute, from: now)
        // digests whose time has passed came: remember their keys, forget old ones
        let t0 = now.timeIntervalSince1970
        for (k, at) in pending where at <= t0 { shown[k] = today }
        pending = pending.filter { $0.value > t0 }
        let cutoff = Days.add(today, -21)
        shown = shown.filter { $0.value >= cutoff }
        UserDefaults.standard.set(shown, forKey: "reminders.shown")
        var list: [Reminder] = Reminders.plan(store.snapshot, today: today, nowMinute: nowMinute, events: events(from: today), settings: settings,
                                  told: Set(shown.keys), dayStartHour: Days.dayStartHour)
        // this sideloaded install stops in a few days: 9:00 two days before and on the last morning (Sources/Common/ThisInstall.swift)
        if let expiry = ThisInstall.expiry {
            list += InstallExpiry.notices(expiry: expiry, now: now, device: Device.name, calendar: c)
        }
        let key = list.map { "\($0.id)|\($0.day)|\($0.minute)|\($0.title)|\($0.body)" }.joined(separator: "\n")
        guard key != lastKey else { return }
        lastKey = key
        Self.removeOurs(center, keep: Set(list.map(\.id)))
        pending = [:]
        for r in list {
            guard let day = Days.date(r.day) else { continue }
            var when = c.dateComponents([.year, .month, .day], from: day)
            when.hour = r.minute / 60
            when.minute = r.minute % 60
            let content = UNMutableNotificationContent()
            content.title = r.title
            content.body = r.body
            content.sound = .default
            content.threadIdentifier = r.kind.rawValue
            if let first = r.taskIds.first { content.userInfo = ["task": first] }
            if r.kind == .event { content.userInfo = ["event": true] }
            if r.kind == .remind || (r.kind == .plan && r.taskIds.count == 1) { content.categoryIdentifier = Self.category }
            if r.kind == .deadline, let fire = c.date(from: when) { for k in r.keys { pending[k] = fire.timeIntervalSince1970 } }
            let request = UNNotificationRequest(identifier: r.id, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
            center.add(request)
        }
        UserDefaults.standard.set(pending, forKey: "reminders.pending")
    }

    /// Removes this center's notices only (`keep`: ids about to be added again, which `add` replaces anyway); a snoozed one stays.
    nonisolated private static func removeOurs(_ center: UNUserNotificationCenter, keep: Set<String> = []) {
        center.getPendingNotificationRequests { reqs in
            var ids: [String] = []
            for r in reqs {
                let id: String = r.identifier
                var ours = false
                for p in prefixes where id.hasPrefix(p) { ours = true }
                if ours && !id.hasSuffix(":snooze") && !keep.contains(id) { ids.append(id) }
            }
            if !ids.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ids) }
        }
    }

    /// The next week's timed events from the calendars shown in Nexus.
    private func events(from today: String) -> [ReminderEvent] {
        guard settings.events, let calendar else { return [] }
        let c = Calendar.current
        // timetable periods aren't the calendar's events: no reminder for every class
        return calendar.events(from: today, through: Days.add(today, 6)).filter { !$0.allDay && !$0.isPeriod }.map { e in
            ReminderEvent(id: e.id, title: e.title, day: Days.iso(e.start),
                          minute: c.component(.hour, from: e.start) * 60 + c.component(.minute, from: e.start),
                          hasAlarm: e.event?.hasAlarms ?? false, block: e.block)
        }
    }

    // MARK: background refresh

    /// Asks iOS to wake the app in a while (it decides when; usually a few times a day for an app that is used).
    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Shows a notice while the app is open too, and hands a tap to the shell.
private final class NoticeDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let done = "nexus.done", snooze = "nexus.snooze"
    var onTap: (@MainActor (String) -> Void)?
    var onDone: (@MainActor (String) -> Void)?
    var onCalendar: (@MainActor () -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let request = response.notification.request
        let info = request.content.userInfo
        if response.actionIdentifier == Self.snooze {
            // the same notice again in 10 minutes (its own id, so working the list out again doesn't remove it)
            let again = UNNotificationRequest(identifier: request.identifier.replacingOccurrences(of: ":snooze", with: "") + ":snooze",
                                              content: request.content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false))
            try? await center.add(again)
            return
        }
        if info["event"] as? Bool == true { await MainActor.run { onCalendar?() }; return }
        guard let id = info["task"] as? String else { return }
        if response.actionIdentifier == Self.done { await MainActor.run { onDone?(id) }; return }
        await MainActor.run { onTap?(id) }
    }
}
