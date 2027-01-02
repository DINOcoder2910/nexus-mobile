import SwiftUI
import NexusCore

/// The panel's quiet "Checklist" beside the add line: each of his lists (a press adds it), then Save these and Edit.
struct ChecklistMenu: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    let task: NexusTask
    @State private var ask: Ask?

    enum Ask: String, Identifiable {
        case save, edit
        var id: String { rawValue }
    }

    var body: some View {
        Menu {
            ForEach(store.checklists()) { l in
                Button { store.addChecklist(l.name, to: task) } label: {
                    Text(l.name)
                    Text(ChecklistWords.count(l.count))
                }
            }
            Divider()
            if !store.snapshot.children(of: task).isEmpty {
                Button { ask = .save } label: { Label("Save these as a checklist…", systemImage: "square.and.arrow.down") }
            }
            Button { ask = .edit } label: { Label("Edit checklists…", systemImage: "pencil") }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "checklist").font(.system(size: 13, weight: .medium))
                if !type.isAccessibilitySize { Text("Checklist").font(.nx(.subheadline)).lineLimit(1) }
            }
            .foregroundStyle(Kit.muted)
            .fixedSize()
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Checklist")
        .accessibilityIdentifier("panel-checklists")
        .sheet(item: $ask) { a in
            switch a {
            case .save: ChecklistSaveSheet(task: task)
            case .edit: ChecklistsSheet()
            }
        }
    }
}

enum ChecklistWords {
    static func count(_ n: Int) -> String { n == 1 ? "1 item" : "\(n) items" }
}

/// "Save these as a checklist…": a name, and what goes in it.
struct ChecklistSaveSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let task: NexusTask
    @State private var name = ""
    @State private var problem: String?

    var body: some View {
        let items = Checklists.items(from: task, in: store.snapshot)
        let clean = Checklists.cleanName(name)
        let there = store.checklist(clean)
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .font(.nx(.body)).frame(minHeight: 44).submitLabel(.done)
                        .onSubmit { save(items) }
                        .accessibilityIdentifier("checklist-save-name")
                    if let there {
                        Label("This replaces your “\(there.name)” (\(ChecklistWords.count(there.count)))", systemImage: "arrow.triangle.2.circlepath")
                            .font(.nx(.subheadline)).foregroundStyle(Theme.soon)
                            .accessibilityIdentifier("checklist-replaces")
                    }
                    if let problem { Text(problem).font(.nx(.subheadline)).foregroundStyle(Theme.late) }
                }
                Section {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, x in ChecklistItemLine(item: x) }
                } header: { Text(ChecklistWords.count(items.filter { $0.depth == 0 }.count)) }
            }
            .navigationTitle("Save as a checklist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(there == nil ? "Save" : "Replace") { save(items) }.disabled(clean == nil || items.isEmpty)
                        .accessibilityIdentifier("checklist-save")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { if name.isEmpty { name = task.text } }
    }

    private func save(_ items: [Checklist.Item]) {
        problem = store.saveChecklist(name, items, replace: true)
        if problem == nil { dismiss() }
    }
}

/// One item as it will be: indented under the one above, its length after it.
private struct ChecklistItemLine: View {
    let item: Checklist.Item
    var body: some View {
        HStack(spacing: 8) {
            Text(item.title).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
            if let e = item.est { Text(e).font(.nx(.caption)).foregroundStyle(Kit.faint) }
        }
        .padding(.leading, CGFloat(item.depth) * 18)
    }
}

/// "Edit checklists…": his lists, and each one's page.
struct ChecklistsSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Page] = []

    /// one list's page; no name: a new one
    struct Page: Hashable { var name: String? }

    var body: some View {
        let lists = store.checklists()
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(lists) { l in
                        NavigationLink(value: Page(name: l.name)) {
                            HStack(spacing: 8) {
                                Text(l.name).font(.nx(.body)).foregroundStyle(Kit.ink)
                                Spacer(minLength: 8)
                                Text("\(l.count)").font(.nx(.subheadline)).foregroundStyle(Kit.faint)
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("checklist-row")
                    }
                } footer: {
                    Text("Add one to any task from its Steps, or while capturing it.")
                }
            }
            .navigationTitle("Checklists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("checklists-done") }
                ToolbarItem(placement: .primaryAction) {
                    Button { path.append(Page(name: nil)) } label: { Label("New checklist", systemImage: "plus") }
                        .accessibilityIdentifier("checklist-new")
                }
            }
            .navigationDestination(for: Page.self) { p in ChecklistPage(was: p.name) { path = [] } }
        }
        .modifier(SheetUndoBar())
    }
}

