import EventKit
import NexusCore
import SwiftUI

/// Tasks and calendar events linked both ways (Dec 17 2026, the laptop's evlinks.rs and EventTasks.tsx): an event's sheet lists the
/// tasks for it and adds more, and a task's panel shows the event it is linked to or puts one on the calendar from the task. Neither
/// replaces the other. The link lives in the task (`event:`), written through the shared backend, so the laptop reads the same.
@MainActor
enum EventLinks {
    /// the event's own id as the backend keeps it: its iCalendar UID (`abc@google.com`; the laptop's Google id is `abc`, the backend
    /// takes either), else this device's id
    nonisolated static func id(_ e: EKEvent) -> String { e.calendarItemExternalIdentifier ?? e.eventIdentifier ?? "" }
    static func day(_ e: EKEvent) -> String { Days.iso(e.startDate ?? Date()) }
    static func start(_ e: EKEvent) -> String? {
        guard !e.isAllDay, let d = e.startDate else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func link(_ e: EKEvent) -> JSONValue {
        var o: [(String, JSONValue)] = [("id", .string(id(e))), ("title", .string(e.title ?? "")), ("day", .string(day(e)))]
        if let s = start(e) { o.append(("start", .string(s))) }
        return .object(o)
    }
}

/// The task panel's Event row: the event it is linked to (opens the Calendar on its day; × unlinks, with Undo, and the event stays),
/// or Add to calendar, which puts an event on his calendar from the task (its planned day and time, else its deadline as a whole
/// day, as long as its estimate) and links the two.
struct TaskEventRow: View {
    @Environment(NexusStore.self) private var store
    let task: NexusTask

