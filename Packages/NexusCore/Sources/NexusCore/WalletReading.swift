import Foundation

/// One line or run of text on a page, in parts of the page (0…1) from its top left. Printed by accident, none of these says what it holds.
public struct WalletWord: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var text: String
    public var x, y, width, height: Double
    public init(text: String, x: Double, y: Double, width: Double, height: Double) {
        self.text = text; self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var description: String { "WalletWord" }
    public var debugDescription: String { "WalletWord" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }
}

/// A barcode found on a page. `format`: one of `WalletBarcode.formats`.
public struct WalletCodeSeen: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var text: String
    public var format: String
    public init(text: String, format: String) { self.text = text; self.format = format }
    public var description: String { "WalletCodeSeen" }
    public var debugDescription: String { "WalletCodeSeen" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }
}

/// One page or picture: what the device's own readers found on it.
public struct WalletSheet: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var words: [WalletWord]
    public var codes: [WalletCodeSeen]
    public init(words: [WalletWord], codes: [WalletCodeSeen] = []) { self.words = words; self.codes = codes }
    public var description: String { "WalletSheet" }
    public var debugDescription: String { "WalletSheet" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }
}

/// A pass read from a page, for him to check and save. `sheet`: which page it came from.
public struct WalletReading: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var form: WalletForm
    public var sheet: Int
    public init(form: WalletForm, sheet: Int) { self.form = form; self.sheet = sheet }
    public var description: String { "WalletReading" }
    public var debugDescription: String { "WalletReading" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }
}

extension WalletReading {
    /// The passes on these pages; empty when none of them is one. The barcode wins where it and the words both speak.
    public static func passes(_ sheets: [WalletSheet], today: String = Days.today()) -> [WalletReading] {
        var out: [WalletReading] = []
        for (i, s) in sheets.enumerated() {
            for f in forms(s, today: today) {
                // the same pass again: on another page, or its stub
                if let at = out.firstIndex(where: { isOne($0.form, f) }) { out[at].form = joined(out[at].form, f) }
                else if out.count < 100 { out.append(WalletReading(form: f, sheet: i)) }
            }
        }
        return out
    }

    private static func forms(_ s: WalletSheet, today: String) -> [WalletForm] {
        var codes: [WalletCodeSeen] = []
        for c in s.codes.prefix(50) where WalletBarcode.formats.contains(c.format) && !c.text.isEmpty && !codes.contains(where: { $0.text == c.text }) { codes.append(c) }
        var fromCodes: [WalletForm] = [], others: [WalletCodeSeen] = []
        for c in codes {
            var legs = WalletForm("pass").flights(c.text, format: c.format, today: today)
            if legs.isEmpty { others.append(c) }
            for i in legs.indices { WalletAirports.fill(&legs[i]) }
            fromCodes += legs
        }
        let read = WalletSheetReader(WalletSheet(words: s.words, codes: codes), coded: fromCodes, today: today)?.forms ?? []
        if fromCodes.isEmpty { return kept(others, in: read) }

        var out = fromCodes
        for w in read {
            let fits = out.indices.filter { isOne(out[$0], w) }
            if !fits.isEmpty { for i in fits.prefix(w["name"].isEmpty || w["line"].isEmpty ? fits.count : 1) { out[i] = joined(out[i], w) } }
            // the only flight here, its number or its name misread or another airline's: the code is right and the words are of it
            else if out.count == 1, read.count == 1, w.type == "flight", w["from"] == out[0]["from"], w["to"] == out[0]["to"] { out[0] = joined(out[0], w) }
            else if w.type != "flight" || !w["line"].isEmpty && !out.contains(where: { WalletPlain.number($0["carrier"], $0["line"]) == WalletPlain.number(w["carrier"], w["line"]) }) { out.append(w) }
        }
        return out
    }

    /// A code that is no airline's is kept with the pass it stands beside. A web address on a boarding pass is an advert.
    private static func kept(_ codes: [WalletCodeSeen], in forms: [WalletForm]) -> [WalletForm] {
        func isLink(_ c: WalletCodeSeen) -> Bool { let t = c.text.lowercased(); return t.hasPrefix("http") || t.hasPrefix("www.") }
        let plain = codes.filter { !isLink($0) }
        return forms.enumerated().map { i, f in
            let mine = plain.isEmpty && f.type != "flight" ? codes : plain
            guard !mine.isEmpty else { return f }
            var f = f
            let c = mine.count == forms.count ? mine[i] : mine[0]
            f.keep(code: c.text, format: c.format)
            return f
        }
    }

