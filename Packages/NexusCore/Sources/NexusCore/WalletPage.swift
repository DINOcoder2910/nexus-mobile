import Foundation

/// What a Wallet page draws of an item: the face of a pass, the lines under it, what runs out soon, and the found words of a search.
/// All of it from a row, so a secret is only ever named here.
public enum WalletPages {
    public struct Line: Identifiable, Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case secret, plain, phone, site }
        public var id: String
        public var label: String
        /// "" for a secret
        public var value: String
        public var kind: Kind
        /// worth a copy button
        public var copies: Bool
    }
    public struct Fact: Identifiable, Equatable, Sendable {
        public var id: String { label }
        public var label: String
        public var value: String
    }

    /// The last four of a card's number: a field of their own, so the number itself can stay secret.
    public static func ends(_ r: WalletRow) -> String? {
        guard r.kind == "card" else { return nil }
        return r["last4"].isEmpty ? nil : r["last4"]
    }

    /// The dots a secret stands as. A card's number keeps its last four.
    public static func dots(_ r: WalletRow, _ field: String) -> String {
        switch field {
        case "number":
            guard let four = ends(r) else { return "••••••••" }
            return "•••• •••• •••• \(four)"
        case "cvv": return "•••"
        case "pin": return "••••"
        default: return "••••••••"
        }
    }

    private static let labels: [String: String] = ["lost": "If it's lost", "cvv": "CVV", "boards": "Boards", "boarding_group": "Group", "number": "Number"]
    public static func label(_ r: WalletRow, _ field: String) -> String {
        if field == "number", r.kind == "pass" { return WalletKinds.label(r.kind, field) }
        if field == "gate", r["type"] == "train" || r["type"] == "bus" { return "Platform" }
        return labels[field] ?? WalletKinds.label(r.kind, field)
    }

    /// drawn on the face, said elsewhere on the page, or of no use to read
    private static let quiet: Set<String> = ["title", "note", "text", "barcode", "barcode_format", "zone", "zone_end", "sequence", "last4", "trip", "away", "new", "removed", "group", "kept"]
    private static let onFace: [String: Set<String>] = [
        "card": ["bank", "network", "type"],
        "pass": ["type", "carrier", "line", "from", "to", "seat", "gate", "boards", "boarding_group", "start", "name"],
    ]
    private static let first: [String: [String]] = ["card": ["number", "pin", "cvv", "expiry", "name", "lost"], "pass": ["booking", "ticket"]]
    private static let copied: Set<String> = ["booking", "ticket", "user", "name", "number", "address", "site", "service"]

    /// The lines under the face: first what is asked for most, then in the order Add asks for them. A field no kind lists comes last.
    public static func lines(_ r: WalletRow) -> [Line] {
        let asked = WalletKinds.kind(r.kind)?.fields.map(\.id) ?? []
        let mine = Set(r.fields.keys).union(r.secrets)
        var order: [String] = []
        for f in (first[r.kind] ?? []) + asked + mine.sorted() where mine.contains(f) && !order.contains(f) { order.append(f) }
        let off = quiet.union(onFace[r.kind] ?? [])
        return order.compactMap { f in
            if r.secrets.contains(f) { return Line(id: f, label: label(r, f), value: "", kind: .secret, copies: true) }
            guard !off.contains(f), !f.hasPrefix("photo"), !f.hasPrefix("file") else { return nil }
            let v = words(r, f)
            guard !v.isEmpty else { return nil }
            let kind: Line.Kind = f == "lost" ? .phone : f == "site" ? .site : .plain
            return Line(id: f, label: label(r, f), value: v, kind: kind, copies: copied.contains(f))
        }
    }

    private static let dated: Set<String> = ["issued", "expires", "born", "end", "start"]
    private static func words(_ r: WalletRow, _ f: String) -> String {
        if f == "checkin" { return WalletWords.time(r, f) ?? r[f] }
        if f == "expiry" { return slashed(r[f]) }
        guard dated.contains(f), let day = dayWords(r[f]) else { return r[f] }
        return WalletWords.time(r, f).map { "\(day), \($0)" } ?? day
    }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    /// "2 Jan 2027"
    static func dayWords(_ t: String, year: Bool = true) -> String? {
        let d = String(t.prefix(10))
        guard Days.isIso(d) else { return nil }
        let p = d.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return nil }
        return "\(p[2]) \(months[p[1] - 1])" + (year ? " \(p[0])" : "")
    }
    /// "2031-03" as a card has it: "03/31"
    public static func slashed(_ t: String) -> String {
        guard let m = WalletWords.month(t) else { return t }
        return String(format: "%02d/%02d", m.month, m.year % 100)
    }

    // MARK: a pass's face

    /// From one place to another: drawn as the two of them.
    public static func isJourney(_ r: WalletRow) -> Bool { !r["from"].isEmpty && !r["to"].isEmpty }

    /// At most four, along the foot of the face.
    public static func facts(_ r: WalletRow) -> [Fact] {
        var out: [Fact] = []
        func add(_ label: String, _ value: String?) { if let value, !value.isEmpty { out.append(Fact(label: label, value: value)) } }
        if r["type"] == "hotel" {
            add("From", dayWords(r["start"], year: false))
            add("Until", dayWords(r["end"], year: false))
            add("Check in", WalletWords.time(r, "checkin"))
            return out
        }
        add(label(r, "gate"), r["gate"])
        add("Seat", r["seat"])
        add("Group", r["boarding_group"])
        if out.count < 3 { add("Terminal", r["terminal"]) }
        add(isJourney(r) ? "Leaves" : "Starts", WalletWords.time(r, "start"))
        return out
    }
    /// "Boards 8:55 PM"
    public static func boards(_ r: WalletRow) -> String? { WalletWords.time(r, "boards").map { "Boards \($0)" } }

    /// Whether its barcode may still be shown to someone: then its page is as bright as it goes.
    public static func isForNow(_ r: WalletRow) -> Bool { r.kind == "pass" && [.now, .next, .kept, .undated].contains(r.shelf) }

    // MARK: running out

    /// "Ran out Mar 2025", "Runs out in 12 days"; nil while it is more than 60 days away.
    public static func notice(_ r: WalletRow, today: String = Days.today()) -> String? {
        guard r.kind != "pass" else { return nil }
        let t = r["expires"].isEmpty ? r["expiry"] : r["expires"]
        guard let last = lastDay(t) else { return nil }
        let n = Days.between(today, last)
        if n < 0 { return "Ran out \(dayWords(last) ?? t)" }
        if n > 60 { return nil }
        return n == 0 ? "Runs out today" : n == 1 ? "Runs out tomorrow" : "Runs out in \(n) days"
    }
    /// the last day it holds: a month's own last
    static func lastDay(_ t: String) -> String? {
        let d = String(t.prefix(10))
        if Days.isIso(d) { return d }
        guard let m = WalletWords.month(t) else { return nil }
        let next = m.month == 12 ? (m.year + 1, 1) : (m.year, m.month + 1)
        return Days.add(String(format: "%04d-%02d-01", next.0, next.1), -1)
    }
}

