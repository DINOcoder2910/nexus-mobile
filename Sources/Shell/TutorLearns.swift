import SwiftUI
import NexusCore

/// Whether the tutor may learn from them (nexus desktop/src/brain/Person.tsx TutorLearns; backend nolearn.rs `recordingLearn`
/// with `person` and the other names they go by): the same list as the laptop's recording ⋯ menu and Settings › Recordings
/// (`recordings/not-learned-from.json`). Off: Like my teacher and the teaching notes leave every recording they are in out, past
/// and to come; the recordings themselves stay. Undo on the toast.
struct TutorLearns: View {
    @Environment(NexusStore.self) private var store
    let name: String
    var also: [String] = []
    @State private var learn: Bool?
    /// the name the list holds them under, when it is another of theirs
    @State private var listedAs: String?
    @State private var recordings = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let learn {
                Toggle(isOn: Binding(get: { !learn }, set: { _ in flip(learn) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Never learn from \(name)").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                        Text(Self.words(learn: learn, recordings: recordings)).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.accent)
                .accessibilityIdentifier("person-learn-switch")
                .accessibilityValue(learn ? "learns" : "never")
            } else {
                Color.clear.frame(height: 1)
            }
        }
        .task(id: "\(name)|\(also.joined(separator: ","))") { await load() }
    }

    /// the line under the switch, as the laptop's
    static func words(learn: Bool, recordings n: Int) -> String {
        if learn {
            let from = n == 0 ? "" : " from the \(n == 1 ? "recording" : "\(n) recordings") they're in"
            return "The tutor may copy how they teach (Like my teacher, teaching notes)\(from)."
        }
        return "The tutor leaves out every recording they're in\(n == 0 ? "" : " (\(n) so far)"), and any to come. The recordings stay."
    }

    private func load() async {
        let folder = store.folder
        let args: [(String, JSONValue)] = [("person", .string(name)), ("also", .array(also.map { .string($0) }))]
        let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("recordingLearn", args, folder: folder) }).value
        guard let v, let on = v["learn"]?.bool else { return }
        learn = on
        listedAs = v["as"]?.string
        recordings = Int(v["recordings"]?.number ?? 0)
    }

    private func flip(_ was: Bool) {
        let folder = store.folder
        let who = was ? name : (listedAs ?? name)
        Task {
            do {
                let r = try await Task.detached(priority: .userInitiated, operation: {
                    try SharedBackend.shared.call("recordingLearn", [("person", .string(who)), ("learn", .bool(!was))], folder: folder)
                }).value
                await load()
                store.toast = .init(message: r["message"]?.string ?? "Saved", action: .init(label: "Undo", testId: "person-learn-undo", run: {
                    Task {
                        _ = try? await Task.detached(priority: .userInitiated, operation: {
                            try SharedBackend.shared.call("recordingLearn", [("person", .string(who)), ("learn", .bool(was))], folder: folder)
                        }).value
                        await load()
                    }
                }))
            } catch {
                store.toast = .init(message: error.localizedDescription)
            }
        }
    }
}
