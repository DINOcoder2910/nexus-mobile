import SwiftUI
import NexusCore

/// Where you stand in a subject, as the laptop's `Stand.tsx` reads it: the laptop's own backend (nexus `desktop/backend/src/stand.rs`,
/// `studyStand`) run here through the shared library. One read per subject and bank version, shared by Practise now, the unit chips'
/// bars and a unit's page, so the backend isn't asked three times for the same answer.
@Observable
final class StandLibrary {
    static let shared = StandLibrary()

    /// A unit's question bank: its questions, how many are marked done, hard or review later, and how many aren't marked yet.
    struct UnitBank: Hashable {
        var questions = 0, done = 0, hard = 0, review = 0, left = 0
        /// "3 of 8 bank questions done · 1 hard · 2 to review later", as the laptop's unit page has it
        var facts: String {
            var parts = ["\(done) of \(questions) bank \(questions == 1 ? "question" : "questions") done"]
            if hard > 0 { parts.append("\(hard) hard") }
            if review > 0 { parts.append("\(review) to review later") }
            return parts.joined(separator: " · ")
        }
        var share: Double { questions > 0 ? Double(done) / Double(questions) : 0 }
    }

    struct Stand {
        var units: [String: UnitBank] = [:]
        var practice: [PractiseNowSection.Row] = []
    }

    private(set) var stands: [String: Stand] = [:]
    @ObservationIgnored private var read: [String: Int] = [:]
    @ObservationIgnored private var busy: Set<String> = []

    /// Reads the subject's stand for this bank version, unless it was read for it or is being read. After the first read it waits a
    /// moment for the version to settle (a read, then sync's), and gives up when a newer version cancelled the asking view's task.
    @MainActor
    func load(_ id: String, version: Int, folder: URL) async {
        let key = id + "#\(version)"
        if read[id] == version || busy.contains(key) { return }
        busy.insert(key)
        defer { busy.remove(key) }
        if stands[id] != nil { try? await Task.sleep(for: .milliseconds(600)) }
        if Task.isCancelled { return }
        let got = await Task.detached(priority: .userInitiated) {
            try? SharedBackend.shared.call("studyStand", [("id", .string(id))], folder: folder)
        }.value
        // kept even when a newer version cancelled the asking view: the next read replaces it (dropping it could leave Practise now
        // empty while the version keeps moving, BankTests Dec 4)
        guard let got else { return }
        stands[id] = Self.parse(got)
        read[id] = version
    }

    static func parse(_ v: JSONValue) -> Stand {
        var s = Stand()
        for u in v["units"]?.array ?? [] {
            guard let code = u["code"]?.string else { continue }
            func n(_ k: String) -> Int { Int(u[k]?.number ?? 0) }
            s.units[code] = UnitBank(questions: n("questions"), done: n("done"), hard: n("hard"), review: n("review"), left: n("left"))
        }
        for p in v["practice"]?.array ?? [] {
            let filter = p["filter"], unit = p["unit"]
            s.practice.append(PractiseNowSection.Row(count: Int(p["count"]?.number ?? 0), label: p["label"]?.string ?? "", at: p["at"]?.string ?? "",
                                                     unit: unit?["code"]?.string ?? "", unitTitle: unit?["title"]?.string ?? "",
                                                     mark: filter?["mark"]?.string ?? "", sub: p["sub"]?.string ?? ""))
        }
        return s
    }
}

extension View {
    /// Keeps the subject's stand read for the bank's current version. Put it on the List, never on a section that may be empty: a
    /// Group hands its modifiers to its children, so with none the task never runs (BankTests Dec 4: Practise now never loaded).
    func readsStand(_ id: String, store: NexusStore) -> some View {
        task(id: BankLibrary.shared.version) { await StandLibrary.shared.load(id, version: BankLibrary.shared.version, folder: store.folder) }
    }
}

