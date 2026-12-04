import SwiftUI
import NexusCore

/// Study's Practise now, as the laptop's `Stand.tsx` has it: the subject's practice due, most pressing first (its own Paper 1
/// mistakes or redos, its cards due, the bank questions marked Review later, then the weakest unit covered with its questions not
/// done). The list is the laptop's own backend (nexus `desktop/backend/src/stand.rs`, `studyStand`), run here through the shared
/// library; a library without that command shows nothing, so this section only appears once the core is rebuilt with it.
struct PractiseNowSection: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    /// opens the question bank with this filter set (StudyPage: on top of the stack, or pushed on the iPhone)
    let openBank: (BankFilter) -> Void

    struct Row: Identifiable, Hashable {
        var count: Int
        var label: String
        var at: String
        var unit: String
        var unitTitle: String
        var mark: String
        var id: String { at + "|" + unit + "|" + mark }
    }

    @State private var rows: [Row] = []
    @State private var loaded = false

    var body: some View {
        Group {
            if !rows.isEmpty {
                Section {
                    ForEach(rows) { r in row(r) }
                } header: {
                    SectionTitle(title: "Practise now")
                } footer: {
                    Text("Most pressing first.")
                }
            }
        }
        .task(id: BankLibrary.shared.version) { await load() }
    }

    @ViewBuilder
    private func row(_ r: Row) -> some View {
        let label = Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(r.count) \(r.label)")
                if !r.unit.isEmpty {
                    Text("Weakest unit you've covered: \(r.unit) \(r.unitTitle)").font(.nx(.caption)).foregroundStyle(.secondary)
                }
            }
        } icon: { Image(systemName: icon(r)) }
        switch r.at {
        case "bank":
            Button {
                var f = BankFilter()
                f.unit = r.unit
                f.mark = r.mark
                openBank(f)
            } label: { label }
                .accessibilityIdentifier("practise-\(r.unit.isEmpty ? r.mark : r.unit)")
        case "paper1":
            NavigationLink { ChemPaper1View(workstreamId: workstreamId) } label: { label }
        case let at where at.hasPrefix("physics"):
            NavigationLink { PhysicsPaper1View(workstreamId: workstreamId) } label: { label }
        case let at where at.hasPrefix("maths"):
            NavigationLink { MathsPrepHome(workstreamId: workstreamId) } label: { label }
        default:
            // cards due: reviewed deck by deck under Memorize
            label.foregroundStyle(.secondary)
        }
    }

    private func icon(_ r: Row) -> String {
        if r.at == "review" { return "rectangle.on.rectangle" }
        if !r.unit.isEmpty { return "gauge.with.dots.needle.33percent" }
        if r.at == "bank" { return "bookmark" }
        return "arrow.counterclockwise"
    }

    private func load() async {
        // the bank's version moves in bursts (a read, then sync's): wait for it to settle rather than queue a studyStand per step
        if loaded { try? await Task.sleep(for: .milliseconds(600)) }
        if Task.isCancelled { return }
        let folder = store.folder, id = workstreamId
        let got = await Task.detached(priority: .userInitiated) {
            try? SharedBackend.shared.call("studyStand", [("id", .string(id))], folder: folder)
        }.value
        let list = got?["practice"]?.array ?? []
        let parsed: [Row] = list.map { v in
            let filter = v["filter"]
            let unit = v["unit"]
            return Row(count: Int(v["count"]?.number ?? 0), label: v["label"]?.string ?? "", at: v["at"]?.string ?? "",
                       unit: unit?["code"]?.string ?? "", unitTitle: unit?["title"]?.string ?? "", mark: filter?["mark"]?.string ?? "")
        }
        // kept even when a newer version cancelled this one: the next load replaces it (dropping it could leave the list empty
        // while the version keeps moving, BankTests Dec 4)
        if got != nil { rows = parsed }
        loaded = true
    }
}
