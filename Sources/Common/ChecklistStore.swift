import Foundation
import NexusCore

/// Checklists he keeps, in the store (NexusCore Checklists.swift has the rules): his lists, one added to a task from any screen, one
/// saved, changed or deleted, each with Undo on the bar.
extension NexusStore {
    private var checklistFolder: ChecklistFolder { ChecklistFolder(editor) }

    /// His lists, read from `checklists/` as it is now; the starters while he has none. Asked again after every read of the folder,
    /// which a sync that brought files is too.
    func checklists() -> [Checklist] {
        _ = filesRead
        _ = notebooksVersion
        return checklistFolder.lists()
    }

    func checklist(_ name: String?) -> Checklist? {
        guard let name else { return nil }
        return checklists().first { Checklists.same($0.name, name) }
    }

    /// Adds a list to a task as subtasks, in one edit with one Undo. What the task has at its top level already is left alone.
    func addChecklist(_ name: String, to t: NexusTask) {
        guard let list = checklist(name) else { problem = ChecklistFolder.Failure.gone(name).description; return }
        guard let now = task(t.id) else { return }
        let plan = Checklists.addPlan(list.items, has: snapshot.children(of: now).map(\.title))
        let words = Checklists.addedWords(list.name, added: plan.added.filter { $0.depth == 0 }.count, skipped: plan.skipped)
        guard !plan.added.isEmpty else { toast = Toast(message: words); return }
        let day = today
        together(words, [{ try $0.addItems(plan.added, under: now, in: $1, today: day, message: words) }])
    }

    /// A captured line with a list picked: the task, its typed subtasks and the list's items as one step with one Undo.
    func addParsed(_ p: CaptureParsed, list: Checklist, workstream: String?, parent: NexusTask?, due: String?, plan: [PlanEntry], key: Bool,
                   est: String?) -> (id: String, subs: Int)? {
        let file = parent?.file ?? self.workstream(workstream)?.tasksFile ?? "inbox.yaml"
        let place = parent.map { "“\($0.text)”" } ?? self.workstream(workstream)?.name ?? "the Inbox"
        let words = Added.words(p.title, place) + " with \(list.name)"
        let day = today
        var made: (id: String, subs: Int)?
        together(words, [{ editor, s in
            let got = try editor.addCaptured(p, list: list.items, to: file, parent: parent, due: due, plan: plan, key: key, est: est,
                                             in: s, today: day, message: words)
            made = (got.id, got.subs)
            return got.change
        }])
        if let id = made?.id {
            toast?.action = ToastAction(label: "Open", testId: "toast-added-open") { [weak self] in self?.openTaskId = id }
        }
        return made
    }

    /// Saves a list; `was` is the one being edited (another name renames it), `replace` writes over one he has. What went wrong, or nil.
    func saveChecklist(_ name: String, _ items: [Checklist.Item], was: String? = nil, replace: Bool = false) -> String? {
        changeChecklists { try $0.save(name, items, was: was, replace: replace) }
    }

    func deleteChecklist(_ name: String) -> String? { changeChecklists { try $0.delete(name) } }

    private func changeChecklists(_ make: (ChecklistFolder) throws -> Change) -> String? {
        if let why = snapshot.readOnlyReason { return why }
        do {
            let c = try make(checklistFolder)
            reload()
            // (`list`: the other windows look at the folder's files again, not only at the tasks)
            didWrite(listChanged: true, touched: c.paths)
            if c.before != c.after || !c.also.isEmpty { toast = Toast(message: c.message, change: c) }
            return nil
        } catch {
            return (error as? ChecklistFolder.Failure)?.description ?? "Couldn't save it: \(error.localizedDescription)"
        }
    }
}
