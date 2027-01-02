import EventKit
import SwiftUI
import NexusCore

/// One event as the screens draw it. The EKEvent itself is kept so tapping it opens the system's event sheet.
struct CalEvent: Identifiable {
    let id: String
    /// the calendar's event; nil for a timetable period (the data folder's timetable.json), which has no event to open
    let event: EKEvent?
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let color: Color
    let calendarName: String
    let location: String?
    /// One of the laptop's study blocks (its notes say "this event follows your plan"): a planned task copied to the calendar.
    let block: Bool
    /// a person's birthday or other yearly date (PeopleDates): the link to their page, which a press opens. Read only, no event behind it.
    var person: String?

    /// The title the Calendar screen draws: a study block is marked as one.
    var shownTitle: String { block ? "Study block · " + title : title }

    /// "09:00 – 10:30", or "All day".
    var timeText: String {
        if allDay { return "All day" }
        return "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    }

    /// What tapping it opens: the system's event sheet, the page of the person whose date it is, or nothing for a timetable period.
    var sheet: EventSheet? { event.map { .show($0) } ?? person.map { .page($0) } }
    var isPeriod: Bool { event == nil && person == nil }

    /// The days it touches (`YYYY-MM-DD`).
    var days: [String] { DayLayout.days(start: start, end: end) }
}

/// The phone's and the iPad's own calendars, through EventKit: whatever accounts are added in iOS Settings (Google, the school's
/// Microsoft 365 / Exchange, iCloud, subscribed ICS links) show here, and can be edited with the system's sheets. Nothing of it
/// is written to the data folder, as on the laptop (its calendar sync keeps events in its own profile, never in the files).
@Observable
final class CalendarStore {
    @ObservationIgnored let ek = EKEventStore()
    private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    private(set) var calendars: [EKCalendar] = []
    /// Goes up when the calendar database changed (another app, an account syncing), so the screens read again.
    private(set) var version = 0

    /// Calendars switched off (their identifiers), remembered on this device.
    var hidden: Set<String> {
        didSet { UserDefaults.standard.set(Array(hidden).sorted(), forKey: "calHidden"); bump() }
    }
    /// Whether the Calendar screen draws timed planned tasks and deadlines too.
    var showTasks: Bool {
        didSet { UserDefaults.standard.set(showTasks, forKey: "calShowTasks") }
    }
    /// Whether the Calendar's hours light the open time.
    var showOpen: Bool {
        didSet { UserDefaults.standard.set(showOpen, forKey: "calShowOpen") }
    }
    /// Whether the Calendar's Week has its Saturday and Sunday.
    var weekends: Bool {
        didSet { UserDefaults.standard.set(weekends, forKey: "calWeekends") }
    }
    /// Whether Today and the Planner show events.
    var eventsOnPlan: Bool {
        didSet { UserDefaults.standard.set(eventsOnPlan, forKey: "calEventsOnPlan") }
    }
    /// The calendar he picked for new events in Settings (its identifier); nil = automatic (his Google calendar, the laptop's).
    var newEventsPick: String? {
        didSet { UserDefaults.standard.set(newEventsPick, forKey: "calNewEventsTo") }
    }

    /// The second time zone, a place's IANA name ("America/New_York"); nil = none (SecondZone.swift).
    var otherZone: String? {
        didSet { UserDefaults.standard.set(otherZone, forKey: "calZone") }
    }

    /// The school timetable (the data folder's timetable.json, set by the store when it reads the folder): its periods show with the
    /// events, read only, as on the laptop.
    var timetable: Timetable? {
        didSet { if timetable != oldValue { cache = [:]; bump() } }
    }

    /// A period's colour when the timetable gives none: its subject's, so Physics is the same blue in the Calendar as everywhere else.
    var periodColors: [String: Color] = [:] {
        didSet { if periodColors != oldValue { cache = [:]; bump() } }
    }

    /// Everyone with a yearly date on their page (set as the timetable is): all-day rows, worked out and written nowhere.
    var people: [PeopleDates.Person] = [] {
        didSet { if people != oldValue { bump() } }
    }

    @ObservationIgnored private var cache: [String: [CalEvent]] = [:]
    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        let d = UserDefaults.standard
        hidden = Set(d.stringArray(forKey: "calHidden") ?? [])
        showTasks = d.object(forKey: "calShowTasks") as? Bool ?? true
        showOpen = d.object(forKey: "calShowOpen") as? Bool ?? true
        weekends = d.object(forKey: "calWeekends") as? Bool ?? true
        eventsOnPlan = d.object(forKey: "calEventsOnPlan") as? Bool ?? true
        newEventsPick = d.string(forKey: "calNewEventsTo")
        otherZone = d.string(forKey: "calZone").flatMap { $0.isEmpty ? nil : $0 }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: ek, queue: .main) { [weak self] _ in
            self?.reloadCalendars()
        }
        reloadCalendars()
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    var canRead: Bool { status == .fullAccess }
    /// Not asked yet: the screens offer a button rather than asking by themselves.
    var notAsked: Bool { status == .notDetermined }

