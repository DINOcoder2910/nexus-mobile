import NexusCore
import SwiftUI

/// A person's yearly dates on their page (nexus desktop/src/brain/PersonDates.tsx): a small list under Remember, each saying what and
/// when and how it is told; a press opens it to change or remove, with Undo. They stand in the Calendar as all-day rows, and the next
/// one near stands among the page's facts.
struct PersonDates: View {
    @Environment(NexusStore.self) private var store
    let name: String
    let workstream: Workstream?
    let story: PersonStory
    @State private var open: Which?

    enum Which: Identifiable {
        case add, edit(PeopleDates.Coming)
        var id: String { if case .edit(let d) = self { return d.id }; return "" }
    }

    private var locked: Bool { store.snapshot.readOnlyReason != nil || !store.snapshot.isDataFolder }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !story.dates.isEmpty {
                Text("Dates").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
            }
            ForEach(story.dates) { d in row(d) }
            if !locked {
                Button { open = .add } label: {
                    Label("Add a date", systemImage: "plus").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("A birthday or another day that comes every year: in the Calendar, with a reminder ahead")
                .accessibilityIdentifier("person-date-add")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("person-dates")
        .sheet(item: $open) { w in
            PersonDateSheet(which: w, name: name, first: !story.dates.contains { $0.what.lowercased() == "birthday" }) { args, said in
                Task { await send(args, said) }
            }
        }
    }

    private func row(_ d: PeopleDates.Coming) -> some View {
        Button { open = .edit(d) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.what).font(.nx(.callout)).foregroundStyle(Kit.ink)
                    Text(PeopleDates.line(d)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !locked { Image(systemName: "pencil").font(.system(size: 13)).foregroundStyle(Kit.faint).accessibilityHidden(true) }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .accessibilityIdentifier("person-date")
    }

    /// The laptop's `personDate`: it picks the file (their People page, else their Brain page, made when there is neither) and answers
    /// the call that puts it back.
    @MainActor private func send(_ args: [(String, JSONValue)], _ said: String) async {
        var all: [(String, JSONValue)] = [("name", .string(name))]
        if let w = workstream { all.append(("ws", .string(w.id))) }
        guard let undo = await Self.write(all + args, store: store, story: story) else { return }
        store.toast = .init(message: said, action: NexusStore.ToastAction(label: "Undo", testId: "toast-undo-date", run: { [store, story] in
            Task { @MainActor in
                if await Self.write(undo, store: store, story: story) != nil { store.toast = .init(message: "Undone") }
            }
        }))
    }

    /// One `personDate`; its undo, or nil with what went wrong on the bar.
    @MainActor private static func write(_ args: [(String, JSONValue)], store: NexusStore, story: PersonStory) async -> [(String, JSONValue)]? {
        let root = store.folder
        do {
            let r = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("personDate", args, folder: root) }.value
            store.reload()
            store.didWrite(touched: (r["changed"]?.array ?? []).compactMap(\.string))
            story.asks += 1
            return r["undo"]?.object ?? []
        } catch {
            store.toast = .init(message: error.localizedDescription)
            return nil
        }
    }

    /// What to read for everyone's dates, taken on the main thread and read off it.
    struct Files: Sendable {
        private let root: URL
        private let pages: [(id: String, name: String, aliases: [String], parked: Bool, folder: String)]

        init(_ store: NexusStore) {
            root = store.folder
            let s = store.snapshot
            var kinds: [String: String] = [:]
            for g in s.groups { kinds[g.id] = g.kind }
            pages = s.workstreams.values.filter { (kinds[$0.group] ?? $0.kind) == "person" }.sorted { $0.folder < $1.folder }
                .map { ($0.id, $0.name, $0.aliases, $0.parked, $0.folder) }
        }

        func people() -> [PeopleDates.Person] { let r = read(); return PeopleDates.gather(people: r.people, brain: r.brain) }
        /// everyone by all the names they go by (AskNext)
        func book() -> AskNext.Book { let r = read(); return AskNext.Book(people: r.people, brain: r.brain) }
        /// both, the files read once
        func both() -> ([PeopleDates.Person], AskNext.Book) {
            let r = read()
            return (PeopleDates.gather(people: r.people, brain: r.brain), AskNext.Book(people: r.people, brain: r.brain))
        }

        private func read() -> (people: [PeopleDates.Page], brain: [(name: String, text: String)]) {
            func text(_ rel: String) -> String? { try? FolderAccess.read(root.appendingPathComponent(rel)) }
            let people = pages.map { PeopleDates.Page(id: $0.id, name: $0.name, aliases: $0.aliases, parked: $0.parked, yaml: text($0.folder + "/workstream.yaml") ?? "") }
            let files = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(Brain.topicsDir).path)) ?? []
            var brain: [(name: String, text: String)] = []
            for f in files where f.hasSuffix(".md") && !f.hasPrefix(".") && !f.contains("(conflict") {
                if let t = text(Brain.topicsDir + "/" + f) { brain.append((String(f.dropLast(3)), t)) }
            }
            return (people, brain)
        }
    }
}

