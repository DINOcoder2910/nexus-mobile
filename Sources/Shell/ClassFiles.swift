import SwiftUI
import UniformTypeIdentifiers
import NexusCore

/// A class's Files (Dec 28 2026, the laptop's ClassPage.tsx): every file in its folder, newest first, by kind at the left. Its folders
/// as they are on disk, with renaming and new folders, are Browse folders (FilesView).
struct ClassFiles: View {
    let workstream: Workstream
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    /// nil until the first read
    @State private var files: [ClassPages.Item]?
    /// how many files its Drive has; nil: not connected, or not known here
    @State private var drive: Int?
    @State private var opened: ClassPages.Item?
    @State private var panes = PanesState()
    @State private var find = ""
    @State private var width: CGFloat = 0
    /// a tile takes them for a page's menu; a file's never uses them
    @State private var actions = NotebookActions()

    private var key: String { workstream.id + "/files" }
    private var own: [ClassPages.Item] { (files ?? []).filter { !$0.study } }
    private var studys: [ClassPages.Item] { (files ?? []).filter(\.study) }
    private var words: String { find.trimmingCharacters(in: .whitespaces) }
    private var locked: Bool { store.snapshot.readOnlyReason != nil }
    private var readKey: String { "\(workstream.id)|\(store.snapshot.loadedAt)|\(store.notebooksVersion)|\(SmallerJobs.shared.changed)" }

    var body: some View {
        let choices = choices
        let asked = ClassPicks.shared.at[key] ?? "all"
        let at = choices.contains { $0.id == asked } ? asked : "all"
        Panes(picked: .constant(String?.none), state: $panes) { page(choices, at) } side: { _ in EmptyView() } left: { left(choices, at) }
            .toolbar { if !Device.isPhone { ToolbarItem(placement: .primaryAction) { bringIn } } }
            .classOpens($opened)
            .task(id: readKey) { await read() }
            .task(id: workstream.id) { await readDrive() }
            .onDrop(of: [.item], isTargeted: nil, perform: dropped)
    }

    private func read() async {
        ClassPages.seed(workstream, store)
        let r = await ClassPages.read(workstream, notebooks: [], root: store.folder)
        if !Task.isCancelled { files = r.files }
    }

    private func readDrive() async {
        guard let v = try? await MailService.shared.call("driveFiles", [("id", .string(workstream.id)), ("limit", .number(1))]) else { return }
        let d = SubjectFeed.drive(v)
        drive = d.connected ? d.total : nil
    }

    // MARK: the left

    private var choices: [ClassChoice] {
        let own = own
        var c = [ClassChoice(id: "all", name: "Everything", symbol: "square.grid.2x2", count: files == nil ? nil : own.count)]
        c += ClassFolder.groups(in: own.map(\.kind)).map { g in
            ClassChoice(id: g.id, name: g.name, symbol: ClassPages.symbol(g.id), count: own.filter { g.kinds.contains($0.kind) }.count)
        }
        if !studys.isEmpty { c.append(ClassChoice(id: "study", name: "Study's own files", symbol: "graduationcap", count: studys.count)) }
        if let drive { c.append(ClassChoice(id: "drive", name: "In Drive", symbol: "externaldrive", count: drive)) }
        return c
    }

    private func pick(_ id: String) {
        ClassPicks.shared.at[key] = id
        panes.showLeft = false
    }

    private func browse() {
        panes.showLeft = false
        go(.files(workstream.folder))
    }

    private func left(_ choices: [ClassChoice], _ at: String) -> some View {
        ClassChoices(choices: choices, picked: at, pick: pick) {
            Button(action: browse) { ClassChoiceRow(choice: ClassChoice(id: "browse", name: "Browse folders", symbol: "folder")) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("class-browse")
        }
    }

    // MARK: the page

    private func page(_ choices: [ClassChoice], _ at: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ClassLine(choices: choices, picked: at, pick: pick, panes: $panes, find: $find, prompt: "Find a file") {
                    Button(action: browse) { Label("Browse folders", systemImage: "folder") }
                }
                if Device.isPhone { bringIn.padding(.trailing, space.colPad) }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if at == "drive" && words.isEmpty { InDrive(workstream: workstream) } else if files != nil { list(shown(at), title(choices, at), at) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(.horizontal, space.colPad)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.immediately)
            .accessibilityIdentifier("class-files")
        }
    }

    /// (a find looks through all of them, Study's too)
    private func shown(_ at: String) -> [ClassPages.Item] {
        if !words.isEmpty { return (files ?? []).filter { ClassFolder.has(name: $0.name, path: $0.path, find: words) } }
        if at == "study" { return studys }
        guard let g = ClassFolder.groups.first(where: { $0.id == at }) else { return own }
        return own.filter { g.kinds.contains($0.kind) }
    }

    private func title(_ choices: [ClassChoice], _ at: String) -> String {
        if !words.isEmpty { return "Found" }
        return at == "all" ? "Files" : choices.first { $0.id == at }?.name ?? "Files"
    }

    @ViewBuilder private func list(_ shown: [ClassPages.Item], _ title: String, _ at: String) -> some View {
        ClassHead(title: title, count: shown.isEmpty ? nil : shown.count) { EmptyView() }
        ClassTiles(items: shown, across: ClassTiles.across(width, space), actions: actions, tint: store.color(workstream: workstream.id)) { opened = $0 }
            .id(at)
        if shown.isEmpty {
            Text(words.isEmpty ? "No files here yet. Bring in adds PDFs, pictures and documents." : "No file here is called “\(words)”.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.vertical, 12)
                .accessibilityIdentifier("class-nothing")
        }
    }

    // MARK: bringing files in

    private var bringIn: some View {
        Button { take() } label: {
            if Device.isPhone {
                Image(systemName: "square.and.arrow.down").font(.nx(.callout, .medium)).foregroundStyle(Kit.onAccent)
                    .frame(width: max(40, space.tap), height: max(36, space.tap))
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            } else {
                Label("Bring in", systemImage: "square.and.arrow.down").labelStyle(.titleAndIcon)
            }
        }
        .disabled(locked)
        .accessibilityLabel("Bring in files")
        .accessibilityIdentifier("class-bring-in")
    }

    private func take() {
        let (folder, store) = (workstream.folder, store)
        FilePicker.pick([.item]) { ClassPages.bringIn($0, into: folder, store) }
    }

    private func dropped(_ providers: [NSItemProvider]) -> Bool {
        guard !locked else { return false }
        let (folder, store) = (workstream.folder, store)
        return FilePicker.dropped(providers) { ClassPages.bringIn($0, into: folder, store) }
    }
}
