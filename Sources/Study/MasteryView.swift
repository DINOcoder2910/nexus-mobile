import SwiftUI
import NexusCore

/// Study › Mastery on the iPad and iPhone (nexus desktop/src/screens/study/Mastery.tsx, backend mastery.rs `studyMastery`): one row
/// per unit of the syllabus, joining what every study tool knows about it: its class status, Learn's lessons and checks, the bank's
/// questions, how well its cards are held, when it was last practised and how solid it is overall. A unit that felt hard in a paper
/// sat in the last month ("How did it go?") shows **felt hard** and counts as weak. Each row opens the unit's lessons or its bank
/// questions; Start studying is at the top, as on the laptop.
struct MasteryView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    /// opens the question bank with this filter set (as Practise now's rows)
    let openBank: (BankFilter) -> Void
    @State private var map: MasteryMap?
    @State private var problem: String?

    var body: some View {
        List {
            if let m = map {
                Section {
                    let taught = m.taught
                    let strong = taught.filter { $0.level == "strong" }.count
                    Text(taught.isEmpty ? "Set which units you have done in class on Study, and they show first here."
                         : "\(strong) of \(taught.count) \(taught.count == 1 ? "unit from class is" : "units from class are") strong. Lessons, checks, bank questions and cards, joined up.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("mastery-lede")
                    if !m.nowLabel.isEmpty {
                        Label {
                            Text("Next: ").foregroundColor(Kit.muted) + Text(m.nowLabel).bold() + Text(m.nowWhy.isEmpty ? "" : " (\(m.nowWhy))").foregroundColor(Kit.muted)
                        } icon: {
                            Image(systemName: "gauge.with.dots.needle.33percent")
                        }
                            .font(.nx(.callout))
                            .accessibilityIdentifier("mastery-now")
                    }
                    StartStudyingRow(workstreamId: workstreamId)
                }
                Section {
                    ForEach(m.units) { u in row(u) }
                } header: {
                    SectionTitle(title: "Units", count: m.units.count)
                }
            } else if let problem {
                Text(problem).foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Mastery")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("mastery")
        .task(id: "\(workstreamId)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await load() }
    }

    @ViewBuilder
    private func row(_ u: MasteryUnit) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(u.code).font(.nx(.body, .bold)).foregroundStyle(Kit.ink)
                if u.title != u.code { Text(u.title).font(.nx(.body)).foregroundStyle(Kit.ink).lineLimit(2) }
                Spacer(minLength: 8)
                level(u)
            }
            // what each tool knows, one line that wraps
            HStack(spacing: 6) {
                if let s = MasteryMap.statusWord[u.status] { chip(s) }
                if let felt = MasteryMap.feltWords(u) {
                    Label("felt hard", systemImage: "flag.fill")
                        .font(.nx(.caption, .semibold)).foregroundStyle(.orange)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.orange.opacity(0.12), in: Capsule())
                        .accessibilityLabel(felt)
                        .accessibilityIdentifier("mastery-felt")
                }
                chip(u.lessons > 0 ? "\(u.lessonsDone)/\(u.lessons) lessons\(u.checks > 0 ? " · checks \(u.checksOk)/\(u.checks)" : "")" : "no lessons")
                chip(u.questions > 0 ? "\(u.questionsDone)/\(u.questions) done\(u.hard > 0 ? " · \(u.hard) hard" : "")" : "no questions")
                if u.cards > 0 { chip("\(u.cards) cards\(u.held.map { " · \(Int(($0 * 100).rounded()))% held" } ?? " · new")") }
                chip(MasteryMap.ago(u.days))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if u.lessons > 0 || u.questions > 0 {
                HStack(spacing: 10) {
                    if u.lessons > 0, let w = store.workstream(workstreamId) {
                        NavigationLink { LearnView(workstream: w, at: u.nextLesson ?? "unit:\(u.code)") } label: {
                            Label(u.nextLesson == nil ? "Lessons" : "Learn", systemImage: "graduationcap")
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        .accessibilityIdentifier("mastery-learn-\(u.code)")
                    }
                    if u.questions > 0 {
                        Button {
                            var f = BankFilter()
                            f.unit = u.code
                            if u.toTry > 0 { f.mark = "none" }
                            openBank(f)
                        } label: { Label(u.toTry > 0 ? "\(u.toTry) to try" : "Questions", systemImage: "rectangle.stack") }
                        .buttonStyle(.bordered).controlSize(.small)
                        .accessibilityIdentifier("mastery-bank-\(u.code)")
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mastery-\(u.code)")
    }

    private func chip(_ s: String) -> some View {
        Text(s).font(.nx(.caption)).foregroundStyle(Kit.muted)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Kit.rests, in: Capsule())
    }

    private func level(_ u: MasteryUnit) -> some View {
        let color: Color = u.level == "strong" ? .green : u.level == "ok" ? Theme.accent : u.level == "weak" ? .orange : Kit.faint
        return HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                Capsule().fill(Kit.line)
                Capsule().fill(color).frame(width: 54 * CGFloat(min(1, max(0, u.score ?? 0))))
            }
            .frame(width: 54, height: 6)
            Text(MasteryMap.levelWord[u.level] ?? u.level).font(.nx(.caption, .semibold)).foregroundStyle(color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MasteryMap.levelWord[u.level] ?? u.level)
        .accessibilityIdentifier("mastery-level-\(u.code)")
    }

    private func load() async {
        let folder = store.folder
        let id = workstreamId
        do {
            let v = try await Task.detached(priority: .userInitiated, operation: {
                try SharedBackend.shared.call("studyMastery", [("id", .string(id))], folder: folder)
            }).value
            map = MasteryMap(v)
            problem = nil
        } catch {
            problem = "The mastery map can't be read: \(error.localizedDescription)"
        }
    }
}

typealias MasteryUnit = MasteryMap.Unit
