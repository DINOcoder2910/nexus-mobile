import SwiftUI
import NexusCore

// The linked Brain's parts on the iPad and iPhone (nexus ties.rs; the laptop's desktop/src/brain/Linked.tsx): a thing's Linked rows,
// the small ring map of its links, and a hub's own page. What the backend answers and every word about it is NexusCore BrainLinks;
// nothing here works a link out. The whole map is BrainMap.swift.

/// How a linked thing looks: its kind's symbol, its link type's colour (the laptop's ICON and TYPE_COLOR).
enum LinkLook {
    static func icon(_ kind: String) -> String {
        switch kind {
        case "subject", "place": return "folder"
        case "unit", "college", "lesson": return "graduationcap"
        case "exam": return "flag"
        case "project": return "cube"
        case "person": return "person.crop.circle"
        case "topic": return "number"
        case "task": return "checkmark.circle"
        case "pdf": return "doc.richtext"
        case "board": return "scribble.variable"
        case "note": return "doc.text"
        case "deck": return "rectangle.on.rectangle.angled"
        case "recording": return "waveform"
        case "idea": return "lightbulb"
        case "brain": return "sparkles"
        case "mail": return "envelope"
        case "day": return "calendar"
        case "file": return "doc"
        default: return "link"
        }
    }

    private static let typeHex: [String: String] = [
        "explains": "#3b82f6", "practises": "#16a34a", "answers": "#0d9488", "for": "#dc2626", "came from": "#9333ea",
        "with": "#ea580c", "about": "#db2777", "next": "#64748b", "replaces": "#a16207",
    ]
    static func typeColor(_ type: String) -> Color {
        guard let hex = typeHex[type] else { return Kit.faint }
        return Color(uiColor: Theme.uiColor(hex))
    }
}

/// Opens a linked thing where it lives (the laptop's openLink): a hub its page in the Brain, a person or topic its Brain page, the
/// rest their own screens. An open task closes first, as for a nexus:// link.
enum LinkOpen {
    /// `push` is the page's `pushPage`; outside a screen (the task panel) there is none, and RootView is asked instead.
    @MainActor
    static func open(_ node: BrainLinks.Node, store: NexusStore, push: ((Screen) -> Void)?) {
        guard let o = node.open else {
            store.toast = .init(message: "“\(node.title)” is gone")
            return
        }
        if o.kind == "task", !node.hub {
            store.openTaskId = o.id
            return
        }
        let overSheet: Bool = store.openTaskId != nil && Device.isPhone
        store.openTaskId = nil
        // (on the iPhone the task is a sheet: what opens waits until it has gone)
        if overSheet {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { go(node, o, store: store, push: push) }
        } else {
            go(node, o, store: store, push: push)
        }
    }

    /// Where a hub's page is: a person or topic has its Brain page, the others the hub page.
    static func page(_ node: BrainLinks.Node) -> Screen {
        if let o = node.open, o.kind == "brain" { return .brainTopic(o.name ?? node.title) }
        return .brainHub(node.key)
    }

    @MainActor
    private static func go(_ node: BrainLinks.Node, _ o: BrainLinks.Open, store: NexusStore, push: ((Screen) -> Void)?) {
        let show: (Screen) -> Void = push ?? { PagePushes.ask($0) }
        if node.hub || o.kind == "brain" { show(page(node)); return }
        let path: String = o.path ?? ""
        switch o.kind {
        case "board": store.openBoard = .init(path: path)
        case "recording":
            store.recordingOpen = path
            show(.recordings)
        case "idea":
            store.ideaFocus = o.id
            show(.ideas)
        case "mail":
            MailService.shared.openNext = (o.id ?? "").replacingOccurrences(of: "gmail/", with: "")
            show(.mail)
        case "subject": show(.subject(o.id ?? ""))
        case "lesson":
            let parts: [String] = node.key.components(separatedBy: "/")
            if parts.count > 1, parts[0] == "file:classes", let id = o.id, !id.isEmpty { show(.learn(parts[1], id)) } else { file(path, store: store, show: show) }
        default: file(path, store: store, show: show)
        }
    }

