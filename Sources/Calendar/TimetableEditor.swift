import SwiftUI
import NexusCore

/// Settings › Calendars › Timetable (the laptop's Timetable.tsx): the class periods of a week, typed once on any device. The data
/// folder's timetable.json holds them (every device shows the same one); Save goes through the laptop's own backend
/// (`calTimetableSet`: checked as the laptop checks it). The term's dates, days off and a two-week timetable's weeks are set on the
/// laptop and kept here as they are.
struct TimetableEditor: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// the periods being edited, each with an id of its own (so taking one away mid-list is safe)
    struct Row: Identifiable { let id = UUID(); var slot: Timetable.Slot }
    @State private var rows: [Row] = []
    @State private var kept = Timetable()
    @State private var problem: String?
    @State private var loaded = false
    static let dayLetters = ["M", "T", "W", "T", "F", "S", "S"]
    static let dayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    var body: some View {
        Form {
            Section {
                Text("Type each class period once: its days, times and room. They show on school days in Today, the Planner and the Calendar, read only, and count as busy time, on every device.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("timetable-lede")
            }
            ForEach($rows) { $row in
                Section {
                    TextField("Class", text: $row.slot.title).accessibilityIdentifier("timetable-title")
                    TextField("Room", text: Binding(get: { row.slot.place ?? "" }, set: { row.slot.place = $0.isEmpty ? nil : $0 }))
                    TimetableDays(days: $row.slot.days)
                    DatePicker("Starts", selection: time($row.slot.start), displayedComponents: .hourAndMinute)
                    DatePicker("Ends", selection: time($row.slot.end), displayedComponents: .hourAndMinute)
                    Button("Take this period away", role: .destructive) { let id = row.id; rows.removeAll { $0.id == id } }
                        .accessibilityIdentifier("timetable-remove")
                }
            }
            Section {
                Button { add() } label: { Label("Add a period", systemImage: "plus") }
                    .accessibilityIdentifier("timetable-add")
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.late).accessibilityIdentifier("timetable-problem")
                }
            } footer: {
                if kept.from != nil || kept.to != nil || !kept.off.isEmpty || kept.aWeek != nil {
                    Text("The term's dates, days off and Week A / Week B are set on the laptop; they stay as they are.")
                }
            }
        }
        .navigationTitle("Timetable")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(!store.snapshot.isDataFolder || store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("timetable-save")
            }
        }
        .task {
            guard !loaded else { return }
            loaded = true
            let t = Timetable.parse(DataFolder.text(store.folder, Timetable.file)) ?? Timetable()
            kept = t
            rows = t.slots.map { Row(slot: $0) }
        }
    }

    /// a new period starts where the last one ended, on its days (the laptop's Add a period)
    private func add() {
        let last = rows.last?.slot
        let start = last?.end ?? "08:00"
        let m: Int = DayOrder.minutes(start) ?? 480
        let e: Int = min(m + 60, 1439)
        let end = String(format: "%02d:%02d", e / 60, e % 60)
        rows.append(Row(slot: Timetable.Slot(days: last?.days ?? [1, 2, 3, 4, 5], start: start, end: end, title: "")))
    }

    private func time(_ hm: Binding<String>) -> Binding<Date> {
        Binding(get: {
            let m = DayOrder.minutes(hm.wrappedValue) ?? 480
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            hm.wrappedValue = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        })
    }

    private func save() {
        problem = nil
        var list: [JSONValue] = []
        for s in rows.map(\.slot) {
            var o: [(String, JSONValue)] = [("days", .array(s.days.map { .number(Double($0)) })), ("start", .string(s.start)),
                                            ("end", .string(s.end)), ("title", .string(s.title))]
            if let p = s.place { o.append(("place", .string(p))) }
            if let c = s.color { o.append(("color", .string(c))) }
            if let w = s.week { o.append(("week", .number(Double(w)))) }
            list.append(.object(o))
        }
        var args: [(String, JSONValue)] = [("slots", .array(list)), ("off", .array(kept.off.map { .string($0) }))]
        if let f = kept.from { args.append(("from", .string(f))) }
        if let t = kept.to { args.append(("to", .string(t))) }
        if let a = kept.aWeek { args.append(("aWeek", .string(a))) }
        do {
            try SharedBackend.shared.call("calTimetableSet", args, folder: store.folder)
            store.didWrite(touched: [Timetable.file])
            store.reload()
            store.toast = .init(message: rows.isEmpty ? "No timetable now" : "Timetable saved: every device shows it")
            dismiss()
        } catch {
            problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
        }
    }
}

/// A period's seven day circles (their own view: written inline, the editor's builder took too long to type-check).
private struct TimetableDays: View {
    @Binding var days: [Int]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { d in day(d) }
        }
    }

    private func day(_ d: Int) -> some View {
        let on: Bool = days.contains(d)
        let fill: Color = on ? Theme.accent.opacity(0.2) : Color(uiColor: .tertiarySystemFill)
        let ink: Color = on ? Theme.accent : Color.secondary
        let said: String = TimetableEditor.dayNames[d - 1] + (on ? ", on" : "")
        return Button(TimetableEditor.dayLetters[d - 1]) { toggle(d) }
            .font(.nx(.callout, .semibold))
            .frame(width: 34, height: 34)
            .background(fill, in: Circle())
            .foregroundStyle(ink)
            .buttonStyle(.borderless)
            .accessibilityLabel(said)
            .accessibilityIdentifier("timetable-day-\(d)")
    }

    private func toggle(_ d: Int) {
        if days.contains(d) { days.removeAll { $0 == d } } else { days = (days + [d]).sorted() }
    }
}
