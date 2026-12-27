import Foundation

/// What the LaTeX editor's page (nexus docs/latex.md "On the iPad and iPhone"; Sources/Writing/LatexView.swift) needs worked out
/// without a screen: which of its commands go to the hub and how long they may take, what the hub's answer says, which files a
/// command wrote, and which changes from elsewhere are the project's.
public enum LatexPage {
    /// The bridge command that asks the G14 (through the hub) instead of the core on this device.
    public static let hubCommand = "latexHub"
    public static let route = "/v2/latex"

    /// A file the editor opens.
    public static func opens(_ path: String) -> Bool {
        ["tex", "bib"].contains((path as NSString).pathExtension.lowercased())
    }

    /// `latexHub`'s own {cmd, args}; nil when it names no command.
    public static func hubAsk(_ args: JSONValue) -> (cmd: String, body: JSONValue)? {
        guard let cmd = args["cmd"]?.string, !cmd.isEmpty else { return nil }
        return (cmd, .object([("cmd", .string(cmd)), ("args", args["args"] ?? .object([]))]))
    }

    /// Seconds to wait for the G14: a compile may fetch packages first, a file or the PDF is megabytes.
    public static func timeout(_ cmd: String) -> TimeInterval {
        switch cmd {
        case "latexCompile": return 300
        case "latexPut", "latexPdf", "latexClaude": return 60
        default: return 20
        }
    }

    public enum Answer: Equatable {
        case ok(JSONValue)
        case failed(String)
    }

    /// The hub answers `{ok}` or `{error}`.
    public static func answer(_ v: JSONValue) -> Answer {
        if let e = v["error"]?.string { return .failed(e) }
        guard let ok = v["ok"] else { return .failed("The G14 sent an answer this Nexus can't read. Update Nexus on the G14.") }
        return .ok(ok)
    }

    /// The hub's refusal as the page takes it: "offline: " in front when the G14 can't be asked at all (sync isn't set up, or nothing
    /// answers), so the page keeps to writing; any other words are shown as they are. `kind` is HubAsk.Failure's.
    public static func words(kind: String, _ words: String) -> String {
        kind == "nohub" || kind == "unreachable" ? "offline: " + words : words
    }

    /// What a command of the core wrote.
    public enum Wrote: Equatable {
        case nothing
        /// these files or folders, relative to the data folder
        case paths([String])
        /// something, not known what
        case something
    }

    /// Commands that change the folder without their arguments saying everything they touched (a rename mends links in other files).
    private static let changes = ["write", "save", "rename", "move", "trash", "delete", "remove", "restore", "import", "copy", "duplicate", "paste", "create", "new", "make", "undo", "redo"]

    public static func wrote(_ cmd: String, _ args: JSONValue, _ answer: JSONValue) -> Wrote {
        let folder = clean(args["folder"]?.string ?? "")
        switch cmd {
        case "writeText", "pdfWrite":
            // changed underneath since it was read: nothing was written, the page asks what to do
            if answer["conflict"]?.bool == true { return .nothing }
            guard let p = answer["path"]?.string ?? args["path"]?.string, !p.isEmpty else { return .something }
            return .paths([clean(p)])
        case "latexSet":
            return folder.isEmpty ? .something : .paths([folder + ".yaml"])
        case "latexKeepPdf":
            if answer["kept"]?.bool == false { return .nothing }
            return folder.isEmpty ? .something : .paths([folder + ".pdf"])
        case "latexAddFile", "latexCite", "latexUncite":
            // the picture, or the project's .bib: the answer names it inside the project (latexUncite's arguments do)
            guard !folder.isEmpty, let f = answer["file"]?.string ?? args["file"]?.string, !f.isEmpty else { return .something }
            let p = clean(f)
            return .paths([p == folder || p.hasPrefix(folder + "/") ? p : folder + "/" + p])
        case "latexComment":
            return folder.isEmpty ? .something : .paths([folder + "-comments.json"])
        case "latexLink":
            // what a figure or table came from in Nexus
            return folder.isEmpty ? .something : .paths([folder + "-links.json"])
        case "latexSwap":
            // a linked picture's bytes for newer ones
            guard !folder.isEmpty, let f = args["file"]?.string, !f.isEmpty else { return .something }
            return .paths([folder + "/" + clean(f)])
        case "claudeChatSave", "claudeChatDrop":
            // a chat with Claude in the editor, kept with the laptop's
            return .paths([LaptopChats.folder])
        case "latexRestore":
            return folder.isEmpty ? .something : .paths([folder])
        case "paperAdd", "paperSet":
            return .paths(["papers"])
        case "latexNew":
            return folder.isEmpty ? .something : .paths([folder, folder + ".yaml"])
        default:
            return changes.contains { cmd.hasPrefix($0) } ? .something : .nothing
        }
    }

    /// The project's folder, as far as the path opened tells: the folder itself, or the one its .tex or .bib is in.
    public static func project(_ path: String) -> String {
        let p = clean(path)
        return opens(p) ? (p as NSString).deletingLastPathComponent : p
    }

    /// What of `touched` (files or folders changed by sync or another screen) is the project's: inside it, a folder it is in, its
    /// settings (`<folder>.yaml`), its comments, its links or its PDF; and what a linked figure can come from, wherever it is: a board
    /// or a Grapher sheet. nil: anything may have changed. Empty: nothing the page shows.
    public static func changed(_ touched: [String]?, project: String) -> [String]? {
        guard let touched else { return nil }
        let at = clean(project)
        if at.isEmpty { return touched }
        return touched.filter {
            let p = clean($0)
            return p.isEmpty || p == at || p.hasPrefix(at + "/") || at.hasPrefix(p + "/") || p == at + ".yaml" || p == at + ".pdf" || p == at + "-comments.json"
                || p == at + "-links.json" || linkable(p)
        }
    }

    /// The Grapher's sheets, `<name>.json` each (nexus boardstudy.rs GRAPHER_DIR).
    public static let sheets = "Grapher"

    /// A board, something in one, or a Grapher sheet.
    private static func linkable(_ p: String) -> Bool {
        if p == sheets || (p.hasPrefix(sheets + "/") && p.lowercased().hasSuffix(".json")) { return true }
        return p.split(separator: "/").contains { $0.lowercased().hasSuffix(".board") }
    }

    /// `__latexChanged`'s argument.
    public static func changedArgument(_ paths: [String]?) -> String {
        paths.map { JSONValue.array($0.map { .string($0) }).text } ?? "null"
    }

    private static func clean(_ p: String) -> String { p.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }

    /// A name for a file added to a project: as it is, without what TeX or Windows can't take in a name, and with -2, -3 … while
    /// another there has it (capitals aside, as on Windows).
    public static func freeName(_ name: String, taken: Set<String>) -> String {
        let bad = CharacterSet(charactersIn: "\\/:*?\"<>|#%&{}$^~").union(.controlCharacters)
        let clean = name.components(separatedBy: bad).joined(separator: "-")
        var ext = (clean as NSString).pathExtension
        var stem = (clean as NSString).deletingPathExtension.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        if stem.isEmpty { stem = "file" }
        ext = ext.isEmpty ? "" : "." + ext
        let has = Set(taken.map { $0.lowercased() })
        var out = stem + ext, n = 2
        while has.contains(out.lowercased()) {
            out = "\(stem)-\(n)\(ext)"
            n += 1
        }
        return out
    }
}
