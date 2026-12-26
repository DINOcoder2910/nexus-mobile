import UIKit
import NexusCore

/// `-NexusTestCards` (UITests/BoardCardsPadTests, BoardCardsPhoneTests): sample data, then a notebook with two boards. "Redox reactions"
/// opens with six cards on it (one on both boards, one with checkboxes, one folded, one from a page of a PDF); "Paper 2 revision" has the
/// shared one. The notes are files of the Brain, as the laptop writes them; made again at every launch.
extension TestHooks {
    /// `-NexusTestCardLines`: the lines a dragged card found stay a few seconds after it is let go, for a picture of them.
    static let keepsCardLines: Bool = ProcessInfo.processInfo.arguments.contains("-NexusTestCardLines")

    static func cardBoards(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let fm = FileManager.default
        let root: URL = store.folder
        let args: [String] = ProcessInfo.processInfo.arguments
        // a dark window alone leaves the board light: it follows the device, not the window
        BoardTools.shared.dark = args.contains("-NexusTestDark") ? .always : .never
        BoardWay.forget() // (what the test before switched)
        let day: String = Days.today()
        let book = "notebooks/Card boards"
        let redox: String = book + "/Redox reactions.board", paper: String = book + "/Paper 2 revision.board"
        try? fm.removeItem(at: root.appendingPathComponent(book))
        let brain: URL = root.appendingPathComponent("brain")
        for name in (try? fm.contentsOfDirectory(atPath: brain.path)) ?? [] {
            let text: String = (try? String(contentsOf: brain.appendingPathComponent(name), encoding: .utf8)) ?? ""
            // (what an earlier test made here goes too)
            if text.contains("id: card-") || name.contains("New card") || name.contains("Electrolysis") { try? fm.removeItem(at: brain.appendingPathComponent(name)) }
        }
        let pdf = "files/Topic 9 Redox.pdf"
        try? fm.createDirectory(at: root.appendingPathComponent("files"), withIntermediateDirectories: true)
        try? FolderAccess.writeData(root.appendingPathComponent(pdf), cardPages())

        struct Seed { var id: String; var title: String; var more: String; var words: String }
        let from: String = "source: \"\(pdf)\"\npage: 3\n"
        let seeds: [Seed] = [
            Seed(id: "card-redox", title: "Redox", more: from + "topics: [Redox]\n",
                 words: "Electrons move from the reducing agent to the oxidising agent, so the two always happen **together**.\n\n- **O**xidation **i**s **l**oss\n- **R**eduction **i**s **g**ain"),
            Seed(id: "card-states", title: "Oxidation states", more: "topics: [Redox]\n",
                 words: "The charge an atom would have if every bond were ionic.\n\n1. Free elements are 0\n2. O is -2, except in peroxides (-1)\n3. H is +1, except in metal hydrides"),
            Seed(id: "card-copper", title: "Why does Cu not react with HCl?", more: "topics: [Electrode potentials]\n",
                 words: "Its standard potential is +0.34 V, above hydrogen, so H⁺ can’t oxidise it. Nitric acid can: the nitrate ion is the oxidising agent."),
            Seed(id: "card-half", title: "Half equations", more: "topics: [Redox, Paper 2]\n",
                 words: "- [x] Balance the atom that changes\n- [x] Add H₂O for the oxygen\n- [ ] Add H⁺ for the hydrogen\n- [ ] Add electrons until the charge balances"),
            Seed(id: "card-winkler", title: "Winkler method", more: "", words: "Dissolved oxygen by two redox titrations."),
        ]
        for s in seeds {
            let head: String = "---\nid: \(s.id)\ntitle: \"\(s.title)\"\nadded: \"\(day)T09:10\"\nfrom: laptop\nkind: note\n" + s.more + "---\n\n"
            let file: String = "brain/\(day) \(s.title.replacingOccurrences(of: "?", with: "")).md"
            try? FolderAccess.write(root.appendingPathComponent(file), head + s.words + "\n")
        }
        func src(_ i: Int) -> String { "../../../brain/\(day) \(seeds[i].title.replacingOccurrences(of: "?", with: "")).md" }
        func card(_ i: Int, _ x: Double, _ y: Double, _ color: String?, fold: Bool = false) -> BoardItem {
            var f: [(String, JSONValue)] = [("w", .number(320)), ("src", .string(src(i))), ("card", .string(seeds[i].id))]
            if let color { f.append(("color", .string(color))) }
            if fold { f.append(("fold", .bool(true))) }
            return BoardItem(id: "c\(i)", type: "card", x: x, y: y, fields: f)
        }
        // one column on the iPhone, so each card can be reached by scrolling down
        let phone: Bool = Device.isPhone
        func at(_ x: Double, _ y: Double, _ py: Double) -> (Double, Double) { phone ? (0, py) : (x, y) }
        let p0 = at(0, 20, 0), p1 = at(385, 0, 270), p2 = at(0, 330, 560), p3 = at(385, 330, 780), p4 = at(770, 330, 1010)
        put([card(0, p0.0, p0.1, "yellow"), card(1, p1.0, p1.1, "purple"), card(2, p2.0, p2.1, "pink"), card(3, p3.0, p3.1, "green"),
             card(4, p4.0, p4.1, nil, fold: true)], on: root.appendingPathComponent(redox))
        put([card(1, 0, 0, "purple")], on: root.appendingPathComponent(paper))
        for b in [redox, paper] { UserDefaults.standard.removeObject(forKey: "board.place." + b) }
        SharedBackend.shared.changed(nil)
        store.notebooksVersion += 1
        store.reload()
        store.didWrite(listChanged: true)
        store.openBoard = .init(path: redox, focus: nil)
    }

    private static func put(_ items: [BoardItem], on board: URL) {
        var c = BoardContent()
        c.items = items
        if board.lastPathComponent.hasPrefix("Redox") { seedSections(&c) } // TestHooks+Sections.swift
        if board.lastPathComponent.hasPrefix("Redox") { seedArrows(&c) } // TestHooks+Arrows.swift
        c.meta = try? JSONValue.parse(BoardFormat.boardJSON())
        do {
            try FileManager.default.createDirectory(at: board, withIntermediateDirectories: true)
            _ = try BoardFiles.save(c, to: board, write: FolderAccess.write)
        } catch { print("CARDS seed: \(error)") }
    }

    /// Five plain pages, each saying its number.
    private static func cardPages() -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            for i in 1...5 {
                ctx.beginPage()
                ("Topic 9 Redox, page \(i)" as NSString).draw(at: CGPoint(x: 60, y: 60), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 26)])
            }
        }
    }
}
