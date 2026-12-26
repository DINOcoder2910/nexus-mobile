import Foundation

/// A client's own project (nexus docs/clients.md, Its project; the cases both apps run: dev/shared/client-project.json): an ordinary
/// project under `projects/`, whose parts the client's overview shows around the client's own.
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

extension Projects {
    /// The start of a project's brief (its notes.md): the first lines that hold words, its headings kept, not its title nor its
    /// Decisions, which show on their own (the laptop's `briefStart`, Project.tsx).
    public static func briefStart(_ notes: String, lines most: Int = 8) -> [String] {
        var out: [String] = []
        var skip = false
        for raw in notes.components(separatedBy: "\n") {
            let l = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = l.hasPrefix("# "), heading = l.hasPrefix("## ")
            if title || heading { skip = heading && l.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased() == "decisions" }
            if skip || title || l.isEmpty { continue }
            out.append(l)
            if out.count == most { break }
        }
        return out
    }
}
