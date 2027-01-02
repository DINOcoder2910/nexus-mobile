import EventKit
import NexusCore

/// The calendar as the Claude conversation uses it (Dec 23 2026; the laptop's claudecal.rs): it reads his events, and an event it adds,
/// changes or deletes waits on a card for Accept, then has Undo. The checks and the words are NexusCore's ClaudeDo. An event with other
/// people invited is left alone: the calendar's server would send them an update, and Claude sends nothing.
@MainActor
extension CalendarStore {
    /// calendar_events: one line per event, with the id calendar_change and calendar_delete take.
    func claudeEvents(_ input: JSONValue) async throws -> String {
        let (from, to, query) = try ClaudeDo.range(input)
        if notAsked { await requestAccess() }
        guard canRead else { throw ClaudeDo.Problem(Self.noAccess) }
        let year = String(Days.today().prefix(4))
        var lines: [String] = []
        for c in events(from: from, through: to) {
            let words = [c.title, c.location ?? "", c.event?.notes ?? ""].joined(separator: " ").lowercased()
            if !query.isEmpty && !words.contains(query) { continue }
            guard let e = c.event else {
                let day = Days.iso(c.start)
                if c.person != nil {
                    let date = ClaudeDo.Event(title: c.title, day: day, start: nil, end: nil, place: nil)
                    lines.append(ClaudeDo.eventLine(date, year: year) + " (a yearly date on their page, read only)")
                    continue
                }
                let slot = ClaudeDo.Event(title: c.title, day: day, start: Self.clock(c.start), end: Self.clock(c.end), place: c.location)
                lines.append(ClaudeDo.eventLine(slot, year: year) + " (the school timetable, read only)")
                continue
            }
            var about: [String] = [c.calendarName]
            if let why = Self.leaveAlone(e) { about.append("can't be changed here: " + why) }
            if e.hasRecurrenceRules { about.append("repeats") }
            lines.append("\(c.id): \(ClaudeDo.eventLine(Self.claudeEvent(e), year: year)) (\(about.joined(separator: ", ")))")
            if lines.count >= 300 { lines.append("… (more; ask for fewer days)"); break }
        }
        let hiddenWords = hiddenCount > 0 ? "\n(\(hiddenCount) of his calendars are switched off in Nexus and not listed.)" : ""
        return (lines.isEmpty ? "No events there." : lines.joined(separator: "\n")) + hiddenWords
    }

    /// A change as its card shows it before Accept: what it does, and a line per event. Throws what Claude got wrong.
    func claudeProposal(_ tool: String, _ input: JSONValue) async throws -> (words: String, rows: [String]) {
        let year = String(Days.today().prefix(4))
        if tool == "calendar_add" {
            let list = try ClaudeDo.newEvents(input)
            // (not asked for the calendars yet: iOS asks when he presses Accept)
            if !notAsked && !canRead { throw ClaudeDo.Problem(Self.noAccess) }
            var name = ""
            if canRead { name = try claudeCalendar(input).title }
            let what = list.count == 1 ? "Add an event" : "Add \(list.count) events"
            return (name.isEmpty ? what + " to your calendar" : "\(what) to \(name)", list.map { ClaudeDo.eventLine($0, year: year) })
        }
        if notAsked { await requestAccess() }
        let e = try claudeExisting(input)
        let old = Self.claudeEvent(e)
        let oneDay = e.hasRecurrenceRules ? " (this day only)" : ""
        let line = ClaudeDo.eventLine(old, year: year)
        if tool == "calendar_delete" { return ("Delete an event" + oneDay, [line]) }
        let new = try ClaudeDo.changed(old, input)
        var rows = ["Now: " + line, "Then: " + ClaudeDo.eventLine(new, year: year)]
        if new.notes != old.notes { rows.append("Notes: " + (new.notes ?? "none")) }
        return ("Change an event" + oneDay, rows)
    }

