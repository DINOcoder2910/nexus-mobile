import Foundation

// What a version is called and what it says (nexus docs/clients.md "What a version is called"; the laptop's clients/versions.rs and
// versionwords.ts). He reads "0.6" or "1.0", never the long number: that stays for ids, comparing, requests and files.

/// Each version's short name and what was built into it, from `clients/<id>/versions.json`, named here where that has none yet.
public struct ClientVersions: Equatable, Sendable {
    /// One thing that was built into a version.
    public struct Built: Equatable, Sendable {
        public var title: String
        public var at: String
    }
    private var names: [String: String] = [:]
    private var made: [String: [Built]] = [:]

    public init() {}

    /// `file`: versions.json; `versions`: every one that was sent or is ready.
    init(file: JSONValue?, versions: [String]) {
        let had = file?["versions"]?.object ?? []
        var kept: [String: String] = [:]
        for (v, x) in had {
            let name = Clients.str(x, "name")
            if !name.isEmpty { kept[v] = name }
            guard let built = x["built"]?.array else { continue }
            made[v] = built.map { Built(title: Clients.str($0, "title"), at: Clients.str($0, "at")) }.filter { !$0.title.isEmpty }
        }
        let known = Set(versions + had.map(\.0)).filter { Clients.version($0) != nil }
        let all: [String] = known.sorted { a, b in Clients.compareVersions(a, b) < 0 }
        // (one that has a name keeps it, and no other gets it)
        var taken = Set(kept.filter { Self.clock($0.key) != nil }.values)
        var n = 0
        for v in all {
            guard Self.clock(v) != nil else { names[v] = Self.short(v); continue }
            n += 1
            if let k = kept[v] { names[v] = k; continue }
            while taken.contains("0.\(n)") { n += 1 }
            names[v] = "0.\(n)"
            taken.insert("0.\(n)")
        }
    }

    /// What he reads for a version: "0.6", "1.0".
    public func name(_ v: String) -> String { names[v] ?? Self.short(v) }
    /// What was built into it, the newest first; empty where nobody knows.
    public func built(_ v: String) -> [Built] { made[v] ?? [] }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// The day and month in one that is named by the clock (0.20261228.357 is 3:57 that morning); nil for any other.
    private static func clock(_ v: String) -> (day: Int, month: Int)? {
        let p = v.split(separator: ".", omittingEmptySubsequences: false)
        func digits(_ s: Substring) -> Bool { !s.isEmpty && s.utf8.allSatisfy { (48...57).contains($0) } }
        guard p.count == 3, p[0] == "0", p[1].count == 8, digits(p[1]), digits(p[2]), let t = Int(p[2]), t / 100 < 24, t % 100 < 60,
              let year = Int(p[1].prefix(4)), let month = Int(p[1].dropFirst(4).prefix(2)), let day = Int(p[1].suffix(2)), (1...12).contains(month) else { return nil }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let long = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
        return (1...long).contains(day) ? (day, month) : nil
    }

    /// A version's name where nothing gives it one: 1.0.0 is "1.0", 1.2.1 stays, one of the clock's is its day, "27 Dec".
    public static func short(_ v: String) -> String {
        if let c = clock(v) { return "\(c.day) \(months[c.month - 1])" }
        return v.hasSuffix(".0") && v.filter({ $0 == "." }).count == 2 ? String(v.dropLast(2)) : v
    }
}

