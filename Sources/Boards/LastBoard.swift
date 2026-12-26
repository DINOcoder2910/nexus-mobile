import Foundation

/// The board open in the main window, remembered so it comes back when iPadOS closed Nexus in the background (a trip to another
/// app in class used to land on Today with the board gone; Nov 12 video, review item A4, built Dec 5 2026). Closing the board
/// yourself forgets it. Kept 12 hours; in the simulator only with `-NexusTestReopenBoard` (`enabled`).
enum LastBoard {
    static let key = "nexus.board.lastOpen"
    static let keepFor: TimeInterval = 12 * 3600

    /// On a device always; in the simulator (where the UI tests run, several launching with no flag or with other ones such as
    /// `-NexusSpanishDemo`) only with `-NexusTestReopenBoard`: a board left open by one test opened over every later test's
    /// screen (Dec 5, iPad train 2: OralTests "no Study row in the sidebar").
    static var enabled: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-NexusTestReopenBoard")
        #else
        return true
        #endif
    }

    /// The board now open (nil: none, closed on purpose).
    static func remember(_ path: String?, _ d: UserDefaults = .standard) {
        guard enabled else { return }
        if let path { d.set(["path": path, "at": Date().timeIntervalSince1970], forKey: key) } else { d.removeObject(forKey: key) }
    }

    /// The board open at the last close of the app, within `keepFor`, whether or not it is still there.
    static func kept(_ d: UserDefaults = .standard, now: Date = Date()) -> String? {
        guard enabled, let v = d.dictionary(forKey: key), let path = v["path"] as? String, let at = v["at"] as? Double,
              now.timeIntervalSince1970 - at < keepFor else { return nil }
        return path
    }

    /// The board to open again at launch: the kept one, still there.
    static func toReopen(_ root: URL, _ d: UserDefaults = .standard, now: Date = Date()) -> String? {
        guard let path = kept(d, now: now),
              FileManager.default.fileExists(atPath: root.appendingPathComponent(path).appendingPathComponent("board.json").path)
        else { return nil }
        return path
    }
}
