import SwiftUI
import UIKit

/// /task and /capture in the editor page, and its task chips (Dec 23 2026). The page has no form of its own for a task: it sends the
/// words so far, the capture box opens with them (the same lit dates, chips and field buttons as everywhere), and the page puts the
/// task's chip where the words were, or leaves the words when the box closes with nothing added.
extension RichEditor {
    private var store: NexusStore? { session?.board?.store ?? fieldStore }

    func askForTask(_ ask: Int, words: String, kind: String) {
        guard let store, let top = FilePicker.topController() else { call("rich.taskAnswer(\(ask), null)"); return }
        web.resignFirstResponder()
        var got: (id: String, title: String)?
        let sheet = CaptureSheet(start: NexusStore.CaptureStart(text: words), onAdded: { id, title in got = (id, title) }, asTask: kind == "task")
        let host = AskHost(rootView: AnyView(sheet.environment(store).tint(Theme.accent)))
        host.gone = { [weak self] in
            guard let self else { return }
            if let got {
                self.made[got.id] = words.isEmpty ? got.title : words
                self.watchForUndo()
                self.call("rich.taskAnswer(\(ask), \(RichEditor.lit(["ref": got.id, "label": got.title])))")
            } else {
                self.call("rich.taskAnswer(\(ask), null)")
            }
            if self.web.superview != nil { self.focus() }
        }
        top.present(host, animated: true)
    }

    /// A task's chip pressed: the task, over whatever is open. A task no longer in the data folder opens nothing.
    func openTask(_ id: String) {
        guard let store else { return }
        // the typing here ends first, so a box that saves when it ends has saved these words (a sheet over it doesn't end it)
        web.resignFirstResponder()
        RichEditor.openTask(id, store: store)
    }

    static func openTask(_ id: String, store: NexusStore) {
        guard store.task(id) != nil, let top = FilePicker.topController() else { return }
        let host = UIHostingController(rootView: TaskDetailView(taskId: id).environment(store).tint(Theme.accent))
        host.modalPresentationStyle = .formSheet
        top.present(host, animated: true)
    }

    /// Undo on the added bar takes the task away: its chip here is his words again.
    private func watchForUndo() {
        guard !made.isEmpty, let store else { return }
        withObservationTracking {
            _ = store.snapshot.loadedAt
            _ = store.toast?.change
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, let store = self.store else { return }
                if store.toast?.change == nil {
                    for (id, words) in self.made where store.task(id) == nil {
                        self.made[id] = nil
                        self.call("rich.untask(\(RichEditor.lit(id)), \(RichEditor.lit(words)))")
                    }
                }
                self.watchForUndo()
            }
        }
    }
}

/// Says when it has closed, however it was closed (Add, Cancel, a swipe down); a camera page over it is not a close.
private final class AskHost: UIHostingController<AnyView> {
    var gone: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        gone?()
        gone = nil
    }
}
