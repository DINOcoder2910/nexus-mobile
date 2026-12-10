import Foundation
import NexusCore

/// The one bar every add ends on (Dec 10, the laptop's desktop/src/added.ts; flow map 6): where it went, Open, and Undo that takes
/// just that one thing out again. The + sheet's task, idea and Keep, Drop's Make the task, Mail's Add the task and the Ideas box all
/// end here. Ideas are added one line at a time through the shared backend's `ideaAdd` (flow map 5), never the file written whole,
/// so a Roadmap change another device makes at the same moment can't park the add in a conflict copy.
@MainActor
enum Added {
    /// `Added “Read ch 4” to Chemistry`
    nonisolated static func words(_ what: String, _ place: String) -> String {
        let t = what.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let cut = t.count > 48 ? String(t.prefix(47)) + "…" : t
        return cut.isEmpty ? "Added to \(place)" : "Added “\(cut)” to \(place)"
    }

    /// A task just made (the backend's `capture`, or the like): Open shows it, Undo deletes it again; `undoAlso` puts back what came
    /// with it (Drop: the file back into Drop; Mail: the mail's flag), `after` shows the screen again.
    static func task(_ store: NexusStore, id: String?, title: String, place: String, words said: String? = nil,
                     undoAlso: (@MainActor () -> Void)? = nil, after: (@MainActor () -> Void)? = nil) {
        var toast = NexusStore.Toast(message: said ?? words(title, place))
        guard let id else { store.toast = toast; return }
        let folder = store.folder
        toast.action = .init(label: "Open", testId: "toast-added-open") {
            store.reload()
            if store.task(id) != nil { store.openTaskId = id }
        }
        toast.also = .init(label: "Undo", testId: "toast-added-undo") {
            Task { @MainActor in
                do {
                    _ = try await Task.detached(priority: .userInitiated) {
                        try SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("delete", .bool(true))], folder: folder)
                    }.value
                    undoAlso?()
                    store.reload()
                    store.didWrite(listChanged: true)
                    after?()
                    store.toast = NexusStore.Toast(message: "Took back “\(title)”")
                } catch {
                    store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
                }
            }
        }
        store.toast = toast
    }

    /// One idea onto nexus-ideas.yaml through `ideaAdd` (one line at the end; `file`: a Capture/… photo; `screen`: app feedback)
    /// -> its id and the words kept; throws what the backend said (a list laid out some other way, a backend without it).
    static func line(_ text: String, store: NexusStore, file: String? = nil, screen: String? = nil) throws -> (id: String, text: String)? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty, file != nil { t = screen != nil ? "Screenshot" : "Photo" }
        guard !t.isEmpty else { return nil }
        var args: [(String, JSONValue)] = [("text", .string(t)), ("from", .string(Device.name)), ("edited", .string(Ideas.stamp()))]
        if let file { args.append(("file", .string(file))) }
        if let screen { args.append(("feedback", .bool(true))); args.append(("screen", .string(screen))) }
        let r = try SharedBackend.shared.call("ideaAdd", args, folder: store.folder)
        store.didWrite(touched: [Ideas.file])
        guard let id = r["id"]?.string else { return nil }
        return (id, t)
    }

    /// `line`, with the problem shown when it couldn't be added -> nil
    static func addIdea(_ text: String, store: NexusStore, file: String? = nil, screen: String? = nil) -> (id: String, text: String)? {
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { store.problem = "Ideas are in the data folder: open it to add one."; return nil }
        do { return try line(text, store: store, file: file, screen: screen) }
        catch {
            store.problem = "The idea wasn't saved: " + ((error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
            return nil
        }
    }

    /// An idea just added: Undo takes that one entry out (`ideaRemove`), the rest of the list as it is.
    static func idea(_ store: NexusStore, id: String, text: String, place: String = "Ideas", after: (@MainActor () -> Void)? = nil) {
        var toast = NexusStore.Toast(message: words(text, place))
        let folder = store.folder
        toast.action = .init(label: "Undo", testId: "toast-added-undo") {
            do {
                _ = try SharedBackend.shared.call("ideaRemove", [("id", .string(id))], folder: folder)
                store.didWrite(touched: [Ideas.file])
                after?()
                store.toast = NexusStore.Toast(message: "Took back “\(text)”")
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
        }
        store.toast = toast
    }

    /// Something kept in the Brain (one file in brain/, a photo beside it): Undo takes it out the way the laptop does (`brainRemove`,
    /// which keeps it restorable), or removes the files it wrote when the backend here can't.
    static func kept(_ store: NexusStore, id: String, title: String, paths: [String]) {
        var toast = NexusStore.Toast(message: words(title, "your Brain"))
        let folder = store.folder
        toast.action = .init(label: "Undo", testId: "toast-added-undo") {
            if (try? SharedBackend.shared.call("brainRemove", [("id", .string(id))], folder: folder)) == nil {
                for p in paths { try? FileManager.default.removeItem(at: folder.appendingPathComponent(p)) }
            }
            store.didWrite(listChanged: true, touched: paths)
            store.toast = NexusStore.Toast(message: "Took back “\(title)”")
        }
        store.toast = toast
    }
}
