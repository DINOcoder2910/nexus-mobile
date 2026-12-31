import SwiftUI
import UIKit
import NexusCore

/// A card being typed in: its title and words, saved 0.7 s after a pause and when it closes, each save made against the last one so
/// another device's change since is merged in. It lives until its last save is done, whatever happens to the board.
@MainActor @Observable
final class CardEditing {
    var title: String
    var text: String
    var color: CardColor?
    /// how tall the panel's inside is, and how tall the words may get before they scroll
    @ObservationIgnored var onHeight: ((CGFloat) -> Void)?
    var room: CGFloat = 480
    var inWords = false
    /// opens in its title, picked whole (a new card)
    let titleFirst: Bool

    @ObservationIgnored private(set) var note: CardNote
    /// what the title and the words were when what is typed now began: a save says so, and only what was typed since is his change
    @ObservationIgnored private var base: (title: String, text: String)
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var going: Task<Void, Never>
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored var onSaved: ((CardNote, String) -> Void)?
    @ObservationIgnored var onProblem: ((String) -> Void)?
    @ObservationIgnored var onColor: ((CardColor?) -> Void)?

    /// a kept photo's own line on top of its words, which the card's page shows as the picture and every save puts back ("": none)
    @ObservationIgnored private var front = ""
    @ObservationIgnored private let hidesPicture: Bool
    /// goes up as a save lands: what was read from before one is old
    @ObservationIgnored private(set) var saves = 0

    init(_ n: CardNote, color: CardColor?, titleFirst: Bool, folder: URL, after: Task<Void, Never>, hidesPicture: Bool = false) {
        note = n
        self.hidesPicture = hidesPicture
        let at = hidesPicture ? CardPicture.split(n.text) : (picture: "", words: n.text)
        front = at.picture
        base = (title: n.title, text: at.words)
        title = n.title
        text = at.words
        self.color = color
        self.titleFirst = titleFirst
        self.folder = folder
        going = after
    }

    private static func bare(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The note as it is now, read again after a change elsewhere: shown unless he is typing (then his next save merges it in).
    /// `asked`: `saves` when the reading began.
    func take(_ n: CardNote, asked: Int) {
        guard asked == saves, Self.bare(title) == Self.bare(base.title), Self.bare(text) == Self.bare(base.text) else { return }
        let at = hidesPicture ? CardPicture.split(n.text) : (picture: "", words: n.text)
        note = n
        front = at.picture
        if title != n.title { title = n.title }
        if Self.bare(text) != Self.bare(at.words) { text = at.words }
        base = (title: title, text: text)
    }

    func typed() {
        pause?.cancel()
        // (held on to until then: the board may be gone before the pause is over)
        pause = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self.save()
        }
    }

    /// Saves what is typed now, after the save under way; the save's own task, for what has to wait for it.
    @discardableResult
    func save() -> Task<Void, Never> {
        pause?.cancel()
        let before: Task<Void, Never> = going, folder = folder
        let hold = BackgroundHold()
        going = Task {
            await before.value
            defer { hold.end() }
            let title: String = self.title, text: String = self.text, was: CardNote = self.note
            let base: (title: String, text: String) = self.base, front: String = self.front
            // (a title he didn't touch isn't sent: it would undo another device's new one)
            let named: String? = Self.bare(title) == Self.bare(base.title) ? nil : title
            if named == nil, Self.bare(text) == Self.bare(base.text) { return }
            let r: Result<CardNote, Error> = await Task.detached(priority: .userInitiated) {
                Result { try SharedBackend.shared.saveCard(was, title: named, text: CardPicture.join(front, text), was: CardPicture.join(front, base.text), folder: folder) }
            }.value
            switch r {
            case .success(let saved):
                self.saves += 1
                self.note = saved
                let words: String = self.hidesPicture ? CardPicture.split(saved.text).words : saved.text
                self.base = (title: title, text: text)
                // Another device's change came in with it. Nothing typed meanwhile: it shows here. Else what is typed still began from
                // the words sent, and the next save merges it in again.
                if Self.bare(words) != Self.bare(text), self.text == text {
                    self.text = words
                    self.base.text = words
                }
                if named == nil, !saved.title.isEmpty, Self.bare(saved.title) != Self.bare(title), self.title == title {
                    self.title = saved.title
                    self.base.title = saved.title
                }
                self.onSaved?(saved, was.path)
            case .failure(let e):
                self.onProblem?(BoardController.cardProblem(e))
            }
        }
        return going
    }
}

/// The card's title, its words in the app's text editor, and its colours.
struct CardEditor: View {
    @State var card: CardEditing
    /// the iPhone's sheet has a Done and fills its height
    var done: (() -> Void)?
    @FocusState private var inTitle: Bool
    @State private var picksTitle = true

