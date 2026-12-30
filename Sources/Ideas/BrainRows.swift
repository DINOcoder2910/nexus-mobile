import SwiftUI
import ImageIO
import NexusCore

// The Brain's parts (BrainView.swift puts them together): the colours of its people and topics, the Keep box, a kept thing's row, and
// the same as the map in a list (BrainSideList), beside the kept things or as the iPhone's page (BrainListPage).

/// A topic's colour: its class's when it is called as one, else its kind's, as on the map (the laptop's topicHue).
enum BrainHue {
    private static let kinds: [String: String] = ["person": "violet", "topic": "pink", "project": "teal", "college": "slate", "place": "olive"]

    /// `hue` is "ws:<a class's name>", a kind, or "alone" (BrainLinks.Placed)
    static func pair(_ hue: String, _ byName: [String: Workstream]) -> (light: String, dark: String) {
        if hue.hasPrefix("ws:") {
            guard let w = byName[String(hue.dropFirst(3))] else { return Tok.faint }
            return Theme.workstreamHex(w.color, key: w.id)
        }
        return kinds[hue].flatMap { WorkstreamColor.hex[$0] } ?? Tok.faint
    }
}

/// The names the rows need, worked out once when the Brain is read: what a topic is really called, its kind, and the classes.
struct BrainNames {
    private var pages: [String: (name: String, kind: String)] = [:]
    private(set) var classes: [String: Workstream] = [:]

    @MainActor
    init(_ all: [Brain.Page] = [], _ store: NexusStore? = nil) {
        for p in all {
            for n in [p.name] + p.aliases where pages[n.lowercased()] == nil { pages[n.lowercased()] = (p.name, p.kind) }
        }
        for w in store?.snapshot.workstreams.values.map({ $0 }) ?? [] { classes[w.name.lowercased()] = w }
    }

    func name(_ t: String) -> String { pages[t.lowercased()]?.name ?? t }
    func color(_ t: String) -> Color {
        let real = name(t)
        if let w = classes[real.lowercased()] { return Theme.dynamic(BrainHue.pair("ws:" + w.name, [w.name: w])) }
        return Theme.dynamic(BrainHue.pair(pages[t.lowercased()]?.kind == "person" ? "person" : "topic", [:]))
    }
}

/// The line to keep something: it looks like a box to write in and opens Capture, where he writes, dictates or adds a photo.
struct BrainKeepBox: View {
    let keep: () -> Void

    var body: some View {
        Button(action: keep) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Keep anything: a note, a link, a photo, a thing to do").font(.nx(.body)).foregroundStyle(Kit.muted)
                    .lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 18) {
                    ForEach(["photo", "mic", "paperclip"], id: \.self) { Image(systemName: $0).foregroundStyle(Kit.muted) }
                    Spacer(minLength: 0)
                    Text("Claude files it").font(.nx(.footnote)).foregroundStyle(Kit.faint)
                    Text("Keep").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                }
                .font(.nx(.callout))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).strokeBorder(Kit.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Keep something")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("brain.keep")
    }
}