    @MainActor
    private static func file(_ path: String, store: NexusStore, show: (Screen) -> Void) {
        guard !path.isEmpty else { return }
        // (a kept thing: its own page, not its file)
        if path.hasPrefix("brain/"), path.hasSuffix(".md"), path.filter({ $0 == "/" }).count == 1 { show(.card(path)); return }
        store.fileOpen = path
        show(.files((path as NSString).deletingLastPathComponent))
    }
}

/// What a thing is linked to and its small map, read off the main thread, asked again while the backend is still working them out.
@MainActor @Observable
final class LinksLoader {
    private(set) var answer: BrainLinks.Answer?
    private(set) var ring: BrainLinks.RingMap?
    /// the backend has answered (or failed to) at least once
    private(set) var asked = false
    /// goes up when a link was taken away or given back: the views' `.task(id:)` then asks again
    private(set) var round = 0

    func again() { round += 1 }

    func groups(skip: [String]) -> [BrainLinks.Group] {
        (answer?.groups ?? []).filter { !skip.contains($0.type) && !$0.items.isEmpty }
    }

    private struct Got { var answer: BrainLinks.Answer?, ring: BrainLinks.RingMap? }

    /// `links` asks `linksOf`, `map` asks `linkMap`. Goes on until the backend is done reading or the view has gone.
    func load(_ args: [(String, JSONValue)], folder: URL, links: Bool = true, map: Bool = false) async {
        while !Task.isCancelled {
            let got: Got = await Task.detached(priority: .utility) { () -> Got in
                var g = Got()
                if links, let v = try? SharedBackend.shared.call("linksOf", args, folder: folder) { g.answer = BrainLinks.Answer.read(v) }
                if map, let v = try? SharedBackend.shared.call("linkMap", args, folder: folder) { g.ring = BrainLinks.RingMap.read(v) }
                return g
            }.value
            if Task.isCancelled { return }
            let reading: Bool = (got.answer?.reading ?? false) || (got.ring?.reading ?? false)
            // still being worked out: what it knows already, never nothing in place of what shows
            if links, !(got.answer?.reading ?? false) || (got.answer?.count ?? 0) > 0 { answer = got.answer }
            if map, !(got.ring?.reading ?? false) || !(got.ring?.nodes.isEmpty ?? true) { ring = got.ring }
            if !reading { asked = true; return }
            try? await Task.sleep(for: .seconds(BrainLinks.readAgain))
        }
    }

