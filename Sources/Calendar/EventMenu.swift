import EventKit
import NexusCore
import SwiftUI

/// An event's hold menu on the Calendar, Today, the Planner and Home's sky (a trackpad's right-click opens it too). A timetable period has no event of its own, so it
/// has only its class's page and Copy.
struct EventMenu: View {
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var cal
    let event: CalEvent
    /// shows one of the event's sheets
    let show: (EventSheet) -> Void

    var body: some View {
        if let sheet = event.sheet {
            Button { show(sheet) } label: { Label(event.person == nil ? "Open" : "Open their page", systemImage: "arrow.up.right.square") }
                .accessibilityIdentifier("event-menu-open")
        }
        if let call = event.call {
            Button { UIApplication.shared.open(call) } label: { Label("Join the call", systemImage: "video") }
                .accessibilityIdentifier("event-menu-join")
        }
        if event.person == nil, let w = CaptureParse.eventWorkstream(event.title, in: store.snapshot) {
            Button { WindowRouter.shared.link = URL(string: NexusLinkTarget.subjectLink(w.id)) } label: { Label("Open \(w.name)", systemImage: "arrow.up.right.circle") }
        }
        // (a study block is a planned task's own copy: it needs no task to prepare for it)
        if let e = event.event, !event.block {
            Button { show(.tasks(e)) } label: { Label("Add a task to prepare…", systemImage: "checklist") }
                .disabled(store.snapshot.readOnlyReason != nil)
                .accessibilityIdentifier("event-menu-task")
        }
        Button {
            UIPasteboard.general.string = event.details
            store.toast = .init(message: "Copied")
        } label: { Label("Copy details", systemImage: "doc.on.doc") }
            .accessibilityIdentifier("event-menu-copy")
        if let e = event.event, cal.canDelete(e) {
            Divider()
            Button(role: .destructive) { cal.delete(e, store: store) } label: { Label("Delete", systemImage: "trash") }
                .accessibilityIdentifier("event-menu-delete")
        }
    }
}

extension CalEvent {
    /// Its video call, from its link, its place or its notes.
    var call: URL? { CallLink.find(in: [event?.url?.absoluteString, location, event?.notes]) }

    /// Its title, day and times, place and link, to paste.
    var details: String {
        func day(_ d: Date) -> String { d.formatted(date: .complete, time: .omitted) }
        let on = days
        var when = day(start)
        if on.count > 1, let last = on.last.flatMap({ Days.date($0) }) { when += " – " + day(last) }
        return EventCopy.words(title: title, when: when + ", " + (allDay ? "all day" : timeText), place: location, link: (call ?? event?.url)?.absoluteString)
    }
}

extension View {
    /// What is drawn on the calendar, held: an event's menu, or a task's own (TaskMenu).
    @ViewBuilder
    func calendarMenu(_ th: CalThing, show: @escaping (EventSheet) -> Void) -> some View {
        switch th.kind {
        case .event(let e): contextMenu { EventMenu(event: e, show: show) }
        case .task(let t), .deadline(let t): contextMenu { TaskMenu(task: t, day: th.day) }
        }
    }
}