/// Study's Practise now, as the laptop's `Stand.tsx` has it: the subject's practice due, most pressing first (its own Paper 1
/// mistakes or redos, its cards due, the bank questions marked Review later, then the weakest unit covered with its questions not
/// done). A library without the `studyStand` command shows nothing.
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
        /// a line under it (Learn's: the lesson whose checks are due again)
        var sub = ""
        var id: String { at + "|" + unit + "|" + mark }
    }

    var body: some View {
        let rows = StandLibrary.shared.stands[workstreamId]?.practice ?? []
        Group {
            if !rows.isEmpty {
                Section {
                    mastery
                    ForEach(rows) { r in row(r) }
                } header: {
                    SectionTitle(title: "Practise now")
                } footer: {
                    Text("Most pressing first.")
                }
            } else if StudyLibrary.shared.study(workstreamId)?.units?.isEmpty == false {
                Section { mastery } header: { SectionTitle(title: "Practise now") }
            }
        }
    }

    /// Mastery (the laptop's Practise now head): where each unit stands, units that felt hard in a paper marked
    private var mastery: some View {
        NavigationLink { MasteryView(workstreamId: workstreamId, openBank: openBank) } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mastery")
                    Text("Where each unit stands: lessons, checks, bank questions and cards, joined up").font(.nx(.caption)).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "square.grid.3x3.topleft.filled") }
        }
        .accessibilityIdentifier("study-mastery")
    }

    @ViewBuilder
    private func row(_ r: Row) -> some View {
        let label = Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(r.count) \(r.label)")
                if !r.unit.isEmpty {
                    Text("Weakest unit you've covered: \(r.unit) \(r.unitTitle)").font(.nx(.caption)).foregroundStyle(.secondary)
                }
                if r.unit.isEmpty && !r.sub.isEmpty { Text(r.sub).font(.nx(.caption)).foregroundStyle(.secondary) }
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
        case let at where at.hasPrefix("learn:"):
            // Learn's checks got wrong two days ago: the lesson, in Learn (learn.rs learn_due)
            if let w = store.workstream(workstreamId) {
                NavigationLink { LearnView(workstream: w, at: String(at.dropFirst(6))) } label: { label }
                    .accessibilityIdentifier("practise-learn")
            } else {
                label.foregroundStyle(.secondary)
            }
        case let at where at.hasPrefix("maths"):
            NavigationLink { MathsPrepHome(workstreamId: workstreamId) } label: { label }
        default:
            // cards due: reviewed deck by deck under Memorise
            label.foregroundStyle(.secondary)
        }
    }

    private func icon(_ r: Row) -> String {
        if r.at == "review" { return "rectangle.on.rectangle" }
        if r.at.hasPrefix("learn:") { return "graduationcap" }
        if !r.unit.isEmpty { return "gauge.with.dots.needle.33percent" }
        if r.at == "bank" { return "bookmark" }
        return "arrow.counterclockwise"
    }
}

/// A unit's question bank on its page: how much is done, and the questions not done yet in the bank (the laptop's `UnitBank`).
/// `open` shows the bank with the filter set (UnitDetailView's own destination: one can't sit inside the lazy list).
struct UnitBankSection: View {
    let workstreamId: String
    let code: String
    let open: () -> Void

    var body: some View {
        let u = StandLibrary.shared.stands[workstreamId]?.units[code]
        Group {
            if let u, u.questions > 0 {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        UnitBar(share: u.share).frame(width: 120)
                        Text(u.facts).font(.nx(.callout)).accessibilityIdentifier("unit-bank")
                    }
                    .padding(.vertical, 4)
                    if u.left > 0 {
                        Button {
                            var f = BankFilter()
                            f.unit = code
                            f.mark = "none"
                            BankLibrary.shared.filters[workstreamId + "|"] = f
                            open()
                        } label: {
                            Label("Practise the \(u.left) not done", systemImage: "rectangle.stack")
                        }
                        .accessibilityIdentifier("unit-bank-go")
                    }
                } header: {
                    SectionTitle(title: "Question bank")
                }
            }
        }
    }
}

/// A unit's bank progress as a thin bar: the questions marked done, on a wash of the text's colour.
struct UnitBar: View {
    let share: Double
    var height: CGFloat = 4

    var body: some View {
        let part: CGFloat = CGFloat(Swift.min(1.0, Swift.max(0.0, share)))
        GeometryReader { g in
            let w: CGFloat = g.size.width * part
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.16))
                Capsule().fill(.primary).frame(width: w)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