    /// An accepted change, made: what it did, and the steps that take it back.
    func claudeMake(_ tool: String, _ input: JSONValue) async throws -> (words: String, undo: [ClaudeDo.CalendarStep]) {
        if notAsked { await requestAccess() }
        guard canRead else { throw ClaudeDo.Problem(Self.noAccess) }
        let year = String(Days.today().prefix(4))
        if tool == "calendar_add" {
            let list = try ClaudeDo.newEvents(input)
            let target = try claudeCalendar(input)
            var made: [(EKEvent, ClaudeDo.Event)] = []
            for ev in list {
                let e = try newClaudeEvent(ev, in: target)
                made.append((e, ev))
            }
            try commitAll { for (e, _) in made { try ek.save(e, span: .futureEvents, commit: false) } }
            let steps = made.map { e, ev in ClaudeDo.CalendarStep(op: "remove", id: Self.claudeId(e), now: Self.claudeEvent(e), all: ev.repeats != nil) }
            let one = list.count == 1 ? "Added " + ClaudeDo.eventLine(list[0], year: year) : "Added \(list.count) events"
            reloadCalendars()
            return ("\(one) to \(target.title)", steps)
        }
        let e = try claudeExisting(input)
        let old = Self.claudeEvent(e)
        let calendarId: String? = e.calendar?.calendarIdentifier
        if tool == "calendar_delete" {
            try commitAll { try ek.remove(e, span: .thisEvent, commit: false) }
            reloadCalendars()
            return ("Deleted " + ClaudeDo.eventLine(old, year: year), [ClaudeDo.CalendarStep(op: "add", event: old, calendar: calendarId)])
        }
        let new = try ClaudeDo.changed(old, input)
        try Self.put(new, over: old, on: e)
        try commitAll { try ek.save(e, span: .thisEvent, commit: false) }
        let step = ClaudeDo.CalendarStep(op: "set", id: Self.claudeId(e), event: old, now: Self.claudeEvent(e))
        reloadCalendars()
        return ("Changed it to " + ClaudeDo.eventLine(new, year: year), [step])
    }

    /// Takes an accepted change back: all of it, or nothing and the reason.
    func claudeUndo(_ steps: [ClaudeDo.CalendarStep]) throws {
        guard canRead else { throw ClaudeDo.Problem("Nexus can’t reach your calendars (iOS Settings › Nexus › Calendars).") }
        try commitAll {
            for step in steps.reversed() {
                if step.op == "add" {
                    guard let ev = step.event else { continue }
                    let own: EKCalendar? = calendars.first { $0.calendarIdentifier == step.calendar && $0.allowsContentModifications }
                    guard let home = own ?? newEventCalendar else { throw ClaudeDo.Problem("There is no calendar to put it back on.") }
                    try ek.save(try newClaudeEvent(ev, in: home), span: .thisEvent, commit: false)
                    continue
                }
                guard let e = claudeFind(step.id ?? "", else: step.now) else { throw ClaudeDo.Problem("That event isn’t on your calendar any more.") }
                let now = Self.claudeEvent(e)
                if let was = step.now, !Self.same(now, was) { throw ClaudeDo.Problem("“\(now.title)” changed since, so it was left as it is.") }
                if step.op == "remove" { try ek.remove(e, span: step.all == true ? .futureEvents : .thisEvent, commit: false) }
                else if let back = step.event {
                    try Self.put(back, over: now, on: e)
                    try ek.save(e, span: .thisEvent, commit: false)
                }
            }
        }
        reloadCalendars()
    }

    // MARK: the hold menu's Delete (EventMenu.swift)

    /// Only what Nexus may change by itself, and never one of a repeating event's days.
    func canDelete(_ e: EKEvent) -> Bool { canRead && !e.hasRecurrenceRules && !e.isDetached && Self.leaveAlone(e) == nil }

