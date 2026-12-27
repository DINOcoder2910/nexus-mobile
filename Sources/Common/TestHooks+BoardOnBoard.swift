import UIKit
import NexusCore

/// `-NexusTestBoardOnBoard` (UITests/BoardOnBoardPadTests, BoardOnBoardPhoneTests): a notebook with a board that shows two others: one
/// with words, a section, a mind map and ink, and one that isn't there any more (it is called "Bonding now"). Made again at every launch.
extension TestHooks {
    static func boardOnBoard(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root: URL = store.folder
        BoardTools.shared.dark = ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .always : .never
        let book = "notebooks/Linked boards"
        try? FileManager.default.removeItem(at: root.appendingPathComponent(book))
        var acids = BoardContent()
        acids.items = items([
            #"{"id":"t1","type":"text","x":0,"y":0,"w":420}"#,
            #"{"id":"s1","type":"section","x":0,"y":220,"w":420,"h":220,"title":"Strong acids","color":"blue"}"#,
            #"{"id":"t2","type":"text","x":24,"y":250,"w":360}"#,
            #"{"id":"m1","type":"mindmap","x":500,"y":120,"way":"right","root":{"id":"r","text":"pH","kids":[{"id":"a","text":"Below 7","kids":[]},{"id":"b","text":"Above 7","kids":[]}]}}"#,
        ])
        acids.texts = ["t1": "# Acids\nA proton donor.\n- turns litmus red\n- reacts with metals", "t2": "HCl, HNO3, H2SO4"]
        var pts: [[Double]] = []
        for i in 0..<60 { pts.append([40 + Double(i) * 5, 380 + 18 * sin(Double(i) / 4), 0.6, 1.2, 1.1, Double(i) * 0.01, 2.4, 2.4, 1]) }
        acids.strokes = [BoardStroke(id: "ink1", ink: "com.apple.ink.pen", color: "#1F3A93FF", points: pts)]
        var overview = BoardContent()
        overview.items = items([
            #"{"id":"b1","type":"board","x":40,"y":120,"w":380,"h":280,"src":"../Acids.board","color":"green"}"#,
            #"{"id":"b2","type":"board","x":40,"y":450,"w":320,"h":190,"src":"../Bonding.board"}"#,
            #"{"id":"t1","type":"text","x":40,"y":60,"w":300}"#,
        ])
        overview.texts = ["t1": "Chemistry, all of it"]
        do {
            for (name, c) in [("Acids", acids), ("Bonding now", BoardContent()), ("Overview", overview)] {
                var c = c
                c.meta = try? JSONValue.parse(BoardFormat.boardJSON())
                let board: URL = root.appendingPathComponent("\(book)/\(name).board")
                try FileManager.default.createDirectory(at: board, withIntermediateDirectories: true)
                _ = try BoardFiles.save(c, to: board, write: FolderAccess.write)
                UserDefaults.standard.removeObject(forKey: "board.place.\(book)/\(name).board")
            }
        } catch { print("BOARDS seed: \(error)") }
        SharedBackend.shared.changed(nil)
        store.notebooksVersion += 1
        store.reload()
        store.didWrite(listChanged: true)
        store.openBoard = .init(path: book + "/Overview.board", focus: nil)
    }

    private static func items(_ all: [String]) -> [BoardItem] {
        all.compactMap { s in (try? JSONValue.parse(s)).flatMap { BoardItem($0) } }
    }
}
