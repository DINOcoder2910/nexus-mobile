import Foundation

/// A client's own project (nexus docs/clients.md, Its project; the cases both apps run: dev/shared/client-project.json): an ordinary
/// project under `projects/`, whose next tasks stand beside the client's page.
public enum ClientProject {
    public static let group = "projects"

    /// The project whose workstream.yaml says `client: <id>`, the first by id when several do; else one named as the client is that
    /// says no client of its own. A parked project counts, and nothing outside `projects/` does.
    public static func of(client id: String, named name: String, in all: [Workstream]) -> Workstream? {
        let projects: [Workstream] = all.filter { $0.folder.hasPrefix(group + "/") }.sorted { $0.id < $1.id }
        if let says = projects.first(where: { $0.client == id }) { return says }
        let want = plain(name)
        guard !want.isEmpty else { return nil }
        return projects.first { $0.client == nil && plain($0.name) == want }
    }

    public static func of(_ c: Client, in s: Snapshot) -> Workstream? {
        of(client: c.id, named: c.name, in: Array(s.workstreams.values))
    }

    /// The client a project belongs to, nil when it is none's.
    public static func client(of w: Workstream, among clients: [Client], in s: Snapshot) -> Client? {
        guard w.folder.hasPrefix(group + "/") else { return nil }
        return clients.first { of($0, in: s)?.id == w.id }
    }

    private static func plain(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
}
