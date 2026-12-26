import SwiftUI
import UIKit
import NexusCore

/// What the Contents list shows; read again after each save and where he looks after each scroll, not as things move.
@MainActor @Observable
final class BoardContentsList {
    var sections: [BoardContents.Row] = []
    var loose: [BoardContents.Row] = []
    var here: String?
    var printouts = false
    @ObservationIgnored var panel: UIViewController?
    @ObservationIgnored var observer: NSObjectProtocol?

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
}

/// Contents (nexus desktop/src/board/contentspanel.tsx): the sections with what is in each, and what is in none; a tap goes there.
/// Beside the board on the iPad, a sheet on the iPhone.
struct BoardContentsPanel: View {
    static let width: CGFloat = 300
    let list: BoardContentsList
    let beside: Bool
    let onGo: (BoardContents.Row) -> Void
    let onPrintouts: () -> Void
    let onClose: () -> Void
    @State private var query = ""
    @State private var shut = Set<String>()

    private struct Line: Identifiable { var row: BoardContents.Row; var deep: Int; var id: String { row.id } }
    private func lines(_ rows: [BoardContents.Row], _ deep: Int = 0) -> [Line] {
        rows.flatMap { r -> [Line] in
            let open: Bool = !query.isEmpty || !shut.contains(r.id)
            return [Line(row: r, deep: deep)] + (open ? lines(r.kids ?? [], deep + 1) : [])
        }
    }