    /// Takes a link away (or gives it back) and lets sync and the other screens know. nil when it went well, else the reason.
    func write(_ cmd: String, _ item: BrainLinks.Item, type: String, store: NexusStore) async -> String? {
        let folder = store.folder
        let args: [(String, JSONValue)] = [("from", .string(item.from)), ("to", .string(item.to)), ("type", .string(type))]
        let failed: String? = await Task.detached(priority: .userInitiated) { () -> String? in
            do {
                _ = try SharedBackend.shared.call(cmd, args, folder: folder)
                return nil
            } catch {
                return (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
        }.value
        guard failed == nil else { return failed }
        store.reload()
        store.didWrite(touched: ["links"])
        again()
        return nil
    }
}

/// A thing's links, a row per type: "Part of", then what it is part of. Tap one to open it, hold it for who linked it and Take this
/// link away. Nothing at all when it has no links. `compact` shows six a row, then how many more. A page that is a List loads the
/// links itself and gives them as `from` (a row with nothing in it would still be a row).
struct LinkedRows: View {
    var key: String? = nil
    var path: String? = nil
    var task: String? = nil
    var name: String? = nil
    var compact = true
    var title: String? = "Linked"
    var skipTypes: [String] = []
    var from: LinksLoader? = nil
    /// what has to close before a link can open (a sheet or a cover these rows are in)
    var leaving: (() -> Void)? = nil
    /// on an iPhone page: each kind of link is a fold, kept under this page's name
    var folds: String? = nil

    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @State private var own = LinksLoader()
    @State private var opened: Set<String> = []

    private var links: LinksLoader { from ?? own }

    static func args(key: String?, path: String?, task: String?, name: String?) -> [(String, JSONValue)] {
        if let key { return [("key", .string(key))] }
        if let path { return [("path", .string(path))] }
        if let task { return [("task", .string(task))] }
        return [("name", .string(name ?? ""))]
    }

    private var askId: String { "\(key ?? "")|\(path ?? "")|\(task ?? "")|\(name ?? "")|\(own.round)" }

    var body: some View {
        if from != nil {
            rows
        } else {
            VStack(alignment: .leading, spacing: 0) { rows.padding(.top, 14) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .task(id: askId) {
                    // after the screen it is on is up
                    try? await Task.sleep(for: .milliseconds(own.asked ? 0 : 350))
                    if Task.isCancelled { return }
                    await own.load(Self.args(key: key, path: path, task: task, name: name), folder: store.folder)
                }
        }
    }

    @ViewBuilder private var rows: some View {
        let groups: [BrainLinks.Group] = links.groups(skip: skipTypes)
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: folds == nil ? 12 : 0) {
                if let title {
                    Text(title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("linked-title")
                }
                ForEach(groups) { g in
                    if let folds {
                        PhoneFold(g.label, page: folds, id: "link-" + g.type.replacingOccurrences(of: " ", with: "-") + "-" + g.label.lowercased().replacingOccurrences(of: " ", with: "-"),
                                  count: "\(g.total)", tint: LinkLook.typeColor(g.type)) { row(g, headed: false).padding(.bottom, 10) }
                    } else {
                        row(g)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("linked")
        }
    }

    private func row(_ g: BrainLinks.Group, headed: Bool = true) -> some View {
        let all: Bool = !compact || opened.contains(g.id)
        let shown: [BrainLinks.Item] = all ? g.items : Array(g.items.prefix(6))
        let more: Int = g.total - shown.count
        return VStack(alignment: .leading, spacing: 6) {
            if headed {
                HStack(spacing: 6) {
                    Circle().fill(LinkLook.typeColor(g.type)).frame(width: 7, height: 7)
                    Text(g.label).font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
                }
            }
            FlowRow(spacing: 6) {
                ForEach(shown, id: \.self) { i in
                    LinkChip(item: i, canChange: canChange(i), open: { open(i.node) }, take: { take(i, g) })
                }
                if more > 0 {
                    if all {
                        Text("and \(more) more").font(.nx(.footnote)).foregroundStyle(Kit.faint).frame(minHeight: 34)
                    } else {
                        Button { opened.insert(g.id) } label: {
                            Text("\(more) more").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent)
                                .padding(.horizontal, 8).frame(minHeight: 34).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("linked-more")
                    }
                }
            }
        }
    }

    private func canChange(_ i: BrainLinks.Item) -> Bool {
        store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil && !i.from.isEmpty && !i.to.isEmpty
    }

    private func open(_ n: BrainLinks.Node) {
        guard let leaving else { LinkOpen.open(n, store: store, push: pushPage); return }
        let store = store, push = pushPage
        leaving()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { LinkOpen.open(n, store: store, push: push) }
    }

    private func take(_ i: BrainLinks.Item, _ g: BrainLinks.Group) {
        let store = store, links = links, type = g.type
        Task { @MainActor in
            if let why = await links.write("linkRemove", i, type: type, store: store) {
                store.toast = .init(message: why)
                return
            }
            let undo = NexusStore.ToastAction(label: "Undo", testId: "linked-undo", run: {
                Task { @MainActor in
                    if let why = await links.write("linkRestore", i, type: type, store: store) { store.toast = .init(message: why) }
                }
            })
            store.toast = .init(message: "Link taken away. It won’t be made again", action: undo)
        }
    }
}

/// One linked thing: a tap opens it, a hold is its menu. (A Menu with a primary action, not a contextMenu: in a List that one
/// belongs to the whole row, whichever chip is held.)
private struct LinkChip: View {
    let item: BrainLinks.Item
    let canChange: Bool
    let open: () -> Void
    let take: () -> Void

    private var past: Bool { !(item.until ?? "").isEmpty }
    private var made: Bool { item.by == "decider" || item.by == "haiku" }

    var body: some View {
        Menu {
            Section(BrainLinks.madeBy(item)) {
                Button { open() } label: { Label("Open", systemImage: "arrow.up.forward.square") }
                if canChange {
                    Button(role: .destructive) { take() } label: { Label("Take this link away", systemImage: "minus.circle") }
                        .accessibilityIdentifier("linked-remove")
                }
            }
        } label: {
            label
        } primaryAction: {
            open()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .opacity(past ? 0.55 : 1)
        .accessibilityLabel(item.node.title)
        .accessibilityHint(BrainLinks.madeBy(item))
        .accessibilityIdentifier("linked-item")
    }

    private var label: some View {
        HStack(spacing: 6) {
            Image(systemName: LinkLook.icon(item.node.kind)).imageScale(.small).foregroundStyle(Kit.muted)
            Text(item.node.title).lineLimit(1)
            if made { Image(systemName: "sparkle").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.claude) }
        }
        .font(.nx(.footnote, item.node.hub ? .semibold : .regular))
        .foregroundStyle(Kit.ink)
        .padding(.horizontal, 10)
        .frame(minHeight: 34)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// What a file is linked to, over Files or a PDF: a sheet, closed before a link opens.
struct LinkedSheet: View {
    let path: String
    let leaving: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var links = LinksLoader()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(((path as NSString).lastPathComponent as NSString).deletingPathExtension).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    if !links.groups(skip: []).isEmpty {
                        LinkedRows(title: nil, from: links, leaving: leaving)
                    } else if links.asked {
                        Text("Nothing is linked to it yet.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Kit.page)
            .navigationTitle("Linked")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("linked-done") }
            }
        }
        .presentationDetents([.medium, .large])
        .modifier(SheetUndoBar())
        .task(id: links.round) { await links.load([("path", .string(path))], folder: store.folder) }
    }
}

/// The small map of a thing's links: it in the middle, what is one link away around it, each line in its type's colour. A tap opens
/// one. Hidden under three links (they read better as rows). As with LinkedRows, a List gives its own loader as `from`.
struct LinkRingMap: View {
    var key: String? = nil
    var name: String? = nil
    var from: LinksLoader? = nil
    var height: CGFloat = 300

    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @State private var own = LinksLoader()

    var body: some View {
        if let from {
            if let m = from.ring, m.worthDrawing { drawn(m) }
        } else {
            VStack(spacing: 0) {
                if let m = own.ring, m.worthDrawing { drawn(m) }
            }
            .frame(maxWidth: .infinity)
            .task(id: "\(key ?? "")|\(name ?? "")") {
                await own.load(LinkedRows.args(key: key, path: nil, task: nil, name: name), folder: store.folder, links: false, map: true)
            }
        }
    }

    private func drawn(_ m: BrainLinks.RingMap) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                RingDrawing(map: m, plan: RingPlan(m, width: Double(geo.size.width), height: Double(geo.size.height))) { n in
                    LinkOpen.open(n, store: store, push: pushPage)
                }
            }
            .frame(height: height)
            FlowRow(spacing: 12) {
                ForEach(m.types, id: \.self) { t in
                    HStack(spacing: 5) {
                        Circle().fill(LinkLook.typeColor(t)).frame(width: 7, height: 7)
                        Text(t).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("link-map")
    }
}

/// Where the ring map's dots and names go at a size: a name is cut to the room beside its dot, and left out where it would lie on
/// another (hubs' names go first).
private struct RingPlan {
    struct Dot: Identifiable {
        var node: BrainLinks.Node, at: CGPoint, side: Int, above: Bool, words: String?
        var id: String { node.key }
    }
    var dots: [Dot] = []
    var places: [String: CGPoint] = [:]
    var middle: CGPoint
    var title: String

    init(_ m: BrainLinks.RingMap, width: Double, height: Double) {
        middle = CGPoint(x: width / 2, y: height / 2)
        title = BrainLinks.short(m.center?.title ?? "", width < 500 ? 24 : 34)
        if let c = m.center { places[c.key] = middle }
        // a narrow screen draws the ring in, to leave the names room
        let squeeze: Double = width < 500 ? 0.78 : 1
        let letter: Double = 6.9
        let titleWide: Double = Double(title.count) * letter
        var taken: [CGRect] = [CGRect(x: width / 2 - titleWide / 2, y: height / 2 + 12, width: titleWide, height: 18)]
        let spots: [BrainLinks.Spot] = BrainLinks.ring(m.nodes, width: width, height: height)
        for (n, s) in zip(m.nodes, spots) {
            let at = CGPoint(x: width / 2 + (s.x - width / 2) * squeeze, y: s.y)
            places[n.key] = at
            dots.append(Dot(node: n, at: at, side: s.side, above: s.above, words: nil))
        }
        let order: [Int] = dots.indices.sorted { a, b in
            dots[a].node.hub != dots[b].node.hub ? dots[a].node.hub : a < b
        }
        for i in order {
            let d = dots[i]
            let px = Double(d.at.x), py = Double(d.at.y)
            let beside: Double = d.side > 0 ? width - px - 12 : px - 12
            let room: Double = d.side == 0 ? min(width * 0.6, 200) : beside
            let words: String = BrainLinks.short(d.node.title, min(28, max(6, Int(room / letter))))
            let w: Double = Double(words.count) * letter
            var x: Double = px - w / 2
            var y: Double = py - 8
            if d.side > 0 { x = px + 10 } else if d.side < 0 { x = px - 10 - w }
            if d.side == 0 { y = d.above ? py - 26 : py + 8 }
            let box = CGRect(x: x, y: y, width: w, height: 16)
            if taken.contains(where: { $0.intersects(box) }) { continue }
            taken.append(box)
            dots[i].words = words
        }
    }
}

private struct RingDrawing: View {
    let map: BrainLinks.RingMap
    let plan: RingPlan
    let open: (BrainLinks.Node) -> Void

    var body: some View {
        ZStack {
            Canvas { ctx, _ in lines(ctx) }.accessibilityHidden(true)
            ForEach(plan.dots) { d in dot(d) }
            Circle().fill(Theme.accent).frame(width: 18, height: 18).position(plan.middle).accessibilityHidden(true)
            Text(plan.title).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink).fixedSize()
                .position(x: plan.middle.x, y: plan.middle.y + 21)
        }
    }

    private func lines(_ ctx: GraphicsContext) {
        for e in map.edges {
            guard let a = plan.places[e.from], let b = plan.places[e.to] else { continue }
            var p = Path()
            p.move(to: a)
            p.addLine(to: b)
            let mid: Bool = map.atCenter(e)
            let c: Color = LinkLook.typeColor(e.type).opacity(mid ? 0.8 : 0.3)
            ctx.stroke(p, with: .color(c), lineWidth: mid ? 1.6 : 0.8)
        }
    }

    private func dot(_ d: RingPlan.Dot) -> some View {
        let size: CGFloat = d.node.hub ? 12 : 8
        return Button { open(d.node) } label: {
            Circle().fill(d.node.hub ? Theme.accent : Kit.muted).frame(width: size, height: size)
                .frame(width: 36, height: 34)
                .contentShape(Rectangle())
                .overlay(alignment: alignment(d)) { words(d) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.node.title)
        .accessibilityIdentifier("link-map-node")
        .position(d.at)
    }

    /// the name outside the ring: its near edge 10 points from the dot's middle
    private func alignment(_ d: RingPlan.Dot) -> Alignment {
        if d.side == 0 { return d.above ? .top : .bottom }
        return d.side > 0 ? .leading : .trailing
    }

    @ViewBuilder private func words(_ d: RingPlan.Dot) -> some View {
        if let w = d.words {
            Text(w).font(.nx(size: 12, d.node.hub ? .medium : .regular)).foregroundStyle(d.node.hub ? Kit.ink : Kit.muted)
                .fixedSize()
                .offset(x: d.side == 0 ? 0 : (d.side > 0 ? 28 : -28), y: d.side == 0 ? (d.above ? -9 : 9) : 0)
        }
    }
}

/// A hub's own page (the laptop's HubView): what it is, where it opens, its small map and everything linked to it. Notes are kept on
/// people and topics' own pages (BrainTopicPage); one written for this hub on the laptop shows here.
struct BrainHubPage: View {
    let key: String
    var go: (Screen) -> Void
    /// the Brain's left half: the big map stands beside it, and the screen's name is Roadmap's
    var half = false

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var links = LinksLoader()
    @State private var notes = ""
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhone && across == .compact && !half }

    var body: some View {
        if half { page } else {
            page.navigationTitle(links.answer?.node?.title ?? "Brain").navigationBarTitleDisplayMode(.inline)
                .phoneName(links.answer?.node?.title ?? "Brain", wordsId: links.answer?.node == nil ? nil : "brain.hub.title", taken: 60)
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: phone ? 14 : 20) {
                if let n = links.answer?.node {
                    head(n)
                    if half && !notes.isEmpty { notesPart }
                    if !half { LinkRingMap(from: links, height: phone ? 210 : 300) }
                    if links.groups(skip: []).isEmpty {
                        if links.asked { Text("Nothing is linked to it yet.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                    } else {
                        LinkedRows(compact: false, title: phone ? nil : half ? "Goes with" : "Everything linked", from: links, folds: phone ? "brain-hub" : nil)
                    }
                    if !half && !notes.isEmpty { notesPart }
                } else if links.asked {
                    EmptyNote(title: "This isn’t in your Brain any more", detail: "It was renamed or removed since.", icon: "link")
                } else {
                    ProgressView("Reading the links…").frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(.horizontal, half ? space.colPad : phone ? phoneEdge : 20)
            .padding(.top, half ? 0 : phone ? 4 : 20)
            .padding(.bottom, half ? 80 : phone ? PhonePlus.room : 20)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .task(id: "\(key)|\(links.round)|\(store.snapshot.loadedAt)") {
            await links.load([("key", .string(key))], folder: store.folder, map: true)
            await readNotes()
        }
    }

    private func eyebrow(_ n: BrainLinks.Node) -> String {
        let word: String = BrainLinks.kindWord(n.kind)
        guard let s = n.subject, !s.isEmpty, n.kind != "subject", n.kind != "college" else { return word }
        return "\(word) · \(s)"
    }

    @ViewBuilder private func head(_ n: BrainLinks.Node) -> some View {
        if phone { phoneTop(n) } else { fullHead(n) }
    }

    /// The iPhone's: what it is and how much is linked in one line, its buttons in one row (the bar has the name).
    private func phoneTop(_ n: BrainLinks.Node) -> some View {
        let count: Int = links.answer?.count ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(eyebrow(n)).lineLimit(1).accessibilityIdentifier("brain.hub.eyebrow")
                Spacer(minLength: 8)
                Text(count == 1 ? "1 link" : "\(count) links").fixedSize().accessibilityIdentifier("brain.hub.count")
            }
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            FlowRow(spacing: 8) {
                Button { go(.brainMap(key)) } label: { Label("Map", systemImage: "circle.hexagongrid") }
                    .softButton().accessibilityLabel("Show on the map").accessibilityIdentifier("brain.hub.map")
                place(n)
            }
        }
    }

    private func fullHead(_ n: BrainLinks.Node) -> some View {
        let count: Int = links.answer?.count ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            Text(eyebrow(n)).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).accessibilityIdentifier("brain.hub.eyebrow")
            Text(n.title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("brain.hub.title")
            Text(count == 1 ? "1 link" : "\(count) links").font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("brain.hub.count")
            FlowRow(spacing: 8) {
                if !half {
                    Button { go(.brainMap(key)) } label: { Label("Show on the map", systemImage: "circle.hexagongrid") }
                        .softButton().accessibilityIdentifier("brain.hub.map")
                }
                place(n)
            }
            .padding(.top, 6)
        }
    }

    @ViewBuilder private func place(_ n: BrainLinks.Node) -> some View {
        let id: String = n.open?.id ?? ""
        switch n.open?.kind ?? "" {
        case "subject":
            Button { go(.subject(id)) } label: { Label(n.kind == "subject" ? "Open the class" : "Open \(n.title)", systemImage: "folder") }
                .softButton().accessibilityIdentifier("brain.hub.subject")
        case "unit":
            Button { go(.learn(n.open?.subject ?? "", "unit:\(n.open?.code ?? "")")) } label: { Label("Learn this unit", systemImage: "graduationcap") }
                .softButton().accessibilityIdentifier("brain.hub.learn")
        case "task":
            Button { store.openTaskId = id } label: { Label("Open the exam", systemImage: "flag") }
                .softButton().accessibilityIdentifier("brain.hub.exam")
        default: EmptyView()
        }
    }

    private var notesPart: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(half ? "Remember" : "Notes").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
            Text(CardChips.markdown(notes))
                .font(.nx(.callout)).textSelection(.enabled)
                .accessibilityIdentifier("brain.hub.notes")
        }
    }

    /// the notes the laptop's hub page keeps: brain/topics/<title>.md
    private func readNotes() async {
        guard let title = links.answer?.node?.title, !title.contains("/") else { return }
        let url = store.folder.appendingPathComponent(Brain.topicsDir + "/" + title + ".md")
        notes = await Task.detached(priority: .utility) { () -> String in
            guard let t = try? FolderAccess.read(url) else { return "" }
            return Brain.parsePage(name: title, text: t).notes
        }.value
    }
}

/// A person or topic's Brain page as a screen of its own (Screen.brainTopic), so it sits in the stack's path and Back works: reads
/// what is kept, then it is the page the Brain's list opens.
struct BrainTopicScreen: View {
    let name: String
    @Environment(NexusStore.self) private var store
    @State private var kept: BrainFiles?

    var body: some View {
        Group {
            if let kept {
                BrainTopicPage(name: name, pages: kept.pages, items: kept.items)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).navigationTitle(name)
            }
        }
        .task(id: "\(name)|\(store.snapshot.loadedAt)") {
            let root = store.folder
            kept = await Task.detached(priority: .userInitiated) { BrainFiles.read(root) }.value
        }
    }
}

/// Every item in brain/ and every page in brain/topics/ (conflict copies and hidden files left out, as brain.rs does).
struct BrainFiles {
    var items: [Brain.Item] = []
    var pages: [Brain.Page] = []

    static func read(_ root: URL) -> BrainFiles {
        var out = BrainFiles()
        for rel in notes(Brain.dir, root) {
            if let t = try? FolderAccess.read(root.appendingPathComponent(rel)) { out.items.append(Brain.parseItem(path: rel, text: t)) }
        }
        for rel in notes(Brain.topicsDir, root) {
            let name = String((rel as NSString).lastPathComponent.dropLast(3))
            if let t = try? FolderAccess.read(root.appendingPathComponent(rel)) { out.pages.append(Brain.parsePage(name: name, text: t)) }
        }
        out.items = Brain.sorted(out.items)
        out.pages.sort { $0.name < $1.name }
        return out
    }

    private static func notes(_ dir: String, _ root: URL) -> [String] {
        let all: [String] = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(dir).path)) ?? []
        return all.filter { $0.hasSuffix(".md") && !$0.hasPrefix(".") && !$0.contains("(conflict") }.map { dir + "/" + $0 }
    }
}

/// A row that opens a screen on top: a link in the iPhone's stacks and a button on the iPad, where the tab beside has no stack of
/// its own to push on.
struct ScreenRow<Label: View>: View {
    let screen: Screen
    @ViewBuilder var label: () -> Label
    @Environment(\.pushPage) private var pushPage

    var body: some View {
        if let pushPage, !Device.isPhone {
            Button { pushPage(screen) } label: {
                HStack(spacing: 8) {
                    label()
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: screen) { label() }
        }
    }
}