/// What a version says, read for the screens: its lines under New, Changed, Fixed and Removed, in that order.
public struct ClientNote: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable, CaseIterable { case new = "New", changed = "Changed", fixed = "Fixed", removed = "Removed" }
    public struct Item: Equatable, Sendable {
        public var title: String
        public var text: String
    }
    public struct Group: Equatable, Sendable, Identifiable {
        public var kind: Kind
        public var items: [Item]
        public var id: String { kind.rawValue }
    }
    /// What stands above the first group, or all of a note without groups.
    public var before: String
    public var groups: [Group]
    public var isEmpty: Bool { before.isEmpty && groups.isEmpty }
    /// "1 changed, 2 fixed", for a line that opens; a note without groups: "What is new".
    public var counts: String {
        groups.isEmpty ? "What is new" : groups.map { "\($0.items.count) \($0.kind.rawValue.lowercased())" }.joined(separator: ", ")
    }

    public init(_ note: String) {
        let all = note.replacingOccurrences(of: "\r\n", with: "\n")
        var above: [String] = [], items: [Kind: [Item]] = [:], into: Kind?
        for line in all.components(separatedBy: "\n") {
            if let k = Self.kind(line) { into = k; continue }
            guard let k = into else { above.append(line); continue }
            if !Self.trimmed(line).isEmpty { items[k, default: []].append(Self.item(line)) }
        }
        groups = Kind.allCases.compactMap { k in items[k].map { Group(kind: k, items: $0) } }
        before = Self.trimmed(groups.isEmpty ? all : above.joined(separator: "\n"))
    }

    private static func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func kind(_ line: String) -> Kind? {
        var t = trimmed(line).lowercased()
        if t.hasSuffix(":") { t.removeLast() }
        return Kind.allCases.first { $0.rawValue.lowercased() == t }
    }

    /// "Title: words", cut where the title still reads as one.
    private static func item(_ line: String) -> Item {
        var t = trimmed(line)
        if let f = t.first, "•*-".contains(f) { t = trimmed(String(t.dropFirst())) }
        guard let cut = t.range(of: ": "), cut.lowerBound > t.startIndex, t[..<cut.lowerBound].utf16.count <= 90 else { return Item(title: t, text: "") }
        return Item(title: String(t[..<cut.lowerBound]), text: trimmed(String(t[cut.upperBound...])))
    }
}

/// All there is to say of one version: the laptop's card (VersionName.tsx).
public struct ClientVersionAbout: Equatable, Sendable, Identifiable {
    /// How many of what was built into it show before "and N more".
    public static let firstBuilt = 6

    /// The long number, for the foot.
    public var version: String
    public var name: String
    public var title: String
    public var note: ClientNote
    public var built: [ClientVersions.Built]
    /// It went out, or waits to: then `date` is when.
    public var sent: Bool
    public var waiting: Bool
    /// It is ready on the laptop and hasn't gone.
    public var ready: Bool
    public var date: Date?
    /// The first he sent, so nothing says what was built into it.
    public var first: Bool
    public var id: String { version }
    /// The number says more than the name does.
    public var hasNumber: Bool { name != version }

    /// `day`: the date in the page's words. "Sent 28 Dec"
    public func when(_ day: (Date) -> String) -> String {
        guard sent else { return ready ? "Not sent yet" : "Not sent from here" }
        let words = waiting ? "Waiting to go since" : "Sent"
        return date.map { "\(words) \(day($0))" } ?? (waiting ? "Waiting to go" : "Sent")
    }

    /// Where a note would stand and there is none.
    public var nothing: String? {
        guard note.isEmpty else { return nil }
        return sent || ready ? "Nothing was written for this one." : "Nothing is known of what it says."
    }
}

extension Client {
    /// What he reads for one of its app's versions: "0.6", "1.0".
    public func versionName(_ v: String) -> String { about.name(v) }

    public func versionAbout(_ v: String) -> ClientVersionAbout {
        let lines = updates.filter { $0.version == v }, b = ready?.builds.first { $0.version == v }
        let title = lines.first { !$0.title.isEmpty }?.title ?? (lines.isEmpty ? b?.title : nil) ?? ""
        let note = lines.first { !$0.note.isEmpty }?.note ?? (lines.isEmpty ? b?.note : nil) ?? ""
        let built = about.built(v), u = lines.first
        let first = u != nil && built.isEmpty && !updates.contains { Clients.compareVersions($0.version, v) < 0 }
        return ClientVersionAbout(version: v, name: versionName(v), title: title, note: ClientNote(note), built: built, sent: u != nil, waiting: u?.state == .waiting, ready: b != nil,
                                  date: u.flatMap { $0.sentAt.flatMap(Clients.date) ?? $0.date }, first: first)
    }
}
