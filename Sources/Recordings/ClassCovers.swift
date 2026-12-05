import SwiftUI
import NexusCore

/// Under a class recording: the syllabus points the class covered and the question bank's questions on them, from its whole
/// transcript (nexus `desktop/backend` reading.rs `readingRecording` through SharedBackend, as the laptop's Recordings shows it;
/// no Claude). Nothing when the subject has no bank or nothing is alike. A question opens on its page in the bank.
struct ClassCoversSection: View {
    let path: String
    /// loaded by the page (`load`): a .task here would never run while there is nothing to show
    @Binding var found: Found?
    @Environment(NexusStore.self) private var store

    struct Unit: Equatable, Identifiable { var code: String; var title: String; var status: String; var id: String { code } }
    struct Q: Equatable, Identifiable { var paper: String; var q: String; var title: String; var topics: String; var id: String { paper + "#" + q } }
    struct Found: Equatable { var subject: String; var units: [Unit]; var questions: [Q] }

    var body: some View {
        Group {
            if let f = found, !(f.units.isEmpty && f.questions.isEmpty) {
                Section {
                    ForEach(f.units) { u in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(u.code).font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.accent)
                            Text(u.title).font(.nx(.subheadline))
                            if u.status == "not-yet" {
                                Spacer()
                                Button("Mark as taught") { taught(f, u.code) }
                                    .buttonStyle(.borderless).font(.nx(.caption))
                                    .accessibilityIdentifier("rec-covers-taught")
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("rec-covers-unit")
                    }
                    ForEach(f.questions.prefix(5)) { q in
                        NavigationLink {
                            BankQuestionView(workstreamId: f.subject, paper: q.paper, q: q.q)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(q.title) · question \(q.q)").font(.nx(.subheadline))
                                Text(q.topics).font(.nx(.caption)).foregroundStyle(Kit.muted)
                            }
                        }
                        .accessibilityIdentifier("rec-covers-q")
                    }
                    Button { practise(f) } label: { Label("Make a practice task", systemImage: "checklist") }
                        .accessibilityIdentifier("rec-covers-task")
                } header: { Text("What the class covered") } footer: { Text("From its words and your question bank: practise these.") }
            }
        }
    }

    /// one task in the subject to practise what the class covered, its questions in the note (the laptop's "make a practice task")
    private func practise(_ f: Found) {
        var names: [String] = []
        for u in f.units {
            let n: String = u.title.isEmpty ? u.code : "\(u.code) \(u.title)"
            names.append(n)
        }
        let what: String = names.isEmpty ? "today's class" : names.joined(separator: ", ")
        do {
            let made = try SharedBackend.shared.call("capture", [("text", .string("Practise " + what)), ("pick", .string(f.subject))], folder: store.folder)
            var lines: [String] = []
            for q in f.questions.prefix(5) { lines.append("- \(q.title) question \(q.q)") }
            let qs: String = lines.joined(separator: "\n")
            if let id = made["id"]?.string, !qs.isEmpty {
                _ = try? SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("set", .object([("note", .string("From the class recording. Questions on it:\n" + qs))]))], folder: store.folder)
            }
            store.didWrite(listChanged: true)
            store.toast = .init(message: "Added to \(made["label"]?.string ?? "the subject"): Practise \(what)")
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    /// the class taught a unit the syllabus still has as not taught: partly covered in units.yaml (the laptop's "mark as taught")
    private func taught(_ f: Found, _ code: String) {
        do {
            _ = try SharedBackend.shared.call("studyUnitStatus", [("id", .string(f.subject)), ("code", .string(code)), ("status", .string("partial"))], folder: store.folder)
            var next = f
            for i in next.units.indices where next.units[i].code == code { next.units[i].status = "partial" }
            found = next
            store.didWrite(listChanged: false)
            store.toast = .init(message: "\(code) is now partly covered")
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    static func load(path p: String, folder: URL) async -> Found? {
        for _ in 0..<30 {
            guard let v = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("readingRecording", [("path", .string(p))], folder: folder) }.value else { return nil }
            // the bank's words are read the first time: ask again
            if let b = v["building"], b != .null, b["error"] == nil {
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            guard let subject = v["subject"]?.string else { return nil }
            let units = (v["units"]?.array ?? []).compactMap { u -> Unit? in
                guard let c = u["code"]?.string else { return nil }
                return Unit(code: c, title: u["title"]?.string ?? "", status: u["status"]?.string ?? "")
            }
            let qs = (v["questions"]?.array ?? []).compactMap { q -> Q? in
                guard let paper = q["paper"]?.string, let n = q["q"]?.string else { return nil }
                return Q(paper: paper, q: n, title: q["title"]?.string ?? "", topics: (q["topics"]?.array ?? []).compactMap(\.string).joined(separator: " · "))
            }
            return Found(subject: subject, units: units, questions: qs)
        }
        return nil
    }
}
