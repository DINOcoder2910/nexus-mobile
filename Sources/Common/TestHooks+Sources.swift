import UIKit
import NexusCore

/// `-NexusTestSources` (UITests/SourceCardsPadTests, SourceCardsPhoneTests): a board "Hear and read" with a video, a podcast's episode, a
/// web page and a book on it, their pictures drawn here. Nothing is asked of the network and a player that only counts stands for
/// YouTube's and the episode's (SourceTest). `-NexusTestCopied <address>`: what Insert › Paste a link finds copied.
extension TestHooks {
    static func sourceBoard(_ store: NexusStore) {
        books(store) // (Alice in Wonderland, for the book's card)
        let fm = FileManager.default
        let root: URL = store.folder, day: String = Days.today()
        BoardTools.shared.dark = ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .always : .never
        SourceHeard.forget()
        let brain: URL = root.appendingPathComponent("brain"), pics = "brain/files"
        for name in (try? fm.contentsOfDirectory(atPath: brain.path)) ?? [] where name.hasSuffix(".md") {
            let text: String = (try? String(contentsOf: brain.appendingPathComponent(name), encoding: .utf8)) ?? ""
            // (what an earlier test pasted goes too)
            if text.contains("id: src-") || text.contains("tides.example") { try? fm.removeItem(at: brain.appendingPathComponent(name)) }
        }
        try? fm.createDirectory(at: root.appendingPathComponent(pics), withIntermediateDirectories: true)
        func picture(_ name: String, _ size: CGSize, _ from: UIColor, _ to: UIColor, _ words: String) {
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            let d: Data = UIGraphicsImageRenderer(size: size, format: fmt).jpegData(withCompressionQuality: 0.9) { c in
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [from.cgColor, to.cgColor] as CFArray, locations: [0, 1]) {
                    c.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
                }
                (words as NSString).draw(at: CGPoint(x: 24, y: size.height - 64), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 34), .foregroundColor: UIColor.white])
            }
            try? FolderAccess.writeData(root.appendingPathComponent("\(pics)/\(name).jpg"), d)
        }
        picture("src-video", CGSize(width: 640, height: 360), UIColor(red: 0.24, green: 0.47, blue: 0.36, alpha: 1), UIColor(red: 0.1, green: 0.22, blue: 0.2, alpha: 1), "Redox")
        picture("src-sound", CGSize(width: 320, height: 320), UIColor(red: 0.12, green: 0.4, blue: 0.62, alpha: 1), UIColor(red: 0.05, green: 0.2, blue: 0.36, alpha: 1), "Water")
        picture("src-page", CGSize(width: 640, height: 360), UIColor(red: 0.84, green: 0.55, blue: 0.3, alpha: 1), UIColor(red: 0.36, green: 0.2, blue: 0.33, alpha: 1), "")
        picture("src-book", CGSize(width: 240, height: 320), UIColor(red: 0.55, green: 0.2, blue: 0.24, alpha: 1), UIColor(red: 0.3, green: 0.1, blue: 0.16, alpha: 1), "Alice")

        struct Seed { var id: String; var title: String; var more: String; var words: String; var x: Double; var y: Double; var phoneY: Double }
        let seeds: [Seed] = [
            Seed(id: "src-video", title: "Redox reactions in ten minutes",
                 more: "kind: video\nurl: https://www.youtube.com/watch?v=abcdefghijk\nby: The Chemistry Room\npic: \(pics)/src-video.jpg\nlength: 613\n",
                 words: "[1:14](#t=74) Oxidation is **loss**, reduction is gain\n[4:32](#t=272) The half equations", x: 0, y: 20, phoneY: 0),
            Seed(id: "src-sound", title: "Why rivers bend",
                 more: "kind: link\nurl: https://water.example/rivers\nsound: https://water.example/rivers.mp3\nby: How Water Works\npic: \(pics)/src-sound.jpg\nlength: 1860\n",
                 words: "", x: 370, y: 20, phoneY: 350),
            Seed(id: "src-page", title: "What pulls the tides", more: "kind: link\nurl: https://news.example/tides\nby: The News\npic: \(pics)/src-page.jpg\n",
                 words: "> The Moon pulls the near side harder than the far side.", x: 740, y: 20, phoneY: 560),
            Seed(id: "src-book", title: "Down the rabbit hole", more: "kind: note\nsource: \(BookPage.folder)/Alice in Wonderland.epub\nby: Lewis Carroll\npic: \(pics)/src-book.jpg\n",
                 words: "Read chapter one for Friday.", x: 370, y: 270, phoneY: 890),
        ]
        var items: [BoardItem] = []
        for s in seeds {
            let head: String = "---\nid: \(s.id)\ntitle: \"\(s.title)\"\nadded: \"\(day)T09:10\"\nfrom: laptop\n" + s.more + "sorted: true\n---\n\n"
            let file = "brain/\(day) \(s.title).md"
            try? FolderAccess.write(root.appendingPathComponent(file), head + s.words + "\n")
            let f: [(String, JSONValue)] = [("w", .number(320)), ("src", .string("../../../" + file)), ("card", .string(s.id))]
            items.append(BoardItem(id: "s-" + s.id, type: "card", x: Device.isPhone ? 0 : s.x, y: Device.isPhone ? s.phoneY : s.y, fields: f))
        }
        let path = "notebooks/Card boards/Hear and read.board"
        let board: URL = root.appendingPathComponent(path)
        try? fm.removeItem(at: board)
        var c = BoardContent()
        c.items = items
        c.meta = try? JSONValue.parse(BoardFormat.boardJSON())
        do {
            try fm.createDirectory(at: board, withIntermediateDirectories: true)
            _ = try BoardFiles.save(c, to: board, write: FolderAccess.write)
        } catch { print("SOURCES seed: \(error)") }
        UserDefaults.standard.removeObject(forKey: "board.place." + path)
        SharedBackend.shared.changed(nil)
        store.notebooksVersion += 1
        store.reload()
        store.didWrite(listChanged: true)
        store.openBoard = .init(path: path, focus: nil)
    }
}
