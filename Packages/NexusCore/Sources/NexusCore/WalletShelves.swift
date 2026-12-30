import Foundation
import NexusRust

/// The Wallet's filters, over one list.
public enum WalletFilter: String, CaseIterable, Identifiable, Sendable {
    case everything, travel, cards, passwords, keys
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .everything: return "Everything"
        case .travel: return "Travel"
        case .cards: return "Cards and IDs"
        case .passwords: return "Passwords"
        case .keys: return "Keys and notes"
        }
    }
    public func has(_ row: WalletRow) -> Bool {
        switch self {
        case .everything: return true
        case .travel: return row.kind == "pass"
        case .cards: return ["card", "id", "document"].contains(row.kind)
        case .passwords: return row.kind == "login"
        // (a kind this app doesn't know yet has to be somewhere)
        case .keys: return !["pass", "card", "id", "document", "login"].contains(row.kind)
        }
    }
}

/// A trip that is over: its passes and bookings, the newest first.
public struct WalletTrip: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var rows: [WalletRow]
    /// when the last of it was
    public var last: Date
}

/// The Wallet's list, put where it belongs. A row is in one place only; what is over is in none of the lists above `pastTrips`.
public struct WalletShelves: Equatable, Sendable {
    /// passes for now: on top
    public var now: [WalletRow] = []
    /// taken in from what was added while locked, until he has looked at it (one for now stays on top instead)
    public var justAdded: [WalletRow] = []
    public var next: [WalletRow] = []
    /// passes that are over and that he brought back by hand
    public var kept: [WalletRow] = []
    /// passes without a date: they ask for one
    public var undated: [WalletRow] = []
    /// everything that isn't a pass
    public var rest: [WalletRow] = []
    public var pastTrips: [WalletTrip] = []
    /// cards, IDs and the rest that he put away
    public var old: [WalletRow] = []
    public var removed: [WalletRow] = []

    public init(_ rows: [WalletRow] = [], _ filter: WalletFilter = .everything) {
        var past: [WalletRow] = []
        for r in rows where filter.has(r) {
            switch r.shelf {
            case .removed: removed.append(r)
            case .now: now.append(r)
            case _ where r.new: justAdded.append(r)
            case .next: next.append(r)
            case .kept: kept.append(r)
            case .undated: undated.append(r)
            case .current: rest.append(r)
            case .past: past.append(r)
            case .old: old.append(r)
            }
        }
        removed.sort { $0.changed > $1.changed }
        justAdded.sort { ($0.added ?? $0.changed) > ($1.added ?? $1.changed) }
        pastTrips = Self.trips(past)
    }
    /// nothing on show, whatever is past, old or removed
    public var isBare: Bool { now.isEmpty && justAdded.isEmpty && next.isEmpty && kept.isEmpty && undated.isEmpty && rest.isEmpty }

    static func when(_ r: WalletRow) -> Date { r.starts ?? r.added ?? r.changed }
    /// By `trip`, else each title for itself.
    static func trips(_ rows: [WalletRow]) -> [WalletTrip] {
        var by: [String: [WalletRow]] = [:]
        for r in rows {
            let key = r["trip"].isEmpty ? "title " + r.title.lowercased() : "trip " + r["trip"].lowercased()
            by[key, default: []].append(r)
        }
        let all = by.map { key, list -> WalletTrip in
            let s = list.sorted { (when($0), $0.id) > (when($1), $1.id) }
            return WalletTrip(id: key, name: s[0]["trip"].isEmpty ? s[0].title : s[0]["trip"], rows: s, last: when(s[0]))
        }
        return all.sorted { ($0.last, $0.id) > ($1.last, $1.id) }
    }
}

/// The short words of a row, from its open fields only: they can't hold a secret, since a row has none.
public enum WalletWords {
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// In a card's corner: "Tonight", "Tomorrow", "2 Jan", "Until 2 Jan", "Ends 0000", "Runs out Mar 2031".
    public static func corner(_ r: WalletRow, now: Date = Date(), zone: TimeZone = .current) -> String {
        if r.kind == "pass" {
            guard let s = Moment(r["start"]) ?? Moment(r["end"]) else { return "No date" }
            let today = self.today(now, r, zone)
            if s.day < today, let e = Moment(r["end"]), e.day >= today {
                return e.day == today ? "Until today" : "Until " + lower(day(e, today))
            }
            return day(s, today)
        }
        if r.kind == "card" {
            if !r["last4"].isEmpty { return "Ends \(r["last4"])" }
        }
        return runsOut(r, now: now, zone: zone) ?? ""
    }

