import Foundation

/// Snip anything to a live board (Dec 15 2026, Roadmap i6emuw0j; the laptop's backend snip.rs): Ctrl+Alt+S on the laptop makes
/// a board of its own in `notebooks/Snips`; when its files come in through the hub, the iPad opens it (the app's SnipArrival).
public enum Snips {
    public static let folder = "notebooks/Snips"

    /// The snip board a synced path is part of ("notebooks/Snips/Snip 2026-12-15 19.24.board/tiles/0_0.json" -> that board), else nil.
    public static func board(of path: String) -> String? {
        let pre = folder + "/"
        guard path.hasPrefix(pre) else { return nil }
        guard let first = path.dropFirst(pre.count).split(separator: "/", omittingEmptySubsequences: true).first,
              first.lowercased().hasSuffix(".board") else { return nil }
        return pre + first
    }

    /// The newest snip board among the paths a sync brought, made in the last `fresh` seconds (its board.json's `created`; a
    /// device syncing for the first time doesn't open old snips) and not opened before (`seen`).
    public static func arrived(_ pulled: [String], created: (String) -> Date?, seen: Set<String>, now: Date = Date(), fresh: TimeInterval = 600) -> String? {
        let boards = Set(pulled.compactMap(board(of:))).subtracting(seen)
        let ok: [(String, Date)] = boards.compactMap { b in
            guard let c = created(b) else { return nil }
            let age = now.timeIntervalSince(c)
            // (`created` is to the minute, and the laptop's clock may run a little ahead)
            return age <= fresh && age >= -300 ? (b, c) : nil
        }
        return ok.max { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }?.0
    }

    /// board.json's `created` ("2026-12-15T13:52Z", BoardFormat.boardJSON), or nil.
    public static func created(boardJSON text: String) -> Date? {
        guard let s = (try? JSONValue.parse(text))?["created"]?.string else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm'Z'"
        if let d = f.date(from: s) { return d }
        return ISO8601DateFormatter().date(from: s)
    }
}
