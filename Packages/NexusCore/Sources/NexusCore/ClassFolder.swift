import Foundation

/// What a class's Notebooks, Files and Home list (Dec 28 2026, the laptop's ClassPage.tsx): every page in its notebooks and loose in
/// its folder, and every file of his in the folder, with when each was last touched. Read from the disk (FolderScan), so off the main
/// thread; the shared core's `subject` isn't asked, because its `edited` is only in newer cores and the dates are here anyway.
public enum ClassFolder {
    public struct Entry: Hashable, Sendable {
        /// board, pdf, image, doc, note, sheet, audio, video or file
        public var kind: String
        /// a page's without ".board", a file's with its ending
        public var name: String
        public var path: String
        public var edited: Date
        /// the notebook of the class a page is in; nil: a loose page, or a file
        public var notebook: String?
        /// in the class's study folder
        public var study: Bool
        public init(kind: String, name: String, path: String, edited: Date, notebook: String? = nil, study: Bool = false) {
            self.kind = kind; self.name = name; self.path = path; self.edited = edited; self.notebook = notebook; self.study = study
        }
    }

    // MARK: reading

    /// Every board in `notebooks` (any depth) and loose in the class's `folder`, newest first. A Learn lesson's own tutor board
    /// (`study/learn-tutor/`) is opened from its lesson and isn't listed, as on the laptop.
    public static func pages(_ root: URL, folder: String, notebooks: [String]) -> [Entry] {
        var out: [Entry] = []
        func add(_ rel: String, _ name: String, _ notebook: String?) {
            let at = edited(board: root.path + "/" + rel)
            out.append(Entry(kind: "board", name: String(name.dropLast(6)), path: rel, edited: at, notebook: notebook))
        }
        for nb in notebooks { walk(root, nb, board: { add($0, $1, nb) }) }
        if !folder.isEmpty { walk(root, folder, board: { rel, name in if !rel.contains("/study/learn-tutor/") { add(rel, name, nil) } }) }
        return out.sorted(by: newestFirst)
    }

    /// Every file of his in the class's folder (any depth, not inside a board), newest first. The YAML files and `ia-docs.json` are
    /// Nexus's own; so are the notes under `study/`, but for the ones he keeps on a lesson (`study/learn-notes/`).
    public static func files(_ root: URL, folder: String) -> [Entry] {
        guard !folder.isEmpty else { return [] }
        let study = folder + "/study/"
        var out: [Entry] = []
        walk(root, folder, file: { rel, name in
            guard isHis(rel, study: study) else { return }
            let at = FolderScan.look(root.path + "/" + rel)?.changed ?? 0
            out.append(Entry(kind: kind(name), name: name, path: rel, edited: Date(timeIntervalSince1970: at), study: rel.hasPrefix(study)))
        })
        return out.sorted(by: newestFirst)
    }

    static func isHis(_ rel: String, study: String) -> Bool {
        let l = rel.lowercased()
        if l.hasSuffix(".yaml") || l.hasSuffix(".yml") || l.hasSuffix("/ia-docs.json") { return false }
        if l.hasSuffix(".md"), rel.hasPrefix(study) { return rel.hasPrefix(study + "learn-notes/") }
        return true
    }

    private static func walk(_ root: URL, _ rel: String, board: (String, String) -> Void = { _, _ in }, file: (String, String) -> Void = { _, _ in }) {
        for i in FolderScan.items(root.path + "/" + rel) {
            let at = rel + "/" + i.name
            if i.isFolder {
                if i.name.lowercased().hasSuffix(".board") { board(at, i.name) } else if i.name != "node_modules" { walk(root, at, board: board, file: file) }
            } else if i.isFile { file(at, i.name) }
        }
    }

    /// The newest of board.json, its tiles and its text files (the app's boardLastEdited, without a URL per file).
    static func edited(board: String) -> Date {
        var at = FolderScan.look(board + "/board.json")?.changed ?? 0
        for d in ["tiles", "text"] {
            for i in FolderScan.items(board + "/" + d) { at = max(at, FolderScan.look(board + "/" + d + "/" + i.name)?.changed ?? 0) }
        }
        return Date(timeIntervalSince1970: at)
    }

    static func newestFirst(_ a: Entry, _ b: Entry) -> Bool {
        a.edited != b.edited ? a.edited > b.edited : a.path.localizedStandardCompare(b.path) == .orderedAscending
    }

    /// The laptop's `file_kind`, and the endings the iPhone and iPad write themselves.
    public static func kind(_ name: String) -> String {
        switch (name.lowercased() as NSString).pathExtension {
        case "pdf": return "pdf"
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "svg": return "image"
        case "md": return "note"
        case "docx", "doc", "odt", "pages", "rtf": return "doc"
        case "csv", "xlsx", "xls", "numbers": return "sheet"
        case "mp3", "m4a", "wav", "ogg", "aac": return "audio"
        case "mp4", "mov", "webm", "m4v": return "video"
        default: return "file"
        }
    }

    // MARK: finding and grouping

    /// Every word he typed is somewhere in the name or in the folders it is in (not the first, "notebooks" or "classes").
    public static func has(name: String, path: String, find: String) -> Bool {
        let folders = path.split(separator: "/").dropFirst().dropLast().joined(separator: " ")
        let all = (name + " " + folders).lowercased()
        return find.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { all.contains($0) }
    }

    /// The choices at the left of Files.
    public struct Group: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let kinds: [String]
    }
    public static let groups: [Group] = [
        Group(id: "pdf", name: "PDFs", kinds: ["pdf"]), Group(id: "image", name: "Pictures", kinds: ["image"]),
        Group(id: "doc", name: "Documents", kinds: ["doc", "note"]), Group(id: "sheet", name: "Spreadsheets", kinds: ["sheet"]),
        Group(id: "media", name: "Sound and video", kinds: ["audio", "video"]), Group(id: "file", name: "Other", kinds: ["file"]),
    ]
    /// Those with something in them; none when everything is of one kind.
    public static func groups(in kinds: [String]) -> [Group] {
        let there = Set(kinds)
        let g = groups.filter { !there.isDisjoint(with: $0.kinds) }
        return g.count > 1 ? g : []
    }

    // MARK: drawing

    /// How many tiles stand on a line of `width`, never fewer than two.
    public static func across(_ width: Double, least: Double, gap: Double) -> Int {
        max(2, Int((width + gap) / (least + gap)))
    }

    /// "just now", "4 min ago", "today 3:10 PM", "yesterday 4:00 AM", "Dec 25", "Nov 2024".
    public static func when(_ d: Date, now: Date = Date(), calendar c: Calendar = .current, locale: Locale = .current) -> String {
        let gone = now.timeIntervalSince(d)
        if gone < 60 { return "just now" }
        if gone < 3600 { return "\(Int(gone / 60)) min ago" }
        var style = Date.FormatStyle(locale: locale, calendar: c, timeZone: c.timeZone)
        let time = style.hour().minute()
        if c.isDate(d, inSameDayAs: now) { return "today " + d.formatted(time) }
        if let y = c.date(byAdding: .day, value: -1, to: now), c.isDate(d, inSameDayAs: y) { return "yesterday " + d.formatted(time) }
        style = c.isDate(d, equalTo: now, toGranularity: .year) ? style.month(.abbreviated).day() : style.month(.abbreviated).year()
        return d.formatted(style)
    }
}
