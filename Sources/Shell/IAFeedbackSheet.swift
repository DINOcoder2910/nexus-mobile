import SwiftUI
import NexusCore

/// What Add feedback opens on: an IA (nil: he picks), or one he added, to change.
struct IASheetStart: Identifiable {
    let id = UUID()
    var workstream: String?
    var editing: IA.Feedback? = nil
}

/// Add feedback: what a teacher or tutor said anywhere but in the Doc, into the IA's ia.yaml.
struct IAFeedbackSheet: View {
    let start: IASheetStart
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var workstream = ""
    @State private var ia: IA?
    @State private var text = ""
    @State private var who = ""
    @State private var from = "in person"
    @State private var part = ""
    @FocusState private var focused: Bool

    static let ways: [(String, String)] = [("in person", "In person"), ("call", "Call"), ("WhatsApp", "WhatsApp"), ("email", "Email"), ("on paper", "On paper")]

    private var said: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                if start.workstream == nil {
                    Picker("IA", selection: $workstream) {
                        ForEach(IAFacts.all(store)) { w in Text(w.name).tag(w.id) }
                    }
                    .accessibilityIdentifier("ia-add-which")
                }
                Section("What they said") {
                    TextField("In their words", text: $text, axis: .vertical).lineLimit(3...8).focused($focused)
                        .accessibilityIdentifier("ia-add-text")
                }
                Section("Who") {
                    TextField("Name", text: $who).textInputAutocapitalization(.words).accessibilityIdentifier("ia-add-who")
                    let people = ia?.people ?? []
                    if !people.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(people, id: \.self) { p in
                                    Button { who = p } label: { Chip(text: p, color: who == p ? Theme.accent : Kit.muted, strong: who == p) }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("ia-add-person")
                                }
                            }
                        }
                    }
                }
                Section {
                    Picker("How", selection: $from) {
                        ForEach(ways, id: \.0) { w in Text(w.1).tag(w.0) }
                    }
                    .accessibilityIdentifier("ia-add-how")
                    Picker("Which part", selection: $part) {
                        Text(IA.whole).tag("")
                        ForEach(parts, id: \.self) { p in Text(p).tag(p) }
                    }
                    .accessibilityIdentifier("ia-add-part")
                }
            }
            .navigationTitle(start.editing == nil ? "Add feedback" : "Edit feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(start.editing == nil ? "Add" : "Save") { save() }
                        .disabled(said.isEmpty || store.workstream(workstream) == nil)
                        .accessibilityIdentifier("ia-add-save")
                }
            }
        }
        .onAppear {
            workstream = start.workstream ?? IAFacts.all(store).first?.id ?? ""
            if let f = start.editing {
                text = f.text; who = f.who; from = f.from; part = f.part
            } else { focused = true }
        }
        .task(id: workstream) {
            let w = store.workstream(workstream), folder = store.folder
            var now = w.flatMap { IA.load(folder, $0) }
            if let w { now?.latex = await IAFacts.latex(folder, w) }
            if Task.isCancelled { return }
            ia = now
            if start.editing == nil && !parts.contains(part) { part = "" }
        }
    }

    /// How it was said, with what the file has when that is none of these.
    private var ways: [(String, String)] {
        Self.ways.contains { $0.0 == from } ? Self.ways : Self.ways + [(from, from.isEmpty ? "Not said" : from)]
    }

    /// The draft's own parts, else what it is marked on; and the part it already has.
    private var parts: [String] {
        var out: [String] = (ia?.partNames ?? []).filter { !$0.isEmpty }
        if out.isEmpty, let k = ia?.kind { out = k.criteria.map(\.name) }
        var seen: Set<String> = []
        out = out.filter { seen.insert($0).inserted }
        if let p = start.editing?.part, !p.isEmpty, !out.contains(p) { out.append(p) }
        return out
    }

    private func save() {
        guard let w = store.workstream(workstream) else { return }
        let name = who.trimmingCharacters(in: .whitespaces)
        let ok: Bool
        if let f = start.editing {
            ok = store.editIA(w, "Feedback changed") { try IAEdit.change($0, feedback: f.id, [("text", said), ("who", name), ("from", from), ("part", part)]) }
        } else {
            let f = IA.Feedback(who: name, from: from, at: store.today, part: part, text: said)
            ok = store.editIA(w, "Feedback added to \(w.name)") { try IAEdit.add($0, f).text }
        }
        if ok { dismiss() }
    }
}
