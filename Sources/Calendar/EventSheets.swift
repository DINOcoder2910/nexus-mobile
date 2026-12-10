import EventKit
import EventKitUI
import NexusCore
import SwiftUI

/// What the calendar's sheet shows: an event (the system's event view, with Edit and Delete), or a new event at a time.
enum EventSheet: Identifiable {
    case show(EKEvent)
    case new(Date)

    var id: String {
        switch self {
        case .show(let e): return "show|\(e.eventIdentifier ?? "")|\(e.startDate?.timeIntervalSince1970 ?? 0)"
        case .new(let d): return "new|\(d.timeIntervalSince1970)"
        }
    }
}

extension View {
    /// The system's event sheets over this view, for the calendar's taps.
    func eventSheet(_ item: Binding<EventSheet?>, store: CalendarStore) -> some View {
        sheet(item: item) { s in
            switch s {
            case .show(let e):
                EventShow(event: e) { item.wrappedValue = nil; store.reloadCalendars() }
            case .new(let d):
                EventEditSheet(store: store.ek, start: d, calendar: store.newEventCalendar) { item.wrappedValue = nil; store.reloadCalendars() }
                    .ignoresSafeArea()
            }
        }
    }
}

/// An event's sheet, with a button to the class or person it is about (the capture's word match on its title, the laptop's
/// eventWs): "Chemistry" opens Chemistry HL's page, "Meeting with Mr Lopez" Mr Lopez's.
private struct EventShow: View {
    @Environment(NexusStore.self) private var store
    let event: EKEvent
    let onDone: () -> Void

    var body: some View {
        let w: Workstream? = CaptureParse.eventWorkstream(event.title ?? "", in: store.snapshot)
        EventDetailSheet(event: event, onDone: onDone, subject: w.map { EventDetailSheet.Subject(id: $0.id, name: $0.name) })
            .ignoresSafeArea()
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

    func makeUIViewController(context: Context) -> UINavigationController {
        let vc = EKEventViewController()
        vc.event = event
        vc.allowsEditing = true
        vc.allowsCalendarPreview = true
        vc.delegate = context.coordinator
        let done = onDone
        let doneItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { _ in done() })
        if let subject {
            let link = URL(string: NexusLinkTarget.subjectLink(subject.id))
            let open = UIBarButtonItem(title: subject.name, image: UIImage(systemName: "arrow.up.right.circle"), primaryAction: UIAction { _ in
                done()
                WindowRouter.shared.link = link
            }, menu: nil)
            open.accessibilityIdentifier = "event-subject"
            open.accessibilityLabel = "Open \(subject.name)"
            vc.navigationItem.leftBarButtonItems = [doneItem, open]
        } else {
            vc.navigationItem.leftBarButtonItem = doneItem
        }
        return UINavigationController(rootViewController: vc)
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
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let vc = EKEventEditViewController()
        vc.eventStore = store
        let e = EKEvent(eventStore: store)
        e.startDate = start
        e.endDate = start.addingTimeInterval(3600)
        if let c = calendar ?? store.defaultCalendarForNewEvents { e.calendar = c }
        vc.event = e
        vc.editViewDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { onDone() }
    }
}
