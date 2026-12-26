import Foundation

/// A form or quiz from Studio as the laptop keeps it here, in `Studio/<id>/` (nexus docs/studio.md "Forms: `<data>/Studio/<id>/`"):
/// `form.json` (the form, its project's name and its link), `answers.json` (what was answered) and the form's files, all written by the
/// laptop alone; and `here/<device>.jsonl`, the answers filled in on each device, which that device alone adds to. The laptop takes those
/// into its own answers; until it has, they are shown together with them. What the answers come to is the laptop's own code
/// (StudioFormCore); here is only what needs no rule of a form.
public struct StudioFormEntry: Equatable, Sendable, Identifiable {
    public enum Link: Equatable, Sendable {
        case none
        /// form.json says there is one, and not where
        case broken
        /// `seen`: when he last looked at the answers on the laptop, in milliseconds
        case at(url: String, on: Bool, seen: Double)
    }

    /// the folder's name
    public var id: String
    public var name: String
    /// when it or its answers last changed on this device
    public var changed: Date
    public var picture: URL?
    /// nil: answers.json is there and can't be read
    public var count: Int?
    /// when each answer from the link came, in milliseconds
    public var came: [Double]
    public var link: Link

    /// Answers from the link that came after he last looked, on the laptop or here.
    public func fresh(seenHere: Double) -> Int {
        var seen: Double = seenHere
        if case .at(_, _, let there) = link { seen = max(seen, there) }
        return came.filter { $0 > seen }.count
    }
}

/// A form's files read once, as text for StudioFormCore.
public struct StudioFormFiles: Equatable, Sendable {
    public var entry: StudioFormEntry
    public var form: String
    /// the laptop's answers with those it hasn't taken yet; nil: nobody has answered
    public var answers: String?
}

public enum StudioForms {
    public struct NotKept: LocalizedError {
        public init() {}
        public var errorDescription: String? { "nothing can be added to this form on this device." }
    }

    /// Every form in the data folder, the one changed last first.
    public static func all(_ root: URL) -> [StudioFormEntry] {
        let dir = root.appendingPathComponent(Studio.folder, isDirectory: true)
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.sorted().compactMap { read($0, root)?.entry }.sorted { $0.changed > $1.changed }
    }

    /// Its folder is named by the laptop; nothing in it may lead out of Studio/.
    static func isFolder(_ id: String) -> Bool {
        !id.isEmpty && !id.hasPrefix(".") && !id.contains("/") && !id.contains("\\") && !id.contains("\0")
    }

    public static func folder(_ id: String, _ root: URL) -> URL? {
        guard isFolder(id) else { return nil }
        return root.appendingPathComponent(Studio.folder, isDirectory: true).appendingPathComponent(id, isDirectory: true)
    }

    /// "Studio/f1a2b3/here/ipad.jsonl": this device's own file, the only one of a form it writes.
    public static func herePath(_ id: String, device: String) -> String { "\(Studio.folder)/\(id)/here/\(BoardHistory.deviceSlug(device)).jsonl" }

