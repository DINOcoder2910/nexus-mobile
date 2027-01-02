import NexusCore
import UIKit

/// The Brain's cards in the editor's page: what their chips say, the cards @ offers, a new card from the words typed, and a tap or a
/// hold on a chip. The page keeps no list of its own (tools/richtext/editor.js "cards"): it asks, and CardStore answers.
extension RichEditor {
    private var store: NexusStore? { session?.board?.store ?? fieldStore }

    /// One of the page's messages about cards; false: it isn't one.
    func cardMessage(_ t: String, _ m: [String: Any]) -> Bool {
        let cards = CardStore.shared
        switch t {
        case "cardTitles":
            shownCards.formUnion(m["refs"] as? [String] ?? [])
            tellTitles()
        case "cardFind":
            askedCards = m["q"] as? String ?? ""
            answerFind()
        case "cardPicked":
            if let ref = m["ref"] as? String { cards.mentioned(ref) }
        case "cardNew":
            if let id = m["id"] as? String, let title = m["title"] as? String { newCard(id, title) }
        case "cardOpen":
            guard let ref = m["ref"] as? String else { break }
            // the typing here ends first, so a box that saves when it ends has saved these words
            web.resignFirstResponder()
            CardOpen.open(ref, store: store)
        case "cardLook":
            guard let ref = m["ref"] as? String else { break }
            let n = { (k: String) in CGFloat((m[k] as? NSNumber)?.doubleValue ?? 0) }
            CardOpen.look(ref, from: web, box: CGRect(x: n("x"), y: n("y"), width: max(1, n("w")), height: max(1, n("h"))), store: store)
        default: return false
        }
        return true
    }

    /// The titles were read, or one changed: the chips here say it, and @ has its cards.
    func cardsNamed() {
        tellTitles()
        if askedCards != nil { answerFind() }
        // a card taken back with Undo: its chip is his words again
        for (id, words) in madeCards where CardStore.shared.titleOf(id) == .gone {
            madeCards[id] = nil
            call("rich.untask(\(RichEditor.lit(id)), \(RichEditor.lit(words)), 'card')")
        }
    }

    private func tellTitles() {
        var out: [String: Any] = [:]
        for ref in shownCards {
            switch CardStore.shared.titleOf(ref) {
            case .now(let t): out[ref] = t.isEmpty ? "Untitled" : t
            case .gone: out[ref] = NSNull()
            case .unread: break
            }
        }
        if !out.isEmpty { call("rich.cardTitles(\(RichEditor.lit(out)))") }
    }

    /// (until the list is read there is no answer: `cardsNamed` gives it)
    private func answerFind() {
        let cards = CardStore.shared
        guard let q = askedCards else { return }
        let hits = cards.find(q)
        guard cards.names != nil else { return }
        askedCards = nil
        let rows = hits.map { ["ref": $0.id, "label": $0.title, "sub": $0.tags.joined(separator: " · ")] }
        call("rich.cardHits(\(RichEditor.lit(q)), \(RichEditor.lit(rows)))")
    }

    private func newCard(_ id: String, _ title: String) {
        guard let store else { call("rich.untask(\(RichEditor.lit(id)), \(RichEditor.lit(title)), 'card')"); return }
        madeCards[id] = title
        shownCards.insert(id)
        CardStore.shared.make(id: id, title: title, store)
    }
}
