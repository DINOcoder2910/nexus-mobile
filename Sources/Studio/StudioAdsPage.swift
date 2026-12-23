import NexusCore
import SwiftUI

/// An ad set, by month, the newest first: each ad in the size he picks, Good or Leave out, the words beside it, and where its claims
/// come from.
struct StudioAdsPage: View {
    let model: StudioSetModel
    let set: StudioSet
    let wide: Bool
    let size: CGSize

    private var months: [String] { Array(Set(set.ads.map { $0.month })).sorted(by: >) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(summary).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("studio-ads-summary")
                    StudioWhole(model: model, prompt: "Note for Claude about all of them")
                }
                .frame(maxWidth: 720, alignment: .leading)
                if set.ads.isEmpty { EmptyNote(title: "No ads yet", detail: "They come here from your laptop when they are ready.", icon: "megaphone") }
                ForEach(months, id: \.self) { m in month(m) }
            }
            .padding(16)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder private func month(_ m: String) -> some View {
        let ads: [StudioSet.Ad] = set.ads.filter { $0.month == m }
        if !m.isEmpty { StudioHead(title: Studio.monthName(m)) }
        ForEach(ads) { a in
            StudioAdCard(model: model, ad: a, pieces: set.pieces(of: a.id), wide: wide, tallest: wide ? 460 : max(300, size.height * 0.56))
        }
    }

    private var summary: String {
        var fresh = 0, good = 0, off = 0
        for a in set.ads {
            switch a.state {
            case nil: fresh += 1
            case .good: good += 1
            case .off: off += 1
            }
        }
        var parts: [String] = []
        if fresh > 0 { parts.append("\(fresh) new") }
        if good > 0 { parts.append("\(good) good") }
        if off > 0 { parts.append("\(off) left out") }
        return parts.joined(separator: ", ")
    }
}

private struct StudioAdCard: View {
    let model: StudioSetModel
    let ad: StudioSet.Ad
    let pieces: [StudioSet.Piece]
    let wide: Bool
    let tallest: CGFloat
    @State private var pick = ""