    public static func isForm(_ id: String, _ root: URL) -> Bool {
        guard let dir = folder(id, root) else { return false }
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent("form.json").path)
    }

    public static func read(_ id: String, _ root: URL) -> StudioFormFiles? {
        guard let dir = folder(id, root), isForm(id, root) else { return nil }
        // a form.json that can't be read is still a form: its screen says so
        let doc: JSONValue? = text(dir.appendingPathComponent("form.json")).flatMap { try? JSONValue.parse($0) }
        let form: String = doc?["form"]?.object != nil ? (doc?["form"]?.text ?? "") : ""
        let file = dir.appendingPathComponent("answers.json")
        let there: Bool = FileManager.default.fileExists(atPath: file.path)
        let mine = hereFiles(dir)
        let answers: String? = together(there ? (text(file) ?? "") : nil, mine.flatMap { lines(text($0) ?? "") })
        var count: Int? = 0
        var came: [Double] = []
        if let answers {
            if let list = list(answers) {
                count = list.count
                came = list.compactMap { $0["from"]?.string == "link" ? $0["at"]?.number : nil }
            } else {
                count = nil
            }
        }
        let fm = FileManager.default
        let thumb = dir.appendingPathComponent("thumb.jpg")
        let changed: [Date] = ([dir.appendingPathComponent("form.json"), file] + mine).compactMap { (u: URL) -> Date? in
            (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
        }
        let name: String = doc?["project"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let entry = StudioFormEntry(id: id, name: name.isEmpty ? "A form" : name, changed: changed.max() ?? .distantPast,
                                    picture: fm.fileExists(atPath: thumb.path) ? thumb : nil, count: count, came: came, link: link(doc?["link"]))
        return StudioFormFiles(entry: entry, form: form, answers: answers)
    }

    private static func text(_ url: URL) -> String? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    /// The answers in the file that are whole enough to count, as the laptop's code counts them.
    static func list(_ text: String) -> [JSONValue]? {
        guard let v = try? JSONValue.parse(text), let l = v["list"]?.array else { return nil }
        return l.filter { $0["id"]?.string != nil && $0["at"]?.number != nil && $0["a"]?.object != nil }
    }

    /// The address people open, whether it takes answers, and when he last looked at the answers on the laptop.
    static func link(_ v: JSONValue?) -> StudioFormEntry.Link {
        guard let v, v.object != nil else { return .none }
        guard let url = v["url"]?.string, url.hasPrefix("https://"), URL(string: url) != nil else { return .broken }
        return .at(url: url, on: v["on"]?.bool == true, seen: v["seen"]?.number ?? 0)
    }

    /// Every device's file of answers filled in there (a conflict copy or a file still coming is nobody's).
    private static func hereFiles(_ dir: URL) -> [URL] {
        let here = dir.appendingPathComponent("here", isDirectory: true)
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: here.path)) ?? []
        return names.filter { $0.hasSuffix(".jsonl") && !$0.hasPrefix(".") && !$0.contains("(conflict") }.sorted().map { here.appendingPathComponent($0) }
    }

    /// The answers in a device's file; a line that is only partly here is left for later.
    static func lines(_ text: String) -> [JSONValue] {
        text.split(separator: "\n").compactMap { (l: Substring) -> JSONValue? in
            guard let v = try? JSONValue.parse(String(l)), isAnswer(v) else { return nil }
            return v
        }
    }

    private static func isAnswer(_ v: JSONValue) -> Bool { v["id"]?.string?.isEmpty == false && v["at"]?.number != nil && v["a"]?.object != nil }

    /// The laptop's answers.json with the lines it hasn't taken yet, each answer once. `gone` in it are lines it took and he then deleted
    /// (or that were no answer to this form): they stay away. A file that can't be read stays as it is, so that is said.
    static func together(_ text: String?, _ lines: [JSONValue]) -> String? {
        guard !lines.isEmpty else { return text }
        var list: [JSONValue] = []
        var had: Set<String> = []
        var file: JSONValue = .object([("v", .number(1))])
        if let text {
            guard let v = try? JSONValue.parse(text), let l = v["list"]?.array else { return text }
            file = v
            list = l
            for x in l { if let id = x["id"]?.string { had.insert(id) } }
            for x in v["gone"]?.array ?? [] { if let id = x.string { had.insert(id) } }
        }
        let before: Int = list.count
        for l in lines {
            guard let id = l["id"]?.string, had.insert(id).inserted else { continue }
            list.append(l.setting("from", .string("here")))
        }
        if list.count == before { return text }
        return file.setting("list", .array(list)).text + "\n"
    }

    /// One person's answer as a line of this device's file: its id, when, how long it took and what they said.
    public static func line(_ answer: String) throws -> String {
        guard let v = try? JSONValue.parse(answer), isAnswer(v), let id = v["id"], let at = v["at"], let a = v["a"] else { throw NotKept() }
        var out: [(String, JSONValue)] = [("id", id), ("at", at)]
        if let secs = v["secs"], secs.number != nil { out.append(("secs", secs)) }
        out.append(("a", a))
        return JSONValue.object(out).text + "\n"
    }

    /// The kinds of file a form shows, and what a page calls them; nothing else of the project is handed to the page.
    static let kinds: [String: String] = ["webp": "image/webp", "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "svg": "image/svg+xml",
                                          "avif": "image/avif", "woff2": "font/woff2", "woff": "font/woff", "ttf": "font/ttf", "otf": "font/otf"]

    /// The files a form names (StudioFormPage.files), as `data:` addresses. One that isn't here, or lies outside the project, is left out.
    public static func files(_ names: [String], of id: String, _ root: URL) -> [String: String] {
        guard let dir = folder(id, root) else { return [:] }
        let inside: String = dir.resolvingSymlinksInPath().path + "/"
        var out: [String: String] = [:]
        for n in names {
            let rel: String = n.removingPercentEncoding ?? n
            guard !rel.hasPrefix("/"), !rel.contains("\\"), !rel.split(separator: "/").contains("..") else { continue }
            let url = dir.appendingPathComponent(rel).resolvingSymlinksInPath()
            guard let kind = kinds[url.pathExtension.lowercased()], url.path.hasPrefix(inside), let d = try? Data(contentsOf: url) else { continue }
            out[n] = "data:\(kind);base64,\(d.base64EncodedString())"
        }
        return out
    }
}
