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
    nonisolated static let prefixes = ["dl:", "pl:", "ev:", "rm:", "pay:", "date:"]
    nonisolated private static let tellLock = NSLock()
    static let category = "nexus.task"
    /// a linked event that began: Start timer
    static let startCategory = "nexus.event.start"
    /// Start timer pressed before the folder was read (the app was closed): started once it is
    @ObservationIgnored private var toTime: String?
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
        delegate.onPage = { link in WindowRouter.shared.link = PageAlerts.tap(link) }
        delegate.onNotices = { WindowRouter.shared.link = URL(string: "nexus://notices") }
        delegate.onPerson = { WindowRouter.shared.link = URL(string: $0) }
        delegate.onPaying = { WindowRouter.shared.link = URL(string: "nexus://paying") }
        delegate.onDone = { [weak self] id in
            guard let store = self?.store, let t = store.task(id), !t.isDone(on: store.today) else { return }
            store.toggleDone(t)
        }
        delegate.onTimer = { [weak self] id in
            self?.toTime = id
            self?.startTimer()
        }
        UNUserNotificationCenter.current().delegate = delegate
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [
            UNNotificationAction(identifier: NoticeDelegate.done, title: "Done", options: []),
            UNNotificationAction(identifier: NoticeDelegate.snooze, title: "Snooze 10 min", options: []),
        ], intentIdentifiers: [], options: []), UNNotificationCategory(identifier: Self.startCategory, actions: [
            // it opens Nexus: a timer's Live Activity can only start with the app in front
            UNNotificationAction(identifier: NoticeDelegate.timer, title: "Start timer", options: [.foreground]),
            UNNotificationAction(identifier: NoticeDelegate.snooze, title: "Snooze 10 min", options: []),
        ], intentIdentifiers: [], options: [])])
    }

    /// Starts the timer a notice's Start timer asked for, once the folder is read, and shows Time.
    private func startTimer() {
        guard let id = toTime, let store, store.snapshot.isDataFolder else { return }
        toTime = nil
        guard let t = store.task(id), !t.isDone(on: store.today), !TimeTracker.shared.isRunning(id) else { return }
        TimeTracker.shared.start(t, store: store)
        WindowRouter.shared.link = URL(string: "nexus://time")
    }

    func attach(_ store: NexusStore, _ calendar: CalendarStore) {
        self.store = store
        self.calendar = calendar
        Task { await refreshStatus() }
    }

    func refreshStatus() async {
        allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        // not in the Nexus PDF tests: on a slow Mac iOS's notifications ask came up over the PDF minutes after launch and ate the
        // toolbar's taps (PR 158 run 9)
        if allowed == .notDetermined && settings.on && store?.snapshot.isDataFolder == true && !TestHooks.pdfAppCheck && !NoticeSeed.on { requestAccess() }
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

    /// Works the notices out again and gives iOS the new list (only when it changed). The working out (the rules over every task, the
    /// focus modes and Claude's notices through the shared backend, which may read the whole folder first) runs off the main thread:
    /// there it stopped the app for 2-5 s at a time at launch, on coming back and after each sync (his iPad's and iPhone's freeze
    /// reports, Dec 17-18 2026). The newest ask wins; `settled()` waits for it (the background refresh, before iOS suspends the app).
    func reschedule() {
        guard let store else { return }
        startTimer()
        let center = UNUserNotificationCenter.current()
        guard settings.on, store.snapshot.isDataFolder, allowed == .authorized || allowed == .provisional || allowed == .ephemeral else {
            if !lastKey.isEmpty || !settings.on { Self.removeOurs(center); lastKey = "" }
            // none of the ones still to come will (not while iOS hasn't answered yet: `allowed` starts as not determined)
            if !settings.on || allowed == .denied { NoticeBook.shared.plan([], source: "plan") }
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
        // (a charge and a birthday can be told weeks before: their keys are kept until they are past)
        let long = Days.add(today, -max(Paying.toldDays, PeopleDates.toldDays))
        shown = shown.filter { $0.value >= ($0.key.hasPrefix("pay:") || $0.key.hasPrefix("date:") ? long : cutoff) }
        UserDefaults.standard.set(shown, forKey: "reminders.shown")
        let snapshot = store.snapshot, folder = store.folder, rules = settings, told = Set(shown.keys), dayStart = Days.dayStartHour
        let timing = Set(TimeTracker.shared.running.map(\.task))
        let evs = events(from: today)
        let dated = PersonDates.Files(store)
        // what waits to be asked, for the notice of the next meeting with each person (AskNext)
        let met: [AskNext.Event] = evs.isEmpty || !snapshot.tasks.values.contains { $0.ask != nil && !$0.done } ? []
            : calendar.map { AskNext.events($0, from: today, through: Days.add(today, 6)) } ?? []
        // this sideloaded install stops in a few days: 9:00 two days before and on the last morning (Sources/Common/ThisInstall.swift)
        let expiry = ThisInstall.expiry, device = Device.name
        planRound += 1
        let mine = planRound
        working = Task {
            let (list, held): ([Reminder], [String]) = await Task.detached(priority: .utility) { () -> ([Reminder], [String]) in
                let asks: [AskNext.Waits] = met.isEmpty ? [] : AskNext.waiting(snapshot, dated.book())
                var made: [Reminder] = Reminders.plan(snapshot, today: today, nowMinute: nowMinute, events: evs, settings: rules,
                                                      told: told, timing: timing, dayStartHour: dayStart, asks: asks, met: met)
                // what a trial or a plan charges next, at the daily notice's time (the shared backend's own words; an older core has none)
                if let pay = try? SharedBackend.shared.call("paying", [], folder: folder) {
                    let charges = Paying.notices(pay, today: today, nowMinute: nowMinute, minute: DayLayout.minutes(rules.deadlineAt) ?? 510, told: told)
                    made = Array(made.prefix(Reminders.most - charges.count)) + charges
                }
                // a birthday or another yearly date of someone's, once, its own days ahead, with the deadlines (their switch, their time)
                if rules.deadlines {
                    let dates = PeopleDates.notices(dated.people(), today: today, nowMinute: nowMinute, minute: DayLayout.minutes(rules.deadlineAt) ?? 510, told: told)
                    made = Array(made.prefix(max(0, Reminders.most - dates.count))) + dates
                }
                if let expiry { made += InstallExpiry.notices(expiry: expiry, now: now, device: device, calendar: c) }
                // a focus mode that will be on then and doesn't let it through: it still comes, quietly (no sound, no banner)
                let quiet = ReminderCenter.holds(made, folder: folder, calendar: c)
                ReminderCenter.tellClaude(folder: folder, now: now)
                if rules.pages { ReminderCenter.tellPages(folder: folder, now: now) }
                return (made, quiet)
            }.value
            guard mine == self.planRound else { return }
            self.hand(list, held, calendar: c)
            await NoticeBook.shared.written()
        }
    }

    @ObservationIgnored private var planRound = 0
    @ObservationIgnored private var working: Task<Void, Never>?

    /// The last `reschedule()` has handed its notices to iOS.
    func settled() async { await working?.value }

    /// The notices worked out, to iOS (only when they changed since the last time).
    private func hand(_ list: [Reminder], _ held: [String], calendar c: Calendar) {
        let center = UNUserNotificationCenter.current()
        let key = list.map { "\($0.id)|\($0.day)|\($0.minute)|\($0.title)|\($0.body)" }.joined(separator: "\n") + "|" + held.joined(separator: ",")
        guard key != lastKey else { return }
        lastKey = key
        Self.removeOurs(center, keep: Set(list.map(\.id)))
        pending = [:]
        var told: [NoticeEntry] = []
        for (i, r) in list.enumerated() {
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
            if r.kind == .paying { content.userInfo = ["paying": true] }
            if let page = r.link { content.userInfo = ["person": page] }
            if r.kind == .event, let first = r.taskIds.first {
                content.userInfo = ["event": true, "timer": first]
                content.categoryIdentifier = Self.startCategory
            }
            if r.kind == .remind || (r.kind == .plan && r.taskIds.count == 1) { content.categoryIdentifier = Self.category }
            if i < held.count, !held[i].isEmpty {
                content.interruptionLevel = .passive
                content.sound = nil
                content.subtitle = "Waited: \(held[i]) is on"
            }
            if r.kind == .deadline || r.kind == .paying || r.kind == .date, let fire = c.date(from: when) { for k in r.keys { pending[k] = fire.timeIntervalSince1970 } }
            let request = UNNotificationRequest(identifier: r.id, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
            center.add(request)
            if let fire = c.date(from: when) {
                let mode: String? = i < held.count ? held[i] : nil
                told.append(NoticeEntry(nid: r.id, at: NoticeBook.ms(fire), kind: r.kind == .install ? "nexus" : r.kind.rawValue,
                                        title: r.title, body: r.body, tasks: r.taskIds, held: mode, source: "plan", link: r.link))
            }
        }
        NoticeBook.shared.plan(told, source: "plan")
        UserDefaults.standard.set(pending, forKey: "reminders.pending")
    }

    /// For each notice, the focus mode that will hold it when it comes ("" when none does): the shared backend's `focusHolds`
    /// (focusmodes.rs). An older library without it holds nothing.
    nonisolated static func holds(_ list: [Reminder], folder: URL, calendar c: Calendar) -> [String] {
        var items: [JSONValue] = []
        for r in list {
            var when = Days.date(r.day).map { c.dateComponents([.year, .month, .day], from: $0) } ?? DateComponents()
            when.hour = r.minute / 60
            when.minute = r.minute % 60
            let at: Double = (c.date(from: when)?.timeIntervalSince1970 ?? 0) * 1000
            items.append(.object([("at", .number(at)), ("kind", .string(r.kind == .install ? "nexus" : r.kind.rawValue)), ("who", .string(""))]))
        }
        guard !items.isEmpty, let v = try? SharedBackend.shared.call("focusHolds", [("items", .array(items))], folder: folder) else { return [] }
        return (v["held"]?.array ?? []).map { $0.string ?? "" }
    }

    /// What Nexus's own Claude did on its own (claude/did, written on the G14) and its new sweep, told once on this device as they
    /// arrive by sync, as the laptop tells them (watch.rs `claude_did_notices`): one notice each, or one for three or more; a sweep's
    /// "Morning sweep: 2 things need you". The first time, what is already there counts as told. A tap opens Notifications.
    /// (Off the main thread, one at a time: two at once would tell the same thing twice.)
    nonisolated static func tellClaude(folder: URL, now: Date) {
        tellLock.lock(); defer { tellLock.unlock() }
        let d = UserDefaults.standard
        var told = Set(d.stringArray(forKey: "reminders.claudeTold") ?? [])
        let first = d.object(forKey: "reminders.claudeTold") == nil
        guard let did = try? SharedBackend.shared.call("claudeDid", [("days", .number(1))], folder: folder) else { return }
        let sweep = try? SharedBackend.shared.call("claudeSweep", [], folder: folder)
        let since: Double = (now.timeIntervalSince1970 - 12 * 3600) * 1000
        var fresh: [JSONValue] = []
        for l in did["list"]?.array ?? [] {
            guard let id = l["id"]?.string, !told.contains("cl:" + id) else { continue }
            told.insert("cl:" + id)
            if (l["at"]?.number ?? 0) >= since && l["undone"]?.bool != true { fresh.append(l) }
        }
        var out: [(String, String, String, String)] = []
        if fresh.count >= 3 {
            let words = fresh.prefix(3).compactMap { $0["words"]?.string }.joined(separator: "\n")
            out.append(("cl:many:\(Int(now.timeIntervalSince1970))", "Claude did \(fresh.count) things on its own", words, "claude"))
        } else {
            for l in fresh {
                let from = l["from"]?.string ?? ""
                let why = l["why"]?.string ?? ""
                let id: String = l["id"]?.string ?? ""
                let words: String = l["words"]?.string ?? "Claude did something"
                let body: String = why.isEmpty ? from : "\(from)\n\(why)"
                out.append(("cl:\(id)", words, body, "claude"))
            }
        }
        if let s = sweep?["latest"], s.object != nil, let day = s["day"]?.string, let slot = s["slot"]?.string {
            let key = "sw:\(day)-\(slot)"
            if !told.contains(key) {
                told.insert(key)
                let n = s["needs"]?.array?.count ?? 0
                if (s["at"]?.number ?? 0) >= since {
                    let part = slot < "12:00" ? "Morning" : (slot < "17:00" ? "Afternoon" : "Evening")
                    let title = n == 0 ? "\(part) sweep: nothing needs you" : "\(part) sweep: \(n) \(n == 1 ? "thing needs" : "things need") you"
                    out.append((key, title, s["headline"]?.string ?? "", "sweep"))
                }
            }
        }
        d.set(Array(told.suffix(400)), forKey: "reminders.claudeTold")
        guard !first, !out.isEmpty else { return }
        let at: Double = now.timeIntervalSince1970 * 1000
        let items: [JSONValue] = out.map { .object([("at", .number(at)), ("kind", .string($0.3)), ("who", .string(""))]) }
        let held = (try? SharedBackend.shared.call("focusHolds", [("items", .array(items))], folder: folder))?["held"]?.array ?? []
        let center = UNUserNotificationCenter.current()
        for (i, n) in out.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = n.1
            content.body = n.2
            content.sound = .default
            content.threadIdentifier = n.3
            content.userInfo = ["notices": true]
            if i < held.count, let mode = held[i].string {
                content.interruptionLevel = .passive
                content.sound = nil
                content.subtitle = "Waited: \(mode) is on"
            }
            center.add(UNNotificationRequest(identifier: n.0, content: content, trigger: nil))
            NoticeBook.shared.told(NoticeEntry(nid: n.0, at: at, kind: n.3, title: n.1, body: n.2, held: i < held.count ? held[i].string : nil))
        }
    }

    /// What the computer at home found on the web pages he watches (`page-alerts/looks`, come by sync), told once on this device. A tap
    /// opens the page. (Off the main thread, one at a time, as `tellClaude`.)
    nonisolated static func tellPages(folder: URL, now: Date) {
        tellLock.lock(); defer { tellLock.unlock() }
        let d = UserDefaults.standard
        let told: [String] = d.stringArray(forKey: "reminders.pagesTold") ?? []
        let at: Double = now.timeIntervalSince1970 * 1000
        guard !NoticeSeed.on, let v = try? SharedBackend.shared.call("pageAlerts", [], folder: folder) else { return }
        let out = PageAlerts.notices(v, now: at, told: Set(told))
        guard !out.isEmpty else { return }
        d.set(Array((told + out.flatMap(\.keys)).suffix(800)), forKey: "reminders.pagesTold")
        let item: JSONValue = .object([("at", .number(at)), ("kind", .string("page")), ("who", .string(""))])
        let held = (try? SharedBackend.shared.call("focusHolds", [("items", .array([item]))], folder: folder))?["held"]?.array?.first?.string
        for n in out {
            let content = UNMutableNotificationContent()
            content.title = n.title
            content.body = n.body
            content.sound = .default
            content.threadIdentifier = "page"
            content.userInfo = ["page": n.link]
            if let held {
                content.interruptionLevel = .passive
                content.sound = nil
                content.subtitle = "Waited: \(held) is on"
            }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: n.id, content: content, trigger: nil))
            NoticeBook.shared.told(NoticeEntry(nid: n.id, at: at, kind: "page", title: n.title, body: n.body, held: held, link: n.link))
        }
    }

    /// Snooze pressed in Notifications: the notice again in ten minutes, as Snooze on the notification itself makes it.
    static func snooze(_ n: NoticeEntry) async throws -> NoticeEntry {
        let later: Date = NoticeSeed.now.addingTimeInterval(600)
        var again: NoticeEntry = n.again(at: NoticeBook.ms(later))
        // he asked for this one: it comes with its sound
        again.held = nil
        guard !NoticeSeed.on else { return again }
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.body = n.body
        content.sound = .default
        content.threadIdentifier = n.kind
        if let first = n.tasks.first { content.userInfo = ["task": first] }
        if n.kind == "event" { content.userInfo = ["event": true] }
        if n.kind == "remind" || (n.kind == "plan" && n.task != nil) { content.categoryIdentifier = category }
        let center = UNUserNotificationCenter.current()
        try await center.add(UNNotificationRequest(identifier: again.nid, content: content,
                                                   trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false)))
        return again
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
        guard settings.events || settings.timers, let calendar else { return [] }
        let c = Calendar.current
        // timetable periods aren't the calendar's events: no reminder for every class
        return calendar.events(from: today, through: Days.add(today, 6)).filter { !$0.allDay && !$0.isPeriod }.map { e in
            ReminderEvent(id: e.id, title: e.title, day: Days.iso(e.start),
                          minute: c.component(.hour, from: e.start) * 60 + c.component(.minute, from: e.start),
                          hasAlarm: e.event?.hasAlarms ?? false, block: e.block, uid: e.event.map { EventLinks.id($0) } ?? "",
                          people: (e.event?.attendees ?? []).compactMap(\.name))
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
    static let done = "nexus.done", snooze = "nexus.snooze", timer = "nexus.timer"
    var onTap: (@MainActor (String) -> Void)?
    var onDone: (@MainActor (String) -> Void)?
    var onTimer: (@MainActor (String) -> Void)?
    var onCalendar: (@MainActor () -> Void)?
    var onNotices: (@MainActor () -> Void)?
    var onPaying: (@MainActor () -> Void)?
    /// a birthday or another date of someone's: their page
    var onPerson: (@MainActor (String) -> Void)?
    var onPage: (@MainActor (String) -> Void)?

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
            guard (try? await center.add(again)) != nil else { return }
            NoticeBook.shared.pressed(request, "Snoozed 10 min", again: Date().addingTimeInterval(600))
            await NoticeBook.shared.written()
            return
        }
        if response.actionIdentifier == Self.timer, let id = info["timer"] as? String { await MainActor.run { onTimer?(id) }; return }
        if info["event"] as? Bool == true { await MainActor.run { onCalendar?() }; return }
        if let page = info["person"] as? String { await MainActor.run { onPerson?(page) }; return }
        if info["paying"] as? Bool == true { await MainActor.run { onPaying?() }; return }
        if info["notices"] as? Bool == true { await MainActor.run { onNotices?() }; return }
        if let link = info["page"] as? String { await MainActor.run { onPage?(link) }; return }
        guard let id = info["task"] as? String else { return }
        if response.actionIdentifier == Self.done {
            await MainActor.run { onDone?(id) }
            NoticeBook.shared.pressed(request, "Done")
            await NoticeBook.shared.written()
            return
        }
        await MainActor.run { onTap?(id) }
    }
}
