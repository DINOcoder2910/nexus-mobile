import Foundation

/// What the book reader (Sources/Books/BookView.swift: the laptop's own reader laid out for touch, Resources/Tools/book.html) and the
/// shelf (BooksView.swift) need worked out without a screen: the page's address, what it asks of the app, what the app asks of it,
/// which files a command of nexus `books.rs` wrote, and the shelf's order and words.
public enum BookPage {
    public static let scheme = "nexus-book"
    /// where the highlights and the place in each book are kept (books.rs `DIR`)
    public static let notes = "Book highlights"
    /// where a book from outside lands (books.rs `SHELF`)
    public static let folder = "Books"
    /// asks a core whether it reads books: it refuses this without a book, and one from before says "unknown command"
    public static let sign = "bookOpen"

    public static func opens(_ path: String) -> Bool { (path as NSString).pathExtension.lowercased() == "epub" }

    /// `mark`: a highlight's id to open at, `at`: a place ("3:120", the part and the character in it).
    public static func url(_ path: String, dark: Bool, phone: Bool, mark: String? = nil, at: String? = nil) -> URL? {
        var q = [("path", path), ("theme", dark ? "dark" : "light"), ("phone", phone ? "1" : "0")]
        if let mark, !mark.isEmpty { q.append(("mark", mark)) } else if let at, !at.isEmpty { q.append(("at", at)) }
        // (all but letters, digits and -._~: URLSearchParams reads a + as a space, and an & in a name would end it)
        var plain = CharacterSet(charactersIn: "-._~")
        plain.insert(charactersIn: "a"..."z")
        plain.insert(charactersIn: "A"..."Z")
        plain.insert(charactersIn: "0"..."9")
        let query = q.map { $0.0 + "=" + ($0.1.addingPercentEncoding(withAllowedCharacters: plain) ?? "") }.joined(separator: "&")
        return URL(string: "\(scheme)://app/book.html?\(query)")
    }

    // MARK: what the page asks of the app

    public enum Side: String, Equatable, Sendable { case toc, marks, find }

    /// What is open on the page, for the bar's buttons.
    public struct State: Equatable, Sendable {
        public var side: Side?
        public var talking = false
        public var marks = 0
        public var look = false
        public init(side: Side? = nil, talking: Bool = false, marks: Int = 0, look: Bool = false) {
            self.side = side
            self.talking = talking
            self.marks = marks
            self.look = look
        }
    }

    public enum Ask: Equatable, Sendable {
        case title(String, author: String)
        case state(State)
        /// hide the app's bars, or bring them back
        case chrome
        case web(URL)
        /// a file of the data folder
        case file(String)
        case claude(text: String, about: String)
        case copy(String)
        /// a box on the page has the cursor (BookWebView's own script)
        case typing(Bool)
    }

    /// One message can say several things; what can't be read is left out.
    public static func asks(_ m: [String: Any]) -> [Ask] {
        var out: [Ask] = []
        if let t = m["title"] as? String { out.append(.title(t, author: m["author"] as? String ?? "")) }
        if let s = m["state"] as? [String: Any] {
            out.append(.state(State(side: (s["side"] as? String).flatMap(Side.init(rawValue:)), talking: s["talking"] as? Bool ?? false,
                                    marks: max(0, s["marks"] as? Int ?? 0), look: s["look"] as? Bool ?? false)))
        }
        if m["chrome"] as? String == "toggle" { out.append(.chrome) }
        if let w = m["web"] as? String, let u = URL(string: w), ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") { out.append(.web(u)) }
        if let f = m["file"] as? String, !f.isEmpty { out.append(.file(f)) }
        if let a = m["ask"] as? [String: Any] { out.append(.claude(text: a["text"] as? String ?? "", about: a["about"] as? String ?? "")) }
        if let c = m["copy"] as? String, !c.isEmpty { out.append(.copy(c)) }
        if let t = m["typing"] as? Bool { out.append(.typing(t)) }
        return out
    }

    /// What Claude is told he is looking at: the book, and the words he picked.
    public static func looking(_ text: String, about: String, title: String) -> String {
        let place = about.isEmpty ? (title.isEmpty ? "a book" : "the book “\(title)”") : about
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.isEmpty { return place }
        return "\(place), these words picked in it: “\(words.count > 6000 ? String(words.prefix(6000)) + "…" : words)”"
    }

    // MARK: what the app asks of the page

    public enum Do: String, CaseIterable, Sendable { case contents, marks, find, listen, look, ask }

    public static func run(_ d: Do) -> String { "window.__bookDo && __bookDo('\(d.rawValue)')" }
    public static func theme(dark: Bool) -> String { "window.__bookTheme && __bookTheme('\(dark ? "dark" : "light")')" }
    public static func tell(_ paths: [String]?) -> String { "window.__bookChanged && __bookChanged(\(LatexPage.changedArgument(paths)))" }
    public static func go(mark: String?, at: String?) -> String? {
        var to: [(String, JSONValue)] = []
        if let mark, !mark.isEmpty { to.append(("mark", .string(mark))) } else if let at, !at.isEmpty { to.append(("at", .string(at))) }
        return to.isEmpty ? nil : "window.__bookGo && __bookGo(\(JSONValue.object(to).text))"
    }

    // MARK: files

    /// What a command wrote, for sync.
    public static func wrote(_ cmd: String, _ args: JSONValue, _ answer: JSONValue) -> LatexPage.Wrote {
        switch cmd {
        case "bookMark", "bookPlace":
            guard let n = answer["note"]?.string, !n.isEmpty else { return .something }
            return .paths([n])
        case "bookAdd":
            let made = Added(answer).fresh
            return made.isEmpty ? .nothing : .paths(made)
        case "brainCapture":
            // a highlight made a card
            guard let p = answer["path"]?.string, !p.isEmpty else { return .something }
            return .paths([p])
        case "brainRemove":
            return .something
        default:
            return LatexPage.wrote(cmd, args, answer)
        }
    }

