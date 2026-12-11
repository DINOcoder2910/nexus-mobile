import SwiftUI
import NexusCore

/// How Nexus works › View map (Dec 10 2026, the laptop's How Nexus works › View map; nexus desktop/src/screens/ViewMap.tsx): every
/// screen of Nexus on the iPad, the iPhone and the laptop, the presses it takes from the sidebar or the tab bar (the path in words),
/// what is inside it and where its buttons lead, and on top the suggestions of where things could move. The iPad and iPhone map is
/// made from this app's code by tools/viewmap/gen.mjs (Resources/Tools/guide/viewmap.json); the laptop's map and the suggestions
/// are a copy of the laptop's (viewmap-laptop.json, by tools/features/copy.sh).
struct ViewMapView: View {
    struct Link: Identifiable { let id: Int; let to: String; let label: String }
    struct MapScreen: Identifiable {
        let id: String
        let label: String
        let group: String
        let how: [String]
        let presses: Int?
        let quick: Bool
        let cards: [String]
        let settings: [String]
        let tabs: [String]
        let links: [Link]
        let from: [String]
    }
    struct Suggestion: Identifiable { let id: String; let title: String; let now: String; let move: String; let why: String; let devices: [String]; let status: String; let on: [String: Bool]; let roadmap: String? }
    struct MapGroup: Identifiable { let title: String; var list: [MapScreen]; var id: String { title } }

    enum Show: String, CaseIterable, Identifiable {
        case all = "Everything", deep = "3+ presses", settings = "In Settings", none = "No button"
        var id: String { rawValue }
    }

    @State private var device = Device.isPhone ? "iphone" : "ipad"
    @State private var show: Show = .all
    @State private var find = ""
    @State private var open: String?
    /// List (rows in words) or Picture (the same map as a tree, ViewMapPicture), kept between visits
    @AppStorage("nexus.viewmap.look") private var look: String = "list"
    @State private var pendingJump: String?
    /// Roadmap's rows (nexus-ideas.yaml), read as the map opens: an OK'd suggestion shows its row's status (NexusCore MapStatus)
    @State private var roadmapIdeas: [Idea]?
    @Environment(NexusStore.self) private var store

    static let deviceNames: [String: String] = ["laptop": "Laptop", "ipad": "iPad", "iphone": "iPhone"]
    static let order = ["Everywhere", "Sidebar", "Tab bar", "Inbox", "More", "Sidebar foot", "Sidebar, bottom", "A class", "Study tools", "Settings", "No sidebar row", "Opened from a page", "Opened over a page", "Your files"]

