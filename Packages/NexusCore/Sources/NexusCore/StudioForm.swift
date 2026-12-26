import Foundation

/// A form or quiz from Studio as it is in `Studio/<folder>/`: `form.json` (its questions), `answers.json` (what was answered) and
/// `share.json` (its link). What the answers come to is the laptop's own code (StudioFormCore); here is only what needs no rule of a
/// form: which there are, how many answers are new, and putting one more answer in. `share.json` also holds the key the link's answers
/// open with: it is never kept in a value here, shown, logged or written.
public struct StudioFormEntry: Equatable, Sendable, Identifiable {
    public enum Link: Equatable, Sendable {
        case none
        /// there is a file, and it can't be read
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
    /// nil: nobody has answered yet
    public var answers: String?
}

public enum StudioForms {
    public struct Broken: LocalizedError {
        public init() {}
        public var errorDescription: String? { "this form’s answers can’t be read on this device, so nothing was written over them." }
    }

    /// Every form in the data folder, the one changed last first.
    public static func all(_ root: URL) -> [StudioFormEntry] {
        let dir = root.appendingPathComponent(Studio.folder, isDirectory: true)
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.sorted().compactMap { read($0, root)?.entry }.sorted { $0.changed > $1.changed }
    }

    /// A project's folder is named as he named it, spaces and all; nothing in it may lead out of Studio/.
    static func isFolder(_ id: String) -> Bool {
        !id.isEmpty && !id.hasPrefix(".") && !id.contains("/") && !id.contains("\\") && !id.contains("\0")
    }

    public static func folder(_ id: String, _ root: URL) -> URL? {
        guard isFolder(id) else { return nil }
        return root.appendingPathComponent(Studio.folder, isDirectory: true).appendingPathComponent(id, isDirectory: true)
    }

    /// "Studio/Club survey/answers.json".
    public static func answersPath(_ id: String) -> String { "\(Studio.folder)/\(id)/answers.json" }

    public static func isForm(_ id: String, _ root: URL) -> Bool {
        guard let dir = folder(id, root) else { return false }
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent("form.json").path)
    }

    public static func read(_ id: String, _ root: URL) -> StudioFormFiles? {
        guard let dir = folder(id, root), isForm(id, root) else { return nil }
        // a form.json that can't be read is still a form: its screen says so
        let form: String = text(dir.appendingPathComponent("form.json")) ?? ""
        let file = dir.appendingPathComponent("answers.json")
        let there: Bool = FileManager.default.fileExists(atPath: file.path)
        let answers: String? = there ? (text(file) ?? "") : nil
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
        let changed: [Date] = ["form.json", "answers.json"].compactMap { f in
            (try? fm.attributesOfItem(atPath: dir.appendingPathComponent(f).path))?[.modificationDate] as? Date
        }
        let entry = StudioFormEntry(id: id, name: name(dir) ?? id, changed: changed.max() ?? .distantPast,
                                    picture: fm.fileExists(atPath: thumb.path) ? thumb : nil, count: count, came: came, link: link(dir))
        return StudioFormFiles(entry: entry, form: form, answers: answers)
    }

    private static func text(_ url: URL) -> String? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    /// What the project calls itself, when that isn't its folder's name.
    private static func name(_ dir: URL) -> String? {
        guard let t = text(dir.appendingPathComponent("studio.json")), let v = try? JSONValue.parse(t),
              let n = v["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return nil }
        return n
    }

    /// The answers in the file that are whole enough to count, as the laptop's code counts them.
    static func list(_ text: String) -> [JSONValue]? {
        guard let v = try? JSONValue.parse(text), let l = v["list"]?.array else { return nil }
        return l.filter { $0["id"]?.string != nil && $0["at"]?.number != nil && $0["a"]?.object != nil }
    }

    /// Only what may be shown leaves the file: the address people open, whether it takes answers, and when he last looked.
    static func link(_ dir: URL) -> StudioFormEntry.Link {
        let file = dir.appendingPathComponent("share.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return .none }
        guard let t = text(file), let v = try? JSONValue.parse(t), let form = v["form"]?.string, let secret = v["secret"]?.string,
              matches(form, "^[0-9a-f]{16}$"), matches(secret, "^[A-Za-z0-9_-]{43}$") else { return .broken }
        return .at(url: "\(StudioRooms.site)/form#\(form).\(secret)", on: v["on"]?.bool == true, seen: v["seen"]?.number ?? 0)
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }

    /// answers.json with one more answer at its end; everything already in it stays as it is, and an answer that is there already is not
    /// put in twice. `text` is the file as it is now (nil: there is none). A file that can't be read is left alone.
    public static func adding(_ answer: String, to text: String?) throws -> String {
        guard let new = try? JSONValue.parse(answer), let id = new["id"]?.string, !id.isEmpty, new["at"]?.number != nil, new["a"]?.object != nil else { throw Broken() }
        let one: JSONValue = new.setting("from", .string("here"))
        guard let text else { return JSONValue.object([("v", .number(1)), ("list", .array([one]))]).text + "\n" }
        guard let v = try? JSONValue.parse(text), var l = v["list"]?.array else { throw Broken() }
        if l.contains(where: { $0["id"]?.string == id }) { return text }
        l.append(one)
        return v.setting("list", .array(l)).text + "\n"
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
