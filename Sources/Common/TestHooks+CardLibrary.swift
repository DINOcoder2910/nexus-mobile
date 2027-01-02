import UIKit
import NexusCore

/// `-NexusTestCardLibrary` (UITests/CardPageTests, CardPagePhoneTests and the library's): sample data, then a card library made again at
/// every launch. 14 cards: books tagged Book (Status, Pages, Finished, Authors, Link, Owned), experiments tagged Experiment (Result, Used
/// in), a video, a page kept to read later and some without a tag; a topic's page tagged Experiment; today's page and the board "Ideas",
/// which mention or hold "The Structure of Scientific Revolutions". `-NexusTestCard <id>` opens a card as well ("lib-kuhn-book").
extension TestHooks {
    static func cardLibrary(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let fm = FileManager.default, root: URL = store.folder, today: String = Days.today()
        let args: [String] = ProcessInfo.processInfo.arguments
        BoardTools.shared.dark = args.contains("-NexusTestDark") ? .always : .never
        SourceHeard.forget()
        // (what an earlier test made or changed here goes too: the cards are all the Brain has)
        for gone in ["brain", "notebooks/Card library"] { try? fm.removeItem(at: root.appendingPathComponent(gone)) }

        func put(_ path: String, _ text: String) {
            let u: URL = root.appendingPathComponent(path)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            do { try FolderAccess.write(u, text) } catch { print("CARD LIBRARY seed: \(error)") }
        }
        put("brain/tags/Book.json", #"""
        {"color": "orange", "props": [
          {"name": "Status", "kind": "choice", "options": [{"name": "To read", "color": "grey"}, {"name": "Reading", "color": "yellow"}, {"name": "Read", "color": "green"}]},
          {"name": "Pages", "kind": "number"}, {"name": "Finished", "kind": "date"}, {"name": "Authors", "kind": "card"},
          {"name": "Link", "kind": "link"}, {"name": "Owned", "kind": "yesno"}]}

        """#)
        put("brain/tags/Experiment.json", #"""
        {"color": "blue", "props": [{"name": "Result", "kind": "text"},
          {"name": "Used in", "kind": "many", "options": [{"name": "Chemistry", "color": "green"}, {"name": "TOK", "color": "purple"}]}]}

        """#)

        let structure = "The Structure of Scientific Revolutions"
        let its = "[\(structure)](nexus-card:lib-kuhn-book)"
        func card(_ id: String, _ title: String, _ days: Int, _ more: String, _ words: String) {
            let day: String = Days.add(today, -days)
            put("brain/\(day) \(title.filter { !"?:/".contains($0) }).md", "---\nid: \(id)\ntitle: \"\(title)\"\nadded: \(day) 10:00\nsorted: true\n\(more)---\n\(words)\n")
        }
        card("lib-kuhn-book", structure, 3, "topics: [TOK]\ntags: [Book]\nStatus: Reading\nPages: 212\nAuthors: [lib-kuhn]\nLink: https://archive.org/details/structure\nOwned: true\n",
             "Science does not grow by piling up facts. Long quiet stretches of **normal science** are broken by revolutions.\n\n## What to use it for\n\n- The question of what counts as evidence\n- The phlogiston example, beside [Lavoisier](nexus-card:lib-lavoisier)")
        card("lib-popper-book", "The Logic of Scientific Discovery", 5, "tags: [Book]\nStatus: To read\nPages: 480\nAuthors: [lib-popper]\nOwned: false\n", "A theory is scientific when something could show it wrong.")
        card("lib-hawking-book", "A Brief History of Time", 9, "tags: [Book]\nStatus: Read\nPages: about 250\nFinished: \(Days.add(today, -12))\n", "Black holes are not quite black.")
        card("lib-sacks-book", "Uncle Tungsten", 14, "tags: [Book]\nStatus: Read\nPages: 337\nFinished: \(Days.add(today, -20))\nOwned: true\n", "A chemical boyhood: metals, light and the periodic table.")
        card("lib-levi-book", "The Periodic Table", 16, "tags: [Book]\nStatus: To read\nPages: 233\n", "Each chapter is an element.")
        card("lib-kuhn", "Thomas Kuhn", 4, "topics: [TOK]\n", "Physicist first, historian after. Wrote \(its) in 1962.")
        card("lib-popper", "Karl Popper", 5, "", "Falsification, and the open society.")
        card("lib-lavoisier", "Lavoisier", 6, "", "Oxygen, not phlogiston: the example in \(its) that everyone remembers.")
        card("lib-clock", "Iodine clock", 7, "tags: [Experiment]\nResult: The rate doubles for every 10 °C\nUsed in: [Chemistry]\n", "Clear for half a minute, then blue all at once.")
        card("lib-slit", "Double slit", 8, "tags: [Experiment]\nUsed in: [TOK]\n", "One electron at a time still makes the stripes.")
        card("lib-oil", "Oil drop", 11, "tags: [Experiment, Book]\nResult: 1.6e-19 C\n", "Millikan left some drops out.")
        card("lib-video", "Oxidation explained", 2, "kind: video\nurl: https://www.youtube.com/watch?v=dQw4w9WgXcQ\nby: Chem channel\nlength: 640\n", "[1:14](#t=74) Oxidation is **loss**")
        card("lib-later", "Equilibrium explained", 1, "kind: link\nurl: https://example.org/equilibrium\nplace: Read later\n", "A page to read.")
        card("lib-loose", "Why is the sky blue?", 0, "", "Short waves scatter more.")
        put("brain/topics/Paradigm shifts.md", "---\nkind: topic\ntags: [Experiment]\nResult: Slow\n---\nWhen the pictures change.\n")
        put("journal/\(today).md", "# \(today)\n\n## My page\n\nRead ten pages of \(its) on the bus.\n")

        let board = "notebooks/Card library/Ideas.board"
        var c = BoardContent()
        let src = "../../../brain/\(Days.add(today, -3)) \(structure).md"
        c.items = [BoardItem(id: "l0", type: "card", x: 0, y: 20, fields: [("w", .number(320)), ("src", .string(src)), ("card", .string("lib-kuhn-book"))])]
        c.meta = try? JSONValue.parse(BoardFormat.boardJSON())
        do {
            try fm.createDirectory(at: root.appendingPathComponent(board), withIntermediateDirectories: true)
            _ = try BoardFiles.save(c, to: root.appendingPathComponent(board), write: FolderAccess.write)
        } catch { print("CARD LIBRARY seed: \(error)") }
        UserDefaults.standard.removeObject(forKey: "board.place." + board)
        SharedBackend.shared.changed(nil)
        store.notebooksVersion += 1
        store.reload()
        store.didWrite(listChanged: true)
        if args.contains("-NexusTestCardBoard") { store.openBoard = .init(path: board, focus: nil) }
        if let i = args.firstIndex(of: "-NexusTestCard"), args.indices.contains(i + 1) {
            let id: String = args[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { PagePushes.ask(.card(id)) }
        }
        // `-NexusTestCardsPage <tag, or all>`: the library's page
        if let i = args.firstIndex(of: "-NexusTestCardsPage"), args.indices.contains(i + 1) {
            let tag: String = args[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { PagePushes.ask(.cards(tag == "all" ? .all : .tag(tag))) }
        }
    }
}
