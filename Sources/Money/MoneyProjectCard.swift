import SwiftUI
import NexusCore

/// The Money ideas project's page shows the money system (Dec 11, as the laptop's MoneyGlance in nexus desktop/src/income/Money.tsx):
/// how many streams move, are for later, need a look or wait to be weighed, the top 3 next steps with Done, and Open What to do now (Money),
/// or Set up while the streams don't exist yet. Everything comes from the shared backend's `money`.
struct MoneyProjectCard: View {
    @Environment(NexusStore.self) private var store
    @State private var v: JSONValue?

    private func lines(_ k: String) -> [JSONValue] { v?[k]?.array ?? [] }
    private func s(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("What to do now").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                Spacer()
                NavigationLink { MoneyView().environment(store) } label: { Text(isSet ? "Open" : "Set up").font(.nx(.callout, .semibold)) }
                    .accessibilityIdentifier("money-glance-open")
            }
            Text(facts).font(.nx(.caption)).foregroundStyle(Kit.muted)
            if isSet {
                if lines("now").isEmpty { Text("Nothing waits on you right now.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                ForEach(Array(lines("now").prefix(3).enumerated()), id: \.offset) { i, x in row(x, i + 1) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .kitSurface()
        .task(id: store.snapshot.loadedAt) { await load() }
    }

    private var isSet: Bool { v?["set"]?.bool == true }

    private var facts: String {
        guard isSet else { return "Every money idea becomes a stream with its next step, so none is forgotten." }
        var parts: [String] = []
        let stands = MoneyMap.stands(v, lines("streams").map { MoneyMap.Stream($0) })
        let later = stands.later.count
        parts.append("\(stands.moving) moving")
        if later > 0 { parts.append("\(later) for later") }
        let quiet = lines("quiet").count
        if quiet > 0 { parts.append("\(quiet) need a look") }
        let weigh = lines("weigh").count
        if weigh > 0 { parts.append("\(weigh) to weigh") }
        return parts.joined(separator: " · ")
    }

    private func row(_ x: JSONValue, _ i: Int) -> some View {
        let id = s(x, "id")
        let step = s(x, "who") == "parent" ? "Ask a parent: \(s(x, "next"))" : s(x, "next")
        return HStack(alignment: .center, spacing: 10) {
            Text("\(i)").font(.nx(.body, .semibold)).foregroundStyle(i == 1 ? Theme.accent : Kit.muted).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(step).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                Text(s(x, "title")).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 8)
            Button { Task { await done(id) } } label: { Label("Done", systemImage: "checkmark") }
                .softButton().accessibilityIdentifier("money-glance-did-\(id)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-glance-now-\(id)")
    }

    private func load() async {
        let folder = store.folder
        v = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("money", [], folder: folder) }.value
    }

    private func done(_ id: String) async {
        guard store.snapshot.readOnlyReason == nil else { return }
        let folder = store.folder
        let args: [(String, JSONValue)] = [("stream", .string(id)), ("did", .bool(true))]
        _ = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("moneyStream", args, folder: folder) }.value
        store.reload()
        await load()
    }
}
