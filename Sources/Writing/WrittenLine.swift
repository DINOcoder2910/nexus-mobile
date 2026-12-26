import NexusCore
import SwiftUI

/// Words written in a one-line box, at rest: their bold, links and chips (a date, a place, a task, a card), without the editor (the laptop's
/// Words part). A press on a chip or link opens it. Use it wherever the app shows a note, a log line, a fact, a reply:
/// `WrittenLine(x.note)`, or `Text(written: x.note)` where a Text is needed. In a button's label pass `links: false`, so the press
/// stays the button's. `WrittenLine.plain(_:)` is the words alone, for labels and messages.
struct WrittenLine: View {
    let words: String
    var links = true
    init(_ words: String, links: Bool = true) { self.words = words; self.links = links }
    @Environment(NexusStore.self) private var store: NexusStore?
    var body: some View { Text(written: words, links: links).cardLooks(words, on: links, store: store) }

    nonisolated static func plain(_ s: String) -> String { WrittenWords.plain(CardLink.rewrite(s) { l in CardLink.make(CardChips.shown(l.id, l.title).words, id: l.id) }) }

    nonisolated static func attributed(_ s: String, links: Bool = true) -> AttributedString {
        var out = AttributedString()
        for x in WrittenWords.spans(s) {
            var a = AttributedString(x.text)
            var how: InlinePresentationIntent = []
            if x.bold { how.insert(.stronglyEmphasized) }
            if x.italic { how.insert(.emphasized) }
            if x.code { how.insert(.code) }
            if x.strike { how.insert(.strikethrough) }
            if !how.isEmpty { a.inlinePresentationIntent = how }
            if x.underline { a.underlineStyle = Text.LineStyle.single }
            if x.lit { a.backgroundColor = Color.yellow.opacity(0.35) }
            if let href = x.href {
                a.foregroundColor = Theme.accent
                if x.chip != nil { a.backgroundColor = Kit.accentWash }
                if x.chip == "card" { CardChips.dress(&a, String(href.dropFirst("nexus-card:".count)), x.text) }
                if links, let u = WrittenWords.url(href) { a.link = u }
            }
            out += a
        }
        return out
    }
}

extension Text {
    init(written s: String, links: Bool = true) { self.init(WrittenLine.attributed(s, links: links)) }
}

/// What a press on a chip or a link in the app's words opens (App.swift's openURL).
@MainActor
enum WrittenOpen {
    static func open(_ url: URL, store: NexusStore) -> Bool {
        if MailLinks.open(url) { return true }
        guard url.scheme == "nexus" else { return false }
        // a task over an open sheet comes over it (the task panel would open behind)
        if case .task(let id)? = NexusLinkTarget.read(url.absoluteString), FilePicker.topController()?.presentingViewController != nil {
            RichEditor.openTask(id, store: store)
        } else if case .card(let id)? = NexusLinkTarget.read(url.absoluteString) {
            CardOpen.open(id, store: store)
        } else if case .dayPage(let day)? = NexusLinkTarget.read(url.absoluteString) {
            CardOpen.open(day: day, store: store)
        } else {
            WindowRouter.shared.link = url
        }
        return true
    }
}
