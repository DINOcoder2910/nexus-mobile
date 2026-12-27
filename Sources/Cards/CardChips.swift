import NexusCore
import SwiftUI
import UIKit

/// A card's chip in his words, `[Title](nexus-card:<id>)`, wherever they are drawn without the editor: it says the title the card has
/// now, or its own words, muted, when the card is gone. The one place that decides this for the app: one-line words (WrittenLine),
/// markdown pages (`markdown`), and the blocks and cards of a board (`box`). The editor's page asks through RichEditor+Cards.swift.
enum CardChips {
    /// Off the main thread nobody knows a title: the chip keeps its own words.
    nonisolated static func title(_ ref: String) -> CardStore.Title {
        guard Thread.isMainThread else { return .unread }
        return MainActor.assumeIsolated { CardStore.shared.titleOf(ref) }
    }

    /// What a chip says.
    nonisolated static func shown(_ ref: String, _ own: String) -> (words: String, gone: Bool) {
        switch title(ref) {
        case .now(let t): return (t.isEmpty ? "Untitled" : t, false)
        case .gone: return (own, true)
        case .unread: return (own, false)
        }
    }

    /// Markdown as words with their links, its card chips drawn as chips.
    nonisolated static func markdown(_ s: String) -> AttributedString {
        let how = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var out = (try? AttributedString(markdown: s, options: how)) ?? AttributedString(s)
        guard s.contains("nexus-card:") else { return out }
        for run in out.runs.reversed() {
            guard let link = run.link, link.scheme == "nexus-card" else { continue }
            let href = link.absoluteString, own = String(out[run.range].characters)
            var chip = AttributedString(own)
            dress(&chip, String(href.dropFirst("nexus-card:".count)), own)
            chip.link = WrittenWords.url(href)
            out.replaceSubrange(run.range, with: chip)
        }
        return out
    }

    /// The words of one chip in the look of the app's other chips.
    nonisolated static func dress(_ a: inout AttributedString, _ ref: String, _ own: String) {
        let now = shown(ref, own)
        a.characters.replaceSubrange(a.startIndex..<a.endIndex, with: now.words)
        a.foregroundColor = now.gone ? Kit.muted : Theme.accent
        a.backgroundColor = now.gone ? Kit.muted.opacity(0.1) : Kit.accentWash
    }

    /// The chip a board's block draws over the link `link`; nil when it isn't a link to a card.
    nonisolated static func box(_ link: String, font: UIFont, color: UIColor, room: CGFloat) -> BlockStyler.MathBox? {
        guard let l = CardLink.all(in: link).first else { return nil }
        let now = shown(l.id, l.title)
        return BlockStyler.MathBox(card: CardChip(ref: l.id, words: now.words, gone: now.gone, font: font, color: color, room: room))
    }
}

/// A card's chip as a block draws it.
final class CardChip: @unchecked Sendable {
    let ref: String, words: String, gone: Bool
    let font: UIFont, color: UIColor, size: CGSize
    private let pad: CGFloat

    init(ref: String, words: String, gone: Bool, font: UIFont, color: UIColor, room: CGFloat) {
        self.ref = ref; self.words = words; self.gone = gone; self.font = font; self.color = color
        pad = font.pointSize * 0.3
        let wide = ceil((words as NSString).size(withAttributes: [.font: font]).width) + 2 * pad
        size = CGSize(width: min(wide, max(font.pointSize * 3, room)), height: ceil(font.lineHeight))
    }

    func draw(in r: CGRect) {
        let ink = gone ? color.withAlphaComponent(0.55) : BlockLook.accent
        ink.withAlphaComponent(gone ? 0.08 : 0.12).setFill()
        UIBezierPath(roundedRect: r, cornerRadius: font.pointSize * 0.3).fill()
        let one = NSMutableParagraphStyle()
        one.lineBreakMode = .byTruncatingTail
        (words as NSString).draw(in: CGRect(x: r.minX + pad, y: r.midY - font.lineHeight / 2, width: r.width - 2 * pad + 1, height: font.lineHeight + 1),
                                 withAttributes: [.font: font, .foregroundColor: ink, .paragraphStyle: one])
    }
}

/// What a tap and a hold on a card's chip do, wherever it is.
@MainActor
enum CardOpen {
    /// The card's page, on top of what is showing; over an open sheet or a board it comes over it, as a task does: the board stays.
    static func open(_ ref: String, store: NexusStore?) {
        let id = CardLink.id(ref)
        if CardStore.shared.titleOf(id) == .gone {
            store?.toast = .init(message: "This card is gone")
            return
        }
        show(.card(id), url(id), store)
    }
    /// A day's page, by the same rule: a date chip's.
    static func open(day: String, store: NexusStore?) { show(.dayPage(day), URL(string: "nexus://day/" + day), store) }

