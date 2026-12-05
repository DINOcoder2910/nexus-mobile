import Foundation

/// The board open in the main window, remembered so it comes back when iPadOS closed Nexus in the background (a trip to another
/// app in class used to land on Today with the board gone; Nov 12 video, review item A4, built Dec 5 2026). Closing the board
/// yourself forgets it. Kept 12 hours; the UI tests leave it alone unless they ask (`-NexusTestReopenBoard`), so one test's
/// board never opens over the next test's screen.
enum LastBoard {
    static let key = "nexus.board.lastOpen"
    static let keepFor: TimeInterval = 12 * 3600

    static var enabled: Bool {
        let a = ProcessInfo.processInfo.arguments
        return a.contains("-NexusTestReopenBoard") || !a.contains { $0.hasPrefix("-NexusTest") }
    }

    /// The board now open (nil: none, closed on purpose).
    static func remember(_ path: String?, _ d: UserDefaults = .standard) {
        guard enabled else { return }
        if let path { d.set(["path": path, "at": Date().timeIntervalSince1970], forKey: key) } else { d.removeObject(forKey: key) }
    }

    /// The board to open again at launch: open at the last close of the app, within `keepFor`, and still there.
    static func toReopen(_ root: URL, _ d: UserDefaults = .standard, now: Date = Date()) -> String? {
        guard enabled, let v = d.dictionary(forKey: key), let path = v["path"] as? String, let at = v["at"] as? Double,
              now.timeIntervalSince1970 - at < keepFor,
              FileManager.default.fileExists(atPath: root.appendingPathComponent(path).appendingPathComponent("board.json").path)
        else { return nil }
        return path
    }
}
