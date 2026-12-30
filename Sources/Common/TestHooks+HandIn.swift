import UIKit
import NexusCore

/// `-NexusTestHandIn` (UITests/HandInPadTests, HandInPhoneTests): a made-up problem set of three pages, open. "Problem 1" has one page,
/// "Problem 2" two; the lines under them are ink. Made afresh at each launch, unless `-NexusTestHandInKept` is given too.
extension TestHooks {
    static func handInBoard(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let rel = "notebooks/Mechanics/Problem set 4.board"
        let board = store.folder.appendingPathComponent(rel, isDirectory: true), fm = FileManager.default
        if !ProcessInfo.processInfo.arguments.contains("-NexusTestHandInKept") {
            UserDefaults.standard.removeObject(forKey: HandInModel.paperKey)
            try? fm.removeItem(at: board.deletingLastPathComponent())
            for d in ["tiles", "text"] { try? fm.createDirectory(at: board.appendingPathComponent(d), withIntermediateDirectories: true) }
            try? FolderAccess.write(board.appendingPathComponent("board.json"), BoardFormat.boardJSON())
            guard var c = try? BoardFiles.load(board) else { return }
            let words: [(String, Double, String)] = [("p1", 0, "## Problem 1\nA block slides down a slope of 30°. Find its acceleration."),
                                                     ("p2", 1100, "## Problem 2\nA pendulum of length 0.80 m. Find its period.")]
            for (id, y, md) in words {
                c.items.append(BoardItem(id: id, type: "text", x: 40, y: y, fields: [("w", .number(560)), ("h", .number(110))]))
                c.texts[id] = md
            }
            for (n, top) in [170.0, 1270, 2200].enumerated() {
                for line in 0..<12 {
                    let y = top + Double(line) * 52, long = 420 + Double((line * 37 + n * 61) % 180)
                    let pts: [[Double]] = (0..<90).map { k in
                        let t = Double(k) / 89
                        return [50 + t * long, y + sin(t * long / 7) * 9 + sin(t * 31) * 4, 0.6, 1.2, 1.1, t * 0.8, 2.6, 2.6, 1]
                    }
                    c.strokes.append(BoardStroke(id: "h\(n)x\(line)", ink: "com.apple.ink.pen", color: n == 1 ? "#1F3A93FF" : "#000000FF", points: pts))
                }
            }
            _ = try? BoardFiles.save(c, to: board, write: { u, t in try FolderAccess.write(u, t) })
        }
        store.boardsChanged(listChanged: true)
        store.openBoard = .init(path: rel, focus: nil)
    }
}
