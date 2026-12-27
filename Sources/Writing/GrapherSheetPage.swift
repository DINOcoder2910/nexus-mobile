import NexusCore
import SwiftUI

/// A Grapher sheet of the data folder (Grapher/<name>.json, the laptop's Grapher tab), as it was read.
struct GrapherSheet: Identifiable {
    let path: String
    let state: JSONValue
    var id: String { path }
    var name: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
}

/// The app's Grapher (StudyTools) on one sheet, over the LaTeX editor: opened from a figure made from it. What is changed is kept in the
/// sheet, not in what the Grapher in Study was left showing.
struct GrapherSheetPage: View {
    let sheet: GrapherSheet
    @Environment(NexusStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var keeper = GrapherSheetKeeper()

    var body: some View {
        NavigationStack {
            Group {
                if let url = StudyTools.pageURL("grapher", root: store.folder) {
                    // (one page while it is open: a change of theme would start it again on the sheet as it was read)
                    ToolWebView(name: "grapher", url: url, dark: scheme == .dark, start: sheet.state, keep: { keeper.hear($0) })
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    EmptyNote(title: "The Grapher isn't here yet", detail: "It comes from the laptop: open Nexus there and it sends it with sync.", icon: "function")
                }
            }
            .background(Kit.page)
            .navigationTitle(sheet.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("grapher-sheet-done")
                }
            }
        }
        .onAppear { keeper.start(sheet, store) }
        .onDisappear { keeper.save() }
    }
}

/// Writes the sheet through the shared core (`grapherSave`), a moment after the last change and when the page goes.
@MainActor
final class GrapherSheetKeeper {
    private var path = ""
    private var store: NexusStore?
    private var kept = ""
    private var next: JSONValue?
    private var waiting: Task<Void, Never>?
    private var writing: Task<Void, Never>?

    func start(_ sheet: GrapherSheet, _ store: NexusStore) {
        guard self.store == nil else { return }
        self.store = store
        path = sheet.path
        kept = sheet.state.text
    }

    func hear(_ state: JSONValue) {
        waiting?.cancel()
        // as it is in the sheet already: opening one changes nothing
        guard state.text != kept else { next = nil; return }
        next = state
        waiting = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { self.save() }
        }
    }

    func save() {
        guard let state = next, let store else { return }
        next = nil
        kept = state.text
        let path = path, folder = store.folder, before = writing
        writing = Task { @MainActor in
            await before?.value
            let ok = await Task.detached(priority: .userInitiated) {
                (try? SharedBackend.shared.call("grapherSave", [("path", .string(path)), ("state", state)], folder: folder)) != nil
            }.value
            if ok { store.didWrite(touched: [path]) }
            else { store.toast = .init(message: "The graph could not be saved.") }
        }
    }
}