    var body: some View {
        let inside: [Line] = lines(BoardContents.filtered(list.sections, query)), loose: [Line] = lines(BoardContents.filtered(list.loose, query))
        VStack(spacing: 0) {
            HStack {
                Text("Contents").font(.nx(.headline))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.nx(.callout, .medium)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Close Contents").accessibilityIdentifier("contents-close")
            }
            .padding(.leading, 16).padding(.trailing, 4).padding(.top, beside ? 4 : 12)
            TextField("Find on this board", text: $query)
                .textFieldStyle(.roundedBorder).padding(.horizontal, 16).padding(.bottom, 8)
                .accessibilityIdentifier("contents-find")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(inside) { line($0) }
                    if !loose.isEmpty {
                        if !inside.isEmpty { Text("Not in a section").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4) }
                        ForEach(loose) { line($0) }
                    }
                    if inside.isEmpty, loose.isEmpty {
                        Text(query.isEmpty ? "Sections, words, printouts and boards on this board are listed here." : "Nothing matches “\(query)”.")
                            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(16)
                    }
                    if list.printouts {
                        Button(action: onPrintouts) {
                            Label("Pages of the printouts", systemImage: "doc.richtext").font(.nx(.subheadline)).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).padding(.horizontal, 16).padding(.top, 8).accessibilityIdentifier("contents-printouts")
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .background(Kit.page)
    }

    private func line(_ l: Line) -> some View {
        let r: BoardContents.Row = l.row, section: Bool = r.kids != nil, here: Bool = list.here == r.id
        return HStack(spacing: 0) {
            if section, !(r.kids ?? []).isEmpty {
                Button { if shut.contains(r.id) { shut.remove(r.id) } else { shut.insert(r.id) } } label: {
                    Image(systemName: "chevron.right").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
                        .rotationEffect(.degrees(shut.contains(r.id) && query.isEmpty ? 0 : 90)).frame(width: 32, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(shut.contains(r.id) ? "Show what is in \(r.title)" : "Hide what is in \(r.title)")
            } else {
                Color.clear.frame(width: 32, height: 1)
            }
            Button { onGo(r) } label: {
                HStack(spacing: 8) {
                    if section {
                        Circle().fill(Color(uiColor: SectionLook.hue(r.color.flatMap { CardColor(rawValue: $0) }))).frame(width: 9, height: 9)
                    } else {
                        Image(systemName: Self.symbol(r.type)).font(.nx(.caption)).foregroundStyle(Kit.muted).frame(width: 16)
                    }
                    Text(r.title).font(.nx(.subheadline, section ? .semibold : .regular)).lineLimit(2).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("contents-row").accessibilityLabel(r.title)
            .accessibilityAddTraits(here ? .isSelected : [])
        }
        .padding(.leading, CGFloat(min(l.deep, 4)) * 16)
        .background(here ? Kit.hover : Color.clear)
    }

    static func symbol(_ type: String) -> String {
        switch type {
        case "image": return "photo"
        case "pdf": return "doc.richtext"
        case BoardCards.type: return "note.text"
        case BoardOnBoard.type: return "rectangle.on.rectangle"
        case MindMap.type: return "point.3.connected.trianglepath.dotted"
        case "tool": return "function"
        default: return "text.alignleft"
        }
    }
}

extension BoardController {
    func contentsAction() -> UIAction {
        let a = UIAction(title: "Contents", image: UIImage(systemName: "list.bullet"), state: contentsList != nil ? .on : .off) { [weak self] _ in self?.toggleBoardContents() }
        a.accessibilityIdentifier = "contents-btn"
        return a
    }

    /// Everything on the board that has a name, as it lies now.
    func boardThings() -> [BoardContents.Thing] {
        content.items.compactMap { it in
            guard !BoardLinks.isLink(it), it.type != "mark" else { return nil }
            let r: CGRect = box(of: it)
            let section: Bool = BoardSections.isSection(it)
            let b: BoardSections.Box = section ? BoardSections.box(it) : .init(Double(r.minX), Double(r.minY), Double(r.maxX), Double(r.maxY))
            let title: String
            switch it.type {
            case "text": title = BoardContents.blockTitle(content.texts[it.id] ?? "")
            case BoardSections.type: title = BoardSections.title(it)
            case BoardCards.type: title = cards.notes[it.id]?.title ?? ""
            case BoardOnBoard.type: title = BoardOnBoard.name(it.src)
            case MindMap.type: title = MindMap.root(it).map { MindMap.pieces($0.text).map(\.text).joined() } ?? ""
            case "pdf": title = (((it.src ?? "") as NSString).lastPathComponent as NSString).deletingPathExtension
            default: title = it.string("title") ?? ""
            }
            return .init(id: it.id, type: it.type, title: title, box: b, color: it.string("color"))
        }
    }

    private func readContents(_ l: BoardContentsList) {
        let things: [BoardContents.Thing] = boardThings()
        let homes: [String: String] = BoardSections.homes(things.map { .init(id: $0.id, box: $0.box, section: $0.type == BoardSections.type) })
        let t = BoardContents.tree(things, homes: homes)
        l.sections = t.sections
        l.loose = t.loose
        l.printouts = !pdfs.isEmpty
        contentsLook()
    }

    /// The view came to rest: the section he looks at is marked.
    func contentsLook() {
        guard let l = contentsList else { return }
        let v: CGRect = visibleBoard, now: String? = BoardContents.lookedAt(l.sections, view: .init(Double(v.minX), Double(v.minY), Double(v.maxX), Double(v.maxY)))
        if l.here != now { l.here = now }
    }

    func toggleBoardContents() { if contentsList == nil { openBoardContents() } else { closeBoardContents() } }

    private func openBoardContents() {
        guard !replay, contentsList == nil, presentedViewController == nil else { return }
        if writing != nil { endWriting() }
        if cards.list != nil { closeCardsList() } // (it stands in the same place)
        let l = BoardContentsList(), beside: Bool = !Device.isPhone && view.bounds.width >= 700
        contentsList = l
        readContents(l)
        l.observer = NotificationCenter.default.addObserver(forName: BoardController.savedNote, object: self, queue: .main) { [weak self, weak l] _ in
            MainActor.assumeIsolated { if let l { self?.readContents(l) } }
        }
        let words = BoardContentsPanel(list: l, beside: beside, onGo: { [weak self] r in
            guard let self else { return }
            if !beside { self.closeBoardContents() }
            self.goTo(r.id)
        }, onPrintouts: { [weak self] in
            guard let self else { return }
            guard !beside, self.presentedViewController != nil else { self.showContents(from: self.bar.pagePill); return }
            self.contentsList = nil
            self.dismiss(animated: true) { self.showContents(from: self.bar.pagePill) }
        }, onClose: { [weak self] in self?.closeBoardContents() })
        if beside {
            if toolPanel != nil { closeToolPanel() }
            let host = UIHostingController(rootView: words.tint(Theme.accent))
            l.panel = host
            addChild(host)
            host.view.backgroundColor = Kit.ui.page
            host.view.layer.shadowColor = UIColor.black.cgColor
            host.view.layer.shadowOpacity = 0.12
            host.view.layer.shadowRadius = 10
            host.view.layer.shadowOffset = .zero
            view.addSubview(host.view)
            view.bringSubviewToFront(bar)
            host.didMove(toParent: self)
            placeFinders()
        } else {
            let sheet = CardsSheet(rootView: AnyView(words.tint(Theme.accent)))
            sheet.onGone = { [weak self] in self?.contentsList = nil; self?.bar.refresh() }
            sheet.sheetPresentationController?.detents = [.medium(), .large()]
            sheet.sheetPresentationController?.prefersGrabberVisible = true
            present(sheet, animated: true)
        }
        bar.refresh()
    }

    func closeBoardContents() {
        guard let l = contentsList else { return }
        contentsList = nil
        if let p = l.panel {
            p.willMove(toParent: nil)
            p.view.removeFromSuperview()
            p.removeFromParent()
        } else if presentedViewController is CardsSheet { dismiss(animated: true) }
        placeFinders()
        bar.refresh()
    }

    /// The panel and the minimap where the view has them now.
    func placeFinders() {
        if let v = contentsList?.panel?.view {
            let f = CGRect(x: view.bounds.width - BoardContentsPanel.width, y: topInset, width: BoardContentsPanel.width, height: max(0, view.bounds.height - topInset))
            if v.frame != f { v.frame = f }
        }
        placeMinimap()
    }

    /// To a thing on the board: all of it on screen, never closer than its own size. One in a folded section: to that section.
    func goTo(_ id: String) {
        var id: String = id
        var home: String? = sectionHomes[id]
        while let h = home { if sections.shut.contains(h) { id = h }; home = sectionHomes[h] }
        guard let it = content.items.first(where: { $0.id == id }) else { return }
        let b: CGRect = box(of: it), top: CGFloat = topInset
        let covered: CGFloat = contentsList?.panel == nil ? cardsListWidth : BoardContentsPanel.width
        let room = CGSize(width: max(120, view.bounds.width - covered - 48), height: max(120, view.bounds.height - top - 72))
        // (a long printout: its width, from its top)
        let long: Bool = b.height > b.width * 3
        let fit: CGFloat = long ? room.width / max(b.width, 1) : min(room.width / max(b.width, 1), room.height / max(b.height, 1))
        let z: CGFloat = min(1, max(canvas.minimumZoomScale, 0.1, fit))
        canvas.zoomScale = z
        updateContentSize()
        let y: CGFloat = long ? b.minY - (top + 24) / z : b.midY - (top + (view.bounds.height - top) / 2) / z
        scroll(toBoard: CGPoint(x: b.midX - (view.bounds.width - covered) / 2 / z, y: y))
        sharpenText()
        contentsLook()
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }
}
