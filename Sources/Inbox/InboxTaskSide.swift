import SwiftUI
import NexusCore
import EventKit

/// What every side of the Inbox can do, and where it stands in the queue.
struct InboxSideBase {
    /// "1 of 7", or "Set for later"
    let at: String
    /// its keys answer: nothing else is open over the page
    let keys: Bool
    let close: () -> Void
    let skip: () -> Void
}

/// "1 of 7", at a side's top
struct InboxAt: View {
    let words: String
    var body: some View {
        Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1)
            .accessibilityIdentifier("inbox-at")
    }
}

/// A side's foot: its main button, Skip, and what is pressed less at the right.
struct InboxFoot<Main: View, More: View>: View {
    let skip: () -> Void
    @ViewBuilder let main: Main
    @ViewBuilder let more: More
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: 8) {
            main
            Button(action: skip) { Text("Skip").inboxTap(space) }
                .softButton()
                .accessibilityIdentifier("inbox-one-skip")
            Spacer(minLength: 0)
            more
        }
        .lineLimit(1)
        .ownFoot() // (beside the list too: the iPad's feedback button covered the bin)
    }
}

/// A key that presses something while no text box has the focus (iOS gives a box its letters first).
struct InboxKey: View {
    let key: KeyEquivalent
    let run: () -> Void
    init(_ key: KeyEquivalent, _ run: @escaping () -> Void) { self.key = key; self.run = run }

    var body: some View {
        Button("", action: run).keyboardShortcut(key, modifiers: []).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
    }
}

/// A day or a length to choose: lit while it is the chosen one, and pressed again it is off.
private struct InboxChoice: View {
    let words: String
    let on: Bool
    let id: String
    let press: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        Button(action: press) { Text(words).foregroundStyle(on ? Theme.accent : Kit.ink).inboxTap(space) }
            .softButton()
            .tint(on ? Theme.accent : nil)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier(id)
    }
}

/// The Inbox's side for a task (the laptop's TaskSide.tsx): where it goes (up to three places, or any other by name), a day and a length
/// if he wants them, and one button that does all of it together with one Undo.
struct InboxTaskSide: View {
    let t: InboxTask
    let base: InboxSideBase
    /// what the rest of the queue points at
    let others: [String]
    /// changes when Pick a place was pressed: Somewhere else opens
    let find: Int
    let done: () -> Void
    let apply: (InboxQueue.Draft) -> Void
    let delete: () -> Void
    let later: (String) -> Void
    /// stop the sender whose emails made it
    let stop: (() -> Void)?
    /// it became an event
    let made: (EKEvent) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(\.space) private var space
    @State private var d = InboxQueue.Draft()
    @State private var began: InboxQueue.Draft?
    @State private var finding = false
    @State private var words = ""
    @FocusState private var typing: Bool
    @State private var pickingDay = false
    @State private var event = false
    @State private var saved: EKEvent?

    private var today: String { store.today }
    private var does: InboxQueue.Does? { InboxQueue.does(t.row, d, today: today) }
    private var live: Bool { store.canEdit(t.task) }
    private var keys: Bool { base.keys && !finding && !pickingDay && !event && live }

    // (in pieces: as one expression the compiler needed minutes, or never ended; docs/ci-lessons.md, Dec 28)
    var body: some View {
        let subjects: [Workstream] = InboxFiling.subjects(store.snapshot)
        let open: [(id: String, n: Int)] = subjects.map { (id: $0.id, n: store.planning.openCount($0.id)) }
        let three: [String] = InboxQueue.places(guess: t.guess?.id, others: others, open: open)
        detail(three, subjects)
            .background { if keys { shortcuts(three) } }
            // (back from a page over it, what he chose stays)
            .onAppear { if began == nil { start() } }
            // (the second guesses are read a moment after the tasks: taken while he has chosen nothing)
            .onChange(of: t.guess?.id) { _, _ in if d == began { start() } }
            .onChange(of: find, initial: true) { _, n in if n > 0 { self.open() } }
            // (the form first goes: the task, and with it this side, go after it)
            .sheet(isPresented: $event, onDismiss: eventGone) { eventForm }
    }

    private func detail(_ three: [String], _ subjects: [Workstream]) -> some View {
        Detail(InboxQueue.split(t.task.text).main, id: t.id, onClose: base.close) {
            came
            DetailPart("Where it goes") { places(three, subjects) }
            DetailPart("When, if you want it on a day") { days }
            DetailPart("How long") { lengths }
            steps
        } head: {
            InboxAt(words: base.at)
            Spacer(minLength: 8)
            openButton
            doneButton
        } foot: {
            InboxFoot(skip: base.skip) { fileButton } more: {
                notTask
                deleteButton
            }
        }
    }

    private var openButton: some View {
        Button { store.open(t.task) } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hoverEffect()
        .accessibilityLabel("Open the task")
        .accessibilityIdentifier("inbox-one-open")
    }

