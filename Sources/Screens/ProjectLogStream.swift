import SwiftUI
import PhotosUI
import NexusCore

/// A side project's log as one stream (the laptop's ProjectLog.tsx; its words and tabs are NexusCore ProjectLog): the dated entries and
/// the brief's decisions, newest first, on a thin line with their days; over it the small tabs and the box that logs a step. An entry
/// opens its note, a photo itself, and a decision's ⋯ changes or removes it.
struct ProjectLogStream: View {
    let workstream: Workstream
    let log: [Projects.LogEntry]
    let decisions: [WorkstreamText.Decision]
    let actions: WorkstreamActions
    @Bindable var model: ProjectPageModel
    /// a new engineering notebook entry (its own sheet)
    let notebook: () -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @State private var tab = "all"
    @State private var all = false
    @State private var note: Note?
    @State private var photo: URL?

    private struct Note: Identifiable { var path: String; var text: String; var id: String { path } }

    private var slim: Bool { Device.isPhone || size == .compact }
    private var editable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        let tabs = ProjectLog.tabs(log, decisions: decisions.count)
        let at = tabs.tabs.contains(tab) || tabs.more.contains(tab) ? tab : "all"
        VStack(alignment: .leading, spacing: 12) {
            head(tabs.tabs, tabs.more, at)
            if model.canLog && editable { ProjectLogBox(workstream: workstream, model: model, slim: slim, notebook: notebook) }
            if editable && at == "decision" {
                ProjectQuietButton(title: "Add a decision", icon: "plus", id: "add-decision") { actions.ask(.decision(workstream.id)) }
            }
            if editable && at == "notebook" && model.canLog {
                ProjectQuietButton(title: "New notebook entry", icon: "plus", id: "project-notebook-new", run: notebook)
            }
            if at == "photos" { photos } else { stream(at) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("project-log")
        .sheet(item: $note) { n in
            NotesEditor(title: (n.path as NSString).lastPathComponent.replacingOccurrences(of: ".md", with: ""), text: n.text) { new in
                store.writeText(n.path, new, base: n.text, message: "Log entry saved")
            }
        }
        .quickLookPreview($photo)
    }

    // MARK: its head

    @ViewBuilder
    private func head(_ tabs: [String], _ more: [String], _ at: String) -> some View {
        let total = log.count + decisions.count
        let name = ProjectHead(title: "Log", said: total > 0 ? "\(total)" : nil)
        let picks = HStack(spacing: 8) {
            if tabs.count > 1 {
                KitSwitch(items: tabs.map { ($0, ProjectLog.tabName($0)) }, selection: Binding(get: { at }, set: { tab = $0 }), tall: true)
            }
            if more.count > 1 { moreKinds(more, at) }
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { name; picks.fixedSize() }
            VStack(alignment: .leading, spacing: 8) {
                name
                ScrollView(.horizontal, showsIndicators: false) { picks }
            }
        }
    }

    private func moreKinds(_ more: [String], _ at: String) -> some View {
        Menu {
            ForEach(more, id: \.self) { k in
                Button { tab = at == k ? "all" : k } label: {
                    if at == k { Label(ProjectLog.kindName(k), systemImage: "checkmark") } else { Text(ProjectLog.kindName(k)) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(more.contains(at) ? ProjectLog.kindName(at) : "More")
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(.nx(.subheadline, more.contains(at) ? .semibold : .regular)).foregroundStyle(more.contains(at) ? Kit.ink : Kit.muted)
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("log-kinds-more")
    }

    // MARK: the stream

    @ViewBuilder
    private func stream(_ at: String) -> some View {
        let items = ProjectLog.items(log, decisions, tab: at)
        let shown = all ? items : Array(items.prefix(ProjectLog.first))
        if shown.isEmpty {
            Text("Nothing logged yet. Log a step above, or the project’s own Claude logs each one as you work on it.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { x in
                VStack(alignment: .leading, spacing: 0) {
                    if slim, x.opensDay { dayWords(x).padding(.top, 6).padding(.bottom, 2) }
                    HStack(alignment: .top, spacing: 12) {
                        if !slim { dayWords(x).frame(width: 92, alignment: .leading).padding(.top, 9) }
                        dot(x)
                        item(x).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    // the thin line from this dot down to the next
                    .background(alignment: .topLeading) {
                        if x.id != shown.last?.id { Kit.line.frame(width: 1).padding(.top, 30).padding(.bottom, -8).padding(.leading, slim ? 5.5 : 109.5) }
                    }
                }
            }
        }
        if items.count > shown.count {
            ProjectQuietButton(title: "Show all \(items.count)", icon: "chevron.down", id: "project-log-all") { all = true }
        }
    }

    private func dayWords(_ x: ProjectLog.Item) -> some View {
        Text(x.opensDay ? x.date.map { ProjectLog.day($0, today: store.today) } ?? "" : "")
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
    }

    private func dot(_ x: ProjectLog.Item) -> some View {
        Circle().fill(Self.color(x.kind)).frame(width: 10, height: 10).padding(.top, 14).frame(width: 12).accessibilityHidden(true)
    }

    private static func color(_ kind: String?) -> Color {
        switch kind {
        case "blocker": return Theme.soon
        case "decision": return Theme.claude
        case "notebook": return Theme.planned
        case "progress": return Theme.accent
        default: return Kit.faint
        }
    }

    @ViewBuilder
    private func item(_ x: ProjectLog.Item) -> some View {
        switch x.what {
        case .entry(let l):
            let pictures = ProjectLog.photos(l)
            VStack(alignment: .leading, spacing: 4) {
                Button { open(l) } label: { said(ProjectLog.words(l, project: workstream.name)) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("project-log-entry")
                if !pictures.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) { ForEach(pictures, id: \.self) { p in picture(p, side: 132, label: "Photo of \(l.title)") } }
                    }
                    .padding(.bottom, 8)
                }
            }
        case .decision(let d):
            HStack(alignment: .top, spacing: 4) {
                said(ProjectLog.words(d, project: workstream.name))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("decision")
                if editable {
                    DecisionMore(workstream: workstream, actions: actions, decision: d, side: 44)
                }
            }
            .contextMenu { if editable { DecisionItems(workstream: workstream, actions: actions, decision: d) } }
        }
    }

    private func said(_ w: ProjectLog.Words) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            (Text(written: w.text, links: false).font(.nx(.body)).foregroundStyle(Kit.ink)
                + Text(w.quiet.isEmpty ? "" : "  " + w.quiet).font(.nx(.subheadline)).foregroundStyle(Kit.muted))
                .lineLimit(6)
            if !w.more.isEmpty {
                Text(written: w.more, links: false).font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(3)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .frame(minHeight: 44, alignment: .top)
        .contentShape(Rectangle())
    }

    private func open(_ l: Projects.LogEntry) {
        note = Note(path: l.path, text: DataFolder.text(store.folder, l.path) ?? "")
    }

    // MARK: photos

    private func picture(_ path: String, side: CGFloat, label: String) -> some View {
        Button { photo = store.folder.appendingPathComponent(path) } label: { TestLogPhoto(path: path, side: side) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityIdentifier("project-photo")
    }

    private var photos: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 14) {
            ForEach(ProjectLog.photos(log)) { p in
                VStack(alignment: .leading, spacing: 4) {
                    picture(p.path, side: 132, label: p.entry.title)
                    Text(ProjectLog.day(p.entry.date, today: store.today)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
            }
        }
    }
}

/// "Log a step…": what he did, found or decided, its kind and its photos, into the project's log (projLog), with Undo.
struct ProjectLogBox: View {
    let workstream: Workstream
    @Bindable var model: ProjectPageModel
    let slim: Bool
    let notebook: () -> Void

    @Environment(NexusStore.self) private var store
    @State private var choosing = false
    @State private var camera = false
    @State private var picks: [PhotosPickerItem] = []

    private var words: String { model.words.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !model.saving && !(words.isEmpty && model.photos.isEmpty) }

    var body: some View {
        let row = slim ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .center, spacing: 4))
        VStack(alignment: .leading, spacing: 8) {
            row {
                WrittenField(text: $model.words, placeholder: "Log a step…", oneLine: false, minHeight: 24, id: "project-log-input", focus: $model.writeStep)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 4) {
                    addPhoto
                    kindPick
                    if slim { Spacer(minLength: 0) }
                    Button("Log it") { send() }
                        .mainButton()
                        .frame(minHeight: 44)
                        .disabled(!ready)
                        .accessibilityIdentifier("project-log-send")
                }
            }
            if !model.photos.isEmpty {
                TestLogNewPhotos(photos: model.photos) { i in model.photos.remove(at: i) }.padding(.bottom, 10)
            }
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .kitSurface()
        .photosPicker(isPresented: $choosing, selection: $picks, maxSelectionCount: TestLog.photosMax, matching: .images)
        .onChange(of: picks) { _, items in
            guard !items.isEmpty else { return }
            picks = []
            Task { @MainActor in
                for it in items {
                    guard let raw = try? await it.loadTransferable(type: Data.self) else { continue }
                    let jpeg = await Task.detached(priority: .userInitiated) { UIImage(data: raw).flatMap { TestLogPhotos.jpeg($0) } }.value
                    if let jpeg { model.photos.append(jpeg) }
                }
            }
        }
        .fullScreenCover(isPresented: $camera) {
            SnapCamera { img in
                camera = false
                if let d = img.flatMap({ TestLogPhotos.jpeg($0) }) { model.photos.append(d) }
            }
            .ignoresSafeArea()
        }
    }

    private var addPhoto: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { camera = true } label: { Label("Take a photo", systemImage: "camera") }
            }
            Button { choosing = true } label: { Label("Choose photos", systemImage: "photo.on.rectangle") }
        } label: {
            Image(systemName: "camera").font(.nx(.callout)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Add photos")
        .accessibilityIdentifier("project-log-photo")
    }

    private var kindPick: some View {
        Menu {
            ForEach(Projects.kinds.filter { $0 != "notebook" }, id: \.self) { k in
                Button { model.kind = k } label: {
                    if model.kind == k { Label(ProjectLog.kindName(k), systemImage: "checkmark") } else { Text(ProjectLog.kindName(k)) }
                }
            }
            Divider()
            Button(action: notebook) { Label("Engineering notebook entry…", systemImage: "book.closed") }
        } label: {
            HStack(spacing: 4) {
                Text(ProjectLog.kindName(model.kind))
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("project-log-kind")
    }

    private func send() {
        guard ready else { return }
        var args: [(String, JSONValue)] = [("id", .string(workstream.id)), ("kind", .string(model.kind)), ("text", .string(words))]
        if !model.photos.isEmpty {
            args.append(("photos", .array(model.photos.map { .object([("name", .string("Photo.jpg")), ("data", .string($0.base64EncodedString()))]) })))
        }
        let folder = store.folder, name = workstream.name, given = args
        model.saving = true
        Task { @MainActor in
            defer { model.saving = false }
            do {
                let v = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    try SharedBackend.shared.call("projLog", given, folder: folder)
                }.value
                model.words = ""
                model.photos = []
                model.kind = "progress"
                store.reload()
                store.didWrite(listChanged: true)
                let undo: JSONValue = v["undo"] ?? .array([])
                var toast = NexusStore.Toast(message: "Added to \(name)’s log")
                toast.action = .init(label: "Undo", testId: "toast-project-undo") {
                    _ = try? SharedBackend.shared.call("projLog", [("undo", undo)], folder: folder)
                    store.reload()
                    store.didWrite(listChanged: true)
                }
                store.toast = toast
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
        }
    }
}
