import SwiftUI
import UIKit
import NexusCore

/// The Brain's cards by the words typed, newest first with none: what the picker and the Cards panel list.
@MainActor @Observable
final class CardFinder {
    var q = ""
    private(set) var found: [CardNote] = []
    private(set) var asked = false
    @ObservationIgnored let folder: URL
    @ObservationIgnored let limit: Int

    init(folder: URL, limit: Int = 60) { self.folder = folder; self.limit = limit }

    var words: String { q.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Run by the list's own task as the words change: a moment after the last letter.
    func find() async {
        try? await Task.sleep(for: .milliseconds(asked ? 120 : 0))
        guard !Task.isCancelled else { return }
        let q = words, folder = folder, limit = limit
        let r: [CardNote] = await Task.detached(priority: .userInitiated) { (try? SharedBackend.shared.cards(q, limit: limit, folder: folder)) ?? [] }.value
        guard !Task.isCancelled else { return }
        found = r
        asked = true
    }
}

/// One found card: its title, a line of its words, the boards it is on.
struct BrainCardRow: View {
    let note: CardNote

    private var excerpt: String {
        let words: String = BoardCards.plain(note.text)
        return words.hasPrefix(note.title) ? "" : words
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(note.title.isEmpty ? "Untitled" : note.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
            if !excerpt.isEmpty { Text(excerpt).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
            if let n = note.boards, n > 0 { Text(n == 1 ? "On 1 board" : "On \(n) boards").font(.nx(.caption)).foregroundStyle(Kit.faint) }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The found cards as rows; what a row does is the caller's (a tap here, a drag in the panel).
struct BrainCardRows<Row: View>: View {
    let cards: [CardNote]
    @ViewBuilder let row: (CardNote) -> Row
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(cards) { c in row(c) }
        }
    }
}

/// Insert › Card: find one, or make a new one with the words typed.
struct CardPicker: View {
    @State var finder: CardFinder
    let onPick: (CardNote) -> Void
    let onNew: (String) -> Void
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField("Find a card, or name a new one", text: $finder.q)
                .textFieldStyle(.kit)
                .focused($typing)
                .submitLabel(.done)
                .onSubmit { if let f = finder.found.first, !finder.words.isEmpty { onPick(f) } else { onNew(finder.words) } }
                .accessibilityIdentifier("card-find")
                .padding(EdgeInsets(top: 14, leading: 14, bottom: 8, trailing: 14))
            ScrollView {
                VStack(spacing: 0) {
                    if finder.words.isEmpty { make }
                    BrainCardRows(cards: finder.found) { c in
                        Button { onPick(c) } label: { BrainCardRow(note: c).padding(.vertical, 5) }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("card-row")
                    }
                    if !finder.words.isEmpty { make }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Kit.page)
        .task(id: finder.q) { await finder.find() }
        .onAppear { typing = true }
    }

    private var make: some View {
        Button { onNew(finder.words) } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus").foregroundStyle(Kit.muted)
                Text(finder.words.isEmpty ? "New card" : "New card “\(finder.words)”").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("card-new")
    }
}

/// Put on another board…: every board, found by its name or notebook.
struct CardBoardPicker: View {
    struct Row: Identifiable, Sendable { let id: String; let name: String; let place: String }
    let boards: [Row]
    let onPick: (Row) -> Void
    let onCancel: () -> Void
    @State private var query = ""

    private var shown: [Row] {
        let q: String = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? boards : boards.filter { $0.name.lowercased().contains(q) || $0.place.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if shown.isEmpty { Text(query.isEmpty ? "No other board yet." : "Nothing matches “\(query)”.").foregroundStyle(.secondary) }
                ForEach(shown.prefix(400)) { b in
                    Button { onPick(b) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(b.name).foregroundStyle(Kit.ink).lineLimit(2)
                            if !b.place.isEmpty { Text(b.place).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
                        }
                    }
                    .accessibilityIdentifier("card-put-board")
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("Put on another board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) } }
        }
    }
}

extension BoardController {
    /// Insert › Card (C on a keyboard): the picker, over the middle of the board; a sheet on the iPhone.
    func pickCard() {
        guard !readOnly, presentedViewController == nil else { return }
        if writing != nil { endWriting() }
        let picker = CardPicker(finder: CardFinder(folder: root), onPick: { [weak self] n in
            self?.dismiss(animated: true)
            self?.placeCard(n)
        }, onNew: { [weak self] words in
            self?.dismiss(animated: true) { self?.makeCard(words) }
        })
        let host = UIHostingController(rootView: picker.tint(Theme.accent))
        if Device.isPhone {
            host.modalPresentationStyle = .pageSheet
            host.sheetPresentationController?.detents = [.medium(), .large()]
            host.sheetPresentationController?.prefersGrabberVisible = true
        } else {
            host.modalPresentationStyle = .popover
            host.preferredContentSize = CGSize(width: 380, height: 440)
            host.popoverPresentationController?.sourceView = view
            host.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: topInset + 8, width: 1, height: 1)
            host.popoverPresentationController?.permittedArrowDirections = []
        }
        present(host, animated: true)
    }
}
