import SwiftUI
import NexusCore

/// "Questions from your projects" on Home: what a side project's Claude asked and is waiting on (nexus `desktop/backend`
/// projects.rs: `projList` for the projects with questions waiting, `projGet` for the questions, `projAnswer` to answer one,
/// which puts the answer under the question and ticks it, as the laptop's Needs you and project page do). Nothing when none wait.
/// The questions waiting, read by Home itself (HomeView's `.task`, as DayLibrary is): a card that loads its own content never
/// appears while it has none to show, so it would never load.
@MainActor
@Observable
final class ProjectQuestionsModel {
    static let shared = ProjectQuestionsModel()
    var asks: [ProjectQuestionsCard.Ask] = []

    func load(_ store: NexusStore) async {
        let folder = store.folder
        let found: [ProjectQuestionsCard.Ask] = (try? await Task.detached(priority: .utility) { () throws -> [ProjectQuestionsCard.Ask] in
            let list = try SharedBackend.shared.call("projList", [], folder: folder)
            var out: [ProjectQuestionsCard.Ask] = []
            for p in list["projects"]?.array ?? [] where (p["questionsWaiting"]?.number ?? 0) > 0 && p["parked"]?.bool != true {
                guard let id = p["id"]?.string else { continue }
                let g = try SharedBackend.shared.call("projGet", [("id", .string(id))], folder: folder)
                let name = g["name"]?.string ?? id
                for q in g["questions"]?.array ?? [] {
                    guard let qid = q["id"]?.string else { continue }
                    out.append(ProjectQuestionsCard.Ask(id: qid, project: name, question: q["question"]?.string ?? "", note: q["note"]?.string))
                }
            }
            return out
        }.value) ?? []
        if found != asks { asks = found }
    }
}

struct ProjectQuestionsCard: View {
    @Environment(NexusStore.self) private var store
    @State private var model = ProjectQuestionsModel.shared
    @State private var answers: [String: String] = [:]

    struct Ask: Identifiable, Equatable { var id: String; var project: String; var question: String; var note: String? }

    private var asks: [Ask] { model.asks }

    var body: some View {
        Group {
            if !asks.isEmpty {
                Card(title: "Questions from your projects", count: asks.count, icon: "questionmark.bubble") {
                    ForEach(asks.prefix(5)) { a in row(a) }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func row(_ a: Ask) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(a.project).font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
            Text(a.question).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
            if let n = a.note, !n.isEmpty { Text(n).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(3) }
            HStack(spacing: 8) {
                TextField("Your answer", text: Binding(get: { answers[a.id] ?? "" }, set: { answers[a.id] = $0 }), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .accessibilityIdentifier("home-question-answer-\(a.id)")
                Button("Answer") { answer(a) }
                    .buttonStyle(.borderedProminent)
                    .disabled((answers[a.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("home-question-send-\(a.id)")
            }
        }
        .padding(.vertical, 4)
        // .contain: the row's id would otherwise be taken by its answer field and button too
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-question-\(a.id)")
    }

    private func answer(_ a: Ask) {
        let text = (answers[a.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try SharedBackend.shared.call("projAnswer", [("task", .string(a.id)), ("answer", .string(text))], folder: store.folder)
            answers[a.id] = nil
            model.asks.removeAll { $0.id == a.id }
            store.didWrite(listChanged: true)
            store.toast = .init(message: "Answered. \(a.project)'s Claude sees it next time")
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }
}