    /// What of `touched` the open book shows: the book itself (or a folder it is in) and the highlights. nil: anything may have changed.
    public static func changed(_ touched: [String]?, path: String) -> [String]? {
        guard let touched else { return nil }
        return touched.filter {
            let p = $0.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return p.isEmpty || p == path || path.hasPrefix(p + "/") || inNotes(p)
        }
    }

    /// Whether a change is one the shelf shows.
    public static func onShelf(_ touched: [String]?) -> Bool {
        touched?.contains { $0.isEmpty || opens($0) || $0 == folder || inNotes($0) } ?? true
    }

    private static func inNotes(_ p: String) -> Bool { p == notes || p.hasPrefix(notes + "/") }

    /// A picked file's name as every device can keep it (Windows takes no : or ? and no dot or space at the end).
    public static func safeName(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
        let clean = name.components(separatedBy: bad).joined(separator: "-")
        let stem = (clean as NSString).deletingPathExtension.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return (stem.isEmpty ? "Book" : stem) + ".epub"
    }

    // MARK: the shelf

    public struct Book: Equatable, Identifiable, Sendable {
        public let path: String
        public let title: String
        public let author: String
        public let cover: Bool
        public let problem: String?
        /// changes when the file does (its cover is kept by it)
        public let stamp: String
        /// how far he is, 0 to 1
        public let read: Double
        /// the day he last read it, "" when never
        public let opened: String
        public let marks: Int
        /// the file of his highlights
        public let note: String?
        public var id: String { path }

        public init?(_ v: JSONValue) {
            guard let p = v["path"]?.string, !p.isEmpty else { return nil }
            path = p
            let t = v["title"]?.string ?? ""
            title = t.isEmpty ? ((p as NSString).lastPathComponent as NSString).deletingPathExtension : t
            author = v["author"]?.string ?? ""
            cover = v["cover"]?.bool ?? false
            problem = v["problem"]?.string
            stamp = v["st"]?.string ?? ""
            read = min(1, max(0, v["read"]?.number ?? 0))
            opened = v["opened"]?.string ?? ""
            marks = v["marks"]?.number.map { Int($0) } ?? 0
            note = v["note"]?.string
        }

        public var done: Bool { read >= 0.995 }
        /// "42%", "Read", nil for one not begun
        public var progress: String? { read <= 0 ? nil : done ? "Read" : "\(Int((read * 100).rounded()))%" }
        /// for VoiceOver
        public var spoken: String {
            if problem != nil { return "\(title), can’t be opened" }
            return ([title, author, read <= 0 ? "" : done ? "read" : "\(progress ?? "") read"]).filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }

    /// The shelf's two parts, as the laptop's: what he is in the middle of (the one opened last first, at most six), then the rest.
    public struct Shelf: Equatable, Sendable {
        public let all: [Book]
        public init(_ answer: JSONValue) { all = (answer["books"]?.array ?? []).compactMap(Book.init) }

        public func shown(_ q: String) -> (going: [Book], rest: [Book]) {
            let words = q.lowercased().split(whereSeparator: \.isWhitespace)
            let l = words.isEmpty ? all : all.filter { b in
                let t = (b.title + " " + b.author).lowercased()
                return words.allSatisfy { t.contains($0) }
            }
            let going = Array(l.filter { !$0.opened.isEmpty && !$0.done && $0.problem == nil }.prefix(6))
            let on = Set(going.map(\.path))
            return (going, l.filter { !on.contains($0.path) })
        }

        /// "2 books · 1 on the go"
        public var words: String {
            let n = shown("").going.count
            return (all.count == 1 ? "1 book" : "\(all.count) books") + (n > 0 ? " · \(n) on the go" : "")
        }
    }

    private static let tints = ["blue", "green", "rose", "violet", "teal", "coral", "amber", "slate"]
    /// The colour of the cover drawn for a book that has none: the laptop's own pick (Shelf.tsx), so it is the same on every device.
    public static func tint(_ title: String) -> String {
        var h: UInt32 = 2_166_136_261
        for c in title.unicodeScalars { h = (h ^ UInt32(String(c).utf16.first ?? 0)) &* 16_777_619 }
        return tints[Int((h >> 11) % 8)]
    }

    /// `bookCover`'s picture ("data:image/jpeg;base64,…").
    public static func picture(_ answer: JSONValue) -> Data? {
        guard let s = answer["cover"]?.string, s.hasPrefix("data:"), let comma = s.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(s[s.index(after: comma)...]), options: .ignoreUnknownCharacters)
    }

    // MARK: adding

    /// What `bookAdd` answered.
    public struct Added: Equatable, Sendable {
        /// copied in now
        public var fresh: [String] = []
        /// every book asked for that is in the folder, the ones that were there already too
        public var paths: [String] = []
        public var wrong: [String] = []

        public init(_ v: JSONValue) {
            for m in v["made"]?.array ?? [] {
                guard let p = m["path"]?.string else { continue }
                paths.append(p)
                if m["had"]?.bool != true { fresh.append(p) }
            }
            wrong = (v["wrong"]?.array ?? []).map { "\($0["name"]?.string ?? "A file"): \($0["why"]?.string ?? "it can’t be read")" }
        }

        /// The laptop's words.
        public var words: String {
            if let w = wrong.first { return w }
            return fresh.isEmpty ? "You have that book already" : fresh.count == 1 ? "Book added" : "\(fresh.count) books added"
        }
    }
}
