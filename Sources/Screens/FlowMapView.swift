import SwiftUI
import NexusCore

/// How Nexus works › Flow map: what he asked it to show, kept while he looks at another tab.
@MainActor @Observable
final class FlowMapModel {
    static let map = FlowMap(GuideFile.text("flowmap"))

    var find = ""
    /// "" is every device
    var device = ""
    var show = FlowMap.Show.all
    var picked: MapPick?
    /// the ways a suggestion joins, after its Show on the map
    var lit: Set<String> = []
    var goTo: String?

    var whole: Bool { show == .all && find.trimmingCharacters(in: .whitespaces).isEmpty }

    /// `close`: what is picked lies over the list
    func light(_ p: FlowMap.Idea, close: Bool) {
        (find, device, show) = ("", "", .all)
        lit = Set(p.ways)
        // (the first of them in the list, not in the suggestion)
        goTo = Self.map.shown().flatMap(\.ways).first { lit.contains($0.id) }?.id
        if close { picked = nil }
    }
}

/// The list's places that are no kind of way in.
private enum FlowPart {
    static let inbox = "part/inbox"
    static let suggestions = "part/suggestions"
}

/// How Nexus works › Flow map (redrawn Dec 28 2026, the laptop's desktop/src/screens/FlowMap.tsx): every way something new gets into
/// Nexus on the laptop, iPad and iPhone under its kind, each with where it lands; the kinds at the left, the picked way at the side,
/// then whether the Inbox is dead and what could merge or go. The laptop's docs/flowmap.json, copied to Resources/Tools/guide by
/// tools/features/copy.sh; tools/flowmap/check.mjs (the View map workflow) fails a pull request whose new way in isn't on it.
struct FlowMapView: View {
    @Bindable var model: FlowMapModel

    @Environment(\.space) private var space
    @State private var panes = PanesState()
    @State private var roadmap: [Idea]?

    private enum Line: Identifiable {
        case head(FlowMap.Group), way(FlowMap.Way), inbox, ideas, idea(FlowMap.Idea), end
        var id: String {
            switch self {
            case .head(let g): return "part/" + g.id
            case .way(let w): return w.id
            case .inbox: return FlowPart.inbox
            case .ideas: return FlowPart.suggestions
            case .idea(let p): return "idea/" + p.id
            case .end: return "part/end"
            }
        }
    }

