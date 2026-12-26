import Foundation

/// A PDF sent for signatures (Dec 24 2026; the laptop's desktop/src/pdf/request.ts and backend pdfrequest.rs): who signs, where, in
/// what order, and what is known so far, one file a request (`signing/<id>.yaml`). A row is kept as the JSON it is, so what this
/// version doesn't know of a person or a box stays as it was. The emails' words and the PDFs are the laptop's own code
/// (tools/pdfedit/engine-request.js). Nothing here writes to anyone.
public struct PdfRequest: Identifiable, Equatable {
    public enum BoxKind: String, CaseIterable, Identifiable, Sendable {
        case sign, initials, name, date
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .sign: return "Signature"
            case .initials: return "Initials"
            case .name: return "Name"
            case .date: return "Date"
            }
        }
        /// the usual size, in the page's points
        public var size: (width: Double, height: Double) {
            switch self {
            case .sign: return (180, 40)
            case .initials: return (64, 32)
            case .name: return (170, 20)
            case .date: return (96, 20)
            }
        }
    }

    /// a person's place on a page: a field of the copy that goes out (`own`: the PDF had it already)
    public struct Box: Equatable {
        public var json: JSONValue
        public init(json: JSONValue) { self.json = json }
        public init(kind: BoxKind, page: Int, rect: [Double], field: String = "", own: Bool = false) {
            json = .object([("kind", .string(kind.rawValue)), ("page", .number(Double(page))), ("rect", .array([])), ("field", .string(field))])
            if own { json = json.setting("own", .bool(true)) }
            self.rect = rect
        }
        public var kind: BoxKind { BoxKind(rawValue: json["kind"]?.string ?? "") ?? .sign }
        public var page: Int { Int(json["page"]?.number ?? 0) }
        public var field: String { json["field"]?.string ?? "" }
        public var own: Bool { json["own"]?.bool ?? false }
        /// left, foot, right, top in the page's points, to a tenth
        public var rect: [Double] {
            get {
                let r = (json["rect"]?.array ?? []).compactMap(\.number)
                return r.count == 4 ? r : [0, 0, 0, 0]
            }
            set { json = json.setting("rect", .array(newValue.map { .number(($0 * 10).rounded() / 10) })) }
        }
    }

    /// a reply with a PDF, seen in his mail and not taken in yet
    public struct Reply: Equatable {
        public var message: String
        public var file: String
        public var name: String
        public var at: Double
        public var from: String
    }

    public struct Person: Identifiable, Equatable {
        public var json: JSONValue
        public init(json: JSONValue) { self.json = json }
        public init(id: String, name: String = "", me: Bool = false) {
            json = .object([("id", .string(id)), ("name", .string(name)), ("email", .string("")), ("role", .string("sign")), ("boxes", .array([])), ("state", .string("waiting"))])
            if me { json = json.setting("me", .bool(true)) }
        }
        private func text(_ k: String) -> String { json[k]?.string ?? "" }
        private func some(_ k: String) -> String? { json[k]?.string.flatMap { $0.isEmpty ? nil : $0 } }

        public var id: String { text("id") }
        public var name: String {
            get { text("name") }
            set { json = json.setting("name", .string(newValue)) }
        }
        public var email: String {
            get { text("email") }
            set { json = json.setting("email", .string(newValue)) }
        }
        /// signs, or only gets the finished copy
        public var signs: Bool {
            get { text("role") != "copy" }
            set { json = json.setting("role", .string(newValue ? "sign" : "copy")) }
        }
        public var me: Bool { json["me"]?.bool ?? false }
        public var boxes: [Box] {
            get { (json["boxes"]?.array ?? []).map(Box.init(json:)) }
            set { json = json.setting("boxes", .array(newValue.map(\.json))) }
        }
        /// waiting; ready: their email was opened for him to send; sent: it went; signed: their copy was taken in
        public var state: String { some("state") ?? "waiting" }
        public var readyAt: String? { some("readyAt") }
        public var sentAt: String? { some("sentAt") }
        public var saidSent: Bool { text("sentHow") == "said" }
        public var thread: String? { some("thread") }
        /// the PDF they were sent
        public var sent: String? { some("sent") }
        public var signedAt: String? { some("signedAt") }
        /// their signed copy
        public var file: String? { some("file") }
        public var passed: [String] { (json["passed"]?.array ?? []).compactMap(\.string) }
        public var reply: Reply? {
            guard let r = json["reply"], let m = r["message"]?.string else { return nil }
            return Reply(message: m, file: r["file"]?.string ?? "", name: r["name"]?.string ?? "", at: r["at"]?.number ?? 0, from: r["from"]?.string ?? "")
        }
    }

    public let id: String
    public var json: JSONValue

    public init(json: JSONValue) {
        self.json = json
        id = json["id"]?.string ?? ""
    }

    private func some(_ k: String) -> String? { json[k]?.string.flatMap { $0.isEmpty ? nil : $0 } }
    public var name: String { some("name") ?? "PDF" }
    /// draft, open, done, off
    public var state: String { some("state") ?? "draft" }
    public var allAtOnce: Bool { some("order") == "all" }
    public var message: String { some("message") ?? "" }
    public var by: String? { some("by") }
    public var made: String { some("made") ?? "" }
    public var pdf: String { some("pdf") ?? "" }
    /// the PDF that is out
    public var latest: String? { some("latest") }
    public var final: String? { some("final") }
    public var record: String? { some("record") }
    /// the PDF that is out isn't on this device
    public var missing: Bool { json["missing"]?.bool ?? false }
    public var people: [Person] { (json["people"]?.array ?? []).map(Person.init(json:)) }
    public var base: String { Self.base(name) }

    // MARK: whose turn it is

    public var signers: [Person] { people.filter(\.signs) }
    /// who has to sign now: himself first, then the next one, or everyone left when it goes to all at once
    public var holders: [Person] { Self.holders(people, allAtOnce: allAtOnce) }
    public var allSigned: Bool { let s = signers; return !s.isEmpty && s.allSatisfy { $0.state == "signed" } }

    public static func holders(_ people: [Person], allAtOnce: Bool) -> [Person] {
        let left = people.filter { $0.signs && $0.state != "signed" }
        if let me = left.first(where: \.me) { return [me] }
        return allAtOnce ? left : Array(left.prefix(1))
    }
    /// who the email opens for once this person has signed
    public func after(_ p: Person) -> [Person] {
        let l = people.map { x in x.id == p.id ? Person(json: x.json.setting("state", .string("signed"))) : x }
        return Self.holders(l, allAtOnce: allAtOnce).filter { $0.state == "waiting" }
    }

    /// each person's own colour (it goes into the PDF too)
    public static let colours = ["#1f6fc4", "#b4540a", "#7a3fb0", "#0f7a49", "#b3264f", "#4d6470"]
    public static func colour(_ people: [Person], _ id: String) -> String {
        colours[max(0, people.filter(\.signs).firstIndex { $0.id == id } ?? 0) % colours.count]
    }
    /// himself at the front, the rest as they were
    public static func meFirst(_ l: [Person]) -> [Person] { l.filter(\.me) + l.filter { !$0.me } }
    public static func newPerson(_ l: [Person], name: String = "", me: Bool = false) -> Person {
        var n = l.count + 1
        while l.contains(where: { $0.id == "p\(n)" }) { n += 1 }
        return Person(id: "p\(n)", name: name, me: me)
    }

    // MARK: words

    public static func base(_ name: String) -> String { name.lowercased().hasSuffix(".pdf") ? String(name.dropLast(4)) : name }
    public static func isAddress(_ s: String) -> Bool {
        address(s).range(of: #"^[^\s@<>"(),;:]+@[^\s@<>"(),;:]+\.[^\s@<>"(),;:.]{2,}$"#, options: .regularExpression) != nil
    }
    public static func address(_ s: String) -> String { MailBox.address(s).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// what is wrong with the people as typed, or the list as it is kept
    public static func checked(_ people: [Person]) -> (people: [Person], problem: String?) {
        let trim = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let l = people.filter { !trim($0.name).isEmpty || !trim($0.email).isEmpty }
        if !l.contains(where: \.signs) { return (people, "Add at least one person who signs") }
        if let bad = l.first(where: { !$0.me && !isAddress($0.email) }) { return (people, "\(trim(bad.name).isEmpty ? "Someone" : trim(bad.name)) needs an email address") }
        if let bad = l.first(where: { trim($0.name).isEmpty }) { return (people, bad.me ? "Type your name as it should show" : "Give each person a name: it goes under their boxes") }
        var seen = Set<String>()
        for p in l where !p.me && !seen.insert(address(p.email)).inserted { return (people, "\(p.email) is there twice") }
        let out = l.map { p -> Person in
            var q = p
            q.name = p.name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            q.email = p.me ? "" : address(p.email)
            if !p.signs { q.boxes = [] }
            return q
        }
        return (out, nil)
    }

    public static func date(_ iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }
    private static func words(_ d: Date?, _ format: String) -> String {
        guard let d else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = format
        return f.string(from: d)
    }
    /// "23 Dec, 10:02"
    public static func short(_ iso: String?) -> String { words(date(iso), "d MMM, HH:mm") }
    public static func short(ms: Double) -> String { words(Date(timeIntervalSince1970: ms / 1000), "d MMM, HH:mm") }
    /// "Friday 25 December"
    public static func day(_ iso: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return words(f.date(from: String(iso.prefix(10))), "EEEE d MMMM")
    }

    /// where the request stands
    public func line(today: String) -> (words: String, late: Bool) {
        let s = signers, n = s.filter { $0.state == "signed" }.count
        var w: String
        switch state {
        case "draft": w = "Not sent yet"
        case "off": w = "Taken back"
        case "done": w = n == s.count ? "Signed by everyone" : "Finished, \(n) of \(s.count) signed"
        default: w = "\(n) of \(s.count) signed"
        }
        w += " · since \(Self.short(made))"
        var late = false
        if let by, state == "open" {
            late = by < today
            w += " · \(late ? "was wanted" : "wanted") by \(Self.day(by))"
        }
        if missing { w += " · the PDF isn’t on this device" }
        return (w, late)
    }
    /// where one person stands
    public func says(_ p: Person) -> String {
        if !p.signs { return "gets the finished copy" }
        if state == "draft" { return "\(p.boxes.count) box\(p.boxes.count == 1 ? "" : "es") placed" }
        if p.state == "signed" { return "signed \(Self.short(p.signedAt))" }
        if state == "off" { return p.sentAt == nil ? "not asked" : "had it since \(Self.short(p.sentAt))" }
        if state == "done" { return "didn’t sign" }
        if let r = p.reply { return "sent a PDF back \(Self.short(ms: r.at))" }
        if p.state == "sent" { return "has it since \(Self.short(p.sentAt))\(p.saidSent ? " (you said so)" : "")" }
        if p.state == "ready" { return "email written, not seen in your sent mail yet" }
        if p.me { return "signs first" }
        return holders.contains { $0.id == p.id } ? "not sent yet" : "after the one before"
    }

    // MARK: the file (line by line as pdfrequest.rs: a detail a line, a person a line; a change rewrites its own lines only)

    public struct Failure: LocalizedError, Equatable {
        public let words: String
        public init(words: String) { self.words = words }
        public var errorDescription: String? { words }
    }

    public static let folder = "signing"
    static let head = "# A PDF sent for signatures (Nexus writes this file; docs/data-format.md \"Signature requests\").\nformat: nexus-signing/1\n"
    static let keys = ["name", "state", "order", "message", "by", "made", "updated", "pdf", "copy", "latest", "final", "record", "gone"]
    static let files = ["pdf", "copy", "latest", "final", "record"]
    static let personFiles = ["file", "sent"]

    public static func plainId(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 24 && id.utf8.allSatisfy { ($0 >= 97 && $0 <= 122) || ($0 >= 48 && $0 <= 57) }
    }
    public static func newId() -> String {
        let l = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        return "r" + String((0..<12).map { _ in l.randomElement() ?? "0" })
    }

    private static func lines(_ text: String) -> [String] {
        var l = text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        if l.last == "" { l.removeLast() }
        return l
    }
    private static func personLine(_ l: String) -> JSONValue? {
        guard l.hasPrefix("  - "), let v = try? JSONValue.parse(l.dropFirst(4).trimmingCharacters(in: .whitespaces)), plainId(v["id"]?.string ?? "") else { return nil }
        return v
    }

    /// a request's file as one value: its details and `people`, paths as they are kept
    static func read(_ text: String) -> JSONValue {
        var o: [(String, JSONValue)] = [], people: [JSONValue] = []
        for l in lines(text) {
            if let p = personLine(l) {
                if !people.contains(where: { $0["id"] == p["id"] }) { people.append(p) }
            } else if let c = l.range(of: ": ") {
                let k = String(l[..<c.lowerBound])
                guard keys.contains(k), let v = try? JSONValue.parse(l[c.upperBound...].trimmingCharacters(in: .whitespaces)) else { continue }
                o.removeAll { $0.0 == k }
                o.append((k, v))
            }
        }
        return .object(o + [("people", .array(people))])
    }

    private static func merged(_ was: JSONValue, _ now: JSONValue) -> JSONValue {
        var out = was
        for (k, v) in now.object ?? [] { out = out.setting(k, v == .null ? nil : v) }
        return out
    }

    /// The file's text with these changes: `set` details (null takes one off), one `person`'s changed details, or all the `people`.
    /// `text` nil: a new request.
    static func saved(_ text: String?, set: [(String, JSONValue)] = [], person: JSONValue? = nil, people: [Person]? = nil, now: String) throws -> String {
        var l = lines(text ?? head + "made: \(JSONValue.string(now).text)\npeople:\n")
        if let people {
            if Set(people.map(\.id)).count != people.count || people.contains(where: { !plainId($0.id) }) { throw Failure(words: "A person on the request came through broken") }
            let had = l.compactMap(personLine)
            l.removeAll { personLine($0) != nil }
            let at: Int
            if let i = l.firstIndex(where: { $0.hasPrefix("people:") }) { at = i + 1 } else { l.append("people:"); at = l.count }
            l.insert(contentsOf: people.map { p in
                // (what this device doesn't know about a person stays theirs)
                "  - " + merged(had.first { $0["id"] == p.json["id"] } ?? .object([]), p.json).text
            }, at: at)
        }
        if let person {
            guard let i = l.firstIndex(where: { personLine($0).map { $0["id"] == person["id"] } ?? false }), let was = personLine(l[i]) else {
                throw Failure(words: "That person isn't on this request any more")
            }
            l[i] = "  - " + merged(was, person).text
        }
        for k in keys where k != "made" && k != "updated" {
            if let v = set.last(where: { $0.0 == k })?.1 { put(&l, k, v) }
        }
        put(&l, "updated", .string(now))
        let out = l.joined(separator: "\n") + "\n"
        if out.utf8.count > 512 << 10 { throw Failure(words: "That is too much for one request") }
        return out
    }
    private static func put(_ l: inout [String], _ k: String, _ v: JSONValue) {
        let at = l.firstIndex { $0.hasPrefix(k + ": ") }
        if v == .null {
            if let at { l.remove(at: at) }
        } else if let at {
            l[at] = "\(k): \(v.text)"
        } else {
            l.insert("\(k): \(v.text)", at: l.firstIndex { $0.hasPrefix("people:") } ?? l.count)
        }
    }

    // MARK: paths (kept from the data folder when they are in it, whole on this device)

    public static func kept(_ p: String, root: URL) -> String {
        let full = URL(fileURLWithPath: p)
        for (r, f) in [(root.standardizedFileURL.path, full.standardizedFileURL.path), (root.resolvingSymlinksInPath().path, full.resolvingSymlinksInPath().path)] {
            if f.hasPrefix(r + "/") { return String(f.dropFirst(r.count + 1)) }
        }
        return p
    }
    static func whole(_ p: String, root: URL) -> String {
        if p.isEmpty || p.hasPrefix("/") || p.hasPrefix("\\") || p.dropFirst().first == ":" { return p }
        // (a path from the folder never climbs out of it)
        return p.split(separator: "/").filter { $0 != ".." }.reduce(root) { $0.appendingPathComponent(String($1)) }.path
    }
    private static func paths(_ v: JSONValue, _ keys: [String], _ f: (String) -> String) -> JSONValue {
        var out = v
        for k in keys { if let p = v[k]?.string { out = out.setting(k, .string(f(p))) } }
        return out
    }

    static func row(_ id: String, _ text: String, root: URL) -> PdfRequest {
        var v = paths(read(text), files) { whole($0, root: root) }
        v = v.setting("people", .array((v["people"]?.array ?? []).map { paths($0, personFiles) { whole($0, root: root) } }))
        v = v.setting("id", .string(id))
        let out = ["latest", "copy", "pdf"].compactMap { v[$0]?.string }.first { !$0.isEmpty } ?? ""
        if !FileManager.default.fileExists(atPath: out) { v = v.setting("missing", .bool(true)) }
        return PdfRequest(json: v)
    }

    // MARK: the folder

    static func url(_ id: String, root: URL) throws -> URL {
        guard plainId(id) else { throw Failure(words: "That isn't a signature request") }
        return root.appendingPathComponent(folder).appendingPathComponent(id + ".yaml")
    }

    /// every request not deleted, newest first
    public static func all(root: URL) -> [PdfRequest] {
        let dir = root.appendingPathComponent(folder)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        let rows = names.compactMap { n -> PdfRequest? in
            guard n.hasSuffix(".yaml"), plainId(String(n.dropLast(5))), let t = try? String(contentsOf: dir.appendingPathComponent(n), encoding: .utf8) else { return nil }
            return row(String(n.dropLast(5)), t, root: root)
        }
        return rows.filter { ($0.json["gone"]?.string ?? "").isEmpty }.sorted { $0.made == $1.made ? $0.id < $1.id : $0.made > $1.made }
    }

    public static func one(_ id: String, root: URL) -> PdfRequest? {
        guard let u = try? url(id, root: root), let t = try? String(contentsOf: u, encoding: .utf8) else { return nil }
        return row(id, t, root: root)
    }

    /// `pdfRequestSave`: the row as it is now, and its file (relative) for sync. `write` puts the text in the folder.
    public static func save(root: URL, id: String? = nil, set: [(String, JSONValue)] = [], person: JSONValue? = nil, people: [Person]? = nil,
                            now: Date = Date(), write: (URL, String) throws -> Void) throws -> (row: PdfRequest, file: String) {
        let name = id ?? newId(), u = try url(name, root: root)
        let text = id == nil ? nil : try? String(contentsOf: u, encoding: .utf8)
        if id != nil, text == nil { throw Failure(words: "That request isn't here any more") }
        let keep = { (p: String) in kept(p, root: root) }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        let details = set.map { kv -> (String, JSONValue) in
            guard files.contains(kv.0), let p = kv.1.string else { return kv }
            return (kv.0, .string(keep(p)))
        }
        let out = try saved(text, set: details, person: person.map { paths($0, personFiles, keep) },
                            people: people?.map { Person(json: paths($0.json, personFiles, keep)) }, now: f.string(from: now))
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try write(u, out)
        return (row(name, out, root: root), "\(folder)/\(name).yaml")
    }

    // MARK: files beside the PDF

    /// a new PDF's name beside the original ("Lease to sign.pdf", "Lease to sign (2).pdf"): nothing is ever written over
    public static func beside(_ dir: URL, name: String, words: String) -> URL {
        let clean = { (s: String, most: Int) -> String in
            let bad = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
            let t = s.components(separatedBy: bad).joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            var out = String(t.prefix(most))
            while let c = out.last, c == "." || c == " " { out.removeLast() }
            return out
        }
        let b = clean(base(name), 80), stem = "\(b.isEmpty ? "PDF" : b) \(clean(words, 60))"
        var u = dir.appendingPathComponent(stem + ".pdf"), n = 2
        while FileManager.default.fileExists(atPath: u.path) {
            u = dir.appendingPathComponent("\(stem) (\(n)).pdf")
            n += 1
        }
        return u
    }
}