/// Search's answer under its heads.
public struct WalletGroup: Identifiable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var rows: [WalletRow]

    public static func of(_ rows: [WalletRow]) -> [WalletGroup] {
        let live = rows.filter { $0.shelf != .removed }
        func at(_ r: WalletRow) -> String {
            switch r.kind {
            case "pass": return "Travel"
            case "card", "id", "document": return "Cards and IDs"
            case "login": return "Passwords"
            case "note": return "Notes"
            default: return "Keys"
            }
        }
        return ["Travel", "Cards and IDs", "Passwords", "Keys", "Notes"].compactMap { g in
            let mine = live.filter { at($0) == g }
            // what is over comes after what isn't
            let old: Set<WalletShelf> = [.past, .old]
            let sorted = mine.filter { !old.contains($0.shelf) } + mine.filter { old.contains($0.shelf) }
            return sorted.isEmpty ? nil : WalletGroup(id: g.lowercased(), label: g, rows: sorted)
        }
    }
}

/// The found words in a line.
public enum WalletMarks {
    public struct Piece: Equatable, Sendable {
        public var text: String
        public var found: Bool
    }
    private static let how: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    private static func words(_ typed: String) -> [String] { typed.split(whereSeparator: \.isWhitespace).map(String.init) }

    public static func pieces(_ text: String, _ typed: String) -> [Piece] {
        let want = words(typed)
        var out: [Piece] = []
        var at = text.startIndex
        while at < text.endIndex {
            let hits = want.compactMap { text.range(of: $0, options: how, range: at..<text.endIndex) }.filter { !$0.isEmpty }
            guard let r = hits.min(by: { $0.lowerBound < $1.lowerBound }) else { break }
            if r.lowerBound > at { out.append(Piece(text: String(text[at..<r.lowerBound]), found: false)) }
            out.append(Piece(text: String(text[r]), found: true))
            at = r.upperBound
        }
        if at < text.endIndex { out.append(Piece(text: String(text[at...]), found: false)) }
        return out
    }
    public static func has(_ text: String, _ typed: String) -> Bool { pieces(text, typed).contains(where: \.found) }

    /// The words round the first one found, for a note whose name doesn't say why it is there; nil when it isn't in the text either.
    public static func around(_ text: String, _ typed: String) -> String? {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        let hit = words(typed).compactMap { flat.range(of: $0, options: how) }.min { $0.lowerBound < $1.lowerBound }
        guard let hit else { return nil }
        let before = flat[..<hit.lowerBound].split(separator: " ").suffix(4)
        let cut = flat[..<hit.lowerBound].split(separator: " ").count > 4
        let tail = flat[hit.lowerBound...].prefix(70)
        return (cut ? "… " : "") + (before.isEmpty ? "" : before.joined(separator: " ") + (flat[..<hit.lowerBound].hasSuffix(" ") ? " " : "")) + tail
    }
}
