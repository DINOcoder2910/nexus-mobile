import UIKit
import NexusCore

/// Snip anything to a live board (Dec 15 2026, Roadmap i6emuw0j; the laptop's src/board/SnipBar.tsx and backend snip.rs).
/// Ctrl+Alt+S on the laptop clips part of its screen into a board of its own in `notebooks/Snips`; it opens here by itself
/// (SnipArrival) and both write on it live. On a snip's board the scissors in the top row hold what to do with it, always with the
/// writing on the picture: Translate (TranslateSheet, the words in it), Share (the system's sheet: Copy, Save Image, Messages, WhatsApp, AirDrop), Copy as picture, Move to a
/// notebook, and Sort it, which hands the picture to the one sorter (SortIt.run, as the Capture box's photos) to file it.
extension BoardController {
    static let snipsFolder = "notebooks/Snips/"
    var isSnip: Bool { path.hasPrefix(Self.snipsFolder) && path.lowercased().hasSuffix(".board") }
    private var snipName: String { String((path as NSString).lastPathComponent.dropLast(6)) }

    func snipBarButtons() -> [UIButton] {
        guard isSnip, !isSidePane else { return [] }
        let share = UIAction(title: "Share…", subtitle: "Copy, Save Image, Messages, WhatsApp, AirDrop", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.shareSnip() }
        share.accessibilityIdentifier = "snip-share"
        let copy = UIAction(title: "Copy as picture", subtitle: "Paste it anywhere, or onto another board", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.copySnip() }
        copy.accessibilityIdentifier = "snip-copy"
        let move = UIMenu(title: "Move to", image: UIImage(systemName: "folder"), children: [
            UIDeferredMenuElement.uncached { [weak self] done in done(self?.snipMoveItems() ?? []) },
        ])
        let sort = UIAction(title: "Sort it", subtitle: "Nexus's sorter files it where it belongs", image: UIImage(systemName: "sparkles")) { [weak self] _ in self?.sortSnip() }
        sort.accessibilityIdentifier = "snip-sort"
        let translate = UIAction(title: "Translate", subtitle: "The words in it, in another language", image: UIImage(systemName: "character.bubble")) { [weak self] _ in self?.translateSnip() }
        translate.accessibilityIdentifier = "snip-translate"
        let b = extraButton("scissors", "Snip", tinted: true, menu: UIMenu(title: "Snip", children: [share, copy, translate, move, sort]))
        b.accessibilityIdentifier = "board-snip"
        b.toolTip = "Snip: share it, copy it, translate it, move it or sort it"
        return [b]
    }

    /// The board as a picture with the writing on it (what is drawn is saved first).
    private func snipPicture() -> UIImage? {
        saveNow()
        guard let img = BoardExport.png(root: root, path: path) else { toast("There is nothing on this snip yet."); return nil }
        return img
    }

    func shareSnip() {
        guard let img = snipPicture() else { return }
        let vc = UIActivityViewController(activityItems: [img], applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.maxX - 120, y: view.safeAreaInsets.top + 44, width: 1, height: 1)
        }
        present(vc, animated: true)
    }

    func copySnip() {
        guard let img = snipPicture() else { return }
        UIPasteboard.general.image = img
        // 3 s, as the bank's note: 1.4 s was gone before a cold CI simulator came back from the menu's tap (train 16+17).
        // UI checks (-NexusTestSlowToast) keep it 12 s, as the Undo bar.
        toast("Copied as a picture", hold: ProcessInfo.processInfo.arguments.contains("-NexusTestSlowToast") ? 12 : 3)
    }

    func translateSnip() {
        guard let img = snipPicture() else { return }
        TranslateSheet.show(.picture(img), in: view.window, store: store ?? AppServices.store)
    }

    /// The notebooks to move it to: the ones moved into lately first, then every top-level notebook (Snips itself left out).
    func snipMoveItems() -> [UIMenuElement] {
        guard let store else { return [] }
        let here = String(Self.snipsFolder.dropLast())
        let tops = store.notebooks().filter { $0.path != here }
        let recent = MovePlaces.list(root).filter { $0 != here && $0 != BoardFormat.notebooks }
        let names = Dictionary(tops.flatMap(\.allNotebooks).map { ($0.path, $0.name) }, uniquingKeysWith: { a, _ in a })
        var out: [UIMenuElement] = []
        let lately = recent.prefix(4).compactMap { p in names[p].map { n in UIAction(title: n, image: UIImage(systemName: "clock")) { [weak self] _ in self?.moveSnip(into: p, name: n) } } }
        if !lately.isEmpty { out.append(UIMenu(title: "Lately", options: .displayInline, children: lately)) }
        out.append(UIMenu(options: .displayInline, children: tops.map { nb in
            let a = UIAction(title: nb.name, image: UIImage(systemName: "book.closed")) { [weak self] _ in self?.moveSnip(into: nb.path, name: nb.name) }
            a.accessibilityIdentifier = "snip-move-to"
            return a
        }))
        return out
    }

    /// Closes the board (it saves), moves its folder into `nb`, and opens it again there.
    func moveSnip(into nb: String, name: String) {
        guard let store else { return }
        let from = path, root = self.root
        let base = snipName
        close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            let dir = root.appendingPathComponent(nb, isDirectory: true)
            let n = BoardFormat.freeName(base, taken: NotebookActions.names(in: dir), suffix: ".board")
            let to = nb + "/" + n
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: root.appendingPathComponent(from, isDirectory: true), to: dir.appendingPathComponent(n, isDirectory: true))
            } catch {
                store.toast = .init(message: "Couldn't move the snip: \(error.localizedDescription)")
                return
            }
            RecentBoards.renamed(from, to)
            MovePlaces.add(nb)
            store.boardsChanged(listChanged: true)
            store.openBoard = .init(path: to, focus: nil)
            store.toast = .init(message: "Moved to \(name)")
        }
    }

    func sortSnip() {
        guard let img = snipPicture() else { return }
        toast("Sorting it…", hold: 3)
        let root = self.root
        Task { @MainActor [weak self] in
            let o = await SortIt.run(words: "", photo: img, voice: false, folder: root)
            let said = o.problem ?? (o.filed.isEmpty ? (o.say.isEmpty ? "Kept in your Brain" : o.say) : o.filed.joined(separator: " · "))
            self?.toast(said, hold: 4)
        }
    }
}
