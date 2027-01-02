import EventKit
import NexusCore
import SwiftUI

/// The invitation in a mail (the laptop's `InviteCard`, nexus desktop/src/mail/Mail.tsx; rules in NexusCore MailInvite): when and where,
/// what else is on then, Yes / Maybe / No, and Add to my plan. It stands at once with the mail's words. The answer goes through the
/// G14's calendars (`calRsvp`), since iOS lets no app answer an invitation; where the G14 can't, an invitation in this device's own
/// calendars has Answer, which opens the system's event sheet with its Accept, Maybe and Decline.
struct MailInviteCard: View {
    let inv: MailInvite.Ask
    let link: String
    let from: String
    let thread: String

    private var cal: CalendarStore { AppServices.calendar }
    /// what the G14 says of its event; nil: not asked yet, or it can't (an older one)
    @State private var at: MailInvite.At?
    /// the G14 has answered, failed or is slow: the device's own way may show
    @State private var settled = false
    /// the device's own way was shown while the G14 was slow: its buttons don't change under his finger
    @State private var kept = false
    @State private var mine: EKEvent?
    @State private var sheet: EventSheet?
    /// the answer on its way
    @State private var sending: String?
    /// counts the answers sent
    @State private var turn = 0
    /// a repeating one: the answer waiting on This event or All events
    @State private var scopeFor: String?
    @State private var failed: String?
    /// the task Add to my plan made
    @State private var added: String?
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    private var when: MailInvite.Start { at?.when ?? .init(day: inv.day, time: inv.time) }
    private var end: String { at?.end ?? inv.end }
    private var event: MailInvite.Event? { at?.answer == true && !inv.cancelled && !kept ? at?.event : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "calendar").font(.system(size: 17, weight: .medium)).foregroundStyle(Kit.muted).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) { title; facts }
            }
            if let failed {
                Text(failed).font(.nx(.footnote)).foregroundStyle(Theme.soon).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("mail-invite-error")
            }
            acts
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-invite")
        .eventSheet($sheet, store: cal)
        .onChange(of: sheet?.id) { was, now in if was != nil, now == nil { cal.reloadCalendars(); look() } }
        .onChange(of: cal.version) { _, _ in look() }
        .task(id: inv) { look(); await ask() }
        .task(id: inv) {
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            guard !settled else { return }
            settled = true
            kept = canAnswerHere
        }
    }

    // MARK: what it says

    @ViewBuilder private var title: some View {
        let words = VStack(alignment: .leading, spacing: 4) {
            Text((inv.cancelled ? "Cancelled: " : "") + (inv.title.isEmpty ? "An invitation" : inv.title))
                .font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
            Text(MailInvite.whenWords(when, end: end) + (inv.place.isEmpty ? "" : " · " + inv.place))
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        if mine != nil || at?.event != nil {
            Button(action: openEvent) { words.frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens it in the Calendar")
                .accessibilityIdentifier("mail-invite-event")
        } else {
            words.accessibilityElement(children: .combine).accessibilityIdentifier("mail-invite-words")
        }
    }

    @ViewBuilder private var facts: some View {
        if !inv.cancelled, let was = MailInvite.wasWords(at?.was, now: when) { fact(was, "mail-invite-was") }
        if inv.cancelled, mine != nil || at?.event != nil { fact("Still on your calendar", "mail-invite-still") }
        if let line = clash {
            Text(line.words).font(.nx(.footnote, line.clash ? .medium : .regular)).foregroundStyle(line.clash ? Theme.soon : Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("mail-invite-clash")
        }
    }

    private func fact(_ words: String, _ id: String) -> some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier(id)
    }

    // MARK: what he can do

    @ViewBuilder private var acts: some View {
        if !inv.cancelled {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { answer; Spacer(minLength: 12); plan }
                VStack(alignment: .leading, spacing: 8) { HStack(spacing: 8) { answer }; plan }
                VStack(alignment: .leading, spacing: 8) { answer; plan }
            }
        }
    }

    @ViewBuilder private var answer: some View {
        if let e = event {
            if let st = scopeFor {
                hint("Answer for")
                choice("This event", "rsvp-one") { send(st, all: false, e) }
                choice("All events", "rsvp-all") { send(st, all: true, e) }
                Button { scopeFor = nil } label: { face("Cancel") }.buttonStyle(.plain).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("rsvp-cancel")
            } else {
                hint("Going?")
                ForEach(MailInvite.answers, id: \.status) { a in
                    let on: Bool = (sending ?? e.myStatus) == a.status
                    choice(a.label, "rsvp-" + a.status, on: on) { pick(a.status, e) }
                }
            }
        } else if settled, canAnswerHere, let m = mine {
            hint(MailInvite.standing(Self.status(m)))
            choice("Answer", "mail-invite-answer") { sheet = .show(m) }
        }
    }

    private func hint(_ words: String) -> some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize().accessibilityIdentifier("mail-invite-going")
    }

    /// (the button's own padding brings it to 44 points)
    private func face(_ words: String) -> some View {
        Text(words).font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize().frame(minWidth: 28, minHeight: 32).contentShape(Rectangle())
    }

    @ViewBuilder private func choice(_ words: String, _ id: String, on: Bool = false, _ run: @escaping () -> Void) -> some View {
        if on {
            Button(action: run) { face(words) }.mainButton().accessibilityAddTraits(.isSelected).accessibilityIdentifier(id)
        } else {
            Button(action: run) { face(words) }.softButton().accessibilityIdentifier(id)
        }
    }

    @ViewBuilder private var plan: some View {
        if let id = added {
            planFace("On your plan", "checkmark", "mail-invite-open") { store.openTaskId = id }
        } else {
            planFace("Add to my plan", "plus", "mail-invite-add", addToPlan)
        }
    }

    private func planFace(_ words: String, _ icon: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) { Image(systemName: icon); Text(words).lineLimit(1).fixedSize() }
                .font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: asking the G14

    /// (what was asked before an answer went says nothing about it: `turn`)
    private func ask() async {
        let mine = turn
        do {
            let first = MailInvite.At(try await MailService.shared.call("mailInvite", inv.args(thread: thread)))
            guard mine == turn else { return }
            at = first
            if first?.lookup == true {
                let found = try await MailService.shared.call("calInviteFind", inv.findArgs)
                if found["found"]?.bool == true {
                    let second = MailInvite.At(try await MailService.shared.call("mailInvite", inv.args(thread: thread)))
                    guard mine == turn else { return }
                    at = second
                }
            }
        } catch {
            // the card stays as the mail has it (an older G14 doesn't know the question), and the device's own way shows
        }
        if !Task.isCancelled { settled = true }
    }

    private func pick(_ status: String, _ e: MailInvite.Event) {
        guard sending == nil, status != e.myStatus else { return }
        if e.repeats { scopeFor = status } else { send(status, all: false, e) }
    }

    private static func rsvp(_ id: String, _ status: String, all: Bool) async throws {
        _ = try await MailService.shared.call("calRsvp", [("id", .string(id)), ("status", .string(status)), ("scope", .string(all ? "all" : "one"))])
    }
    private static func words(_ e: Error) -> String { (e as? MailError)?.words ?? e.localizedDescription }

    private func send(_ status: String, all: Bool, _ e: MailInvite.Event) {
        guard sending == nil else { return }
        scopeFor = nil; failed = nil; sending = status; turn += 1
        let before = e.myStatus
        Task {
            do { try await Self.rsvp(e.id, status, all: all) } catch {
                sending = nil
                failed = "Your answer was not sent: " + Self.words(error)
                return
            }
            at?.event?.myStatus = status
            sending = nil
            var toast = NexusStore.Toast(message: MailInvite.said(status, e.title))
            // (an answer can't be taken back to "no reply yet"; any other can be given again)
            if before != "needsAction" {
                toast.action = .init(label: "Undo", testId: "mail-invite-undo") { takeBack(before, all: all, e) }
            }
            store.toast = toast
            await ask()
        }
    }

    private func takeBack(_ before: String, all: Bool, _ e: MailInvite.Event) {
        guard sending == nil else { return }
        sending = before; turn += 1
        Task {
            do {
                try await Self.rsvp(e.id, before, all: all)
                at?.event?.myStatus = before
                sending = nil
                await ask()
            } catch { sending = nil; store.toast = .init(message: "Your answer was not changed back: " + Self.words(error)) }
        }
    }

    // MARK: this device's calendars

    private static func status(_ e: EKEvent) -> String {
        switch e.attendees?.first(where: \.isCurrentUser)?.participantStatus {
        case .accepted: return "accepted"
        case .tentative: return "tentative"
        case .declined: return "declined"
        default: return "needsAction"
        }
    }
    private static func invited(_ e: EKEvent) -> Bool {
        e.organizer?.isCurrentUser != true && e.attendees?.contains(where: \.isCurrentUser) == true
    }

    private var canAnswerHere: Bool {
        guard let m = mine, Self.invited(m), !inv.cancelled, m.status != .canceled, let ends = m.endDate else { return false }
        return ends > Date()
    }

    private static func minute(_ d: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
    private static func start(_ d: Date, allDay: Bool) -> MailInvite.Start {
        let m = minute(d)
        return .init(day: Days.iso(d), time: allDay ? "" : String(format: "%02d:%02d", m / 60, m % 60))
    }

    /// finds the invitation's event among the shown calendars'
    private func look() {
        guard cal.canRead else { mine = nil; return }
        let today = Days.iso(Date())
        var near: [EKEvent] = on(inv.day, through: inv.day)
        if let r = inv.rid, r.day != inv.day { near += on(r.day, through: r.day) }
        let uid = inv.uid.trimmingCharacters(in: .whitespacesAndNewlines)
        if !uid.isEmpty {
            let known = cal.ek.calendarItems(withExternalIdentifier: uid).compactMap { $0 as? EKEvent }
            near += known.filter { !$0.hasRecurrenceRules }
            // a series: its days around the one it is about (what EventKit gives by the id is only its first)
            if known.contains(where: \.hasRecurrenceRules) {
                let day = inv.rid?.day ?? max(today, inv.day)
                near += on(Days.add(day, -14), through: Days.add(day, 62))
            }
        }
        var seen: Set<String> = []
        var events: [EKEvent] = []
        var facts: [MailInvite.Mine] = []
        for e in near {
            guard let c = e.calendar, cal.isShown(c), let s = e.startDate else { continue }
            let key = "\(e.calendarItemIdentifier)|\(s.timeIntervalSince1970)"
            guard seen.insert(key).inserted else { continue }
            let series: Bool = e.hasRecurrenceRules || e.isDetached
            let orig: Date? = series ? e.occurrenceDate : nil
            events.append(e)
            facts.append(.init(uid: e.calendarItemExternalIdentifier ?? "", title: e.title ?? "", start: Self.start(s, allDay: e.isAllDay),
                               endDay: Days.iso(e.endDate ?? s), orig: orig.map { Self.start($0, allDay: e.isAllDay) }, answers: Self.invited(e)))
        }
        mine = MailInvite.find(inv, in: facts, today: today).map { events[$0] }
    }

    private func on(_ first: String, through last: String) -> [EKEvent] { cal.events(from: first, through: last).compactMap(\.event) }

    /// What else is on then: this device's calendars and the tasks planned at a time. The G14 has no day plan, so its own isn't used.
    private var clash: (words: String, clash: Bool)? {
        let now = when
        guard !inv.cancelled, !now.time.isEmpty else { return nil }
        let found: String? = at?.event?.title ?? mine?.title
        let own: String? = mine?.calendarItemIdentifier
        var busy: [MailInvite.Busy] = []
        // (the timetable's periods come without the calendars' permission too, as the Calendar shows them)
        for e in cal.events(on: now.day) where !e.allDay {
            if let id = e.event?.calendarItemIdentifier, id == own { continue }
            let from: Int = Days.iso(e.start) < now.day ? 0 : Self.minute(e.start)
            let to: Int = Days.iso(e.end) > now.day ? 1440 : Self.minute(e.end)
            if MailInvite.isItself(e.title, at: from, ask: inv, time: now.time, found: found) { continue }
            busy.append(.init(title: e.title, start: from, end: MailInvite.until(from, to)))
        }
        for (t, m) in store.planning.timed(onDate: now.day) where !MailInvite.isFrom(t, thread: thread) && t.id != added {
            let long = Int(((t.estHours ?? 0) * 60).rounded())
            busy.append(.init(title: t.title, start: m, end: m + (long > 0 ? long : 30)))
        }
        return MailInvite.clashLine(inv, time: now.time, end: end, busy: busy, calendars: cal.canRead)
    }

    private func openEvent() {
        if let m = mine { sheet = .show(m) } else if let e = at?.event { WindowRouter.shared.link = URL(string: "nexus://calendar/\(e.day)") }
    }

    // MARK: Add to my plan

    /// A task planned at that time, with a link back to the mail.
    private func addToPlan() {
        let now = when
        let text = inv.title.isEmpty ? "Meeting with \(from)" : inv.title
        do {
            let made = try SharedBackend.shared.call("capture", [("text", .string(text))], folder: store.folder)
            guard let id = made["id"]?.string else { store.toast = .init(message: "The task could not be made"); return }
            let source: JSONValue = .object([("url", .string(link)), ("label", .string("Invitation from \(from): \(inv.title)"))])
            _ = try SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("set", .object([("source", source)]))], folder: store.folder)
            store.reload()
            store.didWrite(listChanged: true)
            guard let t = store.task(id) else { store.toast = .init(message: "The task could not be made"); return }
            // (a time in the small hours belongs to the day before)
            let day: String = DayOrder.minutes(now.time).map { store.planning.planDay(date: now.day, minute: $0) } ?? now.day
            store.plan(t, on: day, time: now.time.isEmpty ? nil : now.time)
            guard store.task(id)?.plannedDays.contains(day) == true else { return }
            added = id
            let time: String = now.time.isEmpty ? "" : " at " + AppsResults.clockAp(now.time)
            Added.task(store, id: id, title: t.title, place: "your plan", words: "On your plan \(Days.label(now.day))\(time)", after: { added = nil })
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }
}
