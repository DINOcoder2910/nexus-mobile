import Foundation
import NexusCore

/// Snip anything to a live board (Dec 15 2026, Roadmap i6emuw0j): a snip made on the laptop (Ctrl+Alt+S, `notebooks/Snips`) came
/// in through the hub. It opens by itself when no board is open (both then write on it live); over another board a note offers
/// Open. Each snip opens once (`snipsOpened`, this device's own); a first sync never opens old ones (NexusCore Snips.arrived).
@MainActor
enum SnipArrival {
    static let key = "snipsOpened"

    static func handle(_ pulled: [String], _ store: NexusStore) {
        var list = UserDefaults.standard.stringArray(forKey: key) ?? []
        let root = store.folder
        guard let b = Snips.arrived(pulled, created: { rel in
            Snips.created(boardJSON: (try? String(contentsOf: root.appendingPathComponent(rel).appendingPathComponent("board.json"), encoding: .utf8)) ?? "")
        }, seen: Set(list)) else { return }
        list.append(b)
        UserDefaults.standard.set(Array(list.suffix(60)), forKey: key)
        store.boardsChanged(listChanged: true)
        if store.openBoard == nil {
            store.openBoard = .init(path: b, focus: nil)
            store.toast = .init(message: "A snip from your laptop: write on it here, it shows there too")
        } else if store.openBoard?.path != b {
            store.toast = .init(message: "A snip came from your laptop", action: .init(label: "Open", testId: "snip-open", run: { store.openBoard = .init(path: b, focus: nil) }))
        }
    }
}
