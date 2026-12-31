import Foundation

/// Import from OneNote (nexus docs/onenote.md): what the importer's page answers (Resources/Tools/onenote.html), read, and the words the
/// screen says about it, as the laptop's dialog says them (nexus desktop/src/onenote/OneNote.tsx). Pure.
public struct OneNoteScan: Equatable {
    public struct Section: Equatable {
        public var name: String
        /// inside what was chosen: "Week 1/Lab.one"
        public var path: String
        public var pages: Int
        public var strokes: Int
        public var error: String?

        /// "Week 1 › Lab" for a section in a group, else its name
        public var label: String {
            guard path.contains("/") else { return name }
            let p = path.lowercased().hasSuffix(".one") ? String(path.dropLast(4)) : path
            return p.replacingOccurrences(of: "/", with: " › ")
        }
        public var said: String { error != nil ? "can't be read" : OneNoteWords.count(pages, "page") + (strokes > 0 ? " · ink" : "") }
    }

    public var notebook: String
    public var sections: [Section]
    public var pages: Int
    public var strokes: Int

    public init?(_ v: JSONValue) {
        guard let name = v["notebook"]?.string, let list = v["sections"]?.array else { return nil }
        notebook = name
        sections = list.map {
            Section(name: $0["name"]?.string ?? "", path: $0["path"]?.string ?? "", pages: $0.whole("pages"), strokes: $0.whole("strokes"),
                    error: $0["error"]?.string)
        }
        pages = v.whole("pages")
        strokes = v.whole("strokes")
    }

    public var bad: Int { sections.filter { $0.error != nil }.count }
    /// "6 pages in 4 sections, with 62 ink strokes of handwriting."
    public var said: String {
        OneNoteWords.count(pages, "page") + " in " + OneNoteWords.count(sections.count - bad, "section")
            + (strokes > 0 ? ", with " + OneNoteWords.count(strokes, "ink stroke") + " of handwriting." : ".")
    }
}

public struct OneNoteResult: Equatable {
    /// the notebook's folder in the data folder
    public var path: String
    public var boards: Int
    /// what came over: "10 typed blocks", "62 ink strokes"
    public var facts: [String]
    /// what isn't exactly as in OneNote
    public var lost: [String]
    /// the sections and pages left out, with why
    public var failed: [String]

    public init?(_ v: JSONValue) {
        guard let p = v["path"]?.string, !p.isEmpty else { return nil }
        path = p
        boards = v.whole("boards")
        let kinds = [("blocks", "typed block"), ("strokes", "ink stroke"), ("pictures", "picture"), ("pdfs", "PDF printout"), ("tables", "table"), ("files", "attached file")]
        facts = kinds.compactMap { key, one in
            let n = v["notes"]?.whole(key) ?? 0
            return n > 0 ? OneNoteWords.count(n, one) : nil
        }
        lost = (v["lost"]?.object ?? []).map { what, n in
            let pages = Int(n.number ?? 0)
            return what.prefix(1).uppercased() + what.dropFirst() + (pages > 1 ? " (\(pages) pages)" : "")
        }
        failed = (v["failed"]?.array ?? []).map { f in
            let place = [f["section"]?.string, f["page"]?.string].compactMap { $0 }.joined(separator: " › ")
            return "\(place): left out (\(f["error"]?.string ?? "it can't be read"))"
        }
    }

    public var name: String { (path as NSString).lastPathComponent }
}

public enum OneNoteWords {
    /// "1 page", "1,204 pages"
    public static func count(_ n: Int, _ one: String) -> String {
        var s = String(n)
        var at = s.count - 3
        while at > 0 { s.insert(",", at: s.index(s.startIndex, offsetBy: at)); at -= 3 }
        return n == 1 ? "1 \(one)" : "\(s) \(one)s"
    }

    /// The line while it looks inside, from the page's progress; nil when there is nothing new to say.
    public static func looking(_ p: JSONValue) -> String? {
        guard p["phase"]?.string == "scan", let s = p["section"]?.string else { return nil }
        return "Reading \(s) (\(p.whole("done") + 1) of \(p.whole("total")))…"
    }

    /// The line and how far (0...1; nil: as it was) while it imports `pages` pages.
    public static func importing(_ p: JSONValue, pages: Int) -> (line: String, share: Double?)? {
        let section = p["section"]?.string ?? ""
        switch p["phase"]?.string {
        case "page":
            let page = p["page"]?.string ?? ""
            return ("\(section) › \(page.isEmpty ? "Untitled page" : page)", min(1, Double(p.whole("n")) / Double(max(1, pages))))
        case "section": return (section, nil)
        default: return nil
        }
    }

    /// The backend commands the importer's page may ask for: reading what was chosen, writing new files in notebooks/.
    public static let allowed: Set<String> = ["onenoteRead", "onenoteExists", "onenoteMkdir", "onenoteWrite"]

    /// The name a file iCloud hasn't fetched yet will have (".Lab.one.icloud" is "Lab.one"); others as they are.
    public static func fetched(_ name: String) -> String {
        guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return name }
        return String(name.dropFirst().dropLast(7))
    }

    /// OneNote's own files in a notebook folder: its sections and their order.
    public static func isOneNote(_ name: String) -> Bool {
        let l = name.lowercased()
        return l.hasSuffix(".one") || l.hasSuffix(".onetoc2")
    }
}

private extension JSONValue {
    func whole(_ key: String) -> Int { Int(self[key]?.number ?? 0) }
}
