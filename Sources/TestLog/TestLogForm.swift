import SwiftUI
import NexusCore

/// Start a test, or change one: its title, what he wants to find out, what he writes down each time (three shapes in plain words
/// fill it in) and what he changes between tries. A renamed option is renamed on its tries too.
struct TestLogForm: View {
    let model: TestLogModel
    let project: String
    /// change the open test (false: start a new one)
    let editing: Bool
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var ask = ""
    @State private var shape = TestLog.Shape.worked
    @State private var fields: [TestLog.FieldDraft] = []
    @State private var problem: String?
    @State private var saving = false
    @State private var ready = false

    var body: some View {
        NavigationStack {
            Form {
                Section(editing ? "The test" : "What are you testing?") {
                    TextField("Its name, like Lift one sheet", text: $title).accessibilityIdentifier("testlog-title")
                    TextField("What do you want to find out? (optional)", text: $ask, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityIdentifier("testlog-ask")
                }
                if !editing { shapes }
                ForEach($fields) { $f in if f.isResult { editor($f) } }
                Section {
                    Button { fields.append(.init(isResult: true, isNumber: true)) } label: { Label("Something else to write down", systemImage: "plus") }
                        .accessibilityIdentifier("testlog-add-result")
                }
                ForEach($fields) { $f in if !f.isResult { editor($f) } }
                Section {
                    Button { fields.append(.init(isResult: false)) } label: {
                        Label(fields.contains { !$0.isResult } ? "Something else you change" : "Something you change", systemImage: "plus")
                    }
                    .accessibilityIdentifier("testlog-add-setting")
                } header: {
                    if !fields.contains(where: { !$0.isResult }) { Text("What do you change between tries? (optional)") }
                }
                if let problem { Text(problem).foregroundStyle(Theme.late).accessibilityIdentifier("testlog-problem") }
                if editing {
                    Section {
                        Button(role: .destructive) { remove() } label: { Label("Take this test off the page", systemImage: "trash") }
                            .disabled(saving)
                            .accessibilityIdentifier("testlog-remove")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing ? "Edit the test" : "New test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("testlog-cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing ? "Save" : "Start") { save() }.disabled(saving).accessibilityIdentifier("testlog-save")
                }
            }
        }
        .onAppear {
            guard !ready else { return }
            ready = true
            fill()
        }
    }

    private func fill() {
        guard editing, let d = model.detail else { fields = [shape.field]; return }
        title = d.title
        ask = d.ask
        fields = (d.results + d.settings).map { TestLog.FieldDraft($0) }
    }

    private var shapes: some View {
        Section("What do you write down each time?") {
            ForEach(TestLog.Shape.allCases, id: \.self) { s in
                Button { pick(s) } label: {
                    HStack {
                        Text(s.rawValue).foregroundStyle(Kit.ink)
                        Spacer()
                        if s == shape { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                    }
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(s == shape ? .isSelected : [])
                .accessibilityIdentifier("testlog-shape-\(s)")
            }
        }
    }

    /// The shape fills in the first result; what else he has added stays.
    private func pick(_ s: TestLog.Shape) {
        guard s != shape else { return }
        shape = s
        if let i = fields.firstIndex(where: \.isResult) { fields[i] = s.field } else { fields.insert(s.field, at: 0) }
    }

    private func editor(_ f: Binding<TestLog.FieldDraft>) -> some View {
        let id = f.wrappedValue.id, isResult = f.wrappedValue.isResult
        // the last result stays: a test has at least one
        let off = !isResult || fields.filter(\.isResult).count > 1
        let first = fields.first(where: \.isResult)?.id == id
        return TestLogFieldEditor(field: f, kinds: f.wrappedValue.field == nil && (editing || !isResult || !first),
                                  remove: off ? { fields.removeAll { $0.id == id } } : nil)
    }

    private func save() {
        guard !saving else { return }
        if let m = TestLog.missing(title: title, fields: fields) { problem = m; return }
        problem = nil
        saving = true
        Task { @MainActor in
            var done: [JSONValue] = []
            do {
                if editing, let d = model.detail {
                    for c in TestLog.setCalls(d, title: title, ask: ask, fields: fields) { done.append(try await model.send("trialSet", c, store: store)) }
                } else {
                    let r = try await model.run("trialStart", TestLog.startArgs(project: project, title: title, ask: ask, fields: fields), store: store)
                    done = [r]
                    model.picked = r["test"]?.string
                }
                await model.load(store)
                dismiss()
                model.offerUndo(done, words: done.count > 1 ? "Changed the test \u{201C}\(title)\u{201D}" : nil, store: store)
            } catch {
                problem = TestLogModel.words(error)
                if !done.isEmpty {
                    // some of it is on the test now: the form starts again from what is there, so nothing is added twice
                    await model.load(store)
                    fill()
                    problem = "\(TestLogModel.words(error)) What you changed before that is saved."
                }
                saving = false
            }
        }
    }

    private func remove() {
        guard !saving else { return }
        saving = true
        Task { @MainActor in
            do {
                let r = try await model.send("trialRemove", [], store: store)
                model.picked = nil
                await model.load(store)
                dismiss()
                model.offerUndo([r], store: store)
            } catch {
                problem = TestLogModel.words(error)
                saving = false
            }
        }
    }
}

/// One field of the form: its name, choices or a number, its options (a result's: the ones that count as worked) or its unit.
private struct TestLogFieldEditor: View {
    @Binding var field: TestLog.FieldDraft
    /// choices or a number can still be picked
    let kinds: Bool
    let remove: (() -> Void)?

    var body: some View {
        Section {
            TextField(field.isResult ? "Its name, like Grip strength" : "Its name, like Pad or Voltage", text: $field.name)
                .accessibilityIdentifier(field.isResult ? "testlog-result-name" : "testlog-setting-name")
            if kinds {
                Picker("Choices or a number", selection: $field.isNumber) {
                    Text("Choices").tag(false)
                    Text("A number").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if field.isNumber {
                TextField("Unit, like V or mm (optional)", text: $field.unit)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .accessibilityIdentifier("testlog-unit")
            } else {
                ForEach($field.options) { $o in option($o) }
                Button { field.options.append(.init()) } label: { Label("Another choice", systemImage: "plus") }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("testlog-add-option")
            }
            if let remove {
                Button(role: .destructive, action: remove) { Label("Take this off", systemImage: "minus.circle") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.late)
            }
        } header: {
            Text(field.isResult ? "You write down" : "You change")
        } footer: {
            if field.isResult && !field.isNumber { Text("Tick the ones that count as worked. With none ticked, the chart counts each one.") }
        }
    }

    private func option(_ o: Binding<TestLog.OptionDraft>) -> some View {
        let id = o.wrappedValue.id, good = o.wrappedValue.good
        return HStack(spacing: 10) {
            if field.isResult {
                Button { o.wrappedValue.good.toggle() } label: {
                    Image(systemName: good ? "checkmark.circle.fill" : "circle").imageScale(.large)
                        .foregroundStyle(good ? Theme.accent : Kit.faint)
                        .frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Counts as worked")
                .accessibilityAddTraits(good ? .isSelected : [])
            }
            TextField("Choice", text: o.name).accessibilityIdentifier("testlog-option")
            if field.options.count > 2 {
                Button { field.options.removeAll { $0.id == id } } label: { Image(systemName: "xmark").imageScale(.small).foregroundStyle(Kit.muted).frame(width: 32, height: 32) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Take this choice off")
            }
        }
    }
}
