import SwiftUI
import UIKit
import NexusCore

/// Smart reading on a board, as the laptop's board has it (nexus desktop/src/board/Board.tsx ReadingButton): a Syllabus button in
/// the bar of a board with a PDF printed on it puts ReadingPane (the same as beside a PDF) in the second pane, following the page
/// in view as the board moves (Dec 13: the iPad had it only beside a PDF, not on a board).
extension BoardController {
    var showingReading: Bool {
        guard let nav = split?.side as? UINavigationController else { return false }
        return nav.viewControllers.first is ReadingHost
    }

    /// the PDF printout most in view and its page there (from 0), as a path in the data folder
    func readingPageInView() -> (path: String, page: Int)? {
        let vis = visibleBoard
        var best: (path: String, page: Int, area: CGFloat)?
        for p in pdfs.values {
            guard let url = resolve(p.item.string("src")) else { continue }
            let rootPath = root.standardizedFileURL.path, full = url.standardizedFileURL.path
            guard full.hasPrefix(rootPath + "/") else { continue }
            let rel = String(full.dropFirst(rootPath.count + 1))
            for (i, f) in p.frames.enumerated() {
                let o = f.intersection(vis)
                guard !o.isNull else { continue }
                let area = o.width * o.height
                if best == nil || area > best!.area { best = (rel, i, area) }
            }
        }
        return best.map { ($0.path, $0.page) }
    }

    /// the Syllabus button, on a board with a PDF printed on it
    func readingBarButtons() -> [UIButton] {
        guard !isSidePane, split != nil, !pdfs.isEmpty else { return [] }
        let on = showingReading
        let b = extraButton("list.bullet.rectangle", on ? "Hide smart reading" : "Syllabus", tinted: on) { [weak self] in self?.toggleReading() }
        b.accessibilityIdentifier = "board-reading"
        b.toolTip = "Smart reading: the syllabus points and bank questions of the page in view"
        return [b]
    }

    func toggleReading() {
        guard let split, let store else { return }
        if showingReading {
            split.closeSide()
        } else {
            guard let at = readingPageInView() else { return }
            let follow = ReadingFollow(path: at.path, page: at.page)
            readingFollow = follow
            let host = ReadingHost(rootView: AnyView(BoardReadingPane(follow: follow, close: { [weak split, weak self] in
                split?.closeSide()
                self?.refreshExtraButtons()
            }).environment(store)))
            let nav = UINavigationController(rootViewController: host)
            nav.setNavigationBarHidden(true, animated: false)
            split.show(nav)
        }
        refreshExtraButtons()
    }

    /// the board moved: the pane follows the page in view (called from syncWorld; changes only when the page does)
    func readingFollowView() {
        guard let f = readingFollow, showingReading, let at = readingPageInView() else { return }
        if f.path != at.path { f.path = at.path }
        if f.page != at.page { f.page = at.page }
    }
}

/// The smart reading pane in Side by side (so the board knows its second pane is it).
final class ReadingHost: UIHostingController<AnyView> {}

/// The page the board shows now, for the pane beside it.
@Observable final class ReadingFollow {
    var path: String
    var page: Int
    init(path: String, page: Int) { self.path = path; self.page = page }
}

struct BoardReadingPane: View {
    let follow: ReadingFollow
    let close: () -> Void
    var body: some View {
        ReadingPane(path: follow.path, page: follow.page, close: close)
    }
}