    /// Deleted as an accepted change of Claude's is, with its Undo on the bar.
    func delete(_ e: EKEvent, store: NexusStore) {
        let input: JSONValue = .object([("id", .string(Self.claudeId(e)))])
        Task { @MainActor in
            do {
                let done = try await claudeMake("calendar_delete", input)
                store.toast = .init(message: done.words, action: .init(label: "Undo", testId: "event-undo", run: {
                    do {
                        try self.claudeUndo(done.undo)
                        store.toast = .init(message: "Back on your calendar")
                    } catch { store.toast = .init(message: "Couldn't put it back: \(error)") }
                }))
            } catch { store.toast = .init(message: "Couldn't delete it: \(error)") }
        }
    }

    // MARK: helpers

    private static let noAccess = "Nexus may not read his calendars on this device: he can allow it in iOS Settings › Nexus › Calendars. Nothing was done."

    /// Every step saved together, or none of them.
    private func commitAll(_ steps: () throws -> Void) throws {
        do {
            try steps()
            try ek.commit()
        } catch {
            ek.reset()
            reloadCalendars()
            if let p = error as? ClaudeDo.Problem { throw p }
            throw ClaudeDo.Problem("The calendar didn’t take it: \(error.localizedDescription)")
        }
    }

    /// The calendar Claude named, else the one new events go to.
    private func claudeCalendar(_ input: JSONValue) throws -> EKCalendar {
        let wanted = (input["calendar"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if wanted.isEmpty {
            guard let c = newEventCalendar, c.allowsContentModifications else { throw ClaudeDo.Problem("No calendar on this device takes new events.") }
            return c
        }
        if let c = writableCalendars.first(where: { $0.title.lowercased() == wanted }) { return c }
        throw ClaudeDo.Problem("No calendar called \(wanted) takes new events. These do: \(writableCalendars.map(\.title).joined(separator: ", ")).")
    }

    /// The event with the id Claude gave, when Nexus may change it.
    private func claudeExisting(_ input: JSONValue) throws -> EKEvent {
        guard canRead else { throw ClaudeDo.Problem(Self.noAccess) }
        guard let e = claudeFind(input["id"]?.string ?? "", else: nil) else { throw ClaudeDo.Problem("There is no event with that id now. Use calendar_events to find it again.") }
        if let why = Self.leaveAlone(e) { throw ClaudeDo.Problem("“\(e.title ?? "")” can't be changed here: \(why).") }
        return e
    }

    private static func leaveAlone(_ e: EKEvent) -> String? {
        if e.calendar?.allowsContentModifications != true { return "its calendar is read only" }
        if e.hasAttendees { return "other people are invited, and changing it would send them an update; he can change it in Calendar himself" }
        if isStudyBlock(e) { return "it follows a planned task; plan that task instead" }
        return nil
    }

    /// As CalEvent's id: the event's identifier and this occurrence's start.
    private static func claudeId(_ e: EKEvent) -> String {
        let start: Date = e.startDate ?? Date(timeIntervalSince1970: 0)
        let ident: String = e.eventIdentifier ?? e.calendarItemIdentifier
        return ident + "|" + String(start.timeIntervalSince1970)
    }

    /// The occurrence with that id; a synced calendar can give an event a new identifier, so Undo also takes the same event by its words.
    private func claudeFind(_ id: String, else like: ClaudeDo.Event?) -> EKEvent? {
        if let bar = id.lastIndex(of: "|"), let at = Double(String(id[id.index(after: bar)...])) {
            let ident = String(id[..<bar])
            let start = Date(timeIntervalSince1970: at)
            let near = ek.predicateForEvents(withStart: start.addingTimeInterval(-60), end: start.addingTimeInterval(60), calendars: nil)
            let hit: EKEvent? = ek.events(matching: near).first { e in
                let first: Date = e.startDate ?? .distantPast
                let own: String = e.eventIdentifier ?? e.calendarItemIdentifier
                return own == ident && abs(first.timeIntervalSince(start)) < 1
            }
            if let hit { return hit }
        }
        guard let like, let day = Days.date(like.day), let next = Days.date(Days.add(like.day, 1)) else { return nil }
        let all: [EKEvent] = ek.events(matching: ek.predicateForEvents(withStart: day, end: next, calendars: nil))
        return all.first { Self.same(Self.claudeEvent($0), like) }
    }

    private static func same(_ a: ClaudeDo.Event, _ b: ClaudeDo.Event) -> Bool {
        a.title == b.title && a.day == b.day && a.start == b.start && a.end == b.end && a.endDay == b.endDay && (a.place ?? "") == (b.place ?? "")
            && (a.notes ?? "") == (b.notes ?? "")
    }

    private static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private static func claudeEvent(_ e: EKEvent) -> ClaudeDo.Event {
        let start: Date = e.startDate ?? Date()
        let end: Date = e.endDate ?? start
        let day = Days.iso(start)
        // an all-day event ends as its last day does
        let last = Days.iso(e.isAllDay && end > start ? end.addingTimeInterval(-1) : end)
        let alarms: [Double] = (e.alarms ?? []).filter { $0.absoluteDate == nil }.map(\.relativeOffset)
        let place: String? = (e.location ?? "").isEmpty ? nil : e.location
        let notes: String? = (e.notes ?? "").isEmpty ? nil : e.notes
        return ClaudeDo.Event(title: e.title ?? "", day: day, start: e.isAllDay ? nil : clock(start), end: e.isAllDay ? nil : clock(end),
                              endDay: last > day ? last : nil, place: place, notes: notes, url: e.url?.absoluteString, alarms: alarms.isEmpty ? nil : alarms)
    }

    private static func date(_ day: String, _ time: String?) throws -> Date {
        guard let d = Days.date(day) else { throw ClaudeDo.Problem("\(day) is not a day.") }
        guard let m = DayLayout.minutes(time) else { return d }
        return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: d) ?? d
    }

    private static func putTimes(_ ev: ClaudeDo.Event, on e: EKEvent) throws {
        e.isAllDay = ev.allDay
        e.startDate = try date(ev.day, ev.start)
        e.endDate = try date(ev.endDay ?? ev.day, ev.allDay ? nil : ev.end)
    }

    /// Only what differs is set, so the rest of the event stays exactly as it is.
    private static func put(_ ev: ClaudeDo.Event, over old: ClaudeDo.Event, on e: EKEvent) throws {
        if ev.title != old.title { e.title = ev.title }
        if ev.place != old.place { e.location = ev.place }
        if ev.notes != old.notes { e.notes = ev.notes }
        if ev.day != old.day || ev.start != old.start || ev.end != old.end || ev.endDay != old.endDay { try putTimes(ev, on: e) }
    }

    private func newClaudeEvent(_ ev: ClaudeDo.Event, in calendar: EKCalendar) throws -> EKEvent {
        let e = EKEvent(eventStore: ek)
        e.calendar = calendar
        e.title = ev.title
        e.location = ev.place
        e.notes = ev.notes
        if let u = ev.url { e.url = URL(string: u) }
        try Self.putTimes(ev, on: e)
        for a in ev.alarms ?? [] { e.addAlarm(EKAlarm(relativeOffset: a)) }
        if let r = ev.repeats { e.addRecurrenceRule(Self.rule(r)) }
        return e
    }

    private static func rule(_ r: String) -> EKRecurrenceRule {
        switch r {
        case "daily": return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
        case "weekdays":
            let days: [EKRecurrenceDayOfWeek] = [EKWeekday.monday, .tuesday, .wednesday, .thursday, .friday].map { EKRecurrenceDayOfWeek($0) }
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: days, daysOfTheMonth: nil, monthsOfTheYear: nil,
                                    weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
        case "monthly": return EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: nil)
        case "yearly": return EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: nil)
        default: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)
        }
    }
}
