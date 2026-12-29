import SwiftUI
import NexusCore

/// The subject's exam at the top of its Study page, as the laptop's Exams panel shows it (nexus `desktop/backend` exams.rs
/// `exams`, through SharedBackend): the paper, the days left and one readiness line from what is already kept (practice due, the
/// bank's marks, the time on it in the last 7 days). Nothing when no exam is set for it.
struct ExamReadinessSection: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @State private var row: Row?

    struct Row: Equatable { var paper: String; var days: Int; var line: String }

    var body: some View {
        // (always a view, so its task runs: on an empty Group it never did)
        VStack(alignment: .leading, spacing: 4) {
            if let r = row {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(r.paper) \(Self.left(r.days))").font(.nx(.body, .semibold))
                        Text(r.line).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("study-exam-ready")
                } header: { SectionTitle(title: "Exam") }
            }
        }
        .task { await load() }
    }

    static func left(_ days: Int) -> String {
        if days <= 0 { return "today" }
        if days == 1 { return "tomorrow" }
        return "in \(days) days"
    }

    /// the laptop's `readyLine` (Exams.tsx), word for word
    static func line(due: Int, done: Int, hard: Int, minutes: Int) -> String {
        var parts: [String] = [due > 0 ? "\(due) to practise" : "nothing due to practise"]
        if done + hard > 0 { parts.append("bank \(done) done, \(hard) hard") }
        if minutes > 0 {
            let h: Int = minutes / 60
            let m: Int = minutes % 60
            let hs: String = h > 0 ? "\(h) h " : ""
            let ms: String = m > 0 ? "\(m) min" : ""
            parts.append((hs + ms).trimmingCharacters(in: .whitespaces) + " in the last 7 days")
        } else {
            parts.append("no time on it in the last 7 days")
        }
        return parts.joined(separator: " · ")
    }

    private func load() async {
        let folder = store.folder, id = workstreamId
        let v = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("exams", [], folder: folder) }.value
        guard let s = v?["subjects"]?.array?.first(where: { $0["id"]?.string == id }), let e = s["exam"], e["days"]?.number != nil else { row = nil; return }
        let days = Int(e["days"]?.number ?? 0)
        guard days >= 0 else { row = nil; return }
        let r = s["ready"]
        let n: (String) -> Int = { k in Int(r?[k]?.number ?? 0) }
        row = Row(paper: e["paper"]?.string ?? "Exam", days: days, line: Self.line(due: n("due"), done: n("done"), hard: n("hard"), minutes: n("minutes")))
    }
}