    /// Under a title in a list: "Tokyo, tonight at 9:40 PM", "Tokyo, tomorrow, check in from 3 PM", "Visa, runs out Mar 2031".
    public static func line(_ r: WalletRow, now: Date = Date(), zone: TimeZone = .current) -> String {
        var parts: [String] = []
        switch r.kind {
        case "pass":
            parts.append(r["place"])
            if let s = Moment(r["start"]) {
                let today = self.today(now, r, zone)
                let from = checkIn(r)
                // (once he is there, until when matters and not when it began)
                if s.day < today || r["type"] == "hotel" { parts.append(lower(corner(r, now: now, zone: zone))) }
                else { parts.append(lower(day(s, today)) + (s.time.map { " at " + $0 } ?? "")) }
                if let from, s.day >= today { parts.append(from) }
            } else { parts.append(lower(corner(r, now: now, zone: zone))) }
        case "card":
            parts.append(contentsOf: [r["network"], runsOut(r, now: now, zone: zone).map(lower) ?? ""])
        case "login":
            parts.append(r["user"].isEmpty ? r["site"] : r["user"])
        case "key":
            parts.append(contentsOf: [r["service"], runsOut(r, now: now, zone: zone).map(lower) ?? ""])
        default:
            parts.append(contentsOf: [r["country"].isEmpty ? r["issuer"] : r["country"], runsOut(r, now: now, zone: zone).map(lower) ?? ""])
        }
        let t = parts.filter { !$0.isEmpty }.joined(separator: ", ")
        // (an address or a site stays as he writes it)
        if r.kind == "login" || r.kind == "key" && !r["service"].isEmpty { return t }
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// "check in from 3 PM", of a stay
    public static func checkIn(_ r: WalletRow) -> String? {
        guard r["type"] == "hotel" else { return nil }
        let c = r["checkin"]
        guard let t = Moment(c)?.time ?? Moment.clock(c) else { return nil }
        return "check in from \(t)"
    }

    /// "Runs out Mar 2031", or "Ran out Mar 2025"
    public static func runsOut(_ r: WalletRow, now: Date = Date(), zone: TimeZone = .current) -> String? {
        let t = r["expires"].isEmpty ? r["expiry"] : r["expires"]
        guard let e = month(t) else { return nil }
        let today = iso(now, zone)
        let day = Moment(t)?.day
        let over = day.map { $0 < today } ?? (String(format: "%04d-%02d", e.year, e.month) < String(today.prefix(7)))
        return "\(over ? "Ran" : "Runs") out \(months[e.month - 1]) \(e.year)"
    }

    /// "Flight NX 412", "Train 12", or its kind
    public static func number(_ r: WalletRow) -> String {
        let n = [r["carrier"], r["line"]].filter { !$0.isEmpty }.joined(separator: " ")
        let what = WalletKinds.passTypes.first { $0.id == r["type"] }?.label ?? "Pass"
        return n.isEmpty ? what : "\(what) \(n)"
    }
    /// "9:40 PM" of a field with a time in it ("start", "end"), as it is there
    public static func time(_ r: WalletRow, _ field: String) -> String? { Moment(r[field])?.time ?? Moment.clock(r[field]) }

    // MARK: days

    /// A date as the core has it: "2026-12-29", with "T21:40" or not.
    struct Moment {
        var day: String
        var hour: Int?
        var time: String?
        init?(_ t: String) {
            day = String(t.prefix(10))
            guard Days.isIso(day) else { return nil }
            let rest = String(t.dropFirst(11))
            time = Moment.clock(rest)
            hour = time == nil ? nil : Int(rest.prefix(2))
        }
        /// "15:00" -> "3 PM"
        static func clock(_ t: String) -> String? {
            let p = t.split(separator: ":")
            guard p.count >= 2, let h = Int(p[0]), let m = Int(p[1].prefix(2)), (0...23).contains(h), (0...59).contains(m) else { return nil }
            let twelve = h % 12 == 0 ? 12 : h % 12
            return "\(twelve)" + (m == 0 ? "" : String(format: ":%02d", m)) + (h < 12 ? " AM" : " PM")
        }
    }

    /// the day it is where the pass is
    private static func today(_ now: Date, _ r: WalletRow, _ zone: TimeZone) -> String {
        iso(now, Int(r["zone"]).flatMap { TimeZone(secondsFromGMT: $0 * 60) } ?? zone)
    }
    static func iso(_ d: Date, _ zone: TimeZone) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let p = c.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }
    private static func day(_ m: Moment, _ today: String) -> String {
        if m.day == today { return (m.hour ?? 0) >= 17 ? "Tonight" : "Today" }
        if m.day == Days.add(today, 1) { return "Tomorrow" }
        if m.day == Days.add(today, -1) { return "Yesterday" }
        let p = m.day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return m.day }
        // the year only where the day alone could be mistaken for another
        let near = m.day > Days.add(today, -180) && m.day < Days.add(today, 300)
        return "\(p[2]) \(months[p[1] - 1])" + (near ? "" : " \(p[0])")
    }
    /// "Tonight" -> "tonight", but "2 Jan" stays
    private static func lower(_ t: String) -> String { t.prefix(1).lowercased() + t.dropFirst() }

    /// "2031-03", "2031-03-14", "03/31", "3/2031"
    static func month(_ t: String) -> (year: Int, month: Int)? {
        let p = t.split(whereSeparator: { "-/. ".contains($0) }).map(String.init)
        guard p.count >= 2 else { return nil }
        let n = p.compactMap { Int($0) }
        guard n.count == p.count else { return nil }
        let (y, m) = p[0].count == 4 ? (n[0], n[1]) : p.count == 2 ? (n[1], n[0]) : (n[2], n[1])
        guard (1...12).contains(m) else { return nil }
        return (y < 100 ? 2000 + y : y, m)
    }
}

