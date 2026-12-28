import SwiftUI
import NexusCore

/// How Nexus works › View map: what he asked it to show, kept while he looks at another tab.
@MainActor @Observable
final class ViewMapModel {
    static let map = ViewMap(mobile: GuideFile.text("viewmap"), laptop: GuideFile.text("viewmap-laptop"))
    static let own = Device.isPhone ? "iphone" : "ipad"

    var find = ""
    var device = ViewMapModel.own
    var show = ViewMap.Show.all
    var picked: MapPick?
    /// the screen whose way in the picture lights: it stays lit after the iPhone's Back, so he sees it on the tree
    var lit: String?
    var goTo: String?

    var whole: Bool { show == .all && find.trimmingCharacters(in: .whitespaces).isEmpty }

    func pick(_ id: String) { (picked, lit) = (.row(id), id) }
    func close() { (picked, lit) = (nil, nil) }
    func turn(to device: String) {
        close()
        self.device = device
    }
    /// A screen another one names: picked, and its row in sight even when a filter or the find had it out.
    func jump(_ id: String) {
        if !Self.map.shown(device, show: show, find: find).contains(where: { $0.screens.contains { $0.id == id } }) { (show, find) = (.all, "") }
        pick(id)
        goTo = id
    }
}

/// where the list's suggestions start
private let viewSuggestions = "part/suggestions"

/// How Nexus works › View map (redrawn Dec 28 2026, the laptop's desktop/src/screens/ViewMap.tsx): every screen of Nexus on the iPad,
/// the iPhone and the laptop with the presses to it, a row each or as a Picture (ViewMapPicture); the groups at the left, the picked
/// screen at the side with where its buttons lead, and under the list where things could move. The iPad and iPhone map is made from
/// this app's code by tools/viewmap/gen.mjs (Resources/Tools/guide/viewmap.json); the laptop's and the suggestions are a copy of the
/// laptop's (viewmap-laptop.json, by tools/features/copy.sh).
struct ViewMapView: View {
    @Bindable var model: ViewMapModel

    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    @State private var panes = PanesState()
    /// Roadmap's rows: a suggestion he OK'd shows its row's status (NexusCore MapStatus)
    @State private var roadmap: [Idea]?
    /// List or Picture, kept between visits
    @AppStorage("nexus.viewmap.look") private var look = "list"

    private enum Line: Identifiable {
        case sum, head(ViewMap.Group), screen(ViewMap.Screen), ideas, idea(ViewMap.Idea), end
        var id: String {
            switch self {
            case .sum: return "part/sum"
            case .head(let g): return "part/" + g.id
            case .screen(let s): return s.id
            case .ideas: return viewSuggestions
            case .idea(let p): return "idea/" + p.id
            case .end: return "part/end"
            }
        }
    }

