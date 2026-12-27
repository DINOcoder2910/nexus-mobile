import SwiftUI
import UIKit
import UniformTypeIdentifiers
import NexusCore

/// View › Cards: the Brain's cards beside the board, to put on it. On the iPad a panel at its right, from which a card is dragged to its
/// place or tapped onto the middle; on the iPhone, and on a narrow board, a sheet of half the screen, gone once a card is chosen.
@MainActor
final class CardsList {
    let finder: CardFinder
    let read = Turn()
    /// nil while it is a sheet
    var panel: UIViewController?
    init(folder: URL) { finder = CardFinder(folder: folder, limit: 100) }

    /// Counts up when cards or their boards changed: the list is read again.
    @MainActor @Observable
    final class Turn { var turn = 0 }

    static let width: CGFloat = 300
    /// a board narrower than this has it as a sheet
    static let least: CGFloat = 700
}

struct CardsPanel: View {
    @State var finder: CardFinder
    let read: CardsList.Turn
    /// the board is beside it: a row can be dragged there
    let beside: Bool
    let onPick: (CardNote) -> Void
    let onNew: (String) -> Void
    let onClose: () -> Void

    private struct Asked: Equatable { var q: String; var turn: Int }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Cards").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                icon("plus", "New card", "cards-panel-new") { onNew(finder.words) }
                icon("xmark", "Close the cards", "cards-panel-close", onClose)
            }
            .padding(EdgeInsets(top: beside ? 4 : 14, leading: 16, bottom: 0, trailing: 4))
            TextField("Find a card", text: $finder.q)
                .textFieldStyle(.kit)
                .submitLabel(.search)
                .accessibilityIdentifier("cards-panel-find")
                .padding(EdgeInsets(top: 2, leading: 14, bottom: 8, trailing: 14))
            ScrollView {
                VStack(spacing: 0) {
                    BrainCardRows(cards: finder.found) { c in row(c) }
                    if finder.asked, finder.found.isEmpty {
                        Text(finder.words.isEmpty ? "No cards yet. Press + to make one: it is kept in your Brain." : "No card says that.")
                            .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                            .accessibilityIdentifier("cards-panel-empty")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Kit.page)
        .task(id: Asked(q: finder.q, turn: read.turn)) { await finder.find() }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { n in
            let touched: [String]? = n.userInfo?["touched"] as? [String]
            if touched?.contains(where: { $0.hasPrefix("brain/") }) ?? true { read.turn += 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { _ in read.turn += 1 }
    }

    @ViewBuilder private func row(_ c: CardNote) -> some View {
        let button = Button { onPick(c) } label: { BrainCardRow(note: c).padding(.vertical, 5) }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("cards-panel-row")
        if beside { button.onDrag { CardDrop.provider(c) } } else { button }
    }

    private func icon(_ symbol: String, _ label: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.nx(.callout, .medium)).foregroundStyle(Kit.muted)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// The sheet: swiped down, the list is let go.
final class CardsSheet: UIHostingController<AnyView> {
    var onGone: (() -> Void)?
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { onGone?() }
    }
}

extension BoardController {
    /// The menu's and the View row's "Cards".
    func cardsListAction() -> UIAction {
        let a = UIAction(title: "Cards", image: UIImage(systemName: "rectangle.stack"), state: cards.list != nil ? .on : .off) { [weak self] _ in
            self?.toggleCardsList()
        }
        a.accessibilityIdentifier = "cards-panel"
        return a
    }

    func toggleCardsList() {
        if cards.list == nil { openCardsList() } else { closeCardsList() }
    }

    /// How much of the board's right the panel covers.
    var cardsListWidth: CGFloat { cards.list?.panel == nil ? 0 : CardsList.width }

    private var cardsListFrame: CGRect {
        CGRect(x: view.bounds.width - CardsList.width, y: topInset, width: CardsList.width, height: max(0, view.bounds.height - topInset))
    }

    func openCardsList() {
        guard !readOnly, !replay, cards.list == nil, presentedViewController == nil else { return }
        if writing != nil { endWriting() }
        if contentsList != nil { closeBoardContents() } // (it stands in the same place)
        let list = CardsList(folder: root)
        let beside: Bool = !Device.isPhone && view.bounds.width >= CardsList.least
        let words = CardsPanel(finder: list.finder, read: list.read, beside: beside, onPick: { [weak self] c in
            self?.afterCardsSheet { me in me.placeCard(c) }
        }, onNew: { [weak self] title in
            self?.afterCardsSheet { me in me.makeCard(title) }
        }, onClose: { [weak self] in self?.closeCardsList() })
        cards.list = list
        if beside {
            if toolPanel != nil { closeToolPanel() } // (it stands in the same place)
            let host = UIHostingController(rootView: words.tint(Theme.accent))
            list.panel = host
            addChild(host)
            host.view.backgroundColor = Kit.ui.page
            host.view.frame = cardsListFrame
            host.view.layer.shadowColor = UIColor.black.cgColor
            host.view.layer.shadowOpacity = 0.12
            host.view.layer.shadowRadius = 10
            host.view.layer.shadowOffset = .zero
            view.addSubview(host.view)
            view.bringSubviewToFront(bar)
            host.didMove(toParent: self)
            host.view.transform = CGAffineTransform(translationX: CardsList.width, y: 0)
            CardMove.animate(0.2, { host.view.transform = .identity })
        } else {
            let sheet = CardsSheet(rootView: AnyView(words.tint(Theme.accent)))
            sheet.onGone = { [weak self, weak list] in
                guard let self, let list, self.cards.list === list else { return }
                self.cards.list = nil
                self.bar.refresh()
            }
            sheet.modalPresentationStyle = .pageSheet
            sheet.sheetPresentationController?.detents = [.medium(), .large()]
            sheet.sheetPresentationController?.prefersGrabberVisible = true
            present(sheet, animated: true)
        }
        bar.refresh()
    }

    func closeCardsList() {
        guard let list = cards.list else { return }
        cards.list = nil
        if let p = list.panel {
            p.view.endEditing(true)
            CardMove.animate(0.2, { p.view.transform = CGAffineTransform(translationX: CardsList.width, y: 0) }, done: {
                p.willMove(toParent: nil)
                p.view.removeFromSuperview()
                p.removeFromParent()
            })
            if !readOnly, cards.panel == nil { canvas.becomeFirstResponder() }
        } else if presentedViewController is CardsSheet {
            dismiss(animated: true)
        }
        bar.refresh()
    }

    /// Runs with the board free again: a sheet goes away first, the panel stays.
    private func afterCardsSheet(_ run: @escaping (BoardController) -> Void) {
        guard let list = cards.list, list.panel == nil, presentedViewController is CardsSheet else { run(self); return }
        cards.list = nil
        bar.refresh()
        dismiss(animated: true) { [weak self] in if let self { run(self) } }
    }

    /// The board was resized: the panel keeps its side, or goes when there is no room beside it any more.
    func placeCardsList() {
        guard let v = cards.list?.panel?.view else { return }
        if view.bounds.width < CardsList.least { closeCardsList(); return }
        let f: CGRect = cardsListFrame
        let mid = CGPoint(x: f.midX, y: f.midY)
        // (not its frame: it may be sliding in)
        if v.bounds.size != f.size { v.bounds.size = f.size }
        if v.center != mid { v.center = mid }
    }
}

/// A card let go on the board: from the panel, or a highlight's row in Nexus PDF beside it. It lands where the finger is.
@MainActor
final class CardDrop: NSObject, UIDropInteractionDelegate {
    private weak var board: BoardController?
    init(board: BoardController) { self.board = board }

    /// A card of the Brain on its way: itself for a board, its title for any other app.
    static func provider(_ c: CardNote) -> NSItemProvider {
        let data: Data = CardDrag(c).data, words = Data(c.title.utf8)
        let p = NSItemProvider()
        p.registerDataRepresentation(forTypeIdentifier: CardDrag.type, visibility: .ownProcess) { done in done(data, nil); return nil }
        p.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .all) { done in done(words, nil); return nil }
        p.suggestedName = c.title
        return p
    }

    private static func holds(_ i: UIDragItem) -> Bool { i.itemProvider.registeredTypeIdentifiers.contains(CardDrag.type) }

    /// Nothing lands under the bar or the panel.
    private func lands(_ session: UIDropSession) -> Bool {
        guard let b = board, !b.readOnly else { return false }
        let p: CGPoint = session.location(in: b.view)
        return p.y > b.topInset && p.x < b.view.bounds.width - b.cardsListWidth
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        guard let b = board, !b.readOnly else { return false }
        return session.items.contains { CardDrop.holds($0) }
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: lands(session) ? .copy : .cancel)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard let b = board, lands(session) else { return }
        let at: CGPoint = session.location(in: b.canvas)
        let z: CGFloat = b.canvas.zoomScale
        var p = CGPoint(x: at.x / z - b.offset.x, y: at.y / z - b.offset.y)
        for item in session.items where CardDrop.holds(item) {
            let here: CGPoint = p
            p.y += CGFloat(BoardCards.gap)
            p.x += CGFloat(BoardCards.gap)
            _ = item.itemProvider.loadDataRepresentation(forTypeIdentifier: CardDrag.type) { [weak b] data, _ in
                guard let drag = data.flatMap({ CardDrag(data: $0) }) else { return }
                DispatchQueue.main.async { b?.takeCard(drag, at: here) }
            }
        }
    }
}

extension BoardController {
    /// A dropped card at `at` (board units); one that isn't made yet is made first, and one Undo takes both away again.
    func takeCard(_ d: CardDrag, at: CGPoint) {
        guard !readOnly else { return }
        guard let make = d.make else {
            placeCard(CardNote(id: d.id ?? "", path: d.path ?? "", title: "", color: d.color), at: at)
            return
        }
        let folder = root
        Task { [weak self] in
            let r: Result<CardNote, Error> = await Task.detached(priority: .userInitiated) {
                Result { try SharedBackend.shared.newCard(make, folder: folder) }
            }.value
            guard let self else { return }
            switch r {
            case .success(let n):
                self.store?.didWrite(touched: [n.path])
                self.placeCard(n, at: at, made: MadeCard(n))
            case .failure(let e):
                self.toast(BoardController.cardProblem(e), hold: 3)
            }
        }
    }
}