    private static func show(_ page: Screen, _ link: URL?, _ store: NexusStore?) {
        if let store, let top = FilePicker.topController(), top.presentingViewController != nil || store.openBoard != nil {
            let sheet = CardOverSheet(first: page, done: { [weak top] in top?.dismiss(animated: true) })
                .environment(store).environment(AppServices.calendar).tint(Theme.accent)
            let host = UIHostingController(rootView: sheet)
            host.modalPresentationStyle = .pageSheet
            top.present(host, animated: true)
        } else {
            WindowRouter.shared.link = link
        }
    }
    static func url(_ id: String) -> URL? { WrittenWords.url("nexus-card:" + (id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id)) }

    /// A small look at the card, by its chip (`box` in `view`).
    static func look(_ ref: String, from view: UIView, box: CGRect, store: NexusStore?) {
        guard let store, let top = FilePicker.topController(), !(top is UIAlertController) else { return }
        let id = CardLink.id(ref)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        weak var shown: UIViewController?
        let peek = CardPeek(id: id) { shown?.dismiss(animated: true) { open(id, store: store) } }
        let host = UIHostingController(rootView: AnyView(peek.frame(width: 300).environment(store).tint(Theme.accent)))
        shown = host
        host.sizingOptions = .preferredContentSize
        host.modalPresentationStyle = .popover
        host.popoverPresentationController?.sourceView = view
        host.popoverPresentationController?.sourceRect = box
        host.presentationController?.delegate = PopoverEnds.shared
        top.present(host, animated: true)
    }
}

/// A card's or a day's page over an open sheet.
private struct CardOverSheet: View {
    let first: Screen
    let done: () -> Void
    @Environment(NexusStore.self) private var store
    @State private var path: [Screen] = []

    var body: some View {
        NavigationStack(path: $path) {
            page(first)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done", action: done).accessibilityIdentifier("card-sheet-done") } }
                .navigationDestination(for: Screen.self) { page($0) }
        }
    }
    @ViewBuilder private func page(_ s: Screen) -> some View {
        switch s {
        case .card(let id): CardPage(id: id, go: go)
        case .dayPage(let day): DayPage(day: day, go: go)
        default: EmptyView()
        }
    }
    /// Another card or day opens here; any other place is behind the sheet, which goes.
    private func go(_ s: Screen) {
        switch s {
        case .card, .dayPage: path.append(s); return
        default: break
        }
        done()
        if Device.isPhone { store.openBoard = nil }
        PagePushes.ask(s)
    }
}

/// A card small: its title, its tags, its first lines and Open (the laptop's quicklook.tsx, which a hold replaces here).
struct CardPeek: View {
    let id: String
    var open: (() -> Void)?
    @Environment(NexusStore.self) private var store
    @State private var lines: [String]?
    @State private var tags: [CardTag] = []
    @State private var title = ""
    @State private var gone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(gone ? "This card is gone" : title.isEmpty ? known : title)
                .font(.nx(.headline)).foregroundStyle(gone ? Kit.muted : Kit.ink).lineLimit(3)
                .accessibilityIdentifier("card-look-title")
            if !tags.isEmpty {
                HStack(spacing: 5) { ForEach(tags.prefix(4), id: \.name) { Chip(text: $0.name, color: Kit.muted) } }
            }
            if let lines, !gone {
                if lines.isEmpty { Text("No words yet").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(written: l, links: false).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2)
                }
            }
            if let open, !gone {
                Button("Open", action: open).buttonStyle(KitButtonStyle(kind: .tone)).frame(minHeight: 44)
                    .accessibilityIdentifier("card-look-open")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.paper)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("card-look")
        .task { await read() }
    }

    private var known: String { CardStore.shared.cardOf(id)?.title ?? "Card" }

    private func read() async {
        let id = id, folder = store.folder
        let got = await Task.detached(priority: .userInitiated) { try? SharedBackend.shared.call("cardGet", [("id", .string(id))], folder: folder) }.value
        guard let got else { gone = CardStore.shared.titleOf(id) == .gone; lines = []; return }
        title = got["title"]?.string ?? ""
        tags = (got["tags"]?.array ?? []).compactMap(\.string).map { CardTag(name: $0) }
        lines = CardNames.firstLines(got["text"]?.string ?? "", title: title)
    }
}

extension View {
    /// A hold on words that mention cards: a look at the first, and Open for each.
    @ViewBuilder
    func cardLooks(_ words: String, on: Bool, store: NexusStore?) -> some View {
        let all = on ? CardLink.all(in: words) : []
        if let first = all.first, let store {
            contextMenu {
                ForEach(Array(all.prefix(6).enumerated()), id: \.offset) { _, l in
                    Button { CardOpen.open(l.id, store: store) } label: { Label("Open “\(CardChips.shown(l.id, l.title).words)”", systemImage: "note.text") }
                }
            } preview: {
                CardPeek(id: first.id).frame(width: 300).environment(store)
            }
        } else {
            self
        }
    }
}
