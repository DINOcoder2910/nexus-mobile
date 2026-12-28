import SwiftUI
import QuickLook
import NexusCore

/// What Drop's page, its rows and the picked file's side share: the files, which one is picked, and the question being asked.
@MainActor @Observable
final class DropDesk {
    private(set) var items: [DropRow] = []
    /// what arrived and hasn't been pressed yet, kept on this device: it says New until it is (looking only clears the count)
    var unopened = Set(DropCount.unopened)
    /// the picked file (DropRow.rel)
    var picked: String? { didSet { if picked != nil { left = nil } } }
    /// the one that was picked when it left Drop: Undo picks it again
    private var left: String?

    var preview: URL?
    var solid: ModelOpen?
    var deleting: DropRow?
    var clearing = false
    /// Make a task…: the file it is for, and the words typed as in capture
    var makingTask: DropRow?
    var taskText = ""
    /// Question bank…: the photos sent together (a paper's pages and its markscheme) and who they are from, for Claude
    var banking: [DropRow]?
    var bankNote = ""
    /// Keep in your Brain shows when this device's core has the Brain (one older than the laptop's doesn't)
    var canBrain = false
    /// shows when this device's core has papers from photos (nexus paperphotos.rs)
    var canBank = false

    func waits(_ i: DropRow) -> Bool { i.isNew || i.record.map { unopened.contains(DropMap.key($0)) } == true }

    /// The files as they are now. The picked one gone (moved, deleted) closes its side; back again it is picked again, but on an iPhone
    /// a page doesn't open by itself.
    func show(_ now: [DropRow]) {
        items = now
        if let p = picked {
            if !now.contains(where: { $0.rel == p }) { picked = nil; left = p }
        } else if let l = left, now.contains(where: { $0.rel == l }) {
            left = nil
            if !Device.isPhone { picked = l }
        }
    }

    /// closed by hand: nothing to come back to
    func close() { picked = nil; left = nil }
}

/// What can be done with a file in Drop (the laptop's dropActs): from its row, its menu or its side, each move with Undo.
@MainActor
struct DropActs {
    let store: NexusStore
    let sync: SyncService
    let desk: DropDesk

    var canEdit: Bool { store.snapshot.readOnlyReason == nil }
    /// (the picture is kept in the Brain on its way)
    func canSort(_ i: DropRow) -> Bool { i.isImage && !i.isFolder && canEdit && desk.canBrain }

    func reload() { desk.show(DropRow.list(store.folder)) }

    /// what is new since Drop was last looked at waits to be pressed from here on, and the sidebar's count clears
    func arrived() {
        DropCount.arrived(DropRow.list(store.folder).filter(\.isNew).compactMap(\.record))
        desk.unopened = Set(DropCount.unopened)
        DropCount.markSeen()
        reload()
    }

    func opened(_ i: DropRow) {
        guard let r = i.record else { return }
        DropCount.opened(r)
        desk.unopened = Set(DropCount.unopened)
    }

    func pick(_ i: DropRow) {
        opened(i)
        desk.picked = i.rel
    }

    func open(_ i: DropRow) {
        opened(i)
        if i.isBoard { store.openBoard = .init(path: i.rel, focus: nil); return }
        if i.isFolder { store.toast = .init(message: "Folders in Drop open in the Files app or in Files here"); return }
        if ModelOpen.opens(i.url) { desk.solid = ModelOpen(url: i.url) } else { desk.preview = i.url }
    }

    func askTask(_ i: DropRow) {
        desk.taskText = (i.name as NSString).deletingPathExtension
        desk.makingTask = i
    }

    func askBank(_ i: DropRow) {
        desk.bankNote = "from my school teacher"
        desk.banking = sentWith(i)
    }

    /// the open classes, projects and people under their groups' names (the colleges' folders stay with Applications)
    var homes: [(group: String, list: [Workstream])] {
        var out: [(group: String, list: [Workstream])] = []
        for g in store.snapshot.groups {
            let list = store.snapshot.workstreams(in: g).filter { !$0.finished && !$0.parked && $0.kind != "school" }
            if !list.isEmpty { out.append((g.label, list)) }
        }
        return out
    }

    /// the class or project the file's name says
    func guess(_ i: DropRow) -> Workstream? {
        guard !i.isFolder else { return nil }
        let all: [Workstream] = homes.flatMap(\.list)
        return DropPlace.says(i.name, all.map(\.name)).map { all[$0] }
    }

