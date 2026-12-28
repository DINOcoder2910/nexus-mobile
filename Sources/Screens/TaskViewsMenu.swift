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

    /// the saved views as the folder has them now (the Second screen's menu asks too)
    static func saved(_ folder: URL) async -> [TaskView] {
        let url = folder.appendingPathComponent(TaskViewsFile.path)
        return await Task.detached(priority: .utility) { TaskViewsFile.list(try? FolderAccess.read(url)) }.value
    }

    private func load() async {
        views = await Self.saved(store.folder)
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

/// A section's heading in a list of tasks: its dot (By day's tone, else the subject's colour), its name, how many. The Tasks screen's
/// and the Second screen's.
struct TaskSectionHead: View {
    @Environment(NexusStore.self) private var store
    let name: String
    let count: Int
    let key: String
    let workstream: String?
    let tone: Color?
    /// a redrawn list's: no dot before a day, whose own colour its name has
    var calm = false

    var body: some View {
        HStack(spacing: 7) {
            if calm && tone != nil {
                EmptyView()
            } else if let tone {
                Circle().fill(tone).frame(width: 8, height: 8)
            } else {
                SubjectDot(color: store.color(workstream: workstream))
            }
            Text(name).font(.nx(calm ? .callout : .subheadline, .semibold)).foregroundStyle(tone == Theme.late ? Theme.late : calm && tone == Theme.accent ? Theme.accent : Kit.ink)
                .accessibilityIdentifier(key.hasPrefix("when-") ? key : "")
            Text("\(count)").font(.nx(.subheadline)).foregroundStyle(Kit.faint)
        }
    }

    /// By day's dot: Late in the late colour, Today in the accent, the rest quiet
    static func tone(_ w: TaskWhen) -> Color {
        switch w {
        case .late: return Theme.late
        case .today: return Theme.accent
        case .none: return Kit.line
        default: return Kit.faint
        }
    }
}