    // MARK: one pass or two

    private static let journeys: Set<String> = ["flight", "train", "bus"]
    private static func day(_ f: WalletForm) -> String { WalletTimes.day(f["start"]) ?? "" }

    /// Nothing in them says they are two, and something says they are one.
    static func isOne(_ a: WalletForm, _ b: WalletForm) -> Bool {
        guard a.type == b.type else { return false }
        func differ(_ x: String, _ y: String) -> Bool { !x.isEmpty && !y.isEmpty && x != y }
        let n = WalletPlain.number(a["carrier"], a["line"]), m = WalletPlain.number(b["carrier"], b["line"])
        if differ(n, m) || differ(day(a), day(b)) || differ(a["seat"], b["seat"]) && differ(a["barcode"], b["barcode"]) { return false }
        if !a["name"].isEmpty, !b["name"].isEmpty, !WalletPlain.samePerson(a["name"], b["name"]) { return false }
        for k in ["from", "to"] where a[k].count == 3 && b[k].count == 3 && a[k] != b[k] { return false }
        if !a["barcode"].isEmpty, a["barcode"] == b["barcode"] { return true }
        if journeys.contains(a.type) {
            if differ(a["seat"], b["seat"]), a["name"].isEmpty || b["name"].isEmpty { return false }
            return n == m && !n.isEmpty && (day(a) == day(b) || a["name"].isEmpty == b["name"].isEmpty && !a["name"].isEmpty || !a["booking"].isEmpty && a["booking"] == b["booking"])
        }
        if differ(a["seat"], b["seat"]) || differ(a["barcode"], b["barcode"]) { return false }
        if !a["booking"].isEmpty, a["booking"] == b["booking"] { return true }
        return !day(a).isEmpty && day(a) == day(b) && !a["title"].isEmpty && WalletPlain.letters(a["title"]) == WalletPlain.letters(b["title"])
    }
    /// One pass of two readings: the one with the airline's code first, the other fills what it leaves open.
    static func joined(_ a: WalletForm, _ b: WalletForm) -> WalletForm {
        func isCoded(_ f: WalletForm) -> Bool { !f["barcode"].isEmpty }
        var (out, more) = isCoded(b) && !isCoded(a) ? (b, a) : (a, b)
        let before = day(out), later = day(more)
        for (n, t) in more.values where n != "type" && n != "barcode_format" && !t.isEmpty && out[n].isEmpty {
            if n == "barcode" { out.keep(code: t, format: more["barcode_format"]); continue }
            // times that go with another day, or with none, would be this one's by chance
            if ["end", "boards", "zone_end"].contains(n), !before.isEmpty, later != before { continue }
            out[n] = t
            if more.unsure.contains(n) { out.unsure.insert(n) }
        }
        // the code has the day, the words its time
        if !before.isEmpty, later == before {
            if WalletTimes.clock(out["start"]) == nil, WalletTimes.clock(more["start"]) != nil { out["start"] = more["start"] }
            else if !out.unsure.isEmpty, !more.unsure.contains("start") { out.unsure.remove("start") }
            if WalletTimes.clock(out["end"]) == nil, WalletTimes.clock(more["end"]) != nil { out["end"] = more["end"]; out["zone_end"] = more["zone_end"] }
        }
        return out
    }

    // MARK: words for it

    private static let said: [(field: String, word: String)] = [
        ("from", "from"), ("to", "to"), ("line", "number"), ("title", "name"), ("place", "place"), ("start", "day"), ("clock", "time"), ("end", "end"), ("boards", "boarding time"), ("checkin", "check-in time"),
        ("seat", "seat"), ("gate", "gate"), ("terminal", "terminal"), ("name", "who it's for"), ("booking", "booking code"), ("barcode", "barcode"),
    ]
    private static func wanted(_ type: String) -> [String] {
        switch type {
        case "flight": return ["from", "to", "line", "start", "clock", "seat", "barcode"]
        case "train", "bus": return ["from", "to", "start", "clock", "seat"]
        case "hotel": return ["title", "start", "end", "booking"]
        case "event": return ["title", "place", "start", "clock"]
        default: return ["title", "start"]
        }
    }
    private static func has(_ f: WalletForm, _ n: String) -> Bool { n == "clock" ? WalletTimes.clock(f["start"]) != nil && !f["start"].isEmpty : !f[n].isEmpty }
    private static func list(_ words: [String]) -> String {
        words.count < 2 ? words.joined() : words.dropLast().joined(separator: ", ") + " and " + words[words.count - 1]
    }