    /// Out of Drop into where it belongs (a class's, project's or person's folder, or the data folder's top), as the laptop's Drop
    /// "Keep it in": a name taken there gets " 2".
    func keep(_ i: DropRow, in folder: String, called place: String) {
        guard let rel = moveOut(i, into: folder) else { return }
        let touched = [i.rel, rel]
        store.didWrite(listChanged: true, touched: touched)
        sync.wake(touched: touched)
        store.toast = .init(message: "Moved “\((rel as NSString).lastPathComponent)” to \(place)", action: undo { putBack([(rel, i)]) })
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

    /// Back into Drop under the name it had there (a free one when something else has it now), after Undo or when what came after the
    /// move failed. Who sent it comes back with it: the record keeps its line.
    func moveBack(_ rel: String, _ i: DropRow) {
        let fm = FileManager.default
        let dir = i.url.deletingLastPathComponent()
        let ext = (i.name as NSString).pathExtension
        let stem = (i.name as NSString).deletingPathExtension
        var to = i.url
        var n = 2
        while fm.fileExists(atPath: to.path) { to = dir.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"); n += 1 }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try fm.moveItem(at: store.folder.appendingPathComponent(rel), to: to)
        } catch { store.problem = "Couldn't put “\(i.name)” back in Drop: \(error.localizedDescription)" }
    }

    /// Undo's half of a move: each file from where it went back into Drop, and sync told.
    private func putBack(_ gone: [(rel: String, row: DropRow)]) {
        for g in gone { moveBack(g.rel, g.row) }
        let touched: [String] = gone.flatMap { [$0.rel, $0.row.rel] }
        store.didWrite(listChanged: true, touched: touched)
        sync.wake(touched: touched)
        reload()
    }

    private func undo(_ run: @escaping @MainActor () -> Void) -> NexusStore.ToastAction {
        .init(label: "Undo", testId: "toast-drop-undo", run: run)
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
                if id == nil {
                    // (he had this task already and none was made: Undo is the file's alone)
                    store.toast = .init(message: "Made “\(title)” in \(place), with \(name)", action: undo { putBack([(back, i)]) })
                    reload()
                    return
                }
                Added.task(store, id: id, title: title, place: place, words: "Made “\(title)” in \(place), with \(name)",
                           undoAlso: { moveBack(back, i) }, after: { reload() })
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            reload()
        }
    }

    /// Keep in your Brain, as the laptop's Drop: the file goes into brain/files and becomes a kept item there (out of Drop, so it
    /// isn't shown twice); back into Drop when the Brain can't take it.
    func keepInBrain(_ i: DropRow) {
        guard let to = moveOut(i, into: "brain/files") else { return }
        let folder = store.folder
        let from = Device.isPhone ? "iphone" : "ipad"
        Task {
            do {
                let kept = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    SharedBackend.shared.changed([to])
                    return try SharedBackend.shared.call("brainCapture", [("file", .string(to)), ("place", .string("Drop")), ("from", .string(from))], folder: folder)
                }.value
                store.didWrite(listChanged: true)
                sync.wake(touched: nil)
                var toast = NexusStore.Toast(message: "Kept “\(kept["title"]?.string ?? i.name)” in your Brain")
                if let id = kept["id"]?.string {
                    toast.action = undo {
                        Task {
                            if await outOfBrain(id) { putBack([(to, i)]) }
                        }
                    }
                }
                store.toast = toast
            } catch {
                moveBack(to, i)
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            reload()
        }
    }