    var body: some View {
        let groups = ViewMapModel.map.shown(model.device, show: model.show, find: model.find)
        Panes(picked: $model.picked, state: $panes) {
            VStack(spacing: 0) {
                top(groups)
                if look == "pic" {
                    ViewMapPicture(list: ViewMapModel.map.screens(model.device), device: model.device, shown: Set(groups.flatMap(\.screens).map(\.id)), lit: model.lit) { id in
                        if model.picked == .row(id) { model.close() } else { model.pick(id) }
                    }
                    .id(model.device)
                } else {
                    list(groups)
                }
            }
        } side: { pick in
            side(pick)
        } left: {
            parts(groups)
        }
        .modifier(MapRoadmapRows(rows: $roadmap))
        .modifier(GuideFind(words: $model.find, prompt: "Find a screen or button"))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { filter } }
    }

    // MARK: its parts

    /// List or Picture, and the left column's menu where that one has no room
    private func top(_ groups: [ViewMap.Group]) -> some View {
        let across = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        return across {
            if panes.leftFolded { partsMenu(groups) }
            KitSwitch(items: [("list", "List"), ("pic", "Picture")], selection: $look)
                .padding(.leading, panes.leftFolded && !type.isAccessibilitySize ? 0 : space.colPad).padding(.trailing, space.colPad)
                .padding(.vertical, 6)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("vm-look")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Kit.line.frame(height: 1) }
    }

    /// (a part is a place in the list: from the picture it turns to that)
    private func toPart(_ id: String) {
        look = "list"
        model.goTo = id
    }

    private func parts(_ groups: [ViewMap.Group]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(groups) { g in GuideNavRow(name: g.name, count: g.screens.count, id: "vm-part-" + g.id) { toPart("part/" + g.id) } }
                if model.whole {
                    Color.clear.frame(height: space.partGap)
                    GuideNavRow(name: "Where things could move", count: ViewMapModel.map.ideas.count, id: "vm-part-ideas") { toPart(viewSuggestions) }
                }
            }
            .padding(.horizontal, space.colPad - 10)
            .padding(.vertical, 12)
        }
    }

    private func partsMenu(_ groups: [ViewMap.Group]) -> some View {
        GuidePickMenu(title: model.show == .all ? "Every screen" : model.show.name, count: groups.reduce(0) { $0 + $1.screens.count }, id: "vm-parts") {
            Section {
                ForEach(groups) { g in GuideMenuItem(name: "\(g.name) (\(g.screens.count))", on: false, id: "vm-part-" + g.id) { toPart("part/" + g.id) } }
            }
            if model.whole {
                Section {
                    GuideMenuItem(name: "Where things could move (\(ViewMapModel.map.ideas.count))", on: false, id: "vm-part-ideas") { toPart(viewSuggestions) }
                }
            }
        }
    }

    private var filter: some View {
        let device = MapDevice.names[model.device] ?? model.device
        return MapFilterMenu(words: model.show == .all ? device : "\(device), \(model.show.name)", on: model.device != ViewMapModel.own || model.show != .all, id: "vm-view") {
            Section("Device") {
                ForEach(MapDevice.order, id: \.self) { d in
                    GuideMenuItem(name: "\(MapDevice.names[d] ?? d) (\(ViewMapModel.map.screens(d).count))", on: model.device == d, id: "vm-dev-" + d) { model.turn(to: d) }
                }
            }
            Section("Show") {
                ForEach(ViewMap.Show.allCases, id: \.self) { s in
                    GuideMenuItem(name: s == .all ? s.name : "\(s.name) (\(ViewMapModel.map.count(model.device, s)))", on: model.show == s, id: "vm-show-" + s.rawValue) { model.show = s }
                }
            }
        }
    }

    // MARK: the list

    private func lines(_ groups: [ViewMap.Group]) -> [Line] {
        var out: [Line] = [.sum]
        for g in groups {
            out.append(.head(g))
            for s in g.screens { out.append(.screen(s)) }
        }
        if model.whole {
            out.append(.ideas)
            for p in ViewMapModel.map.ideas { out.append(.idea(p)) }
            out.append(.end)
        }
        return out
    }

    private func list(_ groups: [ViewMap.Group]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 1).id("vm-top")
                    ForEach(lines(groups)) { l in line(l) }
                    if groups.isEmpty { MapNote(words: model.find.isEmpty ? "No screen matches." : "No screen matches “\(model.find)”.", id: "vm-none") }
                }
                // (the iPhone's + and the iPad's feedback button float over the foot)
                .padding(.bottom, 80)
            }
            .scrollDismissesKeyboard(.immediately)
            // another device's map starts at its top, not where the last one was scrolled to (train 12 run 8)
            .onChange(of: model.device) { _, _ in proxy.scrollTo("vm-top", anchor: .top) }
            .onChange(of: model.show) { _, _ in proxy.scrollTo("vm-top", anchor: .top) }
            .onChange(of: model.find) { _, _ in proxy.scrollTo("vm-top", anchor: .top) }
            .modifier(MapScroll(goTo: $model.goTo, anchor: model.goTo?.hasPrefix("part/") == true ? .top : .center, proxy: proxy))
        }
    }

    @ViewBuilder private func line(_ l: Line) -> some View {
        switch l {
        case .sum: MapNote(words: ViewMapModel.map.summary(model.device), id: "vm-sum")
        case .head(let g): MapHead(name: g.name, count: g.screens.count)
        case .screen(let s):
            MapRow(title: s.label, words: path(s), on: model.lit == s.id, id: "vm-row-" + s.id) { model.pick(s.id) } lead: { PressesDot(presses: s.presses) }
        case .ideas: MapHead(name: "Where things could move", count: ViewMapModel.map.ideas.count)
        case .idea(let p):
            MapRow(title: p.title, mark: stands(p), waits: status(p) == "proposed", on: model.picked == .idea(p.id), id: "vm-idea") {
                (model.picked, model.lit) = (.idea(p.id), nil)
            } lead: { EmptyView() }
        case .end: MapNote(words: "Made from Nexus’s own code, so new screens show up by themselves.", id: "vm-end")
        }
    }

    private var byName: String { model.device == "laptop" ? "Ctrl K" : "Go anywhere" }
    private func path(_ s: ViewMap.Screen) -> String {
        if !s.how.isEmpty { return s.how.joined(separator: " › ") }
        return s.quick ? "only \(byName) or a link" : "from inside a page"
    }

    // MARK: the side

    private func status(_ p: ViewMap.Idea) -> String { MapStatus.live(written: p.status, roadmap: p.roadmap, ideas: roadmap) }
    private func stands(_ p: ViewMap.Idea) -> String { ViewMap.statusWords(p, status: status(p)) }

    @ViewBuilder private func side(_ pick: MapPick) -> some View {
        switch pick {
        case .row(let id): if let s = ViewMapModel.map.screen(id, model.device) { screen(s) }
        case .idea(let id): if let p = ViewMapModel.map.ideas.first(where: { $0.id == id }) { idea(p) }
        }
    }

    @ViewBuilder private func screen(_ s: ViewMap.Screen) -> some View {
        // (the list's has no foot, so no line for one)
        if look == "pic" {
            Detail(s.label, id: s.id, onClose: { model.close() }) { about(s) } head: { presses(s) } foot: {
                Button("In the list") {
                    look = "list"
                    model.jump(s.id)
                    if panes.leftFolded { model.picked = nil }
                }
                .buttonStyle(KitButtonStyle(small: true))
                .accessibilityIdentifier("vm-pic-tolist")
            }
        } else {
            Detail(s.label, id: s.id, onClose: { model.close() }) { about(s) } head: { presses(s) }
        }
    }

    private func presses(_ s: ViewMap.Screen) -> some View {
        HStack(spacing: 8) {
            PressesDot(presses: s.presses)
            Text(s.pressWords).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(s.pressWords)
        .accessibilityIdentifier("vm-presses")
    }

    @ViewBuilder private func about(_ s: ViewMap.Screen) -> some View {
        DetailFacts([
            DetailFact("Way in", s.how.isEmpty ? (s.quick ? "No button: \(byName) or a link" : "Opened from inside a page") : s.how.joined(separator: " › ")),
            DetailFact("By name", s.quick ? "\(byName) finds it" : nil),
            DetailFact("Its tabs", s.tabs.joined(separator: ", ")),
            DetailFact("On", MapDevice.words(ViewMapModel.map.devices(of: s.id))),
        ])
        if !s.links.isEmpty {
            DetailPart("Its buttons lead to") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(s.links.indices, id: \.self) { i in place(s.links[i].to, by: s.links[i].label, id: "vm-link") }
                }
            }
        }
        if !s.from.isEmpty {
            DetailPart("Reached from") {
                VStack(alignment: .leading, spacing: 0) { ForEach(s.from, id: \.self) { id in place(id, by: "", id: "vm-from") } }
            }
        }
        if !s.cards.isEmpty { DetailPart("Inside") { Text(s.cards.joined(separator: ", ")).textSelection(.enabled) } }
        if !s.settings.isEmpty { DetailPart("\(s.settings.count) settings") { Text(s.settings.joined(separator: ", ")).textSelection(.enabled) } }
    }

    /// another screen, with the words of the button to it
    private func place(_ to: String, by label: String, id: String) -> some View {
        let name = ViewMapModel.map.screen(to, model.device)?.label ?? to
        return Button { if look == "pic" { model.pick(to) } else { model.jump(to) } } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).fontWeight(.medium)
                if !label.isEmpty && label != name { Text(label).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: space.tap, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func idea(_ p: ViewMap.Idea) -> some View {
        if let at = ViewMapModel.map.place(of: p, from: model.device) {
            Detail(p.title, id: p.id, onClose: { model.close() }) { about(p) } head: { EmptyView() } foot: {
                Button("Show on the map") {
                    if at.device != model.device { model.turn(to: at.device) }
                    look = "list"
                    model.jump(at.screen)
                    if panes.leftFolded { model.picked = nil }
                }
                .buttonStyle(KitButtonStyle(small: true))
                .accessibilityIdentifier("vm-idea-show")
            }
        } else {
            Detail(p.title, id: p.id, onClose: { model.close() }) { about(p) }
        }
    }

    @ViewBuilder private func about(_ p: ViewMap.Idea) -> some View {
        DetailPart("Now") { Text(p.now).textSelection(.enabled) }
        DetailPart("Move") { Text(p.move).textSelection(.enabled) }
        DetailPart("Why") { Text(p.why).textSelection(.enabled) }
        DetailFacts([DetailFact("Stands") { Text(stands(p)).accessibilityIdentifier("vm-idea-status") },
                     DetailFact("On", MapDevice.words(p.devices)), DetailFact("Size", p.small ? "a small move" : "a bigger change")])
    }
}

/// The presses to a screen: up to one in the accent, three or more in amber, none as an empty ring.
struct PressesDot: View {
    let presses: Int?

    var body: some View {
        let n = presses ?? -1
        Text(presses.map(String.init) ?? "–").font(.nx(.caption, .semibold)).monospacedDigit()
            .foregroundStyle(n < 0 || n == 2 ? Kit.muted : n > 2 ? Theme.soon : Theme.accent)
            .frame(minWidth: 24, minHeight: 24)
            .background(n < 0 ? Color.clear : n > 2 ? Kit.warnWash : n == 2 ? Kit.hover : Kit.accentWash, in: Circle())
            .overlay { if n < 0 { Circle().stroke(Kit.line, lineWidth: 1) } }
            .accessibilityLabel(presses.map { $0 == 1 ? "1 press" : "\($0) presses" } ?? "no button")
    }
}