/// One date: what it is, its day (the year only when he knows it), and the reminder ahead.
private struct PersonDateSheet: View {
    let which: PersonDates.Which
    let name: String
    let first: Bool
    let send: ([(String, JSONValue)], String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var form: PeopleDates.Form

    init(which: PersonDates.Which, name: String, first: Bool, send: @escaping ([(String, JSONValue)], String) -> Void) {
        self.which = which
        self.name = name
        self.first = first
        self.send = send
        if case .edit(let d) = which { _form = State(initialValue: .init(d)) } else { _form = State(initialValue: .init(first: first)) }
    }

    private var had: PeopleDates.Coming? { if case .edit(let d) = which { return d }; return nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What is it?", text: $form.what).submitLabel(.done).accessibilityIdentifier("person-date-what")
                    FlowRow(spacing: 8) { ForEach(PeopleDates.kinds, id: \.self) { kind($0) } }
                }
                Section {
                    Picker("Month", selection: $form.month) {
                        if form.month == 0 { Text("Choose").tag(0) }
                        ForEach(1...12, id: \.self) { Text(PeopleDates.months[$0 - 1]).tag($0) }
                    }
                    .accessibilityIdentifier("person-date-month")
                    Picker("Day", selection: $form.day) {
                        if form.day == 0 { Text("Choose").tag(0) }
                        ForEach(1...PeopleDates.Form.length(form.month), id: \.self) { Text("\($0)").tag($0) }
                    }
                    .accessibilityIdentifier("person-date-day")
                    LabeledContent("Year") {
                        // (the iPad's number pad is a bubble, and the first press outside it only puts it away)
                        TextField("If you know it", text: $form.year).keyboardType(Device.isPhone ? .numberPad : .numbersAndPunctuation)
                            .multilineTextAlignment(.trailing).monospacedDigit().accessibilityIdentifier("person-date-year")
                    }
                } footer: {
                    if let p = form.problem { Text(p) }
                }
                Section {
                    Picker("Remind me", selection: $form.remind) {
                        ForEach(PeopleDates.leads(form.remind), id: \.self) { Text(PeopleDates.leadWord($0)).tag($0) }
                    }
                    .accessibilityIdentifier("person-date-remind")
                }
                if let had {
                    Section {
                        Button(role: .destructive) { done([PeopleDates.was(had), ("remove", .bool(true))], "Removed \(had.title)") } label: {
                            Label("Remove", systemImage: "trash")
                        }
                        .accessibilityIdentifier("person-date-remove")
                    }
                }
            }
            .pickerStyle(.menu)
            .onChange(of: form.month) { _, m in form.day = min(form.day, PeopleDates.Form.length(m)) }
            .onChange(of: form.year) { _, y in
                let digits = String(y.filter(\.isNumber).prefix(4))
                if digits != y { form.year = digits }
            }
            .navigationTitle(had == nil ? "Add a date" : name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("person-date-cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(had == nil ? "Add" : "Save", action: save).disabled(!form.ready).accessibilityIdentifier("person-date-save")
                }
            }
        }
        .accessibilityIdentifier("person-date-form")
    }

    private func kind(_ k: String) -> some View {
        let on: Bool = form.what == k
        return Button { form.what = k } label: {
            Text(k).font(.nx(.subheadline, .medium)).foregroundStyle(on ? Kit.onAccent : Kit.ink)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(on ? Theme.accent : Kit.hover, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("person-date-kind-" + (k.split(separator: " ").first ?? "").lowercased())
    }

    private func save() {
        let what = form.what.trimmingCharacters(in: .whitespaces)
        if let had { done([PeopleDates.was(had)] + form.args, "Changed \(had.title)"); return }
        done(form.args, what == "Birthday" ? "Added \(name)'s birthday" : "Added \(name): \(what)")
    }

    /// (the sheet goes first: Undo stands on the page's bar)
    private func done(_ args: [(String, JSONValue)], _ said: String) {
        dismiss()
        send(args, said)
    }
}