    /// The kept item away again (its file stays, for the caller to move); false, and the store says why, when it couldn't be.
    private func outOfBrain(_ id: String) async -> Bool {
        let folder = store.folder
        do {
            _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("brainRemove", [("id", .string(id))], folder: folder) }.value
            return true
        } catch {
            store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            return false
        }
    }

    /// Sort it, as the laptop's Drop: a picture goes into the Brain, Claude reads it and files what it says (a task with its day, a
    /// class's Files…), through the app's one sorter. Undo takes that back and puts the picture in Drop again; so does a sort that failed.
    func sortIt(_ i: DropRow) {
        guard let to = moveOut(i, into: "brain/files") else { return }
        let folder = store.folder
        store.didWrite(listChanged: true, touched: [i.rel, to])
        sync.wake(touched: [i.rel, to])
        store.toast = .init(message: "Claude is sorting “\(i.name)”…")
        reload()
        Task {
            await Task.detached(priority: .userInitiated) { SharedBackend.shared.changed([to]) }.value
            let r: SortIt.Outcome = await SortIt.run(words: "", photo: nil, file: to, voice: false, folder: folder)
            guard r.sorted else {
                if let id = r.keptId, !(await outOfBrain(id)) { store.reload(); return }
                putBack([(to, i)])
                store.reload()
                store.problem = "Claude couldn't sort “\(i.name)” just now, so it is back in Drop.\(r.why.map { " (\($0))" } ?? "")"
                return
            }
            store.reload()
            store.didWrite(listChanged: true)
            sync.wake(touched: nil)
            let said: String = r.filed.isEmpty ? r.say : r.filed.joined(separator: " · ")
            store.toast = .init(message: said.isEmpty ? "Kept in your Brain" : said, action: undo { Task { await unsort(r, to, i) } })
            reload()
        }
    }

    private func unsort(_ r: SortIt.Outcome, _ to: String, _ i: DropRow) async {
        let folder = store.folder
        do {
            if let u = r.undo {
                _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("captureUndo", [("undo", u)], folder: folder) }.value
            }
        } catch {
            store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            return
        }
        if let id = r.keptId, !(await outOfBrain(id)) { return }
        putBack([(to, i)])
        store.reload()
    }

    /// The photos sent with this one: pictures from the same device that came within 15 minutes of it (PaperJob.sentWith).
    func sentWith(_ i: DropRow) -> [DropRow] {
        PaperJob.sentWith(i, desk.items, path: \.rel, from: { $0.record?.from ?? ($0.record?.here == true ? "here" : "") }, at: \.at, isImage: \.isPaperPhoto)
    }

    /// Question bank…, as the laptop's Drop: the photos move out of Drop into a job (Capture/papers/<id>/) that the computer
    /// reading on its own sorts; Running now shows how far it got. Undo puts them back while nobody has started on them.
    func toBank(_ pics: [DropRow], _ note: String) {
        let folder = store.folder
        let paths: [JSONValue] = pics.map { .string($0.rel) }
        let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let r = try await Task.detached(priority: .userInitiated) {
                    try SharedBackend.shared.call("paperPhotosAdd", [("paths", .array(paths)), ("move", .bool(true)), ("note", .string(words))], folder: folder)
                }.value
                store.didWrite(listChanged: true, touched: pics.map(\.rel))
                sync.wake(touched: nil)
                await PaperJobsWatch.refresh(folder)
                var toast = NexusStore.Toast(message: "\(pics.count == 1 ? "1 photo" : "\(pics.count) photos") for \(r["where"]?.string ?? "the question bank"): Claude sorts them (Running now shows how far)")
                if let id = r["id"]?.string {
                    toast.action = .init(label: "Undo", testId: "toast-bank-undo") {
                        Task {
                            do {
                                _ = try await Task.detached { try SharedBackend.shared.call("paperPhotosCancel", [("id", .string(id))], folder: folder) }.value
                            } catch { store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }
                            store.didWrite(listChanged: true)
                            sync.wake(touched: nil)
                            await PaperJobsWatch.refresh(folder)
                            reload()
                        }
                    }
                }
                store.toast = toast
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            reload()
        }
    }

    /// To the bin, as Files does, with Undo.
    func remove(_ rows: [DropRow]) {
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "")
        var touched: [String] = []
        var gone: [(rel: String, row: DropRow)] = []
        for i in rows {
            let bin = store.folder.appendingPathComponent(".trash/\(stamp)", isDirectory: true).appendingPathComponent(i.rel)
            do {
                try FileManager.default.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: i.url, to: bin)
                touched.append(i.rel)
                gone.append((".trash/\(stamp)/\(i.rel)", i))
            } catch { store.problem = "Couldn't delete “\(i.name)”: \(error.localizedDescription)" }
        }
        guard !touched.isEmpty else { return }
        store.didWrite(listChanged: true, touched: touched)
        sync.wake(touched: touched)
        store.toast = .init(message: touched.count == 1 ? "Moved “\((touched[0] as NSString).lastPathComponent)” to the bin" : "Moved \(touched.count) files to the bin",
                            action: undo { putBack(gone) })
        reload()
    }
}

/// Where a file can be kept: the classes, projects and people by group, or the data folder's top.
struct DropHomes: View {
    let acts: DropActs
    let row: DropRow

    var body: some View {
        ForEach(acts.homes, id: \.group) { g in
            Section(g.group) {
                ForEach(g.list, id: \.id) { w in
                    Button(w.name) { acts.keep(row, in: w.folder, called: w.name) }
                }
            }
        }
        Button { acts.keep(row, in: "", called: "the data folder") } label: { Label("The data folder", systemImage: "folder") }
    }
}

/// The whole menu of a file: a hold on its row, and the ⋯ there and at its side.
struct DropMenu: View {
    let acts: DropActs
    let row: DropRow