/// One kept thing in a list: its kind or its picture, its title and one line of it; at the end the topic it is about (a press opens
/// that), or when it was kept on a topic's own page.
struct BrainKeptRow: View {
    enum End { case topic(BrainNames, (String) -> Void), when(today: String) }
    let item: Brain.Item
    let end: End
    /// room for the topic at the row's end; else it stands under the words
    var wide = false
    /// its page, where a link has to push it (a page that is itself in the iPad's path); else `open` says what a press does
    var page: BrainItemPage?
    let open: () -> Void

    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let page { NavigationLink { page } label: { words } } else { Button(action: open) { words } }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("brain.item." + item.id)
            if wide, case .topic(let names, let go) = end { topic(names, go) }
        }
        .padding(.vertical, 6)
        .frame(minHeight: space.row2)
    }

    private var words: some View {
        HStack(spacing: 12) {
            BrainThumb(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(wide ? 1 : 2).multilineTextAlignment(.leading)
                if !line.isEmpty { Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
                if !wide { under }
            }
            Spacer(minLength: 0)
            if case .when(let today) = end { Text(when(today)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize() }
        }
        .contentShape(Rectangle())
    }

    private var line: String {
        let words = BlockFacts.plainText(item.excerpt)
        guard let u = item.url, let host = URL(string: u)?.host() else { return words }
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return words.isEmpty ? site : "\(site) · \(words)"
    }

    @ViewBuilder private var under: some View {
        if case .topic(let names, _) = end {
            if let t = item.topics.first {
                name(t, names).font(.nx(.caption))
            } else if !item.isSorted {
                Text("Not sorted").font(.nx(.caption)).foregroundStyle(Theme.dynamic(Tok.warn))
            }
        }
    }

    private func name(_ t: String, _ names: BrainNames) -> some View {
        HStack(spacing: 6) {
            Circle().fill(names.color(t)).frame(width: 7, height: 7)
            Text(names.name(t)).foregroundStyle(Kit.muted).lineLimit(1)
            if item.topics.count > 1 { Text("+\(item.topics.count - 1)").foregroundStyle(Kit.faint) }
        }
    }

    @ViewBuilder private func topic(_ names: BrainNames, _ go: @escaping (String) -> Void) -> some View {
        if let t = item.topics.first {
            Button { go(names.name(t)) } label: {
                name(t, names).font(.nx(.footnote)).frame(maxWidth: 150, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .hoverEffect()
            .accessibilityLabel("Open \(names.name(t))")
            .accessibilityIdentifier("brain.item.topic")
        } else if !item.isSorted {
            Text("Not sorted").font(.nx(.footnote)).foregroundStyle(Theme.dynamic(Tok.warn)).fixedSize()
        }
    }

    private func when(_ today: String) -> String {
        let time: String = item.added.count >= 16 ? String(item.added.dropFirst(11).prefix(5)) : ""
        return item.day == today ? "today \(time)" : item.day.isEmpty ? "" : Days.label(item.day)
    }
}

/// A kept photo small, read off the main thread; anything else its kind's symbol.
private struct BrainThumb: View {
    let item: Brain.Item
    @Environment(NexusStore.self) private var store
    @State private var picture: UIImage?

    private static let pictures: Set<String> = ["jpg", "jpeg", "png", "heic", "webp", "gif"]

    var body: some View {
        ZStack {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFill()
            } else {
                Image(systemName: BrainItemPage.icon(item.kind)).font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
        }
        .frame(width: 40, height: 40)
        .background(Kit.rests)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityHidden(true)
        .task(id: item.file) {
            guard let f = item.file, Self.pictures.contains((f as NSString).pathExtension.lowercased()) else { return }
            let url = store.folder.appendingPathComponent(f)
            picture = await Task.detached(priority: .utility) { Self.small(url) }.value
        }
    }

    nonisolated private static func small(_ url: URL) -> UIImage? {
        let how = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 120] as CFDictionary
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let c = CGImageSourceCreateThumbnailAtIndex(s, 0, how) else { return nil }
        return UIImage(cgImage: c)
    }
}

// MARK: the same as the map, in a list

/// What the list is made of: the people and topics by their pages, the hubs Nexus makes itself, and Claude's memory topics.
struct BrainShelfList {
    var items: [Brain.Item] = []
    var pages: [Brain.Page] = []
    var knows: [ClaudeMemory.Topic] = []

    /// The hub groups, the people and topics that have a page or something kept left out (by name or another name).
    func hubs(_ groups: [BrainLinks.HubGroup], besides rows: [Brain.TopicRow]) -> [BrainLinks.HubGroup] {
        var here = Set<String>(rows.map { $0.name.lowercased() })
        for p in pages { for n in [p.name] + p.aliases { here.insert(n.lowercased()) } }
        return groups.compactMap { g -> BrainLinks.HubGroup? in
            guard g.kind == "person" || g.kind == "topic" else { return g }
            var out = g
            out.rows = g.rows.filter { !here.contains($0.node.title.lowercased()) }
            return out.rows.isEmpty ? nil : out
        }
    }
}

/// Subjects, colleges, projects, people and topics in columns, tags on top, what Claude knows at the end.
struct BrainSideList: View {
    let shelf: BrainShelfList
    let loaded: Bool

    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @Environment(\.space) private var space
    @State private var graph = BrainGraphModel.shared
    /// a tag picked over the topics ("Claude research"): only its pages, each saying how old its notes are
    @State private var tag: String?
    /// the long groups shown whole
    @State private var whole: Set<String> = []
    @State private var width: CGFloat = 0

    /// one group of the list: hubs, or people and topics by their pages with the hubs that have none after them
    private struct Part: Identifiable {
        var id: String, head: String, rows: [Brain.TopicRow] = [], hubs: [BrainLinks.HubRow] = []
        var count: Int { rows.count + hubs.count }
    }

    var body: some View {
        let every: [Brain.TopicRow] = Brain.topicRows(items: shelf.items, pages: shelf.pages)
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                tags
                if let tag { tagged(tag, every) } else { groups(every) }
            }
            .padding(space.colPad)
            .padding(.bottom, 70)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("brain.list")
    }

    @ViewBuilder private var tags: some View {
        let tags = Brain.tagCounts(shelf.pages)
        if !tags.isEmpty {
            FlowRow(spacing: 8) {
                ForEach(tags) { g in
                    let on: Bool = tag == g.name
                    Button { tag = on ? nil : g.name } label: {
                        Label("\(g.name) \(g.pages)", systemImage: "tag").font(.nx(.footnote, .medium)).foregroundStyle(on ? Theme.accent : Kit.muted)
                            .padding(.horizontal, 10).frame(minHeight: space.tap)
                            .background(on ? Kit.accentWash : Kit.rests, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("brain.tag." + g.name)
                }
            }
        }
    }

    private func tagged(_ tag: String, _ every: [Brain.TopicRow]) -> some View {
        let rows = every.filter { r in r.tags.contains { $0.lowercased() == tag.lowercased() } }
        return VStack(alignment: .leading, spacing: 0) {
            head("\(tag) · \(rows.count)")
            ForEach(rows) { r in topicRow(r, dated: true) }
        }
    }

    // MARK: the groups in columns

    private func groups(_ every: [Brain.TopicRow]) -> some View {
        let hubs = shelf.hubs(graph.made?.groups ?? [], besides: every)
        var parts: [Part] = hubs.filter { $0.kind != "person" && $0.kind != "topic" }.map { Part(id: $0.kind, head: $0.head, hubs: $0.rows) }
        for (kind, name) in [("person", "People"), ("topic", "Topics")] {
            let p = Part(id: kind, head: name, rows: every.filter { ($0.kind == "person") == (kind == "person") }, hubs: hubs.first { $0.kind == kind }?.rows ?? [])
            if p.count > 0 { parts.append(p) }
        }
        let columns: [[String]] = width >= 620 ? [["subject", "exam", "college"], ["project", "person"], ["topic", "place"]]
            : width >= 400 ? [["subject", "exam", "college", "project"], ["person", "topic", "place"]]
            : [["subject", "exam", "college", "project", "person", "topic", "place"]]
        let empty: Bool = loaded && parts.isEmpty
        return VStack(alignment: .leading, spacing: space.partGap) {
            if empty {
                Text("No people or topics yet: Claude links each thing you keep to the people and topics it is about.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("brain.none")
            }
            HStack(alignment: .top, spacing: 28) {
                ForEach(columns, id: \.self) { kinds in
                    VStack(alignment: .leading, spacing: space.partGap) {
                        ForEach(kinds, id: \.self) { k in if let p = parts.first(where: { $0.id == k }) { part(p) } }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            if !shelf.knows.isEmpty { knows }
        }
    }

    private func head(_ words: String) -> some View {
        Text(words).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader).padding(.bottom, 4)
    }

    private func part(_ p: Part) -> some View {
        let long: Bool = p.count > BrainLinks.hubFold
        let all: Bool = p.id == "subject" || !long || whole.contains(p.id)
        let rows = all ? p.rows : Array(p.rows.prefix(BrainLinks.hubFold))
        let hubs = all ? p.hubs : Array(p.hubs.prefix(BrainLinks.hubFold - rows.count))
        return VStack(alignment: .leading, spacing: 0) {
            head(long ? "\(p.head) · \(p.count)" : p.head)
            ForEach(rows) { r in topicRow(r) }
            ForEach(hubs) { r in hubRow(r) }
            if !all {
                Button("Show all \(p.count)") { whole.insert(p.id) }
                    .font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent).buttonStyle(.plain).frame(minHeight: 44)
                    .accessibilityIdentifier("brain.hubs.more." + p.id)
            }
        }
    }

    private func hubRow(_ r: BrainLinks.HubRow) -> some View {
        go(LinkOpen.page(r.node)) {
            line(LinkLook.icon(r.node.kind), hubColor(r.node), r.title, r.sub, r.count > 0 ? BrainLinks.thousands(r.count) : "")
        }
        .accessibilityIdentifier("brain.hub." + r.node.title)
    }

    private func topicRow(_ r: Brain.TopicRow, dated: Bool = false) -> some View {
        go(.brainTopic(r.name)) {
            line(r.kind == "person" ? "person.crop.circle" : "number", Kit.muted, r.name, dated ? Brain.asOf(r.updated, today: store.today) : nil,
                 r.items > 0 ? "\(r.items)" : "", late: dated && Brain.isStale(r.updated, today: store.today))
        }
        .accessibilityIdentifier("brain.topic." + r.name)
    }

    private func line(_ icon: String, _ tint: Color, _ name: String, _ under: String?, _ count: String, late: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.nx(.subheadline)).foregroundStyle(tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                if let under, !under.isEmpty { Text(under).font(.nx(.caption)).foregroundStyle(late ? Theme.dynamic(Tok.warn) : Kit.muted).lineLimit(1) }
            }
            Spacer(minLength: 4)
            Text(count).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
        }
        .frame(minHeight: max(44, space.row - 4))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// `pushPage` where there is one on the iPad (beside the map it turns the left half), a link on the iPhone
    @ViewBuilder private func go<L: View>(_ screen: Screen, @ViewBuilder _ label: () -> L) -> some View {
        Group {
            if let pushPage, !Device.isPhone {
                Button { pushPage(screen) } label: { label() }
            } else {
                NavigationLink(value: screen) { label() }
            }
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .contextMenu {
            if let pushPage { Button { pushPage(screen) } label: { Label("Open", systemImage: "arrow.up.right.square") } }
            NewTabItem(screen: screen)
        }
    }

    /// a subject in its own colour, as in the sidebar
    private func hubColor(_ n: BrainLinks.Node) -> Color {
        guard n.kind == "subject", let id = n.open?.id, store.workstream(id) != nil else { return Kit.muted }
        return store.color(workstream: id)
    }

    private var knows: some View {
        VStack(alignment: .leading, spacing: 0) {
            head("What Claude knows")
            ForEach(shelf.knows) { t in
                NavigationLink { ClaudeMemoryView(only: t.name) } label: {
                    line("sparkles", Theme.claude, t.title, nil, t.facts.count == 1 ? "1 fact" : "\(t.facts.count) facts")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("brain-memory-topic")
            }
        }
        .frame(maxWidth: 420, alignment: .leading)
    }
}

/// The list as a page of its own (Screen.brainList): the iPhone's, and a narrow iPad's.
struct BrainListPage: View {
    @Environment(NexusStore.self) private var store
    @State private var shelf = BrainShelfList()
    @State private var loaded = false

    var body: some View {
        BrainSideList(shelf: shelf, loaded: loaded)
            .background(Kit.page)
            .navigationTitle("People and topics")
            .phoneName("People and topics", taken: 60)
            .navigationBarTitleDisplayMode(.inline)
            .task(id: store.snapshot.loadedAt) {
                let root = store.folder
                shelf = await Task.detached(priority: .userInitiated) { () -> BrainShelfList in
                    let kept = BrainFiles.read(root)
                    return BrainShelfList(items: kept.items, pages: kept.pages, knows: ClaudeMemory.topics(in: root))
                }.value
                loaded = true
                await BrainGraphModel.shared.load(store)
            }
    }
}