    var body: some View {
        if let done {
            NavigationStack {
                ScrollView { fields.padding(.horizontal, 16).padding(.bottom, 24) }
                    .background(paper)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(paper, for: .navigationBar)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done", action: done).fontWeight(.semibold).accessibilityIdentifier("card-edit-done")
                        }
                    }
            }
        } else {
            fields
                .padding(EdgeInsets(top: 10, leading: 16, bottom: 6, trailing: 16))
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { card.onHeight?($0) }
                .frame(maxHeight: .infinity, alignment: .top)
                .background(paper)
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Title", text: $card.title)
                .font(.nx(size: 16.5, .semibold, display: true))
                .foregroundStyle(Kit.ink)
                .focused($inTitle)
                .submitLabel(.next)
                .onSubmit { card.inWords = true }
                .frame(minHeight: 44)
                .accessibilityIdentifier("card-title")
                .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in
                    guard card.titleFirst, picksTitle, let f = n.object as? UITextField else { return }
                    picksTitle = false
                    DispatchQueue.main.async { f.selectAll(nil) }
                }
            RichTextField(text: $card.text, placeholder: "Write, or / for blocks", minHeight: done == nil ? 72 : 200, size: 15, id: "card-words",
                          takesFocus: !card.titleFirst, maxHeight: done == nil ? card.room : nil, focus: $card.inWords)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 0)], alignment: .leading, spacing: 0) {
                dot(nil)
                ForEach(CardColor.allCases, id: \.self) { c in dot(c) }
            }
            .padding(.leading, -10)
        }
        .onAppear { if card.titleFirst { inTitle = true } }
        .onChange(of: card.title) { _, _ in card.typed() }
        .onChange(of: card.text) { _, _ in card.typed() }
    }

    private var paper: Color {
        let c: CardColor? = card.color
        return Theme.dynamic((light: c?.light ?? CardColor.plainLight, dark: c?.dark ?? CardColor.plainDark))
    }

    private func dot(_ c: CardColor?) -> some View {
        let on: Bool = card.color == c
        let fill: Color = Theme.dynamic((light: c?.light ?? CardColor.plainLight, dark: c?.dark ?? CardColor.plainDark))
        return Button {
            card.color = c
            card.onColor?(c)
        } label: {
            Circle().fill(fill)
                .frame(width: 22, height: 22)
                .overlay { Circle().strokeBorder(on ? Kit.ink : Kit.faint.opacity(0.5), lineWidth: on ? 2 : 1) }
                .frame(width: 40, height: 44) // (nine in a row on the iPhone)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c?.title ?? "White")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("card-dot-" + (c?.rawValue ?? "none"))
    }
}

/// The iPad's editor: a panel standing over its card, kept inside the board and above the keyboard. A touch anywhere else closes it.
@MainActor
final class CardPanel {
    let id: String
    let card: CardEditing
    /// nil on the iPhone, where the editor is a sheet
    private let host: CardPanelHost?
    private let around = UIControl()
    private weak var board: BoardController?
    private var tall: CGFloat = 170
    private var keyboard: CGRect?
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init(id: String, card: CardEditing, board: BoardController, floating: Bool) {
        self.id = id
        self.card = card
        self.board = board
        guard floating else { host = nil; return }
        let h = CardPanelHost(rootView: AnyView(CardEditor(card: card).tint(Theme.accent)))
        host = h
        h.onEscape = { [weak board] in board?.closeCardEditor() }
        h.safeAreaRegions = []
        around.frame = board.view.bounds
        around.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        around.isAccessibilityElement = true
        around.accessibilityLabel = "Close the card"
        around.accessibilityIdentifier = "card-edit-close"
        around.addAction(UIAction { [weak board] _ in board?.closeCardEditor() }, for: [.touchUpInside, .touchDragExit])
        board.view.addSubview(around)
        board.addChild(h)
        h.view.layer.cornerRadius = CardLook.radius
        h.view.layer.masksToBounds = true
        h.view.layer.borderWidth = 2
        h.view.layer.borderColor = Kit.ui.accent.resolvedColor(with: board.traitCollection).withAlphaComponent(0.6).cgColor
        h.view.accessibilityIdentifier = "card-edit"
        board.view.addSubview(h.view)
        h.didMove(toParent: board)
        card.onHeight = { [weak self] t in
            guard let self, abs(t - self.tall) > 0.5 else { return }
            self.tall = t
            self.place()
        }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] n in
            let f: CGRect? = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            MainActor.assumeIsolated { self?.keyboard = f; self?.place(animated: true) }
        })
        observers.append(nc.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.keyboard = nil; self?.place(animated: true) }
        })
        place()
    }

    deinit { for o in observers { NotificationCenter.default.removeObserver(o) } }

    func place(animated: Bool = false) {
        guard let board, let v = host?.view, let it = board.content.items.first(where: { $0.id == id }) else { return }
        let all: CGRect = board.view.bounds
        let z: CGFloat = board.canvas.zoomScale
        let b: CGRect = board.box(of: it)
        let o: CGPoint = board.viewPoint(board: b.origin)
        let top: CGFloat = board.topInset + 8
        var foot: CGFloat = all.height - board.view.safeAreaInsets.bottom - 8
        if let k = keyboard, let w = board.view.window {
            let r: CGRect = board.view.convert(w.convert(k, from: w.screen.coordinateSpace), from: w)
            // (a floating or split keyboard leaves the board's foot free)
            if r.width >= all.width * 0.6, r.maxY >= all.height - 60 { foot = min(foot, r.minY - 8) }
        }
        let most: CGFloat = max(150, foot - top)
        // the title, the dots and the edges take about 160 of it
        let words: CGFloat = max(60, most - 160)
        if abs(card.room - words) > 1 { card.room = words }
        let width: CGFloat = min(all.width - 24, max(428, b.width * z))
        let height: CGFloat = min(most, tall)
        let x: CGFloat = min(max(12, o.x), max(12, all.width - width - 12))
        let y: CGFloat = min(max(top, o.y), max(top, foot - height))
        let frame = CGRect(x: x, y: y, width: width, height: height)
        guard v.frame != frame else { return }
        if animated { UIView.animate(withDuration: 0.22) { v.frame = frame } } else { v.frame = frame }
    }

    func remove() {
        around.removeFromSuperview()
        guard let host else { return }
        host.view.endEditing(true)
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
    }
}

