import SwiftUI
import NexusCore

/// New note on a class (the laptop's newDatedNote), from its Home and from its bar's ⋯: a title if he wants one, then the note open to
/// write in. One per class page.
@Observable
final class ClassNoteActions {
    struct Opened: Identifiable {
        let path: String
        let text: String
        var id: String { path }
    }
    var asking = false
    var title = ""
    var opened: Opened?

    func ask() {
        title = ""
        asking = true
    }

    /// today's date and the title as its name, in the class's folder; Undo takes the file away again
    func make(in w: Workstream, _ store: NexusStore) {
        let root = store.folder
        let new = ClassNotes.new(title, today: store.today) { FileManager.default.fileExists(atPath: root.appendingPathComponent("\(w.folder)/\($0).md").path) }
        let path = "\(w.folder)/\(new.file).md", text = "# \(new.heading)\n\n"
        if let note = store.writeText(path, text, message: "Made \(new.heading)") {
            store.problem = note.message
            return
        }
        store.toast?.change?.created = true
        opened = Opened(path: path, text: text)
    }

    func open(_ path: String, _ store: NexusStore) {
        opened = Opened(path: path, text: DataFolder.text(store.folder, path) ?? "")
    }
}

extension View {
    /// the title's prompt and the note's editor: once on the class's page
    func classNotePrompts(_ a: ClassNoteActions, in w: Workstream, store: NexusStore) -> some View { modifier(ClassNotePrompts(actions: a, workstream: w, store: store)) }
}

private struct ClassNotePrompts: ViewModifier {
    @Bindable var actions: ClassNoteActions
    let workstream: Workstream
    let store: NexusStore

    func body(content: Content) -> some View {
        content
            .alert("New note", isPresented: $actions.asking) {
                TextField("Title, if you want one", text: $actions.title)
                Button("Make it") { actions.make(in: workstream, store) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("A dated note in \(workstream.name), with today’s date in its name.")
            }
            .sheet(item: $actions.opened) { n in
                NotesEditor(title: ((n.path as NSString).lastPathComponent as NSString).deletingPathExtension, text: n.text) { new in
                    store.writeText(n.path, new, base: n.text, message: "Note saved")
                }
            }
    }
}

/// The class's notes: notes.md first, then the dated ones, newest first, then the rest. Nothing while it has none (New note is in ⋯).
struct ClassNotesPart: View {
    let workstream: Workstream
    let actions: ClassNoteActions
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @State private var notes: [ClassNotes.Note] = []
    @State private var all = false
    @ScaledMetric(relativeTo: .subheadline) private var placeWidth: CGFloat = 96
    private let few = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !notes.isEmpty {
                let editable = store.snapshot.readOnlyReason == nil
                let add = ProjectQuietButton(title: "New note", icon: "plus", id: "subject-new-note") { actions.ask() }
                PagePart("Notes", page: "class", id: "notes", count: "\(notes.count)", gap: 0) {
                    HStack(spacing: 8) {
                        ProjectHead(title: "Notes", said: "\(notes.count)")
                        if editable { add }
                    }
                    .frame(minHeight: 44)
                } content: {
                ForEach(all ? notes : Array(notes.prefix(few))) { n in row(n) }
                if notes.count > few && !all {
                    ProjectQuietButton(title: "All \(notes.count) notes", icon: "chevron.right", id: "subject-notes-all") { all = true }
                }
                if Device.isPhone && size == .compact && editable { add }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("subject-notes")
        .task(id: "\(workstream.id)|\(store.notebooksVersion)|\(store.snapshot.loadedAt.timeIntervalSince1970)") {
            let root = store.folder, folder = workstream.folder, name = workstream.name
            let got = await Task.detached(priority: .userInitiated) {
                ClassNotes.list(DataFolder.files(root, in: folder).map { $0.path }, folder: folder, name: name)
            }.value
            if !Task.isCancelled { notes = got }
        }
    }

    private func row(_ n: ClassNotes.Note) -> some View {
        Button { actions.open(n.path, store) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(n.day.map { ClassAhead.day($0, today: store.today) } ?? n.place)
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                    .frame(width: placeWidth, alignment: .leading)
                Text(n.title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: max(44, space.row - 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("subject-note")
    }
}
