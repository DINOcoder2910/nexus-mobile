import SwiftUI
import NexusCore

/// What a file in Drop can become, from Drop itself (DropView) and from the Inbox's New files (Sources/Inbox): kept in a class's or
/// project's folder, or a task with the file beside it. `reload` shows the screen again.
@MainActor
struct DropActs {
    let store: NexusStore
    let sync: SyncService
    let reload: @MainActor () -> Void

    /// Out of Drop into where it belongs (a class's, project's or person's folder, or the data folder's top), as the laptop's Drop
    /// "Keep it in": a name taken there gets " 2".
    func keep(_ i: DropRow, in folder: String, called place: String) {
        guard let rel = moveOut(i, into: folder) else { return }
        let touched = [i.rel, rel]
        store.didWrite(listChanged: true, touched: touched)
        sync.wake(touched: touched)
        store.toast = .init(message: "Moved “\((rel as NSString).lastPathComponent)” to \(place)", action: .init(label: "Undo", testId: "toast-drop-undo") {
            moveBack(rel, i)
            store.didWrite(listChanged: true, touched: touched)
            sync.wake(touched: touched)
            reload()
        })
        reload()
    }

    /// The file out of Drop into `folder` (made when it isn't there; "" is the data folder's top), " 2" when its name is taken
    /// there: its new path, or nil (and the store says why).
    func moveOut(_ i: DropRow, into folder: String) -> String? {
        let fm = FileManager.default
        let dir = folder.isEmpty ? store.folder : store.folder.appendingPathComponent(folder, isDirectory: true)
        let ext = (i.name as NSString).pathExtension
        let stem = (i.name as NSString).deletingPathExtension
        var name = i.name
        var n = 2
        while fm.fileExists(atPath: dir.appendingPathComponent(name).path) { name = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"; n += 1 }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try fm.moveItem(at: i.url, to: dir.appendingPathComponent(name))
        } catch { store.problem = "Couldn't move “\(i.name)”: \(error.localizedDescription)"; return nil }
        return folder.isEmpty ? name : folder + "/" + name
    }

    /// Back into Drop under the name it had there, when what came after the move failed.
    func moveBack(_ rel: String, _ i: DropRow) {
        try? FileManager.default.moveItem(at: store.folder.appendingPathComponent(rel), to: i.url)
    }

    /// Make a task…, as the laptop's Drop: the words go through capture (its list, its deadline), the file moves out of Drop into
    /// that list's folder's files/, and the task links it (`nexus://file/…`).
    func makeTask(_ i: DropRow, _ line: String) {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let folder = store.folder
        Task {
            do {
                let made = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("capture", [("text", .string(text))], folder: folder) }.value
                let list = made["path"]?.string ?? ""
                let dir = (list as NSString).deletingLastPathComponent
                let id = made["id"]?.string
                guard let to = moveOut(i, into: dir.isEmpty ? "files" : dir + "/files") else {
                    if let id { _ = try? await Task.detached { try SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("delete", .bool(true))], folder: folder) }.value }
                    store.reload()
                    return
                }
                let name = (to as NSString).lastPathComponent
                if let id {
                    let src: JSONValue = .object([("url", .string(DropFolder.fileLink(to))), ("label", .string(name))])
                    _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("set", .object([("source", src)]))], folder: folder) }.value
                }
                let touched = list.isEmpty ? [i.rel, to] : [i.rel, to, list]
                store.reload()
                store.didWrite(listChanged: true, touched: touched)
                sync.wake(touched: touched)
                let title = made["title"]?.string ?? text
                let place = made["label"]?.string ?? "the Inbox"
                // where it went, Open, Undo: the task out again and the file back into Drop
                let back: String = to
                Added.task(store, id: id, title: title, place: place, words: "Made “\(title)” in \(place), with \(name)",
                           undoAlso: { moveBack(back, i) }, after: { reload() })
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            reload()
        }
    }
}

/// The places a file can be kept in, as a menu's lines.
struct DropPlaces: View {
    @Environment(NexusStore.self) private var store
    let row: DropRow
    let acts: DropActs

    var body: some View {
        ForEach(store.snapshot.groups) { g in
            let list = store.snapshot.workstreams(in: g).filter { !$0.finished && !$0.parked && $0.kind != "school" }
            if !list.isEmpty {
                Section(g.label) {
                    ForEach(list, id: \.id) { w in
                        Button(w.name) { acts.keep(row, in: w.folder, called: w.name) }
                    }
                }
            }
        }
        Button { acts.keep(row, in: "", called: "the data folder") } label: { Label("The data folder", systemImage: "folder") }
    }
}
