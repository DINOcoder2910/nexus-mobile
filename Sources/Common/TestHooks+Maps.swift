import UIKit
import NexusCore

/// `-NexusTestMaps` (UITests/MindMapPadTests, MindMapPhoneTests): sample data, then a board with a mind map laid to the right (a branch
/// folded, marked words, maths and a formula) and a small one laid down. Made again at every launch.
extension TestHooks {
    static func mapBoard(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let root: URL = store.folder
        BoardTools.shared.dark = ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .always : .never
        let book = "notebooks/Map boards"
        let path: String = book + "/Cell biology.board"
        try? FileManager.default.removeItem(at: root.appendingPathComponent(book))
        let cell = #"""
        {"id":"m1","type":"mindmap","x":0,"y":200,"way":"right","root":{"id":"r","text":"Cell","kids":[
        {"id":"a","text":"Nucleus","kids":[{"id":"a1","text":"DNA, **double** helix"},{"id":"a2","text":"RNA"}]},
        {"id":"b","text":"Membrane","fold":true,"kids":[{"id":"b1","text":"Phospholipids"},{"id":"b2","text":"Proteins"}]},
        {"id":"c","text":"Energy","kids":[{"id":"c1","text":"$E = mc^2$"},{"id":"c2","text":"==ATP== from *glucose*"}]}]}}
        """#
        let down = #"""
        {"id":"m2","type":"mindmap","x":140,"y":560,"way":"down","root":{"id":"s","text":"Division","kids":[
        {"id":"d","text":"Mitosis","kids":[{"id":"d1","text":"Two cells"}]},{"id":"e","text":"Meiosis"}]}}
        """#
        var c = BoardContent()
        c.items = [cell, down].compactMap { s in (try? JSONValue.parse(s)).flatMap { BoardItem($0) } }
        c.meta = try? JSONValue.parse(BoardFormat.boardJSON())
        let board: URL = root.appendingPathComponent(path)
        do {
            try FileManager.default.createDirectory(at: board, withIntermediateDirectories: true)
            _ = try BoardFiles.save(c, to: board, write: FolderAccess.write)
        } catch { print("MAPS seed: \(error)") }
        UserDefaults.standard.removeObject(forKey: "board.place." + path)
        SharedBackend.shared.changed(nil)
        store.notebooksVersion += 1
        store.reload()
        store.didWrite(listChanged: true)
        store.openBoard = .init(path: path, focus: nil)
    }
}
