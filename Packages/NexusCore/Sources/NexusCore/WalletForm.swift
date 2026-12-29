import Foundation

/// A card's number is secret, and "Ends 0000" has to show without it: its last four digits are kept beside it in the open field `last4`.
public enum WalletCard {
    static func digits(_ t: String) -> String { t.filter { $0.isASCII && $0.isNumber } }

    /// The last four of a card's number; nil for one too short to say four of it.
    public static func lastFour(_ number: String) -> String? {
        let d = digits(number)
        return d.count >= 12 ? String(d.suffix(4)) : nil
    }
    static func added(_ kind: String, _ f: [String: String]) -> [String: String] {
        guard kind == "card", let four = lastFour(f["number"] ?? "") else { return f }
        return f.merging(["last4": four]) { $1 }
    }
    static func edited(_ row: WalletRow, _ c: [String: String?]) -> [String: String?] {
        guard row.kind == "card", let number = c["number"] else { return c }
        var out = c
        out["last4"] = .some(lastFour(number ?? ""))
        return out
    }

    /// In fours, an American Express as it is printed (4, 6, 5)
    public static func grouped(_ number: String) -> String {
        let d = String(digits(number).prefix(19))
        let sizes = network(d) == "American Express" ? [4, 6, 9] : [4, 4, 4, 4, 3]
        var rest = Substring(d), out: [Substring] = []
        for s in sizes where !rest.isEmpty {
            out.append(rest.prefix(s))
            rest = rest.dropFirst(s)
        }
        return out.joined(separator: " ")
    }

    /// Whose card it is, from its first digits; nil while they don't say.
    public static func network(_ number: String) -> String? {
        let d = digits(number)
        func first(_ n: Int) -> Int { d.count >= n ? Int(d.prefix(n)) ?? 0 : 0 }
        let two = first(2), three = first(3), four = first(4)
        if d.hasPrefix("4") { return "Visa" }
        if (51...55).contains(two) || (2221...2720).contains(four) { return "Mastercard" }
        if two == 34 || two == 37 { return "American Express" }
        if four == 6011 || (644...649).contains(three) { return "Discover" }
        // (RuPay's and Discover's 65 lie side by side)
        if three == 508 || three == 652 || three == 653 || two == 81 || two == 82 { return "RuPay" }
        if two == 60 { return four == 0 ? nil : "RuPay" }
        if two == 65 { return three == 0 ? nil : "Discover" }
        if (3528...3589).contains(four) { return "JCB" }
        if two == 36 || two == 38 || (300...305).contains(three) { return "Diners Club" }
        if two == 62 { return "UnionPay" }
        if [5018, 5020, 5038, 6304, 6759, 6761, 6762, 6763].contains(four) { return "Maestro" }
        return nil
    }

    /// A whole number whose check digit doesn't fit: a digit is wrong, or two changed places.
    public static func looksWrong(_ number: String) -> Bool {
        let d = digits(number).compactMap(\.wholeNumberValue)
        guard d.count == (network(number) == "American Express" ? 15 : 16) else { return false }
        let sum = d.reversed().enumerated().reduce(0) { s, x in
            let twice = x.element * (x.offset % 2 + 1)
            return s + (twice > 9 ? twice - 9 : twice)
        }
        return sum % 10 != 0
    }

    /// "0331" as it is typed -> "03/31"
    public static func expiryTyped(_ t: String) -> String {
        var d = digits(t)
        if let f = d.first, f > "1" { d = "0" + d }
        // (pasted with the year whole: "03/2031")
        if d.count == 6, d.dropFirst(2).hasPrefix("20") { d = String(d.prefix(2) + d.suffix(2)) }
        d = String(d.prefix(4))
        return d.count > 2 ? d.prefix(2) + "/" + d.dropFirst(2) : d
    }
    /// "03/31" -> "2031-03"; nil where it is no month
    public static func expiryStored(_ t: String) -> String? {
        let d = digits(t)
        guard d.count == 4, let m = Int(d.prefix(2)), (1...12).contains(m) else { return nil }
        return "20\(d.suffix(2))-\(d.prefix(2))"
    }
    /// "2031-03" -> "03/31"
    static func expiryShown(_ t: String) -> String {
        guard let e = WalletWords.month(t) else { return t }
        return String(format: "%02d/%02d", e.month, e.year % 100)
    }
}

