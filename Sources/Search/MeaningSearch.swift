import NexusCore
import Foundation

/// The G14's search by meaning (hub /v1/search, nexus-search), the one place every iPad search box asks it (Dec 17 2026, as the
/// laptop's files/Search.tsx useMeaning): Go anywhere (⌘K) and Find in this notebook. A box shows its own word answer at once and
/// adds what only the meaning found a moment later, each such row saying "by meaning". No hub or the G14 away: nothing more, words only.
enum MeaningSearch {
    /// A board that only the meaning found: its data-folder path ("notebooks/Chem/R3/Lesson 1.board") and its name.
    struct Board: Hashable { let path: String; let title: String }

    /// The hub's answer for the words, or nil. `kinds` narrows it (note, board, recording, idea, task, pdf). `pictures`: also the
    /// pictures found by what is in them (Dec 17 2026, Roadmap i6517sg3), in the answer's `pictures`.
    static func ask(_ q: String, limit: Int = 4, kinds: [String] = ["note", "board", "recording", "idea", "task", "pdf"], pictures: Bool = false) async -> JSONValue? {
        guard HubAsk.hub != nil, q.trimmingCharacters(in: .whitespaces).count >= 3 else { return nil }
        var fields: [(String, JSONValue)] = [("q", .string(q)), ("limit", .number(Double(limit))), ("mode", .string("both")), ("kind", .array(kinds.map { .string($0) }))]
        if pictures { fields.append(("pictures", .bool(true))) }
        let body: JSONValue = .object(fields)
        return try? await HubAsk.call("POST", "/v1/search", body: body, timeout: 3.5)
    }

    /// The boards inside a notebook that only the meaning found (a PDF on a board counts as its board): data-folder board paths
    /// with the board's name, best first, once each.
    static func boards(_ v: JSONValue?, in notebook: String) -> [Board] {
        let inside = (notebook.hasPrefix("notebooks/") ? notebook : "notebooks/" + notebook) + "/"
        var out: [Board] = []
        for x in v?["results"]?.array ?? [] {
            let found: [JSONValue] = x["found"]?.array ?? []
            guard found.contains(where: { $0.string == "meaning" }), let path = x["path"]?.string, path.hasPrefix(inside), !path.contains("..") else { continue }
            guard let r = path.range(of: ".board") else { continue }
            let board = String(path[..<r.upperBound])
            if out.contains(where: { $0.path == board }) { continue }
            out.append(Board(path: board, title: String(((board as NSString).lastPathComponent as NSString).deletingPathExtension)))
        }
        return out
    }
}