    private static func json(_ name: String) -> JSONValue? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Tools/guide"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return try? JSONValue.parse(text)
    }
    private static func strings(_ v: JSONValue?) -> [String] {
        var out: [String] = []
        for x in v?.array ?? [] { if let t = x.string { out.append(t) } }
        return out
    }
    private static func screens(_ v: JSONValue?) -> [MapScreen] {
        var out: [MapScreen] = []
        for s in v?["screens"]?.array ?? [] {
            guard let id = s["id"]?.string, let label = s["label"]?.string else { continue }
            var links: [Link] = []
            var i: Int = 0
            for l in s["links"]?.array ?? [] {
                guard let to = l["to"]?.string else { continue }
                let words: String = l["label"]?.string ?? ""
                links.append(Link(id: i, to: to, label: words.hasPrefix("(") ? "" : words))
                i += 1
            }
            var presses: Int? = nil
            if let n = s["presses"]?.number { presses = Int(n) }
            let quick: Bool = s["ctrlK"]?.bool == true || s["goAnywhere"]?.bool == true
            out.append(MapScreen(id: id, label: label, group: s["group"]?.string ?? "", how: strings(s["how"]), presses: presses,
                                 quick: quick, cards: strings(s["cards"]), settings: strings(s["settings"]),
                                 tabs: strings(s["tabs"]), links: links, from: strings(s["from"])))
        }
        return out
    }
    /// each device's screens, read once
    static let maps: [String: [MapScreen]] = {
        let mobile = json("viewmap"), laptop = json("viewmap-laptop")
        return ["ipad": screens(mobile?["ipad"]), "iphone": screens(mobile?["iphone"]), "laptop": screens(laptop?["laptop"])]
    }()
    static let suggestions: [Suggestion] = {
        var out: [Suggestion] = []
        for p in json("viewmap-laptop")?["proposals"]?.array ?? [] {
            guard let id = p["id"]?.string, let title = p["title"]?.string else { continue }
            out.append(Suggestion(id: id, title: title, now: p["now"]?.string ?? "", move: p["move"]?.string ?? "", why: p["why"]?.string ?? "",
                                  devices: strings(p["devices"]), status: p["status"]?.string ?? "proposed", on: landed(p), roadmap: p["roadmap"]?.string))
        }
        return out
    }()

    /// where a suggestion's move is in (Dec 11: four sat at "Being built" after they shipped): the laptop's as the laptop's build
    /// read it (`on`, by nexus tools/viewmap.mjs), the iPad's and iPhone's from this build's own maps (its `landed` screen or path)
    private static func landed(_ p: JSONValue) -> [String: Bool] {
        var out: [String: Bool] = [:]
        if let b = p["on"]?["laptop"]?.bool { out["laptop"] = b }
        let mobile = json("viewmap")
        for d in ["ipad", "iphone"] {
            guard let proof = p["landed"]?[d] else { continue }
            let screen: String? = proof["screen"]?.string
            let how: String? = proof["how"]?.string
            var found: Bool = false
            for s in screens(mobile?[d]) {
                let idOK: Bool = screen == nil || s.id == screen
                let howOK: Bool = how == nil || s.how.joined(separator: " › ") == how
                if idOK && howOK { found = true; break }
            }
            out[d] = found
        }
        return out
    }
    /// "Done", "On the laptop · iPad in the next update", or the status as written
    static func statusWords(_ p: Suggestion, ideas: [Idea]?) -> String {
        let status: String = MapStatus.live(written: p.status, roadmap: p.roadmap, ideas: ideas)
        if (status == "doing" || status == "approved") && !p.on.isEmpty {
            var inn: [String] = []
            var out: [String] = []
            for d in p.devices where p.on[d] != nil {
                if p.on[d] == true { inn.append(deviceNames[d] ?? d) } else { out.append(deviceNames[d] ?? d) }
            }
            if !inn.isEmpty && out.isEmpty { return "Done" }
            if !inn.isEmpty { return "On the \(inn.joined(separator: " and ")) · \(out.joined(separator: " and ")) in the next update" }
        }
        switch status {
        case "proposed": return "Waiting on your OK"
        case "approved": return "OK’d"
        case "doing": return "Being built"
        case "done": return "Done"
        case "declined": return "Not doing"
        default: return status
        }
    }

    private var list: [MapScreen] { Self.maps[device] ?? [] }
    private var shown: [MapScreen] {
        let words = find.lowercased().split(separator: " ").map(String.init)
        return list.filter { s in
            switch show {
            case .all: break
            case .deep: if (s.presses ?? 0) < 3 { return false }
            case .settings: if s.group != "Settings" { return false }
            case .none: if s.presses != nil { return false }
            }
            if words.isEmpty { return true }
            let t: String = Self.words(of: s)
            return words.allSatisfy { t.contains($0) }
        }
    }
    /// everything a find looks through: the name, the path, the tabs, what is inside, the settings and the buttons
    private static func words(of s: MapScreen) -> String {
        var parts: [String] = [s.label]
        parts.append(contentsOf: s.how)
        parts.append(contentsOf: s.tabs)
        parts.append(contentsOf: s.cards)
        parts.append(contentsOf: s.settings)
        for l in s.links { parts.append(l.label) }
        return parts.joined(separator: " ").lowercased()
    }
    private var groups: [MapGroup] {
        var out: [MapGroup] = []
        for s in shown {
            if let i = out.firstIndex(where: { $0.title == s.group }) { out[i].list.append(s) } else { out.append(MapGroup(title: s.group, list: [s])) }
        }
        let rank = { (g: String) in Self.order.firstIndex(of: g) ?? 99 }
        return out.sorted { rank($0.title) < rank($1.title) }
    }
    /// "40 one press · 51 two · 22 three or more · 3 with no button"
    private var summary: String {
        var one: Int = 0, two: Int = 0, more: Int = 0, none: Int = 0
        for s in list {
            if let n = s.presses {
                if n <= 1 { one += 1 } else if n == 2 { two += 1 } else { more += 1 }
            } else {
                none += 1
            }
        }
        return "\(one) one press · \(two) two · \(more) three or more · \(none) with no button"
    }

    var body: some View {
        Group {
            if look == "pic" { pictureBody } else { listBody }
        }
        .searchable(text: $find, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a screen or button")
        .navigationTitle("View map")
        .task {
            let file = store.folder.appendingPathComponent(Ideas.file)
            let parsed: Ideas.Parsed = await Task.detached(priority: .utility) { Ideas.parse(try? FolderAccess.read(file)) }.value
            roadmapIdeas = parsed.items
        }
    }

    @ViewBuilder private var lookPicker: some View {
        Picker("Look", selection: $look) {
            Text("List").tag("list")
            Text("Picture").tag("pic")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("vm-look")
    }

    private var pictureBody: some View {
        let ids: Set<String> = Set(shown.map { $0.id })
        return VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 8) {
                lookPicker
                Picker("Device", selection: $device) {
                    ForEach(["ipad", "iphone", "laptop"], id: \.self) { d in Text("\(Self.deviceNames[d] ?? d) \(Self.maps[d]?.count ?? 0)").tag(d) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("vm-device")
                Picker("Show", selection: $show) {
                    ForEach(Show.allCases) { s in Text(s.rawValue).tag(s) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("vm-show")
            }
            .padding(.horizontal, 14)
            ViewMapPicture(list: list, device: device, match: { s in ids.contains(s.id) }, toList: { id in
                show = .all
                find = ""
                open = id
                pendingJump = id
                look = "list"
            })
            .id(device)
        }
        .padding(.top, 6)
    }

    private var listBody: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    lookPicker
                    Text("Every screen, the presses it takes from the \(device == "iphone" ? "tab bar" : "sidebar"), what is inside it and where its buttons go. Made from Nexus's own code, so new screens show up by themselves.")
                        .font(.nx(.subheadline)).foregroundStyle(.secondary)
                    Picker("Device", selection: $device) {
                        ForEach(["ipad", "iphone", "laptop"], id: \.self) { d in Text("\(Self.deviceNames[d] ?? d) \(Self.maps[d]?.count ?? 0)").tag(d) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("vm-device")
                    Picker("Show", selection: $show) {
                        ForEach(Show.allCases) { s in Text(s.rawValue).tag(s) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("vm-show")
                    Text(summary)
                        .font(.nx(.footnote)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("vm-sum")
                }
                if show == .all && find.isEmpty && !Self.suggestions.isEmpty {
                    Section {
                        ForEach(Self.suggestions) { p in suggestion(p) }
                    } header: { Text("Where things could move") } footer: { Text("Suggestions from this map. Each says where it stands, and shows Done by itself once its move is in.") }
                }
                if groups.isEmpty {
                    Text(find.isEmpty ? "No screen matches." : "No screen matches “\(find)”.").foregroundStyle(.secondary)
                }
                ForEach(groups) { g in
                    Section(g.title) {
                        ForEach(g.list) { s in row(s, proxy) }
                    }
                }
            }
            .onAppear {
                guard let id = pendingJump else { return }
                pendingJump = nil
                DispatchQueue.main.async { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }

    private func suggestion(_ p: Suggestion) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(p.title).font(.nx(.body, .semibold)).accessibilityIdentifier("vm-idea")
                Spacer(minLength: 6)
                Text(Self.statusWords(p, ideas: roadmapIdeas)).font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("vm-idea-status")
            }
            Text("**Now** \(p.now)").font(.nx(.footnote))
            Text("**Move** \(p.move)").font(.nx(.footnote)).foregroundStyle(Color.accentColor)
            Text("**Why** \(p.why)").font(.nx(.footnote)).foregroundStyle(.secondary)
            Text(p.devices.compactMap { Self.deviceNames[$0] }.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 3)
    }

    /// the presses dot: one press in the accent, three or more in orange, none as an empty ring
    private func dot(_ n: Int?) -> some View {
        let tone: Color
        let fill: Color
        let ring: Double
        if let n = n {
            tone = n >= 3 ? Color.orange : (n <= 1 ? Color.accentColor : Color.secondary)
            fill = tone.opacity(0.16)
            ring = 0
        } else {
            tone = Color.secondary
            fill = Color.clear
            ring = 0.4
        }
        let text: String = n.map { String($0) } ?? "–"
        return Text(text)
            .font(.nx(.caption, .semibold))
            .frame(minWidth: 22, minHeight: 22)
            .background(Circle().fill(fill))
            .overlay(Circle().stroke(Color.secondary.opacity(ring), lineWidth: 1))
            .foregroundStyle(tone)
    }

    private func name(_ id: String) -> String {
        if let s = list.first(where: { $0.id == id }) { return s.label }
        return id
    }

    private func names(_ ids: [String]) -> String {
        var out: [String] = []
        for id in ids {
            if let s = list.first(where: { $0.id == id }) { out.append(s.label) }
        }
        return out.joined(separator: " · ")
    }

    @ViewBuilder private func row(_ s: MapScreen, _ proxy: ScrollViewProxy) -> some View {
        let isOpen = open == s.id
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.snappy(duration: 0.2)) { open = isOpen ? nil : s.id } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    dot(s.presses)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.label).font(.nx(.body)).foregroundStyle(.primary)
                        Text(s.how.isEmpty ? (s.quick ? "only Go anywhere or a link inside a page" : "opened from inside a page") : s.how.joined(separator: " › "))
                            .font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if s.quick { Text(device == "laptop" ? "Ctrl K" : "⌘K").font(.nx(.caption2)).foregroundStyle(.tertiary) }
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("vm-row-\(s.id)")
            if isOpen {
                VStack(alignment: .leading, spacing: 4) {
                    if !s.tabs.isEmpty { Text("**Its tabs** \(s.tabs.joined(separator: " · "))").font(.nx(.footnote)) }
                    if !s.cards.isEmpty { Text("**Inside** \(s.cards.joined(separator: " · "))").font(.nx(.footnote)) }
                    if !s.settings.isEmpty { Text("**\(s.settings.count) settings** \(s.settings.joined(separator: " · "))").font(.nx(.footnote)) }
                    if !s.links.isEmpty {
                        Text("From here").font(.nx(.footnote, .semibold))
                        ForEach(s.links) { l in
                            Button { jump(l.to, proxy) } label: {
                                HStack(spacing: 4) {
                                    if !l.label.isEmpty { Text(l.label).foregroundStyle(.secondary) }
                                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                                    Text(name(l.to))
                                }
                                .font(.nx(.footnote))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("vm-link")
                        }
                    }
                    if !s.from.isEmpty {
                        Text("**Reached from** \(names(s.from))").font(.nx(.footnote)).foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 32)
            }
        }
        .id(s.id)
    }

    /// a link opens the screen it leads to, and scrolls there
    private func jump(_ id: String, _ proxy: ScrollViewProxy) {
        show = .all
        find = ""
        open = id
        DispatchQueue.main.async { withAnimation { proxy.scrollTo(id, anchor: .center) } }
    }
}