/// Dates and times as a pass has them: the clock on the wall there, so no zone moves them. A picker has to run in UTC.
public enum WalletTimes {
    public static let utc = TimeZone(secondsFromGMT: 0) ?? .current
    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = utc
        return c
    }
    /// "2026-12-29", "2026-12-29T21:40"
    public static func day(_ t: String) -> String? {
        let d = String(t.prefix(10))
        return Days.isIso(d) ? d : nil
    }
    /// "21:40" of a moment, or of a bare time
    public static func clock(_ t: String) -> String? {
        let c = day(t) == nil ? t : String(t.dropFirst(11))
        guard WalletWords.Moment.clock(c) != nil else { return nil }
        let p = c.split(separator: ":")
        return String(format: "%02d:%02d", Int(p[0]) ?? 0, Int(p[1].prefix(2)) ?? 0)
    }
    public static func date(_ t: String) -> Date? {
        let d = day(t) ?? "2000-01-01", c = (clock(t) ?? "00:00").split(separator: ":").compactMap { Int($0) }
        let p = d.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, day(t) != nil || clock(t) != nil else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: c[0], minute: c[1]))
    }
    public static func day(of d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    public static func clock(of d: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func joined(_ day: String, _ clock: String?) -> String { day + (clock.map { "T" + $0 } ?? "") }

    /// When boarding starts, written as `start` is: that day, or the evening before for one that leaves just after midnight.
    static func boards(_ time: String, start: String) -> String? {
        guard let t = clock(time), let d = day(start) else { return nil }
        guard let s = clock(start), t > s else { return joined(d, t) }
        return joined(Days.add(d, -1), t)
    }
    /// Minutes from a fixed point, less the zone's
    static func minutes(_ t: String, zone: Int) -> Int? { date(t).map { Int($0.timeIntervalSince1970 / 60) - zone } }

    // MARK: zones

    public struct Zone: Identifiable, Equatable, Sendable {
        /// minutes from UTC, as the field has them
        public var id: String
        public var label: String
    }
    private static let cities: [(String, String)] = [
        ("Honolulu", "Pacific/Honolulu"), ("Anchorage", "America/Anchorage"), ("Los Angeles", "America/Los_Angeles"), ("Denver", "America/Denver"),
        ("Chicago", "America/Chicago"), ("New York", "America/New_York"), ("Toronto", "America/Toronto"), ("Santiago", "America/Santiago"),
        ("São Paulo", "America/Sao_Paulo"), ("London", "Europe/London"), ("Lisbon", "Europe/Lisbon"), ("Paris", "Europe/Paris"), ("Madrid", "Europe/Madrid"),
        ("Berlin", "Europe/Berlin"), ("Cairo", "Africa/Cairo"), ("Johannesburg", "Africa/Johannesburg"), ("Istanbul", "Europe/Istanbul"),
        ("Nairobi", "Africa/Nairobi"), ("Riyadh", "Asia/Riyadh"), ("Tehran", "Asia/Tehran"), ("Dubai", "Asia/Dubai"), ("Kabul", "Asia/Kabul"),
        ("Karachi", "Asia/Karachi"), ("Delhi", "Asia/Kolkata"), ("Colombo", "Asia/Colombo"), ("Kathmandu", "Asia/Kathmandu"), ("Dhaka", "Asia/Dhaka"),
        ("Yangon", "Asia/Yangon"), ("Bangkok", "Asia/Bangkok"), ("Jakarta", "Asia/Jakarta"), ("Singapore", "Asia/Singapore"), ("Hong Kong", "Asia/Hong_Kong"),
        ("Perth", "Australia/Perth"), ("Tokyo", "Asia/Tokyo"), ("Seoul", "Asia/Seoul"), ("Adelaide", "Australia/Adelaide"), ("Sydney", "Australia/Sydney"),
        ("Auckland", "Pacific/Auckland"),
    ]
    /// Each offset there is on that day, with the cities that have it: "Tokyo, Seoul (UTC+9)". `keep`: one that has to be among them.
    public static func zones(on t: String, keep: String = "") -> [Zone] {
        let at = date(day(t) ?? Days.today()) ?? Date()
        var by: [Int: [String]] = [:]
        for (name, id) in cities {
            guard let z = TimeZone(identifier: id) else { continue }
            by[z.secondsFromGMT(for: at) / 60, default: []].append(name)
        }
        if let k = Int(keep), by[k] == nil { by[k] = [] }
        return by.keys.sorted().map { m in
            let off = "UTC" + (m < 0 ? "-" : "+") + "\(abs(m) / 60)" + (m % 60 == 0 ? "" : String(format: ":%02d", abs(m) % 60))
            let names = (by[m] ?? []).prefix(3).joined(separator: ", ")
            return Zone(id: String(m), label: names.isEmpty ? off : "\(names) (\(off))")
        }
    }
}

/// What he types into Add and Edit: the boxes of one item, as they show (a number in groups, a month as MM/YY). Its rules are here, and
/// their words never repeat what was typed. Printed by accident it says nothing.
public struct WalletForm: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A secret the item has already: never filled in by itself.
    public enum Secret: Equatable, Sendable { case kept, changed, emptied }

    public let kind: String
    public let isNew: Bool
    public private(set) var values: [String: String]
    public private(set) var secrets: [String: Secret] = [:]
    /// Boxes a page filled in that could be read two ways ("03/04"), until he writes in them himself
    public internal(set) var unsure: Set<String> = []
    private var was: [String: String]
    /// the network its number gave, until he writes another
    private var guessed = ""

    public var description: String { "WalletForm" }
    public var debugDescription: String { "WalletForm" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }

    public init(_ kind: String) {
        self.kind = kind
        isNew = true
        values = Self.choices(kind, "type").first.map { ["type": $0.id] } ?? [:]
        // (a card is not always one or the other, so nothing is said of it)
        if kind == "card" { values = [:] }
        was = values
    }
    /// An item to change. `row`: with its long texts.
    public init(_ row: WalletRow) {
        kind = row.kind
        isNew = false
        var v: [String: String] = [:]
        for (n, t) in row.fields where !row.secrets.contains(n) { v[n] = t }
        v["title"] = row.title
        if let e = v["expiry"], !e.isEmpty { v["expiry"] = WalletCard.expiryShown(e) }
        if let b = v["boards"] { v["boards"] = WalletTimes.clock(b) ?? "" }
        values = v
        was = v
        for s in row.secrets { secrets[s] = .kept }
        // a name Nexus gave goes on following what it was made of
        if row.title == autoTitle { values["title"] = ""; was["title"] = "" }
    }

    public var type: String { values["type"] ?? "" }
    public subscript(_ field: String) -> String {
        get { values[field] ?? "" }
        set {
            values[field] = typed(field, newValue)
            unsure.remove(field)
            guard kind == "card" else { return }
            if field == "number", self["network"].isEmpty || self["network"] == guessed {
                guessed = WalletCard.network(newValue) ?? ""
                values["network"] = guessed
            }
        }
    }

    // MARK: which boxes

    /// The few that matter at first, and the rest.
    public var first: [WalletField] {
        let all = WalletKinds.asks(kind, type: type)
        return Self.first(kind, type).compactMap { n in all.first { $0.id == n } }
    }
    public var more: [WalletField] {
        let shown = Set(Self.first(kind, type))
        return WalletKinds.asks(kind, type: type).filter { !shown.contains($0.id) }
    }
    /// How many under More have something in them already
    public var moreFilled: Int { more.filter { !self[$0.id].trimmed.isEmpty || secrets[$0.id] != nil }.count }

    static func first(_ kind: String, _ type: String) -> [String] {
        switch kind {
        case "card": return ["number", "expiry", "cvv", "pin", "title"]
        case "id": return type == "Aadhaar" ? ["type", "number", "name"] : type == "Other" ? ["type", "title", "number", "name", "expires"] : ["type", "number", "name", "expires"]
        case "login": return ["site", "user", "password"]
        case "key": return ["service", "key", "title"]
        case "note": return ["title", "text", "hidden"]
        case "document": return ["title", "number", "expires"]
        case "pass":
            switch type {
            case "flight": return ["type", "from", "to", "carrier", "line", "start", "boards", "seat"]
            case "train", "bus": return ["type", "from", "to", "line", "start", "seat"]
            case "hotel": return ["type", "title", "start", "end", "checkin", "booking"]
            case "event": return ["type", "title", "place", "start", "seat"]
            default: return ["type", "title", "place", "start"]
            }
        default: return ["title"]
        }
    }

    public struct Choice: Identifiable, Equatable, Sendable {
        public var id: String
        public var label: String
        public init(id: String, label: String) { self.id = id; self.label = label }
    }
    public static func choices(_ kind: String, _ field: String) -> [Choice] {
        switch (kind, field) {
        case ("pass", "type"): return WalletKinds.passTypes.map { Choice(id: $0.id, label: $0.label) }
        case ("id", "type"): return ["Passport", "Aadhaar", "Driving licence", "Other"].map { Choice(id: $0, label: $0) }
        case ("card", "type"): return [Choice(id: "debit", label: "Debit"), Choice(id: "credit", label: "Credit")]
        default: return []
        }
    }
    /// The photos it asks for by name: an ID and a card have two sides.
    public static func sides(_ kind: String) -> [Choice] {
        ["card", "id"].contains(kind) ? [Choice(id: "photo", label: "Front"), Choice(id: "photo2", label: "Back")] : []
    }

    // MARK: typing

    /// A box's text as it should stand
    public func typed(_ field: String, _ t: String) -> String {
        switch (kind, field) {
        case ("card", "number"): return WalletCard.grouped(t)
        case ("card", "expiry"): return WalletCard.expiryTyped(t)
        case ("card", "cvv"): return String(WalletCard.digits(t).prefix(4))
        case ("card", "pin"): return String(WalletCard.digits(t).prefix(12))
        case ("id", "number") where type == "Aadhaar": return WalletCard.grouped(String(WalletCard.digits(t).prefix(12)))
        case ("id", "number"), ("pass", "booking"), ("pass", "seat"), ("pass", "gate"): return t.uppercased()
        default: return t
        }
    }
    /// The text as it should stand, and where the cursor belongs in it.
    public func typed(_ field: String, _ t: String, cursor: Int) -> (text: String, cursor: Int) {
        let out = typed(field, t)
        if out == t { return (out, cursor) }
        if cursor >= t.count { return (out, out.count) }
        func counts(_ c: Character) -> Bool { c != " " && c != "/" }
        var left = t.prefix(cursor).filter(counts).count, at = 0
        for c in out where left > 0 {
            at += 1
            if counts(c) { left -= 1 }
        }
        return (out, at)
    }

    /// The name it gets when he writes none: never from a secret.
    public var autoTitle: String {
        func v(_ n: String) -> String { self[n].trimmed }
        let label = WalletKinds.kind(kind)?.label ?? "Item"
        let name: String
        switch kind {
        case "pass":
            let number = [v("carrier"), v("line")].filter { !$0.isEmpty }.joined(separator: " ")
            let kindOf = WalletKinds.passTypes.first { $0.id == type }?.label ?? label
            name = !v("from").isEmpty && !v("to").isEmpty ? "\(v("from")) to \(v("to"))" : !v("place").isEmpty ? v("place") : number.isEmpty ? kindOf : "\(kindOf) \(number)"
        case "card": name = !v("bank").isEmpty ? v("bank") : v("network").isEmpty ? "" : v("network") + " card"
        case "id": name = type == "Other" ? "" : type
        case "login": name = Self.host(v("site"))
        case "key": name = v("service")
        case "document": name = v("type")
        default: name = ""
        }
        return name.isEmpty ? label : name
    }
    /// "https://www.shop.example/sign-in" -> "shop.example"
    static func host(_ site: String) -> String {
        var t = Substring(site)
        if let r = t.range(of: "://") { t = t[r.upperBound...] }
        t = t.prefix { $0 != "/" && $0 != "?" }
        return String(t.hasPrefix("www.") ? t.dropFirst(4) : t)
    }

    // MARK: secrets he has already

    public mutating func change(_ field: String) { secrets[field] = .changed; values[field] = "" }
    public mutating func keep(_ field: String) {
        secrets[field] = .kept
        values[field] = nil
        if kind == "card", field == "number" { values["network"] = was["network"] }
    }
    public mutating func empty(_ field: String) { secrets[field] = .emptied; values[field] = nil }

    // MARK: saving

    public var isBlank: Bool { values.allSatisfy { $0.key == "type" || $0.value.trimmed.isEmpty } }
    /// Something here would be lost
    public var isTouched: Bool {
        if secrets.values.contains(where: { $0 != .kept }) { return true }
        if isNew && isBlank { return false }
        return values.filter { !$0.value.trimmed.isEmpty } != was.filter { !$0.value.trimmed.isEmpty }
    }

    /// Why it can't be saved as it is, in words that hold nothing of it.
    public var problem: String? {
        if kind == "card", !self["expiry"].isEmpty, WalletCard.expiryStored(self["expiry"]) == nil { return "When the card runs out is a month and a year, like 03/31." }
        guard kind == "pass" else { return nil }
        let asked = Set(WalletKinds.asks(kind, type: type).map(\.id))
        if asked.contains("boards"), !self["boards"].isEmpty, WalletTimes.day(self["start"]) == nil { return "When it boards needs the day it starts." }
        if asked.contains("end"), endsFirst { return "It ends before it starts." }
        return nil
    }
    private var endsFirst: Bool {
        guard let s = WalletTimes.day(self["start"]), let e = WalletTimes.day(self["end"]) else { return false }
        let timed = WalletTimes.clock(self["start"]) != nil && WalletTimes.clock(self["end"]) != nil
        let journey = ["flight", "train", "bus"].contains(type)
        if timed {
            let from = Int(self["zone"]), to = Int(self["zone_end"])
            if !journey || (from != nil && to != nil) {
                let z = from ?? 0
                guard let a = WalletTimes.minutes(self["start"], zone: z), let b = WalletTimes.minutes(self["end"], zone: journey ? to ?? z : z) else { return false }
                return b < a
            }
        }
        // (a flight over the date line lands the day before it left)
        return e < (journey ? Days.add(s, -1) : s)
    }
    /// Something to look at, that doesn't stop him
    public var hint: String? {
        kind == "card" && WalletCard.looksWrong(self["number"]) ? "One digit of the number looks wrong. Check it against the card." : nil
    }

    /// kept with a pass and never typed
    private static let carried: Set<String> = ["barcode", "barcode_format", "sequence"]
    private func stored(_ field: String) -> String {
        let t = self[field].trimmed
        switch field {
        case "expiry" where kind == "card": return WalletCard.expiryStored(t) ?? ""
        case "boards": return WalletTimes.boards(t, start: self["start"]) ?? ""
        case "title": return t.isEmpty ? autoTitle : t
        default: return t
        }
    }
    private var mine: [String] {
        let asked = WalletKinds.asks(kind, type: type).map(\.id)
        // (a flight's city is never asked for, but he searches by it and its trip is named after it)
        let extra = type == "flight" ? Self.carried.union(["place"]) : Self.carried
        return asked + extra.filter { values[$0] != nil && !asked.contains($0) }.sorted()
    }
    /// With the clocks at a flight's airports where he picked none: by the ones here it would be over at the wrong hour.
    private var clocked: WalletForm {
        var f = self
        // the city goes with the airport: another airport, another city
        if kind == "pass", type == "flight", let old = was["to"], !old.isEmpty, old != self["to"], let to = WalletAirports.airport(self["to"]) { f.values["place"] = to.city }
        WalletAirports.fill(&f)
        return f
    }
    /// A new item's fields
    public var fields: [String: String] {
        var out: [String: String] = [:]
        let f = clocked
        for n in f.mine { let t = f.stored(n); if !t.isEmpty { out[n] = t } }
        return out
    }
    /// What an edit changes. An emptied field is nil; a secret he only looked at with Change stays as it was.
    public var changes: [String: String?] {
        var before = self
        before.values = was
        before.secrets = [:]
        var out: [String: String?] = [:]
        let now = ["from", "to", "start", "end"].contains { self[$0].trimmed != before[$0].trimmed } ? clocked : self
        for n in now.mine {
            if let s = secrets[n] {
                let t = stored(n)
                if s == .emptied { out[n] = .some(nil) } else if s == .changed, !t.isEmpty { out[n] = t }
                continue
            }
            let t = now.stored(n)
            if t != before.stored(n) { out[n] = .some(t.isEmpty ? nil : t) }
        }
        return out
    }

    // MARK: from a barcode

    /// An airline's code: a form for each flight in it, under one trip. The first goes on from what he typed.
    public func flights(_ code: String, format: String, today: String = Days.today()) -> [WalletForm] {
        let legs = WalletBarcode.flights(code, format: format, today: today)
        guard !legs.isEmpty else { return [] }
        // another pass than the one that filled this in: none of that one's words may stay
        let over = !self["barcode"].isEmpty && self["barcode"] != code
        var trip = self["trip"]
        if legs.count > 1, trip.isEmpty || over { trip = Self.trip(legs) }
        return legs.enumerated().map { i, leg in
            var f = i == 0 && !over ? self : WalletForm("pass")
            for (n, t) in leg where n != "title" && (f[n].isEmpty || Self.carried.contains(n)) { f.values[n] = t }
            f.values["type"] = "flight"
            if !trip.isEmpty { f.values["trip"] = trip }
            return f
        }
    }
    /// Any other code: kept to be shown from here
    public mutating func keep(code: String, format: String) {
        values["barcode"] = code
        values["barcode_format"] = format
    }
    /// "DEL to NRT"; there and back: "DEL to BOM"
    static func trip(_ legs: [[String: String]]) -> String {
        let from = legs[0]["from"] ?? "", last = legs[legs.count - 1]["to"] ?? ""
        return from + " to " + (last == from ? legs[(legs.count - 1) / 2]["to"] ?? "" : last)
    }
}

extension WalletBarcode {
    /// The bytes a code is drawn from: Latin-1, as aztec, qr and pdf417 are read without a word about it, else UTF-8. code128 has ASCII only.
    public static func bytes(_ text: String, format: String) -> Data? {
        if format == "code128" { return text.data(using: .ascii) }
        return text.data(using: .isoLatin1) ?? Data(text.utf8)
    }
    /// What the reader made of a code (`read`), and its raw bytes where it gives them. The text kept has one character
    /// for each byte (0 to 255), on every device. Outside ASCII the reader guesses: bytes that say in UTF-8 what it read are those of the
    /// code, and so are bytes that are no UTF-8 and one for each character.
    public static func text(read: String, raw: Data?) -> String {
        if read.allSatisfy(\.isASCII) { return read }
        guard let raw, let t = String(data: raw, encoding: .isoLatin1) else { return read }
        if let u = String(data: raw, encoding: .utf8) { return u == read ? t : read }
        return t.count == read.count ? t : read
    }
}