    var body: some View {
        Group {
            if wide {
                HStack(alignment: .top, spacing: 24) {
                    preview.frame(width: 380)
                    words.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    title
                    preview
                    rest
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
        .onChange(of: pick) { _, _ in if pieces.contains(where: { $0.id == model.playing }) { model.stop() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio-ad-\(ad.id)")
    }

    // MARK: its sizes

    /// One for each size, in the order sent: the film once it is here, else the picture.
    private var sizes: [StudioSet.Piece] {
        var out: [StudioSet.Piece] = []
        for p in pieces {
            let k: String = p.size ?? p.id
            guard let i = out.firstIndex(where: { ($0.size ?? $0.id) == k }) else { out.append(p); continue }
            if better(p, than: out[i]) { out[i] = p }
        }
        return out
    }

    private func better(_ p: StudioSet.Piece, than q: StudioSet.Piece) -> Bool {
        let here: Bool = model.entry?.file(p.file) != nil
        let there: Bool = model.entry?.file(q.file) != nil
        if here != there { return here }
        return p.film && !q.film
    }

    @ViewBuilder private var preview: some View {
        let all: [StudioSet.Piece] = sizes
        if let p = all.first(where: { ($0.size ?? $0.id) == pick }) ?? all.first {
            VStack(alignment: .leading, spacing: 10) {
                if all.count > 1 { StudioSizes(sizes: all, pick: chosen(p), id: "studio-ad-size-\(ad.id)") }
                StudioSetPieceView(model: model, piece: p, title: "\(ad.name), \(p.sizeName)", tallest: tallest, instead: picture(like: p), onOpen: { open(p) })
                    .opacity(ad.state == .off ? 0.5 : 1)
                HStack(spacing: 8) {
                    if p.w > 0 && p.h > 0 { Text("\(p.w) × \(p.h)").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted) }
                    Spacer(minLength: 8)
                    StudioShareButton(model: model, piece: p)
                }
                if p.old { StudioOld() }
            }
        } else {
            StudioStill(url: nil, icon: "megaphone", coming: "No picture yet").aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        }
    }

    private func chosen(_ p: StudioSet.Piece) -> Binding<String> {
        Binding(get: { p.size ?? p.id }, set: { pick = $0 })
    }

    /// The picture of the same size, shown until the film is pressed.
    private func picture(like p: StudioSet.Piece) -> String? {
        pieces.first { !$0.film && $0.size == p.size }?.file
    }

    private func open(_ p: StudioSet.Piece) {
        var list: [StudioLarge.Picture] = []
        for q in pieces where !q.film {
            if let u = model.entry?.file(q.file) { list.append(.init(id: q.id, name: "\(ad.name), \(q.sizeName)", url: u, piece: q)) }
        }
        model.large = StudioLarge(pictures: list, at: p.id)
    }

    // MARK: beside it

    private var words: some View {
        VStack(alignment: .leading, spacing: 14) {
            title
            rest
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ad.name.isEmpty ? "Ad" : ad.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            if !ad.idea.isEmpty { Text(ad.idea).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true) }
            if !ad.why.isEmpty { Text(ad.why).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }

    @ViewBuilder private var rest: some View {
        if model.canWrite { StudioAdState(model: model, ad: ad) }
        if !ad.wrong.isEmpty { found }
        StudioAdWords(model: model, ad: ad)
        if !ad.claims.isEmpty { claims }
        StudioSay(model: model, on: "ad:\(ad.id)", prompt: "Note for Claude about this ad")
    }

    private var found: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("The check found").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.soon)
            ForEach(ad.wrong.indices, id: \.self) { i in
                Text(ad.wrong[i]).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.warnWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("studio-ad-wrong-\(ad.id)")
    }

    private var claims: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Where each claim comes from").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            ForEach(ad.claims.indices, id: \.self) { i in claim(ad.claims[i]) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("studio-ad-claims-\(ad.id)")
    }

    @ViewBuilder private func claim(_ c: StudioSet.Claim) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(c.says).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            if c.from.hasPrefix("https://"), let url = URL(string: c.from) {
                Link(destination: url) {
                    Text(url.host() ?? c.from).font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent).frame(minHeight: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("From \(url.host() ?? c.from)")
            } else if !c.from.isEmpty {
                Text(c.from).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Good, or Leave out; pressed again, neither.
private struct StudioAdState: View {
    let model: StudioSetModel
    let ad: StudioSet.Ad

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                button("Good", "checkmark", .good)
                button("Leave out", "minus.circle", .off)
            }
            if model.entry?.notes.waits(.state(ad: ad.id, state: nil)) == true {
                Text("Waiting for your laptop").font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("studio-ad-waits-\(ad.id)")
            }
        }
    }

    private func button(_ title: String, _ icon: String, _ state: StudioSet.AdState) -> some View {
        let on: Bool = ad.state == state
        let ground: Color = on ? (state == .good ? Theme.accent : Kit.selected) : Kit.hover
        let ink: Color = on && state == .good ? Kit.onAccent : Kit.ink
        return Button { model.set(state, ad) } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                Text(title).font(.nx(.subheadline, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(ground, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 220)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("studio-ad-\(state.rawValue)-\(ad.id)")
    }
}

/// The words beside an ad: each to copy, and all of them to change where they stand.
private struct StudioAdWords: View {
    let model: StudioSetModel
    let ad: StudioSet.Ad
    @State private var editing = false
    @State private var draft: [StudioSet.Field: String] = [:]
    /// as they were when he began: only what he changed is written
    @State private var before: [StudioSet.Field: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Words beside it").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                if model.canWrite && !editing {
                    Button { begin() } label: {
                        Text("Edit").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit the words")
                    .accessibilityIdentifier("studio-ad-edit-\(ad.id)")
                }
            }
            if editing { fields } else { shown }
        }
        .accessibilityElement(children: .contain)
    }

    static func name(_ f: StudioSet.Field) -> String {
        switch f {
        case .text: return "Text"
        case .headline: return "Headline"
        case .line: return "Line under it"
        }
    }

    @ViewBuilder private var shown: some View {
        ForEach(StudioSet.Field.allCases, id: \.self) { f in
            if !ad[f].isEmpty { row(f) }
        }
        if StudioSet.Field.allCases.allSatisfy({ ad[$0].isEmpty }) {
            Text("None yet").font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
    }

    private func row(_ f: StudioSet.Field) -> some View {
        let waits: Bool = model.entry?.notes.waits(.copy(ad: ad.id, field: f, text: "")) ?? false
        let name: String = Self.name(f)
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(waits ? "\(name), waiting for your laptop" : name).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                Text(ad[f]).font(.nx(.callout)).foregroundStyle(Kit.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("studio-ad-\(f.rawValue)-\(ad.id)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StudioCopyButton(text: ad[f], what: name.lowercased(), id: "studio-ad-copy-\(f.rawValue)-\(ad.id)")
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(StudioSet.Field.allCases, id: \.self) { f in
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.name(f)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    TextField(Self.name(f), text: words(f), axis: .vertical)
                        .textFieldStyle(.kit).font(.nx(.body)).lineLimit(f == .text ? 2...10 : 1...3)
                        .accessibilityIdentifier("studio-ad-box-\(f.rawValue)-\(ad.id)")
                }
            }
            HStack(spacing: 10) {
                Button("Save") { save() }.mainButton()
                    .accessibilityIdentifier("studio-ad-save-\(ad.id)")
                Button("Cancel") { editing = false }.softButton()
            }
        }
    }

    private func words(_ f: StudioSet.Field) -> Binding<String> {
        Binding(get: { draft[f] ?? "" }, set: { draft[f] = $0 })
    }

    private func begin() {
        var d: [StudioSet.Field: String] = [:]
        for f in StudioSet.Field.allCases { d[f] = ad[f] }
        draft = d
        before = d
        editing = true
    }

    private func save() {
        var changed: [StudioSet.Field: String] = [:]
        for f in StudioSet.Field.allCases where draft[f] != before[f] { changed[f] = draft[f] }
        model.write(changed, ad)
        editing = false
    }
}