/// One box of Add and Edit.
public struct WalletField: Identifiable, Equatable, Sendable {
    public enum Input: Equatable, Sendable { case line, long, number, day, moment, month, time, choice, zone }
    public var id: String
    public var label: String
    public var secret: Bool
    public var input: Input
}

/// What can be added, and which fields each asks for. Which fields there are, and which are secret, is the core's table
/// (`wallet_kinds`); only the order and the labels are here. A field the core has and this doesn't know comes last, by its name.
public struct WalletKind: Identifiable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var part: String
    public var fields: [WalletField]
}

public enum WalletKinds {
    public struct PassType: Identifiable, Equatable, Sendable { public var id: String; public var label: String }
    public static let passTypes = [PassType(id: "flight", label: "Flight"), PassType(id: "train", label: "Train"), PassType(id: "bus", label: "Bus"),
                                   PassType(id: "hotel", label: "Stay"), PassType(id: "event", label: "Event"), PassType(id: "other", label: "Other")]

    public static let all: [WalletKind] = read(walletKinds())
    public static func kind(_ id: String) -> WalletKind? { all.first { $0.id == id } }

    /// The boxes of Add. `type`: a pass's own, since a stay has no gate.
    public static func asks(_ kind: String, type: String = "") -> [WalletField] {
        let f = self.kind(kind)?.fields ?? []
        guard kind == "pass", let want = passFields[type] else { return f }
        return want.compactMap { n in f.first { $0.id == n } }
    }
    public static func label(_ kind: String, _ field: String) -> String {
        self.kind(kind)?.fields.first { $0.id == field }?.label ?? plain(field)
    }