    var body: some View {
        if let e = task.event {
            HStack(spacing: 8) {
                Button {
                    WindowRouter.shared.link = URL(string: "nexus://calendar/\(e.day)")
                    store.openTaskId = nil
                } label: {
                    Text("\(e.title) · \(DayWords.day(e.day))\(e.start.map { ", \($0)" } ?? "")").lineLimit(1)
                }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .accessibilityLabel("\(e.title), \(DayWords.day(e.day))")
                .accessibilityIdentifier("panel-event")
                Button { relink(nil, said: "No longer linked to “\(e.title)”", back: e) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Unlink the event")
                    .accessibilityIdentifier("panel-event-unlink")
            }
            .accessibilityElement(children: .contain)
        } else {
            Button { Task { await addToCalendar() } } label: { Label("Add to calendar", systemImage: "calendar.badge.plus") }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .accessibilityIdentifier("panel-event-add")
        }
    }

    private func value(_ e: TaskEventLink) -> JSONValue {
        var o: [(String, JSONValue)] = [("title", .string(e.title)), ("day", .string(e.day))]
        if let i = e.id { o.append(("id", .string(i))) }
        if let s = e.start { o.append(("start", .string(s))) }
        return .object(o)
    }

    private func relink(_ link: JSONValue?, said: String, back: TaskEventLink?) {
        do {
            _ = try SharedBackend.shared.call("taskEventLink", [("id", .string(task.id)), ("event", link ?? .null)], folder: store.folder)
            store.reload() // the panel reads the task from the snapshot: without this it keeps showing the old link
            store.didWrite(listChanged: true, touched: [task.file])
            var toast = NexusStore.Toast(message: said)
            if let back {
                let id = task.id, file = task.file, folder = store.folder, v = value(back)
                toast.action = .init(label: "Undo", testId: "toast-undo-event") {
                    _ = try? SharedBackend.shared.call("taskEventLink", [("id", .string(id)), ("event", v)], folder: folder)
                    store.reload()
                    store.didWrite(listChanged: true, touched: [file])
                }
            }
            store.toast = toast
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    private func minutes(_ est: String?) -> Int {
        guard let est else { return 0 }
        var n = 0, total = 0
        for ch in est { if let d = ch.wholeNumberValue { n = n * 10 + d } else if ch == "h" { total += n * 60; n = 0 } else if ch == "m" { total += n; n = 0 } }
        return total
    }

    private func addToCalendar() async {
        let cal = AppServices.calendar
        if cal.notAsked { await cal.requestAccess() }
        guard cal.canRead, let target = cal.newEventCalendar else {
            store.toast = .init(message: "Let Nexus use your calendars (iOS Settings › Nexus › Calendars) to add events.")
            return
        }
        let today = store.today
        let planned: PlanEntry? = task.plan.filter { $0.day >= today }.sorted { $0.raw < $1.raw }.first
        let due: String? = task.due.flatMap { $0 >= today ? $0 : nil }
        let day: String = planned?.day ?? due ?? today
        let time: String? = planned?.time
        let e = EKEvent(eventStore: cal.ek)
        e.title = task.title
        e.calendar = target
        let startText = "\(day) \(time ?? "16:00")"
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        guard let start = f.date(from: startText) else { return }
        let allDay = planned == nil && due != nil
        e.isAllDay = allDay
        e.startDate = start
        let m = minutes(task.est)
        let len = m == 0 ? 60 : max(15, m)
        e.endDate = allDay ? start : start.addingTimeInterval(Double(len) * 60)
        do {
            try cal.ek.save(e, span: .thisEvent, commit: true)
            cal.reloadCalendars()
            relink(EventLinks.link(e), said: "“\(task.title)” is on your calendar \(DayWords.day(day)), linked to the task", back: nil)
        } catch {
            store.toast = .init(message: "Could not add it: \(error.localizedDescription)")
        }
    }
}

/// An event's tasks: the ones linked to it (a tap opens one) and a line to add another, read like the + sheet's line ("past paper 1
/// by fri 1h"), in the event's class when it has one and due on its day (the backend's eventTaskAdd).
struct EventTasksView: View {
    struct Row: Identifiable { let id: String; let title: String; let done: Bool; let due: String? }
    let store: NexusStore
    let event: EKEvent
    let subject: String?
    let onOpen: (String) -> Void
    let onClose: () -> Void
    @State private var rows: [Row] = []
    @State private var line = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(rows) { r in
                        Button { onOpen(r.id) } label: {
                            HStack {
                                Image(systemName: r.done ? "checkmark.circle" : "circle")
                                Text(r.title).strikethrough(r.done)
                                Spacer()
                                if let d = r.due { Text(DayWords.day(d)).foregroundStyle(Kit.muted) }
                            }
                        }
                        .accessibilityIdentifier("ev-linked-task")
                    }
                    TextField("Add a task for it: past paper 1 by fri 1h", text: $line)
                        .onSubmit { add() }
                        .submitLabel(.done)
                        .accessibilityIdentifier("ev-linked-add")
                } footer: {
                    Text("The event stays on your calendar and each task stays a task, linked to it.")
                }
            }
            .navigationTitle(event.title ?? "Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: onClose) } }
        }
        .task { load() }
    }

    private func load() {
        let args: [(String, JSONValue)] = [("evId", .string(EventLinks.id(event))), ("title", .string(event.title ?? "")), ("day", .string(EventLinks.day(event)))]
        guard let r = try? SharedBackend.shared.call("eventLinked", args, folder: store.folder) else { return }
        rows = (r["tasks"]?.array ?? []).compactMap { t in
            guard let id = t["id"]?.string else { return nil }
            return Row(id: id, title: t["title"]?.string ?? "", done: t["done"]?.bool == true || t["done"]?.string != nil, due: t["due"]?.string)
        }
    }

    private func add() {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        var args: [(String, JSONValue)] = [("title", .string(text)), ("event", EventLinks.link(event))]
        if let subject { args.append(("ws", .string(subject))) }
        do {
            let r = try SharedBackend.shared.call("eventTaskAdd", args, folder: store.folder)
            line = ""
            store.didWrite(listChanged: true)
            Added.task(store, id: r["id"]?.string, title: r["title"]?.string ?? text, place: r["label"]?.string ?? "Inbox", after: { load() })
            load()
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }
}
