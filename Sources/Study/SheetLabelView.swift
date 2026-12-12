import SwiftUI
import NexusCore

/// Say what a sheet is (SheetLabels): its name, what kind of sheet, a line on it, its units and who it's from, each saved as it's
/// changed (with Undo on the bar), as the laptop's tag button on a sheet does (nexus SheetLabel.tsx). Opened from a sheet's row in
/// Practice sheets and a unit's sheets, and from a paper in the question bank.
struct SheetLabelView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workstreamId: String
    /// Where its label is kept: its paper's path.
    let paper: String
    /// Its name as the lists show it now.
    let shown: String

    @State private var title = ""
    @State private var what = ""
    @State private var someone = ""
    @State private var started = false

    private var lib: StudyLibrary { StudyLibrary.shared }
    private var book: SheetLabels.Book { lib.study(workstreamId)?.labels ?? SheetLabels.Book() }
    private var label: SheetLabels.Label { book.labels[paper] ?? SheetLabels.Label() }
    private var canWrite: Bool { lib.canWrite(store) }

    var body: some View {
        let l = label, b = book
        NavigationStack {
            Form {
                Section {
                    TextField(shown, text: $title)
                        .onSubmit { saveWords() }
                        .accessibilityIdentifier("label-title")
                } header: { Text("Name") } footer: { Text("Leave it empty and its file name says.") }
                Section("What it is") {
                    Picker("What it is", selection: Binding(get: { l.kind ?? "" }, set: { save("sheetKind", $0.isEmpty ? .null : .string($0)) })) {
                        Text("As its name says").tag("")
                        ForEach(b.kinds, id: \.self) { Text(SheetLabels.word($0)).tag($0) }
                    }
                    .accessibilityIdentifier("label-kind")
                }
                Section("About it") {
                    TextField("A line on it: “Sumit Sir's end-of-unit test”", text: $what, axis: .vertical)
                        .lineLimit(1...3)
                        .onSubmit { saveWords() }
                        .accessibilityIdentifier("label-what")
                }
                Section {
                    ForEach(l.units, id: \.self) { u in
                        HStack {
                            Text(u).font(.nx(.body, .semibold)).foregroundStyle(Theme.accent)
                            Text(b.units.first { $0.code == u }?.title ?? "").foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Button { setUnit(u, on: false) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Take \(u) off")
                        }
                        .accessibilityIdentifier("label-unit-" + u)
                    }
                    if b.units.isEmpty {
                        Text("This subject has no units list yet.").foregroundStyle(.secondary)
                    } else {
                        Menu {
                            ForEach(b.units.filter { !l.units.contains($0.code) }, id: \.self) { u in
                                Button("\(u.code) \(u.title)") { setUnit(u.code, on: true) }
                            }
                        } label: {
                            Label(l.units.isEmpty ? "Pick its unit" : "Add a unit", systemImage: "plus.circle")
                        }
                        .accessibilityIdentifier("label-unit-add")
                    }
                } header: { Text("Units") } footer: { if l.units.isEmpty { Text("Without one, its unit folder and name say.") } }
                Section("From") {
                    ForEach(SheetLabels.fromChoices(b, l), id: \.self) { t in
                        let on = l.from.contains(t)
                        Button { setFrom(t, on: !on) } label: {
                            HStack {
                                Text(t).foregroundStyle(.primary)
                                Spacer()
                                if on { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .accessibilityIdentifier("label-from-" + t)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    HStack {
                        TextField("Someone else…", text: $someone)
                            .onSubmit { addSomeone() }
                            .accessibilityIdentifier("label-from-new")
                        Button("Add") { addSomeone() }.disabled(someone.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if l.isSet {
                    Section {
                        Button("Back to what its name says", role: .destructive) {
                            title = ""; what = ""
                            save([("title", .null), ("sheetKind", .null), ("what", .null), ("units", .null)])
                        }
                        .accessibilityIdentifier("label-clear")
                    }
                }
            }
            .disabled(!canWrite)
            .navigationTitle("What it is")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { saveWords(); dismiss() }.accessibilityIdentifier("label-done")
                }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            title = label.title ?? ""
            what = label.what ?? ""
        }
    }

    private func save(_ k: String, _ v: JSONValue) { save([(k, v)]) }
    private func save(_ s: [(String, JSONValue)]) { lib.setLabel(store, workstreamId, paper: paper, s) }

    /// The name and the line, when they changed (empty takes them back).
    private func saveWords() {
        var s: [(String, JSONValue)] = []
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines), w = what.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != (label.title ?? "") { s.append(("title", t.isEmpty ? .null : .string(String(t.prefix(160))))) }
        if w != (label.what ?? "") { s.append(("what", w.isEmpty ? .null : .string(String(w.prefix(160))))) }
        if !s.isEmpty { save(s) }
    }

    private func setUnit(_ code: String, on: Bool) {
        var units: [String] = label.units.filter { $0 != code }
        if on { units.append(code) }
        save("units", SheetLabels.strings(units))
    }

    private func setFrom(_ tag: String, on: Bool) {
        var from: [String] = label.from.filter { $0 != tag }
        if on { from.append(tag) }
        save("source", SheetLabels.strings(from))
    }

    private func addSomeone() {
        let t = someone.trimmingCharacters(in: .whitespaces)
        someone = ""
        guard !t.isEmpty, !label.from.contains(t) else { return }
        setFrom(t, on: true)
    }
}
