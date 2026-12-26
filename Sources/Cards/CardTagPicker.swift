import SwiftUI
import NexusCore

/// Puts tags on cards and takes them off, for one card or several: finds or makes one, and changes a tag itself behind its … button.
/// Inside `.cardPop`: `CardTagPicker(ids: […], on: tags every one of them has, change: …)`.
struct CardTagPicker: View {
    let ids: [String]
    let on: [String]
    let change: CardChange
    @State private var editing: CardTag?

    var body: some View {
        let all = CardStore.shared.library?.tags ?? []
        if let t = editing {
            VStack(alignment: .leading, spacing: 4) {
                CardEditBack(title: "Tags") { editing = nil }
                CardTagEditor(tag: all.first { CardLibrary.same($0.name, t.name) } ?? t, change: change, renamed: { _ in editing = nil }, close: { editing = nil })
            }
        } else {
            CardPickList(id: "tag", hint: "Find or make a tag",
                         rows: all.map { t in .init(id: t.name, title: t.name, dot: t.color, sub: nil, on: has(t.name)) },
                         none: "No tags yet. Type a name to make one.",
                         make: { put($0, color: CardEdits.nextColor(all.map(\.color))) },
                         side: { r in editing = all.first { $0.name == r.id } },
                         pick: { r in has(r.id) ? take(r.id) : put(r.id, color: nil) })
        }
    }
    private func has(_ n: String) -> Bool { on.contains { CardLibrary.same($0, n) } }
    private var these: String { ids.count == 1 ? "this card" : "\(ids.count) cards" }
    /// `color`: a new tag's
    private func put(_ name: String, color: String?) {
        change((color.map { [CardEdits.color(name, $0)] } ?? []) + [.set(ids, addTags: [name])], "“\(name)” is on \(these)")
    }
    private func take(_ name: String) { change([.set(ids, removeTags: [name])], "“\(name)” is off \(these)") }
}

/// A tag itself: its name, its colour, gone from every card. `off`: takes it off the card it was opened on.
struct CardTagEditor: View {
    let tag: CardTag
    let change: CardChange
    var off: (() -> Void)?
    /// it has another name now (a page of the tag follows it)
    var renamed: ((String) -> Void)?
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardEditBox(value: tag.name, hint: "The tag’s name", id: "tag-name") { to in
                change([CardEdits.rename(tag: tag.name, to: to)], "“\(tag.name)” is now “\(to)” on every card")
                renamed?(to)
                close()
            }
            CardSwatches(color: tag.color) { c in change([CardEdits.color(tag.name, c)], "“\(tag.name)” is \(c)") }
            Divider().padding(.vertical, 4)
            if let off { CardEditRow(title: "Take off this card", icon: "xmark", id: "tag-off") { close(); off() } }
            CardEditRow(title: "Remove the tag everywhere", icon: "trash", danger: true, id: "tag-remove") {
                close()
                change([CardEdits.remove(tag: tag.name)], "The tag “\(tag.name)” is gone; its cards stay")
            }
        }
    }
}
