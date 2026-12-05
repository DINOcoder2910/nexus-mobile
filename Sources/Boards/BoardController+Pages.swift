import UIKit
import NexusCore

// Pages (as the laptop's Pages column, nexus desktop/src/board/pages.tsx, and OneNote's page list): the boards of this board's
// notebook folder in the notebook's order, from the title menu, each with its picture and when it was last edited, this one ticked;
// Next page and Previous page, also on a keyboard (⌃⇟ and ⌃⇞, the laptop's Ctrl+PageDown and Ctrl+PageUp); New page.

extension BoardController {
    /// This board's notebook folder, when it is in one.
    var pagesFolder: String? {
        let dir = (path as NSString).deletingLastPathComponent
        return dir == BoardFormat.notebooks || dir.hasPrefix(BoardFormat.notebooks + "/") ? dir : nil
    }

    /// The boards beside this one (one listing of its folder, notebook.json's order then by name); [] outside notebooks.
    var siblingBoards: [Notebook.BoardRef] {
        guard let dir = pagesFolder else { return [] }
        return Notebook.level(root, dir).boards
    }

    /// The board `by` places after (1) or before (-1) this one, or nil at either end.
    func siblingBoard(_ by: Int) -> Notebook.BoardRef? {
        let s = siblingBoards
        guard let i = s.firstIndex(where: { $0.path == path }), s.indices.contains(i + by) else { return nil }
        return s[i + by]
    }

    /// Opens another board in this one's place (saved first), as New page does; in the side pane or over a link, with a way back.
    func goToBoard(_ rel: String) {
        guard rel != path, !replay else { return }
        saveNow()
        let pushed = navigationController.map { $0.viewControllers.first !== self } ?? false
        if isSidePane || pushed, navigationController != nil {
            openBoard(rel, end: nil)
        } else if let store {
            store.openBoard = .init(path: rel, focus: nil)
        } else if navigationController != nil {
            openBoard(rel, end: nil) // (no store to change the main board through: over this one, with a way back)
        } else {
            toast("Couldn't open \(((rel as NSString).lastPathComponent as NSString).deletingPathExtension)")
        }
    }

    func goToSibling(_ by: Int) {
        if let b = siblingBoard(by) { goToBoard(b.path) } else { toast(by > 0 ? "This is the last page" : "This is the first page") }
    }

    /// The title menu's Pages: read when it opens, so a board made meanwhile is there.
    func pagesMenu() -> UIMenu {
        UIMenu(title: "Pages", image: UIImage(systemName: "doc.on.doc"), children: [
            UIDeferredMenuElement.uncached { [weak self] done in done(self?.pagesItems() ?? []) },
        ])
    }

    func pagesItems() -> [UIMenuElement] {
        let all = siblingBoards
        var nav: [UIMenuElement] = []
        if let n = siblingBoard(1) {
            nav.append(UIAction(title: "Next page", subtitle: n.name, image: UIImage(systemName: "chevron.down")) { [weak self] _ in self?.goToBoard(n.path) })
        }
        if let p = siblingBoard(-1) {
            nav.append(UIAction(title: "Previous page", subtitle: p.name, image: UIImage(systemName: "chevron.up")) { [weak self] _ in self?.goToBoard(p.path) })
        }
        if !readOnly {
            nav.append(UIAction(title: "New page", image: UIImage(systemName: "doc.badge.plus")) { [weak self] _ in self?.newPage() })
        }
        let rows: [UIMenuElement] = all.map { b in
            let url = root.appendingPathComponent(b.path, isDirectory: true)
            let edited = boardLastEdited(url).map { "Edited " + $0.formatted(.relative(presentation: .named)) }
            return UIAction(title: b.name, subtitle: edited, image: pagePicture(url), state: b.path == path ? .on : .off) { [weak self] _ in
                self?.goToBoard(b.path)
            }
        }
        return [UIMenu(options: .displayInline, children: nav), UIMenu(options: .displayInline, children: rows)]
    }

    /// "3 of 12": where this board is among its notebook folder's pages (the bar's page arrows); nil outside notebooks.
    var pagePlace: (at: Int, of: Int)? {
        let s = siblingBoards
        guard let i = s.firstIndex(where: { $0.path == path }) else { return nil }
        return (i + 1, s.count)
    }

    /// The title menu's Recent: the boards opened last anywhere (RecentBoards, as the sidebar's), this one left out, so a Physics
    /// paper is one tap from Chemistry notes without closing the board (Dec 5 2026 review).
    func recentMenu() -> UIMenu? {
        var rows: [UIMenuElement] = []
        for rel in RecentBoards.list(root) where rel != path && rows.count < 5 {
            let name: String = ((rel as NSString).lastPathComponent as NSString).deletingPathExtension
            let place: String = ((rel as NSString).deletingLastPathComponent as NSString).lastPathComponent
            let pic: UIImage? = pagePicture(root.appendingPathComponent(rel, isDirectory: true))
            rows.append(UIAction(title: name, subtitle: place, image: pic) { [weak self] _ in self?.goToBoard(rel) })
        }
        guard !rows.isEmpty else { return nil }
        return UIMenu(title: "Recent", image: UIImage(systemName: "clock.arrow.circlepath"), children: rows)
    }

    /// A board's picture (thumb.png), small enough for a menu row; nil when it has none.
    func pagePicture(_ board: URL) -> UIImage? {
        guard let img = UIImage(contentsOfFile: board.appendingPathComponent(BoardThumb.file).path) else { return nil }
        return img.preparingThumbnail(of: CGSize(width: 40, height: 30))?.withRenderingMode(.alwaysOriginal)
    }
}