/// Holds the panel's view; Esc closes it (the board's own keys rest while it is open).
final class CardPanelHost: UIHostingController<AnyView> {
    var onEscape: (() -> Void)?
    override var keyCommands: [UIKeyCommand]? {
        let c = UIKeyCommand(title: "Close the card", action: #selector(escape), input: UIKeyCommand.inputEscape)
        c.wantsPriorityOverSystemBehavior = true
        return [c]
    }
    @objc private func escape() { onEscape?() }
}

extension BoardController {
    /// Opens a card for typing where it is (the iPad), or in a sheet (the iPhone).
    func openCardEditor(_ id: String, title: Bool = false) {
        guard !readOnly, let it = content.items.first(where: { $0.id == id }), let n = cards.notes[id], !n.missing else { return }
        if writing != nil { endWriting() }
        closeCardEditor()
        let card = CardEditing(n, color: it.string("color").flatMap { CardColor(rawValue: $0) }, titleFirst: title, folder: root, after: cards.saving)
        card.onSaved = { [weak self] saved, was in
            self?.cardSaved(saved, was: was)
            self?.tellCardOther(saved)
        }
        card.onProblem = { [weak self] m in self?.toast(m, hold: 3) }
        card.onColor = { [weak self] c in self?.colourCard(id, c) }
        selected = id
        let floating: Bool = !Device.isPhone
        cards.panel = CardPanel(id: id, card: card, board: self, floating: floating)
        guard !floating else { return }
        let host = CardSheet(rootView: AnyView(CardEditor(card: card, done: { [weak self] in self?.dismiss(animated: true) }).tint(Theme.accent)))
        host.onGone = { [weak self] in self?.closeCardEditor() }
        host.modalPresentationStyle = .pageSheet
        host.sheetPresentationController?.detents = [.large()]
        host.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        present(host, animated: true)
    }

    /// Closes the open card; what was typed is saved.
    func closeCardEditor() {
        guard let p = cards.panel else { return }
        cards.panel = nil
        p.remove()
        // (the editor gives its last words as it lets go of the keyboard: they are in by the next turn)
        cards.saving = p.card.save()
        let card: CardEditing = p.card
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            let last: Task<Void, Never> = card.save()
            guard let self else { return }
            // (something else may have begun to save meanwhile, a tick say: what waits, waits for both)
            let before: Task<Void, Never> = self.cards.saving
            self.cards.saving = Task { await before.value; await last.value }
        }
        if !readOnly { canvas.becomeFirstResponder() }
    }

    /// The app is going away, or the board is: what is typed is saved now.
    func saveOpenCard() {
        guard let p = cards.panel else { return }
        cards.saving = p.card.save()
    }
}

/// The iPhone's sheet: swiped down or Done, the card is closed.
final class CardSheet: UIHostingController<AnyView> {
    var onGone: (() -> Void)?
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { onGone?() }
    }
}