    private var doneButton: some View {
        Button(action: done) {
            Label("Done", systemImage: "checkmark").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .padding(.horizontal, 6).frame(minHeight: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hoverEffect()
        .disabled(!live)
        .accessibilityIdentifier("inbox-one-done")
    }

    private var fileButton: some View {
        let does = self.does
        return Button { if does != nil { apply(d) } } label: { Label(does?.button ?? "File it", systemImage: "checkmark").inboxTap(space) }
            .mainButton()
            .disabled(does == nil || !live)
            .accessibilityIdentifier("inbox-one-file")
    }

    private var deleteButton: some View {
        Button(role: .destructive, action: delete) {
            Image(systemName: "trash").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hoverEffect()
        .disabled(!live)
        .accessibilityLabel("Delete it")
        .accessibilityIdentifier("inbox-one-delete")
    }

    private var eventForm: some View {
        EventEditSheet(store: calendar.ek, start: eventStart, calendar: calendar.newEventCalendar, title: InboxQueue.split(t.task.text).main, onSaved: { saved = $0 }) {
            event = false
            calendar.reloadCalendars()
        }
        .ignoresSafeArea()
    }

    private func eventGone() {
        guard let e = saved else { return }
        saved = nil
        made(e)
    }

    private func start() {
        d = InboxQueue.draft(t.row, guess: t.guess?.id, today: today)
        began = d
    }

    @ViewBuilder private func shortcuts(_ three: [String]) -> some View {
        ZStack {
            InboxKey(.return) { if does != nil { apply(d) } }
            InboxKey("s", base.skip)
            InboxKey("/", open)
            ForEach(Array(three.enumerated()), id: \.element) { i, id in InboxKey(KeyEquivalent(Character("\(i + 1)"))) { choose(id) } }
        }
    }

    // MARK: where it came from

    private var came: some View {
        let age = t.row.age, from = InboxQueue.split(t.task.text).from
        return FlowRow(spacing: 8) {
            if let v = InboxFrom.via(t.task) { Chip(text: v, color: Theme.accent).accessibilityIdentifier("inbox-via") }
            if !from.isEmpty { Text("From \(from)") }
            if let who = t.task.waitingOn { Chip(text: "Waiting on \(who)", icon: "hourglass", color: Theme.soon) }
            if let due = t.task.due { Text(due < today ? "Past its deadline" : "Due \(InboxQueue.dayName(due, today: today))") }
            if let age { Text(age > 7 ? "Here for \(age) days" : "Added \(InboxQueue.since(age, today: today))") }
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-came")
    }

    // MARK: where it goes

    private func choose(_ id: String) { d.place = d.place == id ? nil : id }
    private func open() { finding = true; typing = true }
    private func shut() { finding = false; typing = false; words = "" }

    private func places(_ three: [String], _ subjects: [Workstream]) -> some View {
        let elsewhere = d.place.flatMap { three.contains($0) ? nil : store.workstream($0) }
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(three.enumerated()), id: \.element) { i, id in
                if let w = store.workstream(id) {
                    placeLine(w, key: "\(i + 1)", on: d.place == id, note: i == 0 && w.id == t.guess?.id ? why : nil) { choose(id) }
                        .accessibilityIdentifier("inbox-place-\(id)")
                }
            }
            if finding {
                findBox(subjects)
            } else if let w = elsewhere {
                placeLine(w, key: "/", on: true, note: nil, press: open).accessibilityIdentifier("inbox-find-open")
            } else {
                Button(action: open) {
                    HStack(spacing: 10) {
                        keyCap("/", on: false)
                        Image(systemName: "magnifyingglass").font(.nx(.footnote))
                        Text("Somewhere else")
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Kit.muted)
                    .placeFrame(space)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("inbox-find-open")
            }
        }
        .padding(.horizontal, -8)
        .disabled(!live)
    }

    private var why: String { t.like.map { "like “\(InboxQueue.short($0))”" } ?? "best guess" }

    private func placeLine(_ w: Workstream, key: String, on: Bool, note: String?, press: @escaping () -> Void) -> some View {
        Button(action: press) {
            HStack(spacing: 10) {
                keyCap(key, on: on)
                SubjectDot(color: store.color(workstream: w.id), size: 8)
                Text(w.name).fontWeight(on ? .medium : .regular).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 6)
                if let note { Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
            }
            .placeFrame(space)
            .background(on ? Kit.accentWash : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// the key that chooses it, where there may be a keyboard; on the iPhone a mark for the chosen one
    @ViewBuilder private func keyCap(_ key: String, on: Bool) -> some View {
        if Device.isPhone {
            Image(systemName: "checkmark").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).opacity(on ? 1 : 0).frame(width: 16)
        } else {
            Text(key).font(.nx(.caption, .medium)).foregroundStyle(on ? Kit.onAccent : Kit.muted).monospacedDigit()
                .frame(width: 22, height: 22)
                .background(on ? Theme.accent : Kit.selected, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    private func findBox(_ subjects: [Workstream]) -> some View {
        let hits = InboxQueue.find(words, in: subjects.map { (id: $0.id, name: $0.name) })
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 22)
                TextField("Find a subject or project", text: $words)
                    .textFieldStyle(.plain)
                    .focused($typing)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onAppear { typing = true }
                    .onSubmit { if let first = hits.first { take(first) } else { shut() } }
                    .accessibilityIdentifier("inbox-find")
                Button("Cancel", action: shut).font(.nx(.footnote)).buttonStyle(.plain).foregroundStyle(Kit.muted)
            }
            .placeFrame(space)
            .background(Kit.selected, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            ForEach(hits, id: \.self) { id in
                if let w = store.workstream(id) {
                    let group = store.snapshot.groups.first { $0.id == w.group }?.label
                    placeLine(w, key: "", on: false, note: group) { take(id) }
                        .accessibilityIdentifier("inbox-hit-\(id)")
                }
            }
            if hits.isEmpty { Text("No subject or project called that.").font(.nx(.footnote)).foregroundStyle(Kit.muted).placeFrame(space) }
        }
        .accessibilityElement(children: .contain)
    }

    private func take(_ id: String) { d.place = id; shut() }

    // MARK: when and how long

    private func on(_ day: String) -> Bool { !d.someday && d.day == day }
    private func setDay(_ day: String) { d.day = on(day) ? "" : day; d.someday = false }

    private var days: some View {
        let near = InboxQueue.near(today), other = !d.someday && !d.day.isEmpty && !near.contains(d.day)
        return FlowRow(spacing: 8) {
            InboxChoice(words: "Today", on: on(near[0]), id: "inbox-one-today") { setDay(near[0]) }
            InboxChoice(words: "Tomorrow", on: on(near[1]), id: "inbox-one-tomorrow") { setDay(near[1]) }
            InboxChoice(words: "\(Days.shortDay(near[2])) \(Int(near[2].suffix(2)) ?? 0)", on: on(near[2]), id: "inbox-one-soon") { setDay(near[2]) }
            InboxChoice(words: other ? Days.label(d.day) : "Pick a day", on: other, id: "inbox-one-day") { pickingDay = true }
                .popover(isPresented: $pickingDay) {
                    DatePicker("Day", selection: Binding(get: { Days.date(d.day.isEmpty ? today : d.day) ?? Date() }, set: { d.day = Days.iso($0); d.someday = false; pickingDay = false }),
                               in: (Days.date(today) ?? Date())..., displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden()
                        .frame(width: 320, height: 340).padding(12)
                        .presentationCompactAdaptation(.popover)
                }
            InboxChoice(words: "Someday", on: d.someday, id: "inbox-one-someday") {
                d.someday.toggle()
                d.day = t.row.nextPlan(today) ?? ""
            }
        }
        .disabled(!live)
    }

    private var lengths: some View {
        FlowRow(spacing: 8) {
            ForEach(InboxQueue.lengths(t.row.est), id: \.self) { m in
                InboxChoice(words: InboxQueue.length(m), on: d.est == m, id: "inbox-one-est-\(m)") { d.est = d.est == m ? 0 : m }
            }
        }
        .disabled(!live)
    }

    /// what is under it, to tick or open
    @ViewBuilder private var steps: some View {
        let list = store.snapshot.descendants(of: t.task).filter { !$0.done }
        if !list.isEmpty {
            DetailPart("Its steps") {
                ForEach(list) { s in TaskRow(task: s, showWorkstream: false, showCrumb: false, compact: true, swipes: .none) }
            }
        }
    }

    // MARK: not a task

    private var eventStart: Date {
        let day = Days.date(d.day.isEmpty ? today : d.day) ?? Date()
        return Calendar.current.date(bySettingHour: 16, minute: 0, second: 0, of: day) ?? day
    }

    private var notTask: some View {
        Menu {
            Button { event = true } label: { Label("Make it an event…", systemImage: "calendar.badge.plus") }.accessibilityIdentifier("inbox-event")
            if let stop, let who = t.row.sender {
                Button(action: stop) { Label("Stop tasks from \(who)", systemImage: "nosign") }.accessibilityIdentifier("inbox-stop")
            }
            InboxLaterItems(today: today, later: later)
        } label: {
            Text("Not a task").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .padding(.horizontal, 6).frame(minHeight: space.tap).contentShape(Rectangle())
        }
        .disabled(!live)
        .accessibilityIdentifier("inbox-one-not")
    }
}

/// Not now, as a menu's lines: the days it can come back on.
struct InboxLaterItems: View {
    let today: String
    let later: (String) -> Void

    var body: some View {
        Section("Not now: back on") {
            ForEach(InboxLater.days(today), id: \.label) { o in
                Button { later(o.day) } label: { Label("\(o.label) (\(Days.label(o.day)))", systemImage: "clock.arrow.circlepath") }
            }
        }
    }
}

private extension View {
    /// a line of Where it goes: right across, tall enough to press
    func placeFrame(_ space: LayoutSpace) -> some View {
        padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: max(space.tap, space.row - 8), alignment: .leading)
            .contentShape(Rectangle())
    }
}