    /// Asks for access to the calendars (the system's prompt, once).
    func requestAccess() async {
        _ = try? await ek.requestFullAccessToEvents()
        await MainActor.run {
            status = EKEventStore.authorizationStatus(for: .event)
            ek.reset()
            reloadCalendars()
        }
    }

    /// Coming back to the app: access may have changed in Settings.
    func refreshStatus() {
        let now = EKEventStore.authorizationStatus(for: .event)
        if now != status { status = now; reloadCalendars() }
    }

    func reloadCalendars() {
        guard canRead else { calendars = []; bump(); return }
        let all: [EKCalendar] = ek.calendars(for: .event)
        calendars = all.sorted { a, b in
            let sa: String = a.source?.title ?? "", sb: String = b.source?.title ?? ""
            return sa != sb ? sa < sb : a.title < b.title
        }
        bump()
    }

    private func bump() { cache = [:]; version += 1 }

    func isShown(_ c: EKCalendar) -> Bool { !hidden.contains(c.calendarIdentifier) }

    /// How many of this device's calendars are switched off here (an id left from a calendar since removed doesn't count).
    var hiddenCount: Int {
        var n = 0
        for c in calendars where hidden.contains(c.calendarIdentifier) { n += 1 }
        return n
    }

    func setShown(_ c: EKCalendar, _ on: Bool) {
        if on { hidden.remove(c.calendarIdentifier) } else { hidden.insert(c.calendarIdentifier) }
    }

    /// The calendars that can take a new event (not subscribed, holidays or birthdays).
    var writableCalendars: [EKCalendar] { calendars.filter { $0.allowsContentModifications } }

    /// Where a new event goes (New event, a date heard in a recording): his pick, else his Google calendar, the one the laptop adds
    /// to (CalendarPick), else the device's default. So an event made here shows on the laptop too.
    var newEventChoice: CalendarPick.Choice? {
        var list: [CalendarPick.Cal] = []
        for c in calendars {
            let kind: EKSourceType = c.source?.sourceType ?? .local
            list.append(CalendarPick.Cal(id: c.calendarIdentifier, title: c.title, source: c.source?.title ?? "",
                                         calDAV: kind == .calDAV, writable: c.allowsContentModifications))
        }
        return CalendarPick.choose(list, picked: newEventsPick, deviceDefault: ek.defaultCalendarForNewEvents?.calendarIdentifier)
    }

    var newEventCalendar: EKCalendar? {
        guard canRead, let id = newEventChoice?.id else { return ek.defaultCalendarForNewEvents }
        return calendars.first { $0.calendarIdentifier == id } ?? ek.defaultCalendarForNewEvents
    }

    /// The calendars by account ("Google", "Exchange", "iCloud", "Subscribed Calendars").
    var bySource: [CalSource] {
        var out: [CalSource] = []
        for c in calendars {
            let s: String = c.source.title
            if let i = out.firstIndex(where: { $0.source == s }) { out[i].calendars.append(c) } else { out.append(CalSource(source: s, calendars: [c])) }
        }
        return out
    }

    struct CalSource: Identifiable {
        let source: String
        var calendars: [EKCalendar]
        var id: String { source }
    }

    /// The events on the shown calendars from `first` through `last` (days, `YYYY-MM-DD`), all-day first, then by start. The
    /// laptop's study blocks are left out unless `blocks` (only the Calendar screen asks): Today, the Planner, free time and the
    /// notices already show the planned task itself.
    func events(from first: String, through last: String, blocks: Bool = false) -> [CalEvent] {
        let all: [CalEvent] = allEvents(from: first, through: last)
        return blocks ? all : all.filter { !$0.block }
    }

    private func allEvents(from first: String, through last: String) -> [CalEvent] {
        _ = version // the screens that ask are redrawn when the calendars change
        let key = "\(first)|\(last)"
        if let hit = cache[key] { return hit }
        var list: [CalEvent] = periods(from: first, through: last)
        let shown = canRead ? calendars.filter(isShown) : []
        if !shown.isEmpty, let s = Days.date(first), let lastDay = Days.date(Days.add(last, 1)) {
            let predicate = ek.predicateForEvents(withStart: s, end: lastDay, calendars: shown)
            let found: [EKEvent] = ek.events(matching: predicate)
            for e in found where !Self.isStudyBlock(e) { list.append(Self.make(e, fallback: s)) }
        }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-NexusTestAllDay") { list += Self.testAllDay(from: first, through: last) }
        #endif
        list += dates(from: first, through: last, beside: list)
        list.sort(by: Self.before)
        if cache.count > 40 { cache = [:] }
        cache[key] = list
        return list
    }

