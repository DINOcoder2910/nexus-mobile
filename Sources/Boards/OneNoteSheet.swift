import SwiftUI
import NexusCore

/// Import from OneNote… (a class page's ⋯, and Notebooks where a class has none): the laptop's dialog as a sheet, one step at a time.
/// While it imports the sheet can't be swiped away; Stop ends it.
struct OneNoteSheet: View {
    let workstream: Workstream
    let store: NexusStore
    /// the notebook to open once the sheet has gone
    let opens: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var importer: OneNoteImporter

    init(workstream: Workstream, store: NexusStore, opens: @escaping (String) -> Void) {
        self.workstream = workstream
        self.store = store
        self.opens = opens
        _importer = State(initialValue: OneNoteImporter(subject: workstream.id))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { acts }
            .background(Kit.page)
            .navigationTitle("Import from OneNote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // (while it imports, Stop is the way out)
                    if !importer.importing { Button("Close") { dismiss() }.accessibilityIdentifier("on-close") }
                }
            }
        }
        .interactiveDismissDisabled(importer.importing)
        .onDisappear { importer.close() }
    }

    @ViewBuilder private var content: some View {
        switch importer.step {
        case .choose(let error): choose(error)
        case .scan(let line): LoadingNote(what: line, now: true).accessibilityElement(children: .combine).accessibilityIdentifier("on-line")
        case .preview(let scan): preview(scan)
        case .run(let line, let share): running(line, share)
        case .failed(let error):
            ProblemNote(what: importer.stopped ? "You stopped the import." : "The import stopped: \(error).",
                        safe: "Whatever was written so far is in Notebooks; delete it there if you want to start again.", id: "on-err")
        case .done(let r): done(r)
        }
    }

    // MARK: the buttons at the foot

    @ViewBuilder private var acts: some View {
        switch importer.step {
        case .choose, .scan: EmptyView()
        case .preview(let scan):
            foot {
                Button("Choose another") { importer.chooseAnother() }.softButton().accessibilityIdentifier("on-back")
                Button("Import \(OneNoteWords.count(scan.pages, "page"))") { importer.run(scan, store) }.mainButton()
                    .disabled(scan.pages == 0).accessibilityIdentifier("on-go")
            }
        case .run: foot { Button("Stop") { importer.stop() }.softButton().accessibilityIdentifier("on-stop") }
        case .failed: foot { Button("Close") { dismiss() }.mainButton().accessibilityIdentifier("on-end") }
        case .done(let r):
            foot { Button("Open the notebook") { opens(r.path); dismiss() }.mainButton().accessibilityIdentifier("on-open") }
        }
    }

    private func foot<B: View>(@ViewBuilder _ buttons: () -> B) -> some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            buttons()
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Kit.page)
    }

    // MARK: choose

    @ViewBuilder private func choose(_ error: String?) -> some View {
        Text("Bring your OneNote notebooks into Nexus. Typed notes stay editable text, handwriting becomes real ink you can keep writing on, and each page becomes a board in \(workstream.name).")
            .font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
        if let error { ProblemNote(what: error, id: "on-err") }
        VStack(spacing: 10) {
            way("A notebook file", ".zip from OneDrive, .onepkg, or one .one section", "doc.zipper", "on-pick-file") { importer.pickFile(store) }
            way("A notebook folder", "a folder of .one files (OneNote 2016, or an unzipped download)", "folder", "on-pick-folder") { importer.pickFolder(store) }
        }
        Fold(title: "How do I get my notebooks out of OneNote?", icon: "questionmark.circle", id: "on-how") {
            VStack(alignment: .leading, spacing: 8) {
                Text("1. Open **onedrive.live.com** (or your school's OneDrive) in a browser and sign in.")
                Text("2. Find the notebook (usually in **Documents**), tick it and choose **Download**. You get a .zip.")
                Text("3. Come back here and choose that .zip. You don't need to unzip it.")
                Text("OneNote for Windows can also save a notebook as a .onepkg (File › Export). Your notebooks in OneNote stay as they are.")
                    .foregroundStyle(Kit.muted)
            }
            .font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func way(_ title: String, _ sub: String, _ icon: String, _ id: String, press: @escaping () -> Void) -> some View {
        Button(action: press) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.nx(.title3)).foregroundStyle(Theme.accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    Text(sub).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .kitSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: what is in it

    @ViewBuilder private func preview(_ scan: OneNoteScan) -> some View {
        @Bindable var importer = importer
        Text(scan.said).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("on-sum")
        VStack(alignment: .leading, spacing: 6) {
            label("It becomes the notebook")
            TextField(scan.notebook, text: $importer.name).textFieldStyle(.kit).autocorrectionDisabled().submitLabel(.done)
                .accessibilityLabel("The notebook's name").accessibilityIdentifier("on-name")
        }
        if scan.bad > 0 { ProblemNote(what: "\(OneNoteWords.count(scan.bad, "section")) can't be read and will be left out.") }
        LazyVStack(spacing: 0) {
            ForEach(Array(scan.sections.enumerated()), id: \.offset) { _, s in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(s.label).font(.nx(.callout)).foregroundStyle(Kit.ink).frame(maxWidth: .infinity, alignment: .leading)
                    Text(s.said).font(.nx(.footnote)).monospacedDigit().foregroundStyle(s.error == nil ? Kit.muted : Theme.late).fixedSize()
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 5)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("on-secs")
    }

    private func label(_ s: String) -> some View { Text(s).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted) }

    // MARK: importing, and what came of it

    @ViewBuilder private func running(_ line: String, _ share: Double) -> some View {
        Text(line).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2).accessibilityIdentifier("on-line")
        ProgressView(value: share).tint(Theme.accent).accessibilityLabel("How far it is").accessibilityIdentifier("on-bar")
        Text("Keep Nexus open while it imports.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
    }

    @ViewBuilder private func done(_ r: OneNoteResult) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text("**Imported \(OneNoteWords.count(r.boards, "page"))** into Notebooks › \(r.name).")
                .font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("on-done")
        }
        if !r.facts.isEmpty { lines(r.facts, Kit.ink).accessibilityIdentifier("on-facts") }
        if !(r.lost.isEmpty && r.failed.isEmpty) {
            VStack(alignment: .leading, spacing: 6) {
                label("Not exactly as in OneNote")
                lines(r.lost, Kit.ink)
                lines(r.failed, Theme.late)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("on-lost")
        }
    }

    private func lines(_ all: [String], _ color: Color) -> some View {
        LazyVStack(alignment: .leading, spacing: 6) {
            ForEach(Array(all.enumerated()), id: \.offset) { _, s in
                Text(s).font(.nx(.callout)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// The Import from OneNote sheet for a page whose NotebookActions ask for it (`oneNote`).
    func oneNoteImport(_ actions: NotebookActions, store: NexusStore, go: @escaping (Screen) -> Void) -> some View {
        modifier(OneNoteDoor(actions: actions, store: store, go: go))
    }
}

private struct OneNoteDoor: ViewModifier {
    @Bindable var actions: NotebookActions
    let store: NexusStore
    let go: (Screen) -> Void
    @State private var opening: String?

    func body(content: Content) -> some View {
        content.sheet(item: $actions.oneNote, onDismiss: {
            if let p = opening { opening = nil; go(.notebook(p)) }
        }) { w in
            OneNoteSheet(workstream: w, store: store) { opening = $0 }
        }
    }
}
