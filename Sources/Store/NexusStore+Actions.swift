import Foundation
import NexusCore

/// Actions, as on the laptop (nexus desktop/backend actions.rs, desktop/src/screens/Actions.tsx): what you did on every device, each
/// with Undo. The shared backend logs its own commands (a question's Done or Hard, bankMark…) and answers `action {id, words}`, which
/// the undo bar offers; this iPad's own task edits (TaskEditor's Change) are logged through `actionRecord`. Each device appends only
/// its own `actions/<device>.jsonl`, which sync carries like any file.
extension NexusStore {
    /// this device's log in the data folder
    static var actionsFile: String { "actions/\(Device.isPhone ? "iphone" : "ipad").jsonl" }

    /// The bar after a backend command Actions logged: what it did, with Undo (`first` shows it undone at once, before the backend
    /// answers; `after` shows the screen again once undone).
    func offerUndo(_ answer: JSONValue?, first: @escaping @MainActor () -> Void = {}, after: @escaping @MainActor () -> Void = {}) {
        guard let a = answer?["action"], let id = a["id"]?.string, let words = a["words"]?.string else { return }
        toast = Toast(message: words, action: ToastAction(label: "Undo", testId: "toast-undo-action", run: { [weak self] in
            first()
            Task { @MainActor in await self?.undoAction(id); after() }
        }))
    }

    /// Undo one action (yours from any device, or Claude's): the backend puts back just that change; the bar says what came back.
    @discardableResult
    func undoAction(_ id: String) async -> Bool {
        do {
            let r = try await Task.detached(priority: .userInitiated) { [folder = self.folder] in
                try SharedBackend.shared.call("actionUndo", [("id", .string(id))], folder: folder)
            }.value
            let paths = (r["paths"]?.array ?? []).compactMap(\.string)
            reload()
            didWrite(touched: paths + [Self.actionsFile])
            toast = Toast(message: r["words"]?.string ?? "Undone")
            TestTrace.note("UNDO done, wrote \(paths)")
            return true
        } catch {
            TestTrace.note("UNDO not done: \(error)")
            toast = Toast(message: "\(error)")
            return false
        }
    }

    /// This iPad's own edit (a tick, a rename… through TaskEditor), logged so Actions lists it; nothing waits on it. A folder move
    /// (a workstream to another group) isn't a change of lines, so it stays on the bar's own Undo only.
    func recordAction(_ c: Change) {
        guard c.moved == nil, snapshot.isDataFolder, snapshot.readOnlyReason == nil else { return }
        var head = c; head.also = []
        let all = [head] + c.also
        let files: [JSONValue] = all.filter { $0.before != $0.after }.map { x in
            .object([("path", .string(x.file)), ("before", x.before.isEmpty && x.created ? .null : .string(x.before)), ("after", .string(x.after))])
        }
        guard !files.isEmpty else { return }
        let words = c.message
        let key = toast?.id
        let job = Task.detached(priority: .utility) { [folder = self.folder] () -> String? in
            (try? SharedBackend.shared.call("actionRecord", [("words", .string(words)), ("files", .array(files))], folder: folder))?["id"]?.string
        }
        if let key { recorded[key] = job }
        Task { @MainActor in if await job.value != nil { didWrite(touched: [Self.actionsFile]) } }
    }

    /// The bar's own Undo of a recorded edit put it back here: Actions shows it undone too (`actionUndo` with `done`).
    func markRecordedUndone(_ toastId: UUID?) {
        guard let toastId, let job = recorded.removeValue(forKey: toastId) else { return }
        Task { @MainActor in
            guard let id = await job.value else { return }
            _ = try? await Task.detached(priority: .utility) { [folder = self.folder] in
                try SharedBackend.shared.call("actionUndo", [("id", .string(id)), ("done", .bool(true))], folder: folder)
            }.value
            didWrite(touched: [Self.actionsFile])
        }
    }
}
