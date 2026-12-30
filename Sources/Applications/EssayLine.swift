import NexusCore
import SwiftUI

/// A prompt: its written tick (the laptop's too: `done` on its entry), its words, how long it may be, and its Google Doc; the menu
/// links a doc or changes its kind. On the board it says its school, with a bar for its length beside the longest of its kind; one of a
/// school sent in full is violet, with the final essays a press away.
struct EssayLine: View {
    enum Place: Equatable {
        /// on the board; `max` the longest of its kind
        case board(max: Int, wide: Bool)
        /// beside the list, and on its school's page
        case side
    }
    let essay: Essay
    let model: AppsModel
    let place: Place
    var cut: String
    var go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    @State private var linking = false
    @State private var docText = ""

    private var sent: [FinalDoc]? { essay.general || place == .side ? nil : model.sentDocs(essay.school) }
    private var school: String { essay.general ? essay.generalName : model.school(essay.school)?.short ?? essay.school }
    private var size: String { cut.hasPrefix("cut") ? cut + " words" : essay.limitText }

    var body: some View {
        let sent = sent
        HStack(spacing: 10) {
            tick(sent != nil)
            words(sent != nil)
            links(sent)
            menu
        }
        .frame(minHeight: place == .side ? space.tap : space.row)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(sent != nil ? "essay-sent" : "essay-line")
        .alert("Google Doc link", isPresented: $linking) {
            TextField("https://docs.google.com/…", text: $docText).textInputAutocapitalization(.never).keyboardType(.URL)
            Button("Save") {
                let u = docText.trimmingCharacters(in: .whitespaces)
                change("Doc linked: \(essay.title)") { $0.doc = u }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Only the link is kept, never anything from the doc.") }
    }

    private func tick(_ sent: Bool) -> some View {
        Button { change(essay.done ? "Not written yet: \(essay.title)" : "Written: \(essay.title)") { $0.done.toggle() } } label: {
            Image(systemName: essay.done ? "checkmark.circle.fill" : "circle").font(.system(size: 18))
                .foregroundStyle(!essay.done ? Kit.muted : sent ? Theme.sent : Theme.accent)
                .frame(width: 22)
                .frame(minHeight: space.tap)
                .contentShape(Rectangle().inset(by: -5))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("essay-written").accessibilityLabel(essay.done ? "Written" : "Not written")
        .disabled(store.snapshot.readOnlyReason != nil)
    }

    @ViewBuilder private func words(_ sent: Bool) -> some View {
        switch place {
        case .side:
            title.frame(maxWidth: .infinity, alignment: .leading)
            Text(essay.lim == nil && essay.opt ? "optional" : size).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize()
        case .board(let most, let wide):
            if wide {
                title.frame(maxWidth: .infinity, alignment: .leading)
                whose(sent).frame(width: 150, alignment: .leading)
                length(most, sent).frame(width: 132)
            } else {
                VStack(alignment: .leading, spacing: 2) { title; whose(sent) }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                length(most, sent).frame(width: 108)
            }
        }
    }

    private var title: some View {
        Text(essay.title).font(.nx(.subheadline)).foregroundStyle(essay.done ? Kit.muted : Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
    }

    private func whose(_ sent: Bool) -> some View {
        HStack(spacing: 6) {
            Text(school).foregroundStyle(sent ? Theme.sent : Kit.muted)
            if sent { Text("sent").foregroundStyle(Kit.muted) } else if essay.opt { Text("optional").foregroundStyle(Kit.muted) }
        }
        .font(.nx(.footnote)).lineLimit(1)
    }

    /// how long it may be, over a bar beside the longest of its kind
    private func length(_ most: Int, _ sent: Bool) -> some View {
        let part: Double = essay.unit == "words" ? essay.lim.map { max(0.08, min(1, Double($0) / Double(max(1, most)))) } ?? 0 : 0.3
        return VStack(alignment: .leading, spacing: 4) {
            Text(size).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.9)
            Capsule().fill(Kit.selected).frame(height: 3)
                .overlay(alignment: .leading) {
                    GeometryReader { g in Capsule().fill(!essay.done ? Kit.faint : sent ? Theme.sent : Theme.accent).frame(width: g.size.width * part) }
                }
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func links(_ sent: [FinalDoc]?) -> some View {
        if let fin = sent?.first, let u = URL(string: fin.url) {
            link("doc.text.fill", Theme.sent, u).accessibilityLabel("Open the final essays you sent").accessibilityIdentifier("essay-final-open")
        }
        if !essay.doc.isEmpty, let u = URL(string: essay.doc) {
            link("doc.text", Theme.accent, u).accessibilityLabel("Open its Google Doc")
        }
    }

    private func link(_ icon: String, _ color: Color, _ to: URL) -> some View {
        Button { openURL(to) } label: { Image(systemName: icon).foregroundStyle(color).frame(width: 28, height: space.tap).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    private var menu: some View {
        Menu {
            if !essay.general { Button { go(.school(essay.school)) } label: { Label("Open the school", systemImage: "building.columns") } }
            Button { docText = essay.doc; linking = true } label: { Label(essay.doc.isEmpty ? "Link a Google Doc" : "Change the doc link", systemImage: "link") }
            if !essay.doc.isEmpty {
                Button(role: .destructive) { change("Doc link removed") { $0.doc = ""; $0.docTitle = "" } } label: { Label("Remove the doc link", systemImage: "link.badge.plus") }
            }
            Menu("Kind of essay") {
                ForEach(Apps.families, id: \.id) { f in
                    Button { change("\(essay.title): \(f.name)") { $0.fam = f.id } } label: { if f.id == essay.fam { Label(f.name, systemImage: "checkmark") } else { Text(f.name) } }
                }
            }
        } label: { Image(systemName: "ellipsis").font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: space.tap, height: space.tap).contentShape(Rectangle()) }.accessibilityLabel("More")
        .disabled(store.snapshot.readOnlyReason != nil)
    }

    private func change(_ message: String, _ f: @escaping (inout Essay) -> Void) {
        AppsData.shared.edit(store) { e, m in try e.editEssay(essay, model: m, message: message, f) }
    }
}