    private static let names: [(String, String)] = [("card", "Card"), ("id", "ID"), ("pass", "Travel pass"), ("login", "Password"), ("key", "Key"), ("note", "Note"), ("document", "Document")]
    private static let order: [String: [String]] = [
        "card": ["title", "number", "expiry", "cvv", "pin", "name", "bank", "network", "type", "lost", "note"],
        "id": ["title", "type", "number", "name", "born", "country", "issuer", "issued", "expires", "note"],
        "login": ["title", "site", "user", "password", "otp", "note"],
        "key": ["title", "service", "user", "key", "secret", "expires", "note"],
        "note": ["title", "text", "hidden"],
        "document": ["title", "type", "number", "name", "issuer", "issued", "expires", "note"],
        "pass": ["type", "title", "carrier", "line", "from", "to", "place", "address", "start", "boards", "end", "checkin", "seat", "cabin", "gate", "terminal", "boarding_group", "name", "booking", "ticket", "trip", "zone", "zone_end", "note"],
    ]
    private static let journey = ["type", "title", "carrier", "line", "from", "to", "start", "boards", "end", "seat", "cabin", "gate", "terminal", "boarding_group", "name", "booking", "ticket", "trip", "zone", "zone_end", "note"]
    private static let passFields: [String: [String]] = [
        "flight": journey, "train": journey, "bus": journey,
        "hotel": ["type", "title", "place", "address", "start", "end", "checkin", "name", "booking", "trip", "zone", "note"],
        "event": ["type", "title", "place", "address", "start", "end", "seat", "gate", "name", "booking", "ticket", "trip", "zone", "note"],
        "other": ["type", "title", "place", "start", "end", "name", "booking", "ticket", "trip", "zone", "note"],
    ]
    /// kept with a pass and never typed
    private static let unasked: Set<String> = ["sequence", "barcode", "barcode_format", "group", "trip", "last4"]

    private static let labels: [String: String] = [
        "title": "Name", "name": "Name on it", "note": "Note", "trip": "Trip", "group": "Group", "type": "What it is",
        "bank": "Bank", "network": "Visa, Mastercard, RuPay…", "last4": "Last four digits", "lost": "Number to ring if it's lost",
        "boards": "Boarding from", "boarding_group": "Boarding group", "expiry": "Runs out", "number": "Number", "cvv": "Security code (CVV)", "pin": "PIN",
        "country": "Country", "issuer": "Given by", "issued": "Given on", "expires": "Runs out", "born": "Date of birth",
        "site": "Website", "user": "Email or user name", "password": "Password", "otp": "Sign-in code key",
        "service": "What it opens", "key": "Key", "secret": "Its secret", "text": "Words", "hidden": "Hidden words",
        "carrier": "Airline or line", "line": "Number", "from": "From", "to": "To", "place": "Place", "address": "Address",
        "start": "Starts", "end": "Ends", "checkin": "Check in from", "seat": "Seat", "cabin": "Class", "gate": "Gate", "terminal": "Terminal",
        "booking": "Booking code", "ticket": "Ticket number", "zone": "Time zone", "zone_end": "Time zone at the end",
        "sequence": "Check-in number", "barcode": "Barcode", "barcode_format": "Kind of barcode",
    ]
    private static func input(_ kind: String, _ f: String) -> WalletField.Input {
        switch f {
        case "type": return kind == "document" ? .line : .choice
        case "note", "text", "hidden", "secret": return .long
        case "number": return kind == "card" ? .number : .line
        case "cvv", "pin": return .number
        case "expiry": return .month
        case "issued", "expires", "born": return .day
        case "start", "end": return .moment
        case "checkin", "boards": return .time
        case "zone", "zone_end": return .zone
        // (a key file has lines, and a one-line box would run them together)
        case "key": return .long
        default: return .line
        }
    }
    private static func plain(_ f: String) -> String {
        if let l = labels[f] { return l }
        let t = f.replacingOccurrences(of: "_", with: " ")
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    static func read(_ json: String) -> [WalletKind] {
        let v = try? JSONValue.parse(json)
        let found: [WalletKind] = (v?.array ?? []).compactMap { k in
            guard let id = k["kind"]?.string else { return nil }
            let secret = (k["secret"]?.array ?? []).compactMap(\.string)
            let has = (k["open"]?.array ?? []).compactMap(\.string) + secret
            let first = order[id] ?? []
            let known = first.filter { has.contains($0) }
            let rest = has.filter { !known.contains($0) && !unasked.contains($0) }
            let fields = (known + rest).map { WalletField(id: $0, label: plain($0), secret: secret.contains($0), input: input(id, $0)) }
            return WalletKind(id: id, label: names.first { $0.0 == id }?.1 ?? plain(id), part: k["part"]?.string ?? "", fields: fields)
        }
        let at = { (k: WalletKind) in names.firstIndex { $0.0 == k.id } ?? names.count }
        return found.sorted { at($0) < at($1) }
    }
}