    var body: some View {
        let groups = FlowMapModel.map.shown(device: model.device, show: model.show, find: model.find)
        Panes(picked: $model.picked, state: $panes) {
            list(groups)
        } side: { pick in
            side(pick)
        } left: {
            parts(groups)
        }
        .modifier(MapRoadmapRows(rows: $roadmap))
        .modifier(GuideFind(words: $model.find, prompt: "Find a way in"))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { filter } }
    }

    // MARK: its parts

    private func parts(_ groups: [FlowMap.Group]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(groups) { g in GuideNavRow(name: g.name, count: g.ways.count, id: "fm-part-" + g.id) { model.goTo = "part/" + g.id } }
                if model.whole {
                    Color.clear.frame(height: space.partGap)
                    GuideNavRow(name: "Is the Inbox dead?", id: "fm-part-inbox") { model.goTo = FlowPart.inbox }
                    GuideNavRow(name: "What could merge or go", count: FlowMapModel.map.ideas.count, id: "fm-part-ideas") { model.goTo = FlowPart.suggestions }
                }
            }
            .padding(.horizontal, space.colPad - 10)
            .padding(.vertical, 12)
        }
    }

    /// the same where the column has no room: what shows, with its parts to go to
    private func partsMenu(_ groups: [FlowMap.Group]) -> some View {
        GuidePickMenu(title: model.show == .all ? "Every way in" : model.show.name, count: groups.reduce(0) { $0 + $1.ways.count }, id: "fm-parts") {
            Section {
                ForEach(groups) { g in GuideMenuItem(name: "\(g.name) (\(g.ways.count))", on: false, id: "fm-part-" + g.id) { model.goTo = "part/" + g.id } }
            }
            if model.whole {
                Section {
                    GuideMenuItem(name: "Is the Inbox dead?", on: false, id: "fm-part-inbox") { model.goTo = FlowPart.inbox }
                    GuideMenuItem(name: "What could merge or go (\(FlowMapModel.map.ideas.count))", on: false, id: "fm-part-ideas") { model.goTo = FlowPart.suggestions }
                }
            }
        }
    }

    private var filter: some View {
        let device = MapDevice.names[model.device] ?? "Every device"
        return MapFilterMenu(words: model.show == .all ? device : "\(device), \(model.show.name)", on: !model.device.isEmpty || model.show != .all, id: "fm-view") {
            Section("Device") {
                ForEach([""] + MapDevice.order, id: \.self) { d in
                    GuideMenuItem(name: "\(MapDevice.names[d] ?? "Every device") (\(FlowMapModel.map.count(device: d)))", on: model.device == d,
                                  id: "fm-dev-" + (d.isEmpty ? "all" : d)) { model.device = d; model.lit = [] }
                }
            }
            Section("Show") {
                ForEach(FlowMap.Show.allCases, id: \.self) { s in
                    GuideMenuItem(name: s == .all ? s.name : "\(s.name) (\(FlowMapModel.map.count(device: model.device, show: s)))", on: model.show == s,
                                  id: "fm-show-" + s.rawValue) { model.show = s; model.lit = [] }
                }
            }
        }
    }

    // MARK: the list

    private func lines(_ groups: [FlowMap.Group]) -> [Line] {
        var out: [Line] = []
        for g in groups {
            out.append(.head(g))
            for w in g.ways { out.append(.way(w)) }
        }
        if model.whole {
            out += [.inbox, .ideas]
            for p in FlowMapModel.map.ideas { out.append(.idea(p)) }
            out.append(.end)
        }
        return out
    }

    private func list(_ groups: [FlowMap.Group]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 1).id("fm-top")
                    if groups.isEmpty { MapNote(words: model.find.isEmpty ? "No way in matches." : "No way in matches “\(model.find)”.", id: "fm-none") }
                    ForEach(lines(groups)) { l in line(l) }
                }
                // (the iPhone's + and the iPad's feedback button float over the foot)
                .padding(.bottom, 80)
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: model.show) { _, _ in proxy.scrollTo("fm-top", anchor: .top) }
            .onChange(of: model.device) { _, _ in proxy.scrollTo("fm-top", anchor: .top) }
            .onChange(of: model.find) { _, _ in proxy.scrollTo("fm-top", anchor: .top) }
            .modifier(MapScroll(goTo: $model.goTo, anchor: model.goTo?.hasPrefix("part/") == true ? .top : .center, proxy: proxy))
        }
        .safeAreaInset(edge: .top, spacing: 0) { if panes.leftFolded { partsMenu(groups) } }
    }

    @ViewBuilder private func line(_ l: Line) -> some View {
        switch l {
        case .head(let g): MapHead(name: g.name, count: g.ways.count)
        case .way(let w):
            MapRow(title: w.name, words: w.lands, arrow: true, mark: w.alwaysInbox || model.show == .inbox ? w.inboxWords : nil, waits: w.alwaysInbox,
                   on: model.picked == .row(w.id) || model.lit.contains(w.id), id: "fm-row-" + w.id) { model.picked = .row(w.id) } lead: { EmptyView() }
        case .inbox: inboxAnswer
        case .ideas: MapHead(name: "What could merge or go", count: FlowMapModel.map.ideas.count)
        case .idea(let p):
            let status = status(p)
            MapRow(title: p.title, mark: FlowMap.statusWords(status), waits: status == "proposed", on: model.picked == .idea(p.id), id: "fm-idea") {
                model.lit = []
                model.picked = .idea(p.id)
            } lead: {
                Text("\(p.n)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit().frame(minWidth: 18, alignment: .leading)
            }
        case .end: MapNote(words: "Checked against Nexus’s own code, so a new way in can’t ship without its row here.", id: "fm-end")
        }
    }

    private var inboxAnswer: some View {
        VStack(alignment: .leading, spacing: 0) {
            MapHead(name: "Is the Inbox dead?").accessibilityIdentifier("fm-inbox")
            VStack(alignment: .leading, spacing: 10) {
                Text(FlowMapModel.map.verdict).foregroundStyle(Kit.ink)
                Text("**Always lands there:** \(FlowMapModel.map.always)").foregroundStyle(Kit.muted)
                Text("**Lands there when unplaced:** \(FlowMapModel.map.fallback)").foregroundStyle(Kit.muted)
            }
            .font(.nx(.subheadline))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 680, alignment: .leading)
            .padding(.horizontal, space.colPad)
        }
    }

    // MARK: the side

    private func status(_ p: FlowMap.Idea) -> String { MapStatus.live(written: p.status, roadmap: p.roadmap, ideas: roadmap) }

    @ViewBuilder private func side(_ pick: MapPick) -> some View {
        switch pick {
        case .row(let id): if let w = FlowMapModel.map.ways.first(where: { $0.id == id }) { way(w) }
        case .idea(let id): if let p = FlowMapModel.map.ideas.first(where: { $0.id == id }) { idea(p) }
        }
    }

    private func way(_ w: FlowMap.Way) -> some View {
        Detail(w.name, id: w.id, onClose: { model.picked = nil }) {
            DetailPart("How you get to it") { Text(w.reach).textSelection(.enabled).accessibilityIdentifier("fm-reach") }
            DetailPart("What it makes") { Text(w.makes).textSelection(.enabled) }
            DetailPart("Where it lands") { Text(w.lands).textSelection(.enabled).accessibilityIdentifier("fm-lands") }
            if !w.ai.isEmpty { DetailPart("What Claude decides") { Text(w.ai).textSelection(.enabled) } }
            DetailFacts([DetailFact("Inbox", w.inboxWords), DetailFact("Undo", w.undo ? "Yes" : "No"), DetailFact("On", MapDevice.words(w.devices))])
        }
    }

    private func idea(_ p: FlowMap.Idea) -> some View {
        Detail("\(p.n). \(p.title)", id: p.id, onClose: { model.picked = nil }) {
            DetailPart("Now") { Text(p.now).textSelection(.enabled) }
            DetailPart("Change") { Text(p.change).textSelection(.enabled) }
            DetailPart("Why") { Text(p.why).textSelection(.enabled) }
            DetailFacts([DetailFact("Stands") { Text(FlowMap.statusWords(status(p))).accessibilityIdentifier("fm-idea-status") },
                         DetailFact("Kind", p.kindWords), DetailFact("Size", p.sizeWords)])
        } head: {
            EmptyView()
        } foot: {
            Button("Show on the map") { model.light(p, close: panes.leftFolded) }
                .buttonStyle(KitButtonStyle(small: true))
                .accessibilityIdentifier("fm-idea-show")
        }
    }
}
