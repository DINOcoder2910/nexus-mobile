import UIKit
import NexusCore

/// `-NexusTestCardMentions` (UITests/CardMentionTests, CardMentionPhoneTests): sample data, three cards of the Brain, and a board, open,
/// with a card and a text block below it (at 0, 260) whose words mention cards: one renamed since, one that is gone.
extension TestHooks {
    static func cardMentions(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let fm = FileManager.default, root: URL = store.folder
        BoardTools.shared.dark = ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .always : .never
        let day: String = Days.today()
        let brain: URL = root.appendingPathComponent("brain")
        for name in (try? fm.contentsOfDirectory(atPath: brain.path)) ?? [] {
            let text: String = (try? String(contentsOf: brain.appendingPathComponent(name), encoding: .utf8)) ?? ""
            // (what an earlier test made here goes too)
            if text.contains("id: mention-") || name.contains("Quantum foam") { try? fm.removeItem(at: brain.appendingPathComponent(name)) }
        }
        let cards: [(id: String, title: String, words: String)] = [
            ("mention-redox", "Redox in one page", "Electrons move from the reducing agent to the oxidising agent.\n\n- Oxidation is loss\n- Reduction is gain"),
            ("mention-states", "Oxidation states", "The charge an atom would have if every bond were ionic."),
            ("mention-half", "Half equations", "[Old redox name](nexus-card:mention-redox) comes first, then the electrons."),
        ]
        func file(_ title: String) -> String { "brain/\(day) \(title).md" }
        for c in cards {
            let head: String = "---\nid: \(c.id)\ntitle: \"\(c.title)\"\nadded: \"\(day)T09:10\"\nfrom: laptop\nkind: note\ntags: [Chemistry]\n---\n\n"
            try? FolderAccess.write(root.appendingPathComponent(file(c.title)), head + c.words + "\n")
        }
        let board = "notebooks/Card mentions/Mentions.board"
        try? fm.removeItem(at: root.appendingPathComponent("notebooks/Card mentions"))
        var c = BoardContent()
        c.items.append(BoardItem(id: "c1", type: "card", x: 0, y: 0, fields: [
            ("w", .number(320)), ("src", .string("../../../" + file("Half equations"))), ("card", .string("mention-half")),
        ]))
        c.items.append(BoardItem(id: "t1", type: "text", x: 0, y: 260))
        c.texts["t1"] = "[Old redox name](nexus-card:mention-redox) is where it starts.\nThen [A lost card](nexus-card:mention-lost)."
        c.meta = try? JSONValue.parse(BoardFormat.boardJSON())
        do {
            let at: URL = root.appendingPathComponent(board)
            try fm.createDirectory(at: at, withIntermediateDirectories: true)
            _ = try BoardFiles.save(c, to: at, write: FolderAccess.write)
        } catch { print("MENTIONS seed: \(error)") }
        UserDefaults.standard.removeObject(forKey: "board.place." + board)
        SharedBackend.shared.changed(nil)
        store.notebooksVersion += 1
        store.reload()
        store.didWrite(listChanged: true)
        store.openBoard = .init(path: board, focus: nil)
    }
}
