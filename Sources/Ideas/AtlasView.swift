import SwiftUI
import NexusCore

/// Ideas › Atlas on the iPad and iPhone (the laptop's Ideas › Atlas, claude/Atlas.tsx): how Nexus stands, as the daily cloud run left
/// it each morning. The laptop copies it into the data folder's atlas/atlas.json (NexusCore AtlasDoc), so it arrives with sync. Read
/// only, no Claude: the one write is Add to Ideas, which adds a finding, an improvement or a proposed feature as a new idea.
struct AtlasView: View {
    @Environment(NexusStore.self) private var store
    let model: IdeasModel
    @State private var doc: AtlasDoc.Doc?
    @State private var loaded = false
    @State private var kind = ""

    var body: some View {
        List {
            if let d = doc { content(d) } else if loaded {
                Section {
                    EmptyNote(title: "No Atlas yet", detail: "Nexus on the laptop fetches it from the morning run, and it arrives here with the next sync.", icon: "map")
                        .accessibilityElement(children: .combine).accessibilityIdentifier("atlas.none")
                        .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.insetGrouped)
        .textCase(nil)
        .task {
            if IdeasModel.testSeed, !Self.seeded { Self.seeded = true; try? FolderAccess.write(store.folder.appendingPathComponent(AtlasDoc.file), Self.seed) }
            while !Task.isCancelled {
                load()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func load() {
        let text = try? FolderAccess.read(store.folder.appendingPathComponent(AtlasDoc.file))
        doc = text.flatMap(AtlasDoc.parse)
        loaded = true
    }

    @ViewBuilder private func content(_ d: AtlasDoc.Doc) -> some View {
        Section {
            if let s = d.summary { Text(s).font(.nx(.callout)).foregroundStyle(.secondary) }
        } header: {
            Text(updatedLine(d)).accessibilityIdentifier("atlas.updated")
        }
        let open = AtlasDoc.open(d)
        Section {
            if open.isEmpty { Text("Nothing open: every finding is fixed.").foregroundStyle(.secondary) }
            ForEach(open) { f in
                row(title: f.title, why: [f.why, f.place].compactMap { $0 }.joined(separator: " · "), badge: f.sev.uppercased(),
                    badgeColor: f.sev == "high" ? Theme.late : f.sev == "medium" ? .orange : .secondary, chip: f.status.replacingOccurrences(of: "routed:", with: "with "),
                    idea: AtlasDoc.ideaText(f.title, f.why))
            }
        } header: {
            Text("Needs attention · \(open.count) open, \(AtlasDoc.fixedCount(d)) fixed").accessibilityIdentifier("atlas.findings")
        }
        let all = AtlasDoc.better(d, ideas: model.items)
        if !all.isEmpty {
            Section {
                Picker("Kind", selection: $kind) {
                    ForEach(AtlasDoc.kinds.filter { k in k.id.isEmpty || all.contains { $0.kind == k.id } }, id: \.id) { Text($0.label).tag($0.id) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("atlas.kinds")
                ForEach(AtlasDoc.better(d, ideas: model.items, kind: kind)) { x in
                    row(title: x.title, why: x.why + ((x.areas ?? []).isEmpty ? "" : " · " + (x.areas ?? []).joined(separator: ", ")),
                        badge: AtlasDoc.kindLabel(x.kind), badgeColor: x.kind == "merge" ? Theme.accent : x.kind == "integration" ? .orange : x.kind == "rework" ? .purple : .secondary,
                        chip: x.size, idea: AtlasDoc.ideaText(x.title, x.why), onRoadmap: x.onRoadmap == true)
                }
            } header: {
                Text("Ways to make it better").accessibilityIdentifier("atlas.better")
            }
        }
        // What's being built and what's next is Roadmap's (Dec 11 2026: the Atlas's own roadmap list went)
        Section {
            Label("What's being built and what's next is on Roadmap, where every thread and the ship queue keep it current", systemImage: "map")
                .font(.nx(.callout)).foregroundStyle(.secondary)
                .accessibilityIdentifier("atlas.toRoadmap")
        }
        if let runs = d.runs, !runs.isEmpty { runsSections(runs) }
        let next = AtlasDoc.next(d)
        if !next.isEmpty {
            Section("What could come next") {
                ForEach(next) { x in row(title: x.title, why: x.why ?? "", badge: nil, badgeColor: .secondary, chip: x.tag, idea: AtlasDoc.ideaText(x.title, x.why)) }
            }
        }
    }

    /// Where it runs (the laptop's Atlas › Map): each feature under where it works with the Duo shut, the Duo's with what moves off it
    @ViewBuilder private func runsSections(_ runs: [AtlasDoc.Run]) -> some View {
        ForEach(AtlasDoc.places, id: \.id) { place in
            let xs = runs.filter { $0.place == place.id }
            if !xs.isEmpty {
                Section {
                    ForEach(xs) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.feature).font(.nx(.body))
                            if place.id == "duo", let c = r.closed, !c.isEmpty { Text(c).font(.nx(.caption)).foregroundStyle(.secondary) }
                            if let p = AtlasDoc.runPlan(r.plan) {
                                Text((p.kind == "move" ? "Moving: " : p.kind == "later" ? "Later: " : "Stays: ") + p.text)
                                    .font(.nx(.caption)).foregroundStyle(p.kind == "move" ? Theme.accent : .secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("atlas.run")
                    }
                } header: {
                    Text("Where it runs · \(place.label) · \(xs.count)").accessibilityIdentifier("atlas.runs.\(place.id)")
                } footer: { Text(place.sub) }
            }
        }
    }

    private func updatedLine(_ d: AtlasDoc.Doc) -> String {
        guard let u = d.updated, let at = ISO8601DateFormatter.withFraction.date(from: u) ?? ISO8601DateFormatter().date(from: u) else { return "From the daily run" }
        return "Updated " + at.formatted(.relative(presentation: .named)) + ", from the daily run"
    }

    private func row(title: String, why: String, badge: String?, badgeColor: Color, chip: String?, idea: String, onRoadmap: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let b = badge {
                    Text(b).font(.nx(.caption2)).fontWeight(.semibold).foregroundStyle(badgeColor)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(badgeColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                }
                Text(title).font(.nx(.body)).fontWeight(.medium)
                Spacer(minLength: 6)
                if !Device.isPhone { state(title, chip: chip, idea: idea, onRoadmap: onRoadmap) }
            }
            if !why.isEmpty { Text(why).font(.nx(.callout)).foregroundStyle(.secondary) }
            // its own line on the iPhone: beside the title it left that a word a line
            if Device.isPhone { HStack(spacing: 10) { state(title, chip: chip, idea: idea, onRoadmap: onRoadmap) } }
        }
        .padding(.vertical, 2)
    }

    /// where it stands (proposed, shipped), and Add to Ideas or where it already is
    @ViewBuilder
    private func state(_ title: String, chip: String?, idea: String, onRoadmap: Bool) -> some View {
        if let c = chip, !c.isEmpty { Text(c).font(.nx(.caption)).foregroundStyle(.secondary) }
        if onRoadmap {
            Label("In Roadmap › Suggestions", systemImage: "checkmark").font(.nx(.caption)).foregroundStyle(Theme.accent).accessibilityIdentifier("atlas.suggested")
        } else if AtlasDoc.inIdeas(title, model.items) {
            Label("On Roadmap", systemImage: "checkmark").font(.nx(.caption)).foregroundStyle(Theme.accent).accessibilityIdentifier("atlas.inIdeas")
        } else {
            Button { _ = model.add(idea) } label: { Label("Add to Roadmap", systemImage: "lightbulb") }
                .softButton().controlSize(.small).font(.nx(.caption))
                .accessibilityIdentifier("atlas.add")
        }
    }

    static var seeded = false
    /// The UI check's Atlas (-NexusTestIdeas): a fixed finding, two open ones, three improvements (one shipped).
    static let seed = """
    {"updated": "2026-12-03T03:16:54.976Z", "summary": "Nexus is one data folder of plain files shared by the laptop app, the iPad and iPhone app, the always-on hub and Claude Duet.",
     "findings": [
      {"id": "P1", "sev": "high", "area": "Platform", "title": "A full disk can empty a task file", "why": "Overwrites.", "status": "shipped"},
      {"id": "S2", "sev": "medium", "area": "Sync", "title": "Sync conflicts are listed but can't be resolved", "why": "Ticks from two devices can land in a conflict copy.", "where": "SyncSettings.tsx:84", "status": "proposed"},
      {"id": "U3", "sev": "low", "area": "iPad", "title": "Capture is a Swift copy", "why": "Deadlines can differ per device.", "status": "proposed"}],
     "improvements": [
      {"title": "One chemistry model: a reaction opens in every tool", "kind": "merge", "why": "Molecules, VSEPR, acids and enthalpies are separate; one reaction should open in all of them.", "areas": ["chemistry"], "size": "L", "status": "proposed"},
      {"title": "One mistakes deck across subjects", "kind": "integration", "why": "Each subject keeps its own redo list.", "areas": ["bank", "review"], "size": "M", "status": "proposed"},
      {"title": "Planner drag", "kind": "polish", "why": "Slow.", "status": "shipped"}],
     "gaps": [{"gap": "A weekly review", "why": "Sunday: what got done, what slipped.", "status": "proposed"}],
     "runs": [{"feature": "Today, tasks and the Planner", "where": "ipad"}, {"feature": "Schoology homework into tasks", "where": "g14"},
              {"feature": "Change Nexus (the in-app door)", "where": "duo", "closed": "no changes to the app", "plan": "later: through the G14"}]}
    """
}

private extension ISO8601DateFormatter {
    static let withFraction: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
}
