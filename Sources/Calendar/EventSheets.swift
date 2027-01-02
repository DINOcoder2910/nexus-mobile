import EventKit
import EventKitUI
import NexusCore
import SwiftUI

/// What the calendar's sheet shows: an event (the system's event view, with Edit and Delete), or a new event at a time.
enum EventSheet: Identifiable {
    case show(EKEvent)
    case new(Date)
    /// the tasks linked to an event, with the line to add one (its Tasks button's page, opened from its hold menu)
    case tasks(EKEvent)
    /// no sheet: a person's date opens their page (`PeopleDates.link`)
    case page(String)

    var id: String {
        switch self {
        case .show(let e): return "show|\(e.eventIdentifier ?? "")|\(e.startDate?.timeIntervalSince1970 ?? 0)"
        case .new(let d): return "new|\(d.timeIntervalSince1970)"
        case .tasks(let e): return "tasks|\(EventLinks.id(e))|\(e.startDate?.timeIntervalSince1970 ?? 0)"
        case .page(let l): return "page|" + l
        }
    }
}

extension EventSheet {
    /// the page it opens instead of a sheet
    var page: String? { if case .page(let l) = self { return l }; return nil }
}

extension View {
    /// The system's event sheets over this view, for the calendar's taps.
    func eventSheet(_ item: Binding<EventSheet?>, store: CalendarStore) -> some View {
        sheet(item: Binding(get: { item.wrappedValue?.page == nil ? item.wrappedValue : nil }, set: { item.wrappedValue = $0 })) { s in
            switch s {
            case .show(let e):
                EventShow(event: e, cal: store) { item.wrappedValue = nil; store.reloadCalendars() }
            case .new(let d):
                EventEditSheet(store: store.ek, start: d, calendar: store.newEventCalendar) { item.wrappedValue = nil; store.reloadCalendars() }
                    .ignoresSafeArea()
            case .tasks(let e):
                EventTasksShow(event: e) { item.wrappedValue = nil }
            case .page:
                EmptyView()
            }
        }
        .onChange(of: item.wrappedValue?.page) { _, link in
            guard let link else { return }
            item.wrappedValue = nil
            WindowRouter.shared.link = URL(string: link)
        }
    }
}

/// An event's tasks as a sheet of their own, in the event's class when it has one.
private struct EventTasksShow: View {
    @Environment(NexusStore.self) private var store
    let event: EKEvent
    let onDone: () -> Void

    var body: some View {
        EventTasksView(store: store, event: event, subject: CaptureParse.eventWorkstream(event.title ?? "", in: store.snapshot)?.id,
                       onOpen: { id in
                           onDone()
                           // once this sheet is away: the task's page is a sheet too
                           Task { @MainActor in
                               try? await Task.sleep(for: .milliseconds(450))
                               store.openTaskId = id
                           }
                       }, onClose: onDone)
            .modifier(SheetUndoBar())
    }
}

/// An event's sheet, with a button to the class or person it is about (the capture's word match on its title, the laptop's
/// eventWs): "Chemistry" opens Chemistry HL's page, "Meeting with Mr Lopez" Mr Lopez's.
private struct EventShow: View {
    @Environment(NexusStore.self) private var store
    let event: EKEvent
    let cal: CalendarStore
    let onDone: () -> Void
    /// someone in it has something waiting (AskNext)
    @State private var asks = false

    var body: some View {
        // (read so that a time changed in its Edit is said anew)
        let _ = cal.version
        let words: String? = EventZoneLine.say(event, zone: cal.otherZone)
        // under the system's view, which takes no row of ours
        VStack(spacing: 0) {
            detail.ignoresSafeArea(.container, edges: words == nil && !asks ? .all : [.top, .horizontal])
            EventAsks(event: event, cal: cal, shown: $asks) { id in
                onDone()
                // once this sheet is away: the task's page is a sheet too
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(450))
                    store.openTaskId = id
                }
            }
            if let words { EventZoneLine(words: words) }
        }
        // (the box to add one more stays over the keyboard; without it nothing here is typed in)
        .ignoresSafeArea(.keyboard, edges: asks ? [] : .bottom)
    }

    private var detail: some View {
        let w: Workstream? = CaptureParse.eventWorkstream(event.title ?? "", in: store.snapshot)
        return EventDetailSheet(event: event, onDone: onDone, subject: w.map { EventDetailSheet.Subject(id: $0.id, name: $0.name) }, store: store)
    }
}