/// One list: its name, its items as lines of plain text, Delete.
private struct ChecklistPage: View {
    @Environment(NexusStore.self) private var store
    let was: String?
    let close: () -> Void
    @State private var name = ""
    @State private var text = ""
    @State private var opened = ""
    @State private var loaded = false
    @State private var problem: String?
    @ScaledMetric(relativeTo: .body) private var boxHeight: CGFloat = 300

    private var changed: Bool { loaded && (name != (was ?? "") || text != opened) }

    var body: some View {
        let items = Checklists.typed(text)
        Form {
            Section {
                TextField("Name", text: $name)
                    .font(.nx(.body)).frame(minHeight: 44).submitLabel(.done)
                    .accessibilityIdentifier("checklist-name")
                if let problem {
                    Text(problem).font(.nx(.subheadline)).foregroundStyle(Theme.late).accessibilityIdentifier("checklist-problem")
                }
            }
            Section {
                TextEditor(text: $text)
                    .font(.nx(.body)).foregroundStyle(Kit.ink)
                    .scrollContentBackground(.hidden)
                    .frame(height: boxHeight)
                    .accessibilityLabel("Items, one a line")
                    .accessibilityIdentifier("checklist-items")
            } header: {
                Text(ChecklistWords.count(items.filter { $0.depth == 0 }.count))
            } footer: {
                Text("One item a line. Start a line with a space to put it under the one above. (30m) at the end is how long it takes.")
            }
            if let was {
                Section {
                    Button(role: .destructive) {
                        problem = store.deleteChecklist(was)
                        if problem == nil { close() }
                    } label: {
                        Label("Delete this checklist", systemImage: "trash").foregroundStyle(Theme.late)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("checklist-delete")
                }
            }
        }
        .navigationTitle(was ?? "New checklist")
        .navigationBarTitleDisplayMode(.inline)
        // what he typed doesn't go with a slip of the finger: Cancel instead of Back while something is unsaved
        .navigationBarBackButtonHidden(changed)
        .interactiveDismissDisabled(changed)
        .toolbar {
            if changed { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { close() } } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(items) }
                    .disabled(!changed || items.isEmpty || Checklists.cleanName(name) == nil)
                    .accessibilityIdentifier("checklist-save")
            }
        }
        .onAppear {
            guard !loaded else { return }
            name = was ?? ""
            text = store.checklist(was).map { Checklists.plain($0.items) } ?? ""
            opened = text
            loaded = true
        }
    }

    private func save(_ items: [Checklist.Item]) {
        problem = store.saveChecklist(name, items, was: was)
        if problem == nil { close() }
    }
}

// MARK: capture

/// Capture's "Checklist" among the other options: one list, or none.
struct CaptureChecklistMenu<Words: View>: View {
    @Environment(NexusStore.self) private var store
    @Binding var picked: String?
    @ViewBuilder let words: () -> Words

    var body: some View {
        Menu {
            Picker("Checklist", selection: $picked) {
                Text("None").tag(String?.none)
                ForEach(store.checklists()) { l in Text(l.name).tag(Optional(l.name)) }
            }
        } label: { words().contentShape(Rectangle().inset(by: -6)) }
        .accessibilityIdentifier("capture-checklist")
    }
}

/// The picked list as a chip on the card: what comes with the task, and × to leave it out.
struct CaptureChecklistChip: View {
    @Environment(NexusStore.self) private var store
    @Binding var picked: String?

    var body: some View {
        if let l = store.checklist(picked) {
            Button { picked = nil } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checklist").font(.system(size: 12))
                    Text("\(l.name) · \(ChecklistWords.count(l.count))").font(.nx(.subheadline)).lineLimit(1)
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Kit.faint)
                }
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 10).frame(minHeight: 30)
                .background(Theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                .contentShape(Rectangle().inset(by: -7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Leave out the checklist \(l.name)")
            .accessibilityIdentifier("capture-checklist-chip")
        }
    }
}

/// A list goes with a task only: another kind picked, or a photo, leaves it out.
struct ChecklistLeaves: ViewModifier {
    let kind: String?
    let photo: Bool
    @Binding var picked: String?
    func body(content: Content) -> some View {
        content
            .onChange(of: kind) { _, k in if k == "sort" || k == "idea" { picked = nil } }
            .onChange(of: photo) { _, on in if on { picked = nil } }
    }
}
