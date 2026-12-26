import NexusCore
import SwiftUI

/// The map of a client's app, made on the laptop from its code: a card for each screen (what it is for, who asked for it, its pieces, where it
/// leads, its open requests), the pieces on every page, and the parts shared between his clients' apps with who uses which version.
/// Pressing a piece says what it is for and which screens have it. Changing a version is the laptop's.
struct ClientMapView: View {
    let client: String
    let pushed: Bool
    let go: (ClientPage) -> Void

    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var map: ClientMap?
    @State private var began = false
    @State private var piece: ClientMap.Piece?
    @State private var width: CGFloat = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHead(title: pushed ? nil : "Map", sub: about).padding(.horizontal, -16)
                    if let map {
                        page(map, proxy)
                    } else if began {
                        EmptyNote(title: "No map yet", detail: "Your laptop makes it from the app's code.", icon: "map")
                    } else {
                        LoadingNote(what: "Reading the map", rows: 3)
                    }
                }
                .padding(.horizontal, 16).padding(.top, pushed ? 0 : 12).padding(.bottom, 80)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .accessibilityIdentifier("client-map")
        }
        .background(Kit.page)
        .modifier(ClientBar(pushed: pushed, title: "Map"))
        .task(id: lib.version) { await load() }
        .sheet(item: $piece) { p in
            if let map { ClientPieceSheet(piece: p, map: map) }
        }
    }

    private var about: String {
        guard let c = lib.list?[client] else { return "" }
        return "What each screen of \(c.appName) is for"
    }

    private func load() async {
        let data = store.folder
        let c = client
        let got = await Task.detached(priority: .userInitiated) { Clients.map(of: c, in: data) }.value
        guard !Task.isCancelled else { return }
        map = got
        began = true
    }

    /// side by side on the iPad, one under the other on the iPhone
    private var columns: Int { Device.isPhone ? 1 : max(1, Int((width - 32 + 12) / (280 + 12))) }

    /// Cards in columns, each under the one above it whatever its neighbour's height. Plain stacks, not a lazy grid: a lazy grid measuring
    /// cards of wrapped chips let them go and took them back without end, and the app froze.
    private func cards<T: Identifiable, C: View>(_ all: [T], @ViewBuilder card: @escaping (T) -> C) -> some View {
        let n: Int = min(columns, max(1, all.count))
        return HStack(alignment: .top, spacing: 12) {
            ForEach(0..<n, id: \.self) { col in
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(stride(from: col, to: all.count, by: n).map { all[$0] }) { card($0) }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }

    @ViewBuilder private func page(_ m: ClientMap, _ proxy: ScrollViewProxy) -> some View {
        cards(m.screens) { s in card(s, m, proxy).id(s.id) }
        let round = m.pieces.filter(\.everywhere)
        if !round.isEmpty {
            heading("On every page")
            chips(round)
        }
        if !m.shared.isEmpty {
            heading("Shared parts")
            cards(m.shared) { p in shared(p) }
        }
    }

    private func heading(_ t: String) -> some View {
        Text(t).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).padding(.top, 10).accessibilityAddTraits(.isHeader)
    }

    private func small(_ t: String) -> some View {
        Text(t).font(.nx(.footnote)).foregroundStyle(Kit.muted)
    }

    // MARK: a screen

    private func card(_ s: ClientMap.Screen, _ m: ClientMap, _ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(s.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                if !s.what.isEmpty { Text(s.what).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                if s.extra { small("A feature, not everyone has it") }
            }
            if let a = s.asked { asked(a) }
            if !s.pieces.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    small("Pieces")
                    chips(s.pieces.compactMap { m[piece: $0] })
                }
            }
            if !s.opens.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    small("Leads to")
                    FlowRow(spacing: 6) {
                        ForEach(s.opens.compactMap { m[screen: $0] }) { to in
                            Button { withAnimation { proxy.scrollTo(to.id, anchor: .top) } } label: { chip(to.name, icon: "arrow.right") }
                                .buttonStyle(.plain)
                                .accessibilityHint("Shows its card")
                        }
                    }
                }
            }
            if !s.reports.isEmpty { reports(s.reports) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-map-screen-\(s.id)")
    }

    private func asked(_ a: ClientMap.Asked) -> some View {
        let day: String? = Clients.date(a.when + "T12:00:00Z")?.formatted(.dateTime.day().month(.abbreviated).year())
        let who: String = a.who.isEmpty ? "Asked for" : "\(a.who) asked for it"
        return VStack(alignment: .leading, spacing: 3) {
            small([who, day].compactMap { $0 }.joined(separator: ", "))
            if !a.words.isEmpty { Text("“\(a.words)”").font(.nx(.subheadline)).foregroundStyle(Kit.ink) }
        }
        .accessibilityElement(children: .combine)
    }

    private func reports(_ all: [ClientMap.Report]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            small(all.count == 1 ? "1 open request" : "\(all.count) open requests")
            ForEach(all) { r in
                Button { go(.requests(client: client, open: r.id)) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(r.state.tone.color).frame(width: 7, height: 7)
                        Text(r.title).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Request, \(r.title), \(r.state.word)")
                .accessibilityIdentifier("client-map-request")
            }
        }
    }

    // MARK: pieces and shared parts

    private func chips(_ all: [ClientMap.Piece]) -> some View {
        FlowRow(spacing: 6) {
            ForEach(all) { p in
                Button { piece = p } label: { chip(p.name) }
                    .buttonStyle(.plain)
                    .accessibilityHint("What it is for and where it is")
                    .accessibilityIdentifier("client-map-piece-\(p.id)")
            }
        }
    }

    private func chip(_ words: String, icon: String? = nil) -> some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).imageScale(.small).foregroundStyle(Kit.muted).accessibilityHidden(true) }
            Text(words).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
        }
        .font(.nx(.footnote, .medium))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    private func shared(_ p: ClientMap.Shared) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(p.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                if !p.what.isEmpty { Text(p.what).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                if let f = p.from { small("First made for \(name(f))") }
            }
            if p.uses.isEmpty { small("Nobody uses it yet") }
            ForEach(p.uses) { u in
                let old: Bool = p.isBehind(u)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name(u.client)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 8)
                    Text(old ? "version \(u.version), behind" : "version \(u.version)").foregroundStyle(old ? Theme.soon : Kit.muted)
                }
                .font(.nx(.subheadline))
                .accessibilityElement(children: .combine)
            }
            if let n = p.newest, p.uses.contains(where: p.isBehind) {
                small(p.news.isEmpty ? "The newest is version \(n)" : "New in version \(n): \(p.news)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-map-shared-\(p.id)")
    }

    private func name(_ client: String) -> String { lib.list?[client]?.name ?? client }
}

/// One piece of the app: what it is for and which screens have it.
private struct ClientPieceSheet: View {
    var piece: ClientMap.Piece
    var map: ClientMap
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !piece.what.isEmpty { Text(piece.what).font(.nx(.body)).foregroundStyle(Kit.ink) }
                    if piece.everywhere {
                        Text("On every page").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    } else {
                        names("Screens that have it", piece.screens.compactMap { map[screen: $0]?.name })
                    }
                    names("Used by", piece.within.compactMap { map[piece: $0]?.name })
                    if piece.shared != nil {
                        Text("A shared part: the same one can be in more than one app.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(Kit.page)
            .navigationTitle(piece.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("client-piece-done") }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private func names(_ title: String, _ all: [String]) -> some View {
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                ForEach(all, id: \.self) { n in Text(n).font(.nx(.body)).foregroundStyle(Kit.ink) }
            }
        }
    }
}