/// The system's event view (what Apple's Calendar shows): details, Edit, Delete, the reply to an invitation.
struct EventDetailSheet: UIViewControllerRepresentable {
    struct Subject: Equatable {
        var id: String
        var name: String
    }

    let event: EKEvent
    let onDone: () -> Void
    /// The class or person the event is about: a button beside Done opens its page.
    var subject: Subject? = nil
    /// for Tasks (EventTasks.swift): the tasks linked to the event, and adding one
    var store: NexusStore? = nil

    func makeUIViewController(context: Context) -> UINavigationController {
        let vc = EKEventViewController()
        vc.event = event
        vc.allowsEditing = true
        vc.allowsCalendarPreview = true
        vc.delegate = context.coordinator
        let done = onDone
        let doneItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { _ in done() })
        let nav = UINavigationController(rootViewController: vc)
        // Tasks: the tasks linked to it and a line to add one (the laptop's Tasks for it); a class's lesson adds to the class
        var tasksItem: UIBarButtonItem? = nil
        if let store {
            let ev = event, ws = subject?.id
            let item = UIBarButtonItem(title: "Tasks", image: UIImage(systemName: "checklist"), primaryAction: UIAction { [weak nav] _ in
                guard let nav else { return }
                var host: UIViewController?
                let view = EventTasksView(store: store, event: ev, subject: ws, onOpen: { id in
                    host?.dismiss(animated: false)
                    done()
                    store.openTaskId = id
                }, onClose: { host?.dismiss(animated: true) })
                let h = UIHostingController(rootView: AnyView(view.environment(store)))
                host = h
                nav.present(h, animated: true)
            }, menu: nil)
            item.accessibilityIdentifier = "event-tasks"
            item.accessibilityLabel = "Tasks for it"
            tasksItem = item
        }
        // (Dec 21 2026, his "let the where … link to gmaps") the event's place in Google Maps; the system view's own map opens
        // Apple Maps. A school room or a call has none (PlaceLink).
        var more: [UIBarButtonItem] = tasksItem.map { [$0] } ?? []
        if let place = event.location, PlaceLink.kind(place) == .place, let url = PlaceLink.url(place) {
            let maps = UIBarButtonItem(title: "Google Maps", image: UIImage(systemName: "map"), primaryAction: UIAction { _ in UIApplication.shared.open(url) }, menu: nil)
            maps.accessibilityIdentifier = "event-maps"
            maps.accessibilityLabel = "Open in Google Maps"
            more.append(maps)
        }
        if let subject {
            let link = URL(string: NexusLinkTarget.subjectLink(subject.id))
            let open = UIBarButtonItem(title: subject.name, image: UIImage(systemName: "arrow.up.right.circle"), primaryAction: UIAction { _ in
                done()
                WindowRouter.shared.link = link
            }, menu: nil)
            open.accessibilityIdentifier = "event-subject"
            open.accessibilityLabel = "Open \(subject.name)"
            vc.navigationItem.leftBarButtonItems = [doneItem, open] + more
        } else {
            vc.navigationItem.leftBarButtonItems = [doneItem] + more
        }
        return nav
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, EKEventViewDelegate {
        let onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }
        func eventViewController(_ controller: EKEventViewController, didCompleteWith action: EKEventViewAction) { onDone() }
    }
}

/// The system's new-event form, starting at a time, saved to the calendar the laptop adds to (CalendarStore.newEventCalendar: his
/// Google calendar unless he picked another in Settings) unless another is picked in the form.
struct EventEditSheet: UIViewControllerRepresentable {
    let store: EKEventStore
    let start: Date
    /// where the event goes; nil = the device's default
    let calendar: EKCalendar?
    /// the words it starts with (the Inbox's Make it an event)
    var title = ""
    /// told of the event only when it was saved, before `onDone`
    var onSaved: ((EKEvent) -> Void)? = nil
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let vc = EKEventEditViewController()
        vc.eventStore = store
        let e = EKEvent(eventStore: store)
        if !title.isEmpty { e.title = title }
        e.startDate = start
        e.endDate = start.addingTimeInterval(3600)
        if let c = calendar ?? store.defaultCalendarForNewEvents { e.calendar = c }
        vc.event = e
        vc.editViewDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onSaved: onSaved, onDone: onDone) }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let onSaved: ((EKEvent) -> Void)?
        let onDone: () -> Void
        init(onSaved: ((EKEvent) -> Void)?, onDone: @escaping () -> Void) { self.onSaved = onSaved; self.onDone = onDone }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            if action == .saved, let e = controller.event { onSaved?(e) }
            onDone()
        }
    }
}