    /// What was filled in and what to look at, never a value from the pass.
    public static func note(_ forms: [WalletForm]) -> String {
        guard let f = forms.first else { return "No pass found here." }
        var out: [String] = []
        if forms.count == 1 {
            let filled = said.filter { n in has(f, n.field) && !(n.field == "place" && f.type == "flight") }.map(\.word)
            if !filled.isEmpty { out.append("Filled in: " + list(filled) + ".") }
        } else {
            out.append("\(forms.count) passes found.")
        }
        let missing = said.filter { n in forms.contains { wanted($0.type).contains(n.field) && !has($0, n.field) } }.map(\.word)
        if !missing.isEmpty { out.append("Not found" + (forms.count > 1 ? " on all of them: " : ": ") + list(missing) + ".") }
        if forms.contains(where: { !$0.unsure.isEmpty }) { out.append("Check the date: it isn't certain.") }
        return out.joined(separator: " ")
    }

    // MARK: against what he has

    private static func there(_ rows: [WalletRow]) -> [WalletRow] { rows.filter { $0.kind == "pass" && $0.shelf != .removed } }

    /// The pass he has already
    public static func same(_ form: WalletForm, in rows: [WalletRow]) -> WalletRow? {
        there(rows).first { r in
            guard r["type"] == form.type else { return false }
            let n = WalletPlain.number(form["carrier"], form["line"]), m = WalletPlain.number(r["carrier"], r["line"])
            let on = day(form), theirs = WalletTimes.day(r["start"]) ?? ""
            // (a code with two flights is on both of their passes)
            if !form["barcode"].isEmpty, form["barcode"] == r["barcode"] { return n.isEmpty || m.isEmpty || n == m }
            let isOther = !form["name"].isEmpty && !r["name"].isEmpty && !WalletPlain.samePerson(form["name"], r["name"])
            if isOther { return false }
            if journeys.contains(form.type) { return !n.isEmpty && n == m && !on.isEmpty && on == theirs }
            // two tickets of one booking are two
            if !form["seat"].isEmpty, !r["seat"].isEmpty, form["seat"] != r["seat"].uppercased() { return false }
            if !form["booking"].isEmpty, form["booking"] == r["booking"].uppercased() { return on.isEmpty || theirs.isEmpty || on == theirs }
            func names(_ title: String, _ place: String) -> Set<String> { Set([title].map(WalletPlain.letters).filter { !$0.isEmpty } + (title.isEmpty ? [WalletPlain.letters(place)].filter { !$0.isEmpty } : [])) }
            let title = form["title"].isEmpty ? form.autoTitle : form["title"]
            return !on.isEmpty && on == theirs && !names(title, form["place"]).isDisjoint(with: names(r.title, r["place"]))
        }
    }

    /// The trip it belongs to, while it names none
    public static func trip(_ form: WalletForm, in rows: [WalletRow]) -> String? {
        guard form["trip"].isEmpty else { return nil }
        let mine = there(rows).filter { !$0["trip"].isEmpty }
        if !form["booking"].isEmpty, let r = mine.first(where: { $0["booking"].uppercased() == form["booking"] }) { return r["trip"] }
        let on = day(form)
        guard !on.isEmpty else { return nil }
        if !journeys.contains(form.type) {
            let at = " " + WalletPlain.letters(form["place"] + " " + form["address"]) + " "
            func goesThere(_ r: WalletRow) -> Bool {
                let ends = [r["place"], WalletAirports.airport(r["to"])?.city ?? r["to"]].map(WalletPlain.letters).filter { !$0.isEmpty }
                return ends.contains { at.contains(" " + $0 + " ") }
            }
            let arrived = mine.filter { r in
                guard journeys.contains(r["type"]), let d = WalletTimes.day(r["end"]) ?? WalletTimes.day(r["start"]) else { return false }
                return d <= on && d >= Days.add(on, -1) && goesThere(r)
            }
            if let r = arrived.max(by: { $0["start"] < $1["start"] }) { return r["trip"] }
        }
        return mine.first { r in
            guard r["type"] == "hotel", let a = WalletTimes.day(r["start"]), let b = WalletTimes.day(r["end"]) else { return false }
            return a <= on && on <= b
        }?["trip"]
    }
}