    /// The timetable's periods on the days from…through, as read-only events in their class's colour (its subject's without one, else the Timetable's grey).
    private func periods(from first: String, through last: String) -> [CalEvent] {
        guard let t = timetable else { return [] }
        var out: [CalEvent] = []
        for (n, p) in t.periods(from: first, through: last).enumerated() {
            guard let day = Days.date(p.day), let a = DayOrder.minutes(p.slot.start), let b = DayOrder.minutes(p.slot.end) else { continue }
            let start = Calendar.current.date(byAdding: .minute, value: a, to: day) ?? day
            let end = Calendar.current.date(byAdding: .minute, value: b, to: day) ?? start
            out.append(CalEvent(id: "timetable|\(p.day)|\(n)", event: nil, title: p.slot.title, start: start, end: end, allDay: false,
                                color: p.slot.color.map { Self.color(hex: $0) } ?? periodColors[p.slot.title] ?? Self.color(hex: Timetable.color), calendarName: "Timetable", location: p.slot.place, block: false))
        }
        return out
    }

    /// People's birthdays and other yearly dates as read-only all-day events, less those a calendar shown here already has.
    private func dates(from first: String, through last: String, beside list: [CalEvent]) -> [CalEvent] {
        if people.isEmpty { return [] }
        var told: [(day: String, title: String)] = []
        for e in list where e.allDay { for d in e.days { told.append((d, e.title)) } }
        return PeopleDates.events(people, from: first, through: last, told: told).compactMap { d -> CalEvent? in
            guard let day = Days.date(d.day), let next = Days.date(Days.add(d.day, 1)) else { return nil }
            return CalEvent(id: "date|" + d.key, event: nil, title: d.title, start: day, end: next.addingTimeInterval(-60), allDay: true,
                            color: Self.color(hex: PeopleDates.color), calendarName: PeopleDates.calendarName, location: nil, block: false,
                            person: PeopleDates.link(ws: d.ws, name: d.person))
        }
    }

    #if targetEnvironment(simulator)
    /// `-NexusTestAllDay`: a holiday from yesterday for six days (UITests/CalendarDeclutterPhoneTests).
    private static func testAllDay(from first: String, through last: String) -> [CalEvent] {
        let today = Days.iso(Date())
        let from = Days.add(today, -1), to = Days.add(today, 4)
        guard from <= last, to >= first, let start = Days.date(from), let end = Days.date(Days.add(to, 1)) else { return [] }
        return [CalEvent(id: "test-holiday", event: nil, title: "Winter Holiday", start: start, end: end.addingTimeInterval(-60), allDay: true,
                         color: color(hex: "#d08a3c"), calendarName: "Holidays", location: nil, block: false)]
    }
    #endif

    /// "#rrggbb" as a colour (grey when it isn't one)
    static func color(hex: String) -> Color {
        guard hex.count == 7, hex.hasPrefix("#"), let v = UInt32(hex.dropFirst(), radix: 16) else { return .secondary }
        let r = Double((v >> 16) & 0xff) / 255
        let g = Double((v >> 8) & 0xff) / 255
        let b = Double(v & 0xff) / 255
        return Color(red: r, green: g, blue: b)
    }

    /// What the laptop writes under a study block (nexus calblocks.rs): a task planned at a time, copied to his calendar so other
    /// calendars show the plan. The task shows here already, so its block is left out, as the laptop leaves it out of its own lists.
    static let studyBlockMark = "Move or change it in Nexus: this event follows your plan."
    static func isStudyBlock(_ e: EKEvent) -> Bool { e.notes?.contains(studyBlockMark) == true }

    private static func make(_ e: EKEvent, fallback: Date) -> CalEvent {
        let start: Date = e.startDate ?? fallback
        let end: Date = e.endDate ?? start
        let ident: String = e.eventIdentifier ?? e.calendarItemIdentifier
        let raw: String = e.title ?? ""
        let title: String = raw.isEmpty ? "(No title)" : raw
        let calendar: EKCalendar? = e.calendar
        let color: Color = calendar.map { Color(cgColor: $0.cgColor) } ?? .secondary
        let place: String? = (e.location?.isEmpty ?? true) ? nil : e.location
        return CalEvent(id: ident + "|" + String(start.timeIntervalSince1970), event: e, title: title, start: start, end: end,
                        allDay: e.isAllDay, color: color, calendarName: calendar?.title ?? "", location: place,
                        block: DayLayout.isStudyBlock(notes: e.notes))
    }

    /// All-day first, then by start, then by title.
    private static func before(_ a: CalEvent, _ b: CalEvent) -> Bool {
        if a.allDay != b.allDay { return a.allDay }
        if a.start != b.start { return a.start < b.start }
        return a.title < b.title
    }

    /// The events touching one day (study blocks only with `blocks`).
    func events(on day: String, blocks: Bool = false) -> [CalEvent] {
        events(from: day, through: day, blocks: blocks).filter { $0.days.contains(day) }
    }

    /// The next timed event today that hasn't ended, for Today's header.
    func next(today: String, now: Date = Date()) -> CalEvent? {
        events(on: today).first { !$0.allDay && $0.end > now }
    }
}
