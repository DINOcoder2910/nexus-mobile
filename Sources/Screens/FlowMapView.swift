import SwiftUI
import NexusCore

/// How Nexus works › Flow map: every way something new gets into Nexus on the laptop, iPad and iPhone (the +, Siri, Share, Sort it,
/// Say it, Claude, Mail, Drop, recordings …), what it makes and where it lands, which ways end in the Inbox, and the numbered
/// suggestions of what could merge or go. The laptop's docs/flowmap.json, copied to Resources/Tools/guide/flowmap.json by
/// tools/features/copy.sh; tools/flowmap/check.mjs (the View map workflow) fails a pull request whose new way in isn't on it.
struct FlowMapView: View {
    struct Way: Identifiable {
        let id: String; let group: String; let devices: [String]; let name: String; let reach: String
        let makes: String; let lands: String; let ai: String; let undo: Bool; let inbox: String
        var always: Bool { inbox.hasPrefix("always") }
        /// a task from it can end in the Inbox: always, or when its words place it nowhere
        var reachesInbox: Bool { always || inbox.hasPrefix("fallback") }
    }
    struct Idea: Identifiable { let id: String; let n: Int; let kind: String; let title: String; let now: String; let change: String; let why: String; let status: String; let ways: [String]; let roadmap: String? }
    enum Show: String, CaseIterable, Identifiable {
        case all = "Everything", inbox = "To Inbox", ai = "Claude", noUndo = "No Undo"
        var id: String { rawValue }
    }

    @State private var device = "all"
    @State private var show: Show = .all
    @State private var find = ""
    @State private var lit: Set<String> = []
    /// Roadmap's rows (nexus-ideas.yaml), read as the map opens: a picked suggestion shows its row's status (NexusCore MapStatus;
    /// this view's own `Idea` is a suggestion, so Roadmap's is NexusCore.Idea here)
    @State private var roadmapRows: [NexusCore.Idea]?
    @Environment(NexusStore.self) private var store

    static let deviceNames: [String: String] = ["all": "Every device", "laptop": "Laptop", "ipad": "iPad", "iphone": "iPhone"]
    static let kinds: [String: String] = ["merge": "Merge", "remove": "Remove", "rework": "Rework", "fix": "Fix", "keep": "Keep as is"]

    private static let data: JSONValue? = {
        guard let url = Bundle.main.url(forResource: "flowmap", withExtension: "json", subdirectory: "Tools/guide"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return try? JSONValue.parse(text)
    }()
    private static func strings(_ v: JSONValue?) -> [String] {
        var out: [String] = []
        for x in v?.array ?? [] { if let t = x.string { out.append(t) } }
        return out
    }
    static let groups: [String] = strings(data?["groups"])
    static let ways: [Way] = {
        var out: [Way] = []
        for w in data?["ways"]?.array ?? [] {
            guard let id = w["id"]?.string, let name = w["name"]?.string else { continue }
            out.append(Way(id: id, group: w["group"]?.string ?? "", devices: strings(w["devices"]), name: name, reach: w["reach"]?.string ?? "",
                           makes: w["makes"]?.string ?? "", lands: w["lands"]?.string ?? "", ai: w["ai"]?.string ?? "",
                           undo: w["undo"]?.bool == true, inbox: w["inbox"]?.string ?? "never"))
        }
        return out
    }()
    static let ideas: [Idea] = {
        var out: [Idea] = []
        for p in data?["proposals"]?.array ?? [] {
            guard let id = p["id"]?.string, let title = p["title"]?.string else { continue }
            out.append(Idea(id: id, n: Int(p["n"]?.number ?? 0), kind: p["kind"]?.string ?? "", title: title, now: p["now"]?.string ?? "",
                            change: p["change"]?.string ?? "", why: p["why"]?.string ?? "", status: p["status"]?.string ?? "proposed", ways: strings(p["ways"]), roadmap: p["roadmap"]?.string))
        }
        return out
    }()
    static let inbox: (verdict: String, always: String, fallback: String) = (data?["inbox"]?["verdict"]?.string ?? "", data?["inbox"]?["always"]?.string ?? "",
                                                                            data?["inbox"]?["fallback"]?.string ?? "")

    private var shown: [Way] {
        let words = find.lowercased().split(separator: " ").map(String.init)
        return Self.ways.filter { w in
            if device != "all" && !w.devices.contains(device) { return false }
            switch show {
            case .all: break
            case .inbox: if !w.reachesInbox { return false }
            case .ai: if w.ai.isEmpty { return false }
            case .noUndo: if w.undo { return false }
            }
            if words.isEmpty { return true }
            let t: String = [w.name, w.reach, w.makes, w.lands, w.ai, w.group].joined(separator: " ").lowercased()
            return words.allSatisfy { t.contains($0) }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    Text("Every way something new gets into Nexus, what it makes and where it lands. Checked against Nexus's own code, so a new way in can't ship without its row here.")
                        .font(.nx(.subheadline)).foregroundStyle(.secondary)
                        .id("fm-top")
                }
                if show == .all && find.isEmpty {
                    Section {
                        Text(Self.inbox.verdict).font(.nx(.footnote))
                        Text("**Always lands there** \(Self.inbox.always)").font(.nx(.footnote))
                        Text("**When unplaced** \(Self.inbox.fallback)").font(.nx(.footnote)).foregroundStyle(.secondary)
                    } header: { Text("Is the Inbox dead?").accessibilityIdentifier("fm-inbox") }
                    Section {
                        ForEach(Self.ideas) { p in idea(p, proxy) }
                    } header: { Text("What could merge or go") } footer: { Text("Suggestions from this map; pick them by number.") }
                }
                if shown.isEmpty {
                    Text(find.isEmpty ? "No way in matches." : "No way in matches “\(find)”.").foregroundStyle(.secondary)
                }
                ForEach(Self.groups, id: \.self) { g in
                    let rows = shown.filter { $0.group == g }
                    if !rows.isEmpty {
                        Section(g) { ForEach(rows) { w in row(w) } }
                    }
                }
            }
            .searchable(text: $find, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a way in (mail, photo, Inbox…)")
            // the filters stay above the list, so they are still there after Show on the map scrolls to a suggestion's ways
            .safeAreaInset(edge: .top, spacing: 0) { filters }
            // a new filter or find starts at the top (Show on the map may have scrolled far down)
            .onChange(of: show) { _, _ in proxy.scrollTo("fm-top", anchor: .top) }
            .onChange(of: device) { _, _ in proxy.scrollTo("fm-top", anchor: .top) }
            .onChange(of: find) { _, _ in proxy.scrollTo("fm-top", anchor: .top) }
        }
        .navigationTitle("Flow map")
        .task {
            let file = store.folder.appendingPathComponent(Ideas.file)
            let parsed: Ideas.Parsed = await Task.detached(priority: .utility) { Ideas.parse(try? FolderAccess.read(file)) }.value
            roadmapRows = parsed.items
        }
    }

