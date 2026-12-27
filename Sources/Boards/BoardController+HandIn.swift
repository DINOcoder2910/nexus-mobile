import SwiftUI
import UIKit
import NexusCore

/// Hand in… from an open board (HandInSheet.swift). The shared core reads and writes the board's files while this app has the board open:
/// what isn't saved yet is saved first, and once the matching is in board.json this board takes it in, so its own next save has it.
extension BoardController {
    /// The board menu's row: only on a board of the data folder, and with a core that has it. Asked away from the main thread, as the
    /// core may be at work.
    func handInItem() -> UIMenuElement? {
        guard !replay, !path.isEmpty, pensRoot != nil else { return nil }
        if HandInModel.known == true { return handInAction() }
        let folder = root
        return UIDeferredMenuElement.uncached { done in
            Task { @MainActor [weak self] in
                let has: Bool = await HandInModel.there(folder)
                done(has ? [self?.handInAction()].compactMap { $0 } : [])
            }
        }
    }

    private func handInAction() -> UIAction {
        let a = UIAction(title: "Hand in…", image: UIImage(systemName: "checklist")) { [weak self] _ in self?.handIn() }
        a.accessibilityIdentifier = "board-hand-in"
        return a
    }

    func handIn() {
        guard presentedViewController == nil, !opening, !inkComing else { return }
        saveOpenCard()
        endMapTyping()
        endWriting()
        saveNow()
        guard !dirty else { return } // (it said why it couldn't save)
        let m = HandInModel(root: root, path: path, store: store)
        m.onKept = { [weak self] in _ = self?.takeKeptMatching() }
        let host = UIHostingController(rootView: HandInSheet(m: m).tint(Theme.accent))
        host.modalPresentationStyle = Device.isPhone ? .pageSheet : .formSheet
        host.preferredContentSize = CGSize(width: 1000, height: 820)
        present(host, animated: true)
    }

    /// board.json has the matching now. The rest of what this board holds, its unsaved ink with it, stays as it is; false when something
    /// else in board.json changed too (the next look at the files reads that, and a save merges it: LiveBoard.reconcile).
    @discardableResult func takeKeptMatching() -> Bool {
        guard !readOnly else { return false }
        settleSave()
        let stamp = fileStamps()["board.json"]
        guard let had = content.metaOnDisk, let mine = content.meta,
              let text = try? String(contentsOf: boardURL.appendingPathComponent("board.json"), encoding: .utf8),
              let disk = try? JSONValue.parse(text), disk.setting("handIn", nil) == had.setting("handIn", nil) else { return false }
        content.meta = LiveBoard.mergeMeta(base: had, theirs: disk, mine: mine)
        content.metaOnDisk = disk
        stamps["board.json"] = stamp
        return true
    }

    /// Only the matching changed since the last look (kept from here, or on the laptop): taken in without reading the board again, so
    /// the ink and its Undo stay as they are.
    func takeOutsideMatching(_ now: [String: String]) -> Bool {
        let changed = Set(now.keys).union(stamps.keys).filter { now[$0] != stamps[$0] }
        return changed == ["board.json"] && takeKeptMatching()
    }
}
