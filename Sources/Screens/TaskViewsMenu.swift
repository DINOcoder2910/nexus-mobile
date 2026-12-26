import SwiftUI
import NexusCore

/// Tasks' Views (Dec 17 2026, the laptop's Views menu): the lens, subjects, tags and look saved under a name. They are the data
/// folder's `views/tasks.json` through the shared backend (`taskViews`, `taskViewSave`, `taskViewForget`; NexusCore TaskViews.swift),
/// so a view saved on the laptop is here and one saved here is on the laptop. A core too old to know them hides the menu.
struct TaskViewsMenu: View {
    @Environment(NexusStore.self) private var store
    /// the screen as it is now, under a name
    let current: (String) -> TaskView
    let apply: (TaskView) -> Void
    @State private var views: [TaskView] = []
    @State private var known = true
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
                    ForEach(views) { v in Button(v.name, role: .destructive) { run("taskViewForget", [("name", .string(v.name))]) } }
                } label: { Label("Forget", systemImage: "trash") }
                .accessibilityIdentifier("tasks-view-forget")
            }
        } label: {
            Label(views.isEmpty ? "Views" : "Views \(views.count)", systemImage: "bookmark").font(.nx(.subheadline))
        }
        .softButton().tint(Theme.accent).fixedSize()
        .opacity(known ? 1 : 0)
        .disabled(!known)
        .accessibilityIdentifier("tasks-views")
        .alert("Name this view", isPresented: $naming) {
            TextField("Name", text: $name).accessibilityIdentifier("tasks-view-name")
            Button("Save") {
                let n = name.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { run("taskViewSave", [("view", current(n).json)]) }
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
    static func saved(_ folder: URL) async -> Result<[TaskView], Error> {
        await Task.detached(priority: .utility) { [folder] in
            Result(catching: { TaskView.list(try SharedBackend.shared.call("taskViews", [], folder: folder)) })
        }.value
    }

    private func load() async {
        switch await Self.saved(store.folder) {
        case .success(let v):
            views = v
            known = true
        case .failure(let e):
            // an older core answers "unknown command": no Views until the app's next update
            known = !String(describing: e).hasPrefix("unknown command")
        }
    }

    private func run(_ cmd: String, _ args: [(String, JSONValue)]) {
        let folder = store.folder
        Task {
            let got: Result<JSONValue, Error> = await Task.detached(priority: .userInitiated) { [folder, cmd, args] in
                Result(catching: { try SharedBackend.shared.call(cmd, args, folder: folder) })
            }.value
            switch got {
            case .success(let v): views = TaskView.list(v)
            case .failure(let e): problem = String(describing: e)
            }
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

    var body: some View {
        HStack(spacing: 7) {
            if let tone {
                Circle().fill(tone).frame(width: 8, height: 8)
            } else {
                SubjectDot(color: store.color(workstream: workstream))
            }
            Text(name).font(.nx(.subheadline, .semibold)).foregroundStyle(tone == Theme.late ? Theme.late : Kit.ink)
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