    static func statusWords(_ s: String) -> String {
        switch s {
        case "proposed": return "Waiting on your pick"
        case "approved": return "OK’d"
        case "doing": return "Being built"
        case "done": return "Done"
        case "declined": return "Not doing"
        default: return s.capitalized
        }
    }

    private var filters: some View {
        VStack(spacing: 8) {
            Picker("Device", selection: $device) {
                ForEach(["all", "iphone", "ipad", "laptop"], id: \.self) { d in Text(Self.deviceNames[d] ?? d).tag(d) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("fm-device")
            Picker("Show", selection: $show) {
                ForEach(Show.allCases) { s in Text(s.rawValue).tag(s) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("fm-show")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
    }

    private func idea(_ p: Idea, _ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(p.n)").font(.nx(.caption, .semibold)).foregroundStyle(Color.accentColor)
                    .frame(minWidth: 22, minHeight: 22).background(Circle().fill(Color.accentColor.opacity(0.12)))
                Text(p.title).font(.nx(.body, .semibold)).accessibilityIdentifier("fm-idea")
                Spacer(minLength: 6)
                Text(Self.statusWords(MapStatus.live(written: p.status, roadmap: p.roadmap, ideas: roadmapRows))).font(.nx(.caption)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("fm-idea-status")
            }
            Text("**Now** \(p.now)").font(.nx(.footnote))
            Text("**Change** \(p.change)").font(.nx(.footnote)).foregroundStyle(Color.accentColor)
            Text("**Why** \(p.why)").font(.nx(.footnote)).foregroundStyle(.secondary)
            HStack {
                Text(Self.kinds[p.kind] ?? p.kind).font(.nx(.caption)).foregroundStyle(.tertiary)
                Spacer()
                Button("Show on the map") {
                    device = "all"; show = .all; lit = Set(p.ways)
                    // after the filters' own jump to the top (onChange), so the ways are where it stops
                    if let first = p.ways.first {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { withAnimation { proxy.scrollTo(first, anchor: .center) } }
                    }
                }
                .font(.nx(.caption, .semibold)).buttonStyle(.borderless)
                .accessibilityIdentifier("fm-idea-show")
            }
        }
        .padding(.vertical, 3)
    }

    private func row(_ w: Way) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(w.name).font(.nx(.body, .semibold))
            Text(w.reach).font(.nx(.caption)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(w.makes).font(.nx(.footnote))
                    Text(w.lands).font(.nx(.footnote)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                if w.always || (show == .inbox && w.reachesInbox) {
                    Text(w.always ? "Always to the Inbox" : "Inbox if unplaced").font(.nx(.caption, .semibold))
                        .foregroundStyle(w.always ? Color.orange : Color.secondary).accessibilityIdentifier("fm-tag-inbox")
                }
                if !w.ai.isEmpty { Text("Claude").font(.nx(.caption)).foregroundStyle(Color.accentColor) }
                if !w.undo { Text("No Undo").font(.nx(.caption)).foregroundStyle(.secondary) }
                Spacer()
                Text(w.devices.compactMap { Self.deviceNames[$0] }.joined(separator: " · ")).font(.nx(.caption2)).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(lit.contains(w.id) ? Color.accentColor.opacity(0.10) : Kit.rests)
        .id(w.id)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fm-row-\(w.id)")
    }
}
