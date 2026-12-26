import SwiftUI
import NexusCore

/// Tasks' Views (Dec 17 2026, the laptop's Views menu): the lens, subjects, tags and look saved under a name. They are the data
/// folder's `views/tasks.json` (NexusCore TaskViewsFile), so a view saved on the laptop is here and one saved here is on the laptop. In
/// the Table look its strip of views stands in this one's place: the same views.
struct TaskViewsMenu: View {
    @Environment(NexusStore.self) private var store
    /// the screen as it is now, under a name
    let current: (String) -> TaskView
    let apply: (TaskView) -> Void
    @State private var views: [TaskView] = []
    @State private var naming = false
    @State private var name = ""
    @State private var problem: String?

    var body: some View {
        Menu {
            if views.isEmpty { Text("Save the lens, subjects and tags you have on now. The laptop gets them too.") }
            ForEach(views) { v in
                Button(v.name) { apply(v) }.accessibilityIdentifier("tasks-view")
            }
            Divider()
            Button { name = ""; naming = true } label: { Label("Save this view…", systemImage: "plus") }
                .accessibilityIdentifier("tasks-view-save")
            if !views.isEmpty {
                Menu {
                    ForEach(views) { v in Button(v.name, role: .destructive) { write("Forgot the view “\(v.name)”") { try TaskViewsFile.drop($0, id: v.id) } } }
                } label: { Label("Forget", systemImage: "trash") }
                .accessibilityIdentifier("tasks-view-forget")
            }
        } label: {
            Label(views.isEmpty ? "Views" : "Views \(views.count)", systemImage: "bookmark").font(.nx(.subheadline))
        }
        .softButton().tint(Theme.accent).fixedSize()
        .accessibilityIdentifier("tasks-views")
        .alert("Name this view", isPresented: $naming) {
            TextField("Name", text: $name).accessibilityIdentifier("tasks-view-name")
            Button("Save") {
                let n = name.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { write("Saved the view “\(n)”") { try TaskViewsFile.save($0, current(n)).text } }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Couldn't change the views", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
        // read again whenever the folder changes (sync brought the laptop's views)
        .task(id: store.snapshot.loadedAt) { await load() }
    }

    private func load() async {
        let url = store.folder.appendingPathComponent(TaskViewsFile.path)
        let text = await Task.detached(priority: .utility) { try? FolderAccess.read(url) }.value
        views = TaskViewsFile.list(text)
    }

    /// Reads the file again, changes it and writes it, with Undo on the bar. One that is there and can't be read is never written over.
    private func write(_ message: String, _ make: (String?) throws -> String) {
        do {
            let url = store.folder.appendingPathComponent(TaskViewsFile.path)
            if store.snapshot.readOnlyReason == nil, !FileManager.default.fileExists(atPath: url.path) { try FolderAccess.write(url, TaskViewsFile.blank) }
            let before = try FolderAccess.read(url)
            let after = try make(before)
            if let note = store.writeText(TaskViewsFile.path, after, base: before, message: message) { problem = note.message; return }
            views = TaskViewsFile.list(after)
        } catch let e as TableViews.Problem {
            problem = e.description
        } catch {
            problem = error.localizedDescription
        }
    }
}