    var body: some View {
        let desk = acts.desk
        if !row.isFolder || row.isBoard { Button { acts.open(row) } label: { Label("Open", systemImage: "arrow.up.forward.square") } }
        if !row.isFolder { Button { acts.opened(row); PdfShare.present(row.url) } label: { Label("Share…", systemImage: "square.and.arrow.up") } }
        if acts.canSort(row) {
            Button { acts.sortIt(row) } label: { Label("Sort it", systemImage: "sparkles") }.accessibilityIdentifier("drop-sort")
        }
        // the laptop's Drop triage (round 3): a task with the file beside it, or a kept item in the Brain
        if !row.isFolder && acts.canEdit {
            Button { acts.askTask(row) } label: { Label("Make a task…", systemImage: "checklist") }
                .accessibilityIdentifier("drop-task")
            if desk.canBrain {
                Button { acts.keepInBrain(row) } label: { Label("Keep in your Brain", systemImage: "bookmark") }
                    .accessibilityIdentifier("drop-brain")
            }
            // a paper's photos (and its markscheme's) into the subject's question bank, as the laptop's Drop
            if desk.canBank && row.isPaperPhoto {
                let n = acts.sentWith(row).count
                Button { acts.askBank(row) } label: {
                    Label(n > 1 ? "Question bank (\(n) photos)…" : "Question bank…", systemImage: "graduationcap")
                }
                .accessibilityIdentifier("drop-bank")
            }
        }
        Menu { DropHomes(acts: acts, row: row) } label: { Label("Keep it in…", systemImage: "folder.badge.plus") }
            .accessibilityIdentifier("drop-keep")
            .disabled(!acts.canEdit)
        Button(role: .destructive) { desk.deleting = row } label: { Label("Delete…", systemImage: "trash") }
    }
}

/// The questions Drop asks and the files it shows over itself. They hang on the page that is in front (`on`): the list, or on an iPhone
/// the picked file's own page, since one asked from a page under another may not come up.
struct DropQuestions: ViewModifier {
    let acts: DropActs
    let on: Bool

    private var desk: DropDesk { acts.desk }

    private var bankTitle: String {
        guard let n = desk.banking?.count else { return "" }
        return n == 1 ? "Put this photo in the question bank" : "Put these \(n) photos in the question bank"
    }
    private var deleteTitle: String {
        guard let name = desk.deleting?.name else { return "" }
        return "Delete “\(name)”?"
    }
    private func shown<T>(_ which: ReferenceWritableKeyPath<DropDesk, T?>) -> Binding<Bool> {
        Binding(get: { on && desk[keyPath: which] != nil }, set: { if !$0 && on { desk[keyPath: which] = nil } })
    }
    private func item<T>(_ which: ReferenceWritableKeyPath<DropDesk, T?>) -> Binding<T?> {
        Binding(get: { on ? desk[keyPath: which] : nil }, set: { if on { desk[keyPath: which] = $0 } })
    }
    private var clearing: Binding<Bool> { Binding(get: { on && desk.clearing }, set: { if on { desk.clearing = $0 } }) }
    private var taskText: Binding<String> { Binding(get: { desk.taskText }, set: { desk.taskText = $0 }) }
    private var bankNote: Binding<String> { Binding(get: { desk.bankNote }, set: { desk.bankNote = $0 }) }

    func body(content: Content) -> some View {
        asks(content)
            .quickLookPreview(item(\.preview))
            .modelPage(item(\.solid))
    }

    // (in two parts: as one chain it took the compiler over 20 s, Dec 22 2026)
    private func asks(_ content: Content) -> some View {
        content
            .writtenAsk(bankTitle, isPresented: shown(\.banking), text: bankNote, placeholder: "Who they're from, which subject", id: "drop-bank-note",
                        message: "Claude puts the pages together into papers and markschemes and files each paper's questions. Running now shows how far it got.",
                        save: "Sort them", saveId: "drop-bank-go") { if let b = desk.banking { acts.toBank(b, desk.bankNote) } }
            .alert("Make a task from this file", isPresented: shown(\.makingTask)) {
                TextField("What to do", text: taskText)
                Button("Make the task") { [i = desk.makingTask] in if let i { acts.makeTask(i, desk.taskText) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Type it as you would in capture: \"by fri\" gives it a deadline. The file moves out of Drop, beside the task, and the task links it.")
            }
            .confirmationDialog(deleteTitle, isPresented: shown(\.deleting), titleVisibility: .visible) {
                Button("Delete", role: .destructive) { [i = desk.deleting] in if let i { acts.remove([i]) } }
            } message: {
                Text("It goes to the bin in this \(Device.name)'s Nexus folder (.trash), and away from your other devices when they sync.")
            }
            .confirmationDialog("Clear Drop?", isPresented: clearing, titleVisibility: .visible) {
                Button("Delete all \(desk.items.count)", role: .destructive) { acts.remove(desk.items) }
            } message: {
                Text("Everything in Drop goes to the bin in this \(Device.name)'s Nexus folder (.trash), and away from your other devices when they sync.")
            }
    }
}
