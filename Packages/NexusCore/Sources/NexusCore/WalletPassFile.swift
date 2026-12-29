import Foundation

/// A .pkpass (Apple Wallet's file: a zip with pass.json in it), or a .pkpasses with several. It comes from anywhere, so nothing in it is
/// believed: read in memory only, never written to a file, and nothing it links to is opened.
public enum WalletPassFile {
    /// Larger than any part of a pass has reason to be, unpacked
    static let most = 8 << 20
    private static let mostPasses = 40

    public static func isPass(_ d: Data) -> Bool {
        guard d.count < 200 << 20, d.starts(with: [0x50, 0x4B]), let list = try? ZipFile.central([UInt8](d)) else { return false }
        return list.contains { $0.name == "pass.json" || isInner($0.name) }
    }
    private static func isInner(_ name: String) -> Bool { name.lowercased().hasSuffix(".pkpass") && !name.hasPrefix("__MACOSX") }

    /// The passes in it, filled in; empty when it can't be read.
    public static func forms(_ d: Data, today: String = Days.today()) -> [WalletForm] {
        guard isPass(d) else { return [] }
        let bytes = [UInt8](d)
        guard let list = try? ZipFile.central(bytes) else { return [] }
        if list.contains(where: { $0.name == "pass.json" }) { return one(bytes, list, today) }
        var out: [WalletForm] = []
        for r in list.filter({ isInner($0.name) }).prefix(mostPasses) {
            guard let inner = body(r, bytes).map({ [UInt8]($0) }), let parts = try? ZipFile.central(inner) else { continue }
            for f in one(inner, parts, today) {
                if let i = out.firstIndex(where: { WalletReading.isOne($0, f) }) { out[i] = WalletReading.joined(out[i], f) } else { out.append(f) }
            }
        }
        return out
    }
    private static func body(_ r: ZipFile.Raw, _ d: [UInt8]) -> Data? {
        guard r.usize <= most, r.csize <= most else { return nil }
        return try? ZipFile.body(of: r, in: d)
    }
    private static func one(_ d: [UInt8], _ list: [ZipFile.Raw], _ today: String) -> [WalletForm] {
        guard let r = list.first(where: { $0.name == "pass.json" }), let json = body(r, d),
              let o = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return [] }
        return Pass(o, words: words(d, list), today: today).forms
    }

    // MARK: its languages

    /// The words of its English, or else of its first language
    private static func words(_ d: [UInt8], _ list: [ZipFile.Raw]) -> [String: String] {
        let files = list.filter { $0.name.lowercased().hasSuffix(".lproj/pass.strings") }.sorted { $0.name < $1.name }
        func isEnglish(_ r: ZipFile.Raw) -> Bool { let n = r.name.lowercased(); return n.hasPrefix("en.") || n.hasPrefix("en-") || n.hasPrefix("en_") || n.hasPrefix("english.") }
        guard let r = files.first(where: { $0.name.lowercased().hasPrefix("en.") }) ?? files.first(where: isEnglish) ?? files.first, let b = body(r, d) else { return [:] }
        return strings(b)
    }
    /// `"key" = "value";` lines, in UTF-16 or UTF-8
    static func strings(_ d: Data) -> [String: String] {
        let b = [UInt8](d.prefix(4))
        let text: String?
        if b.starts(with: [0xFF, 0xFE]) || b.starts(with: [0xFE, 0xFF]) { text = String(data: d, encoding: .utf16) }
        else if b.count == 4, b[0] == 0, b[2] == 0 { text = String(data: d, encoding: .utf16BigEndian) }
        else if b.count == 4, b[1] == 0, b[3] == 0 { text = String(data: d, encoding: .utf16LittleEndian) }
        else { text = String(data: d, encoding: .utf8) }
        guard let text else { return [:] }
        let c = Array(text.unicodeScalars)
        var out: [String: String] = [:], i = 0, key: String?, isValue = false
        while i < c.count {
            if c[i] == "/", i + 1 < c.count, c[i + 1] == "*" {
                i += 2
                while i + 1 < c.count, !(c[i] == "*" && c[i + 1] == "/") { i += 1 }
                i += 2
            } else if c[i] == "/", i + 1 < c.count, c[i + 1] == "/" {
                while i < c.count, c[i] != "\n", c[i] != "\r" { i += 1 }
            } else if c[i] == "\"" {
                var t = String.UnicodeScalarView()
                i += 1
                while i < c.count, c[i] != "\"" {
                    if c[i] == "\\", i + 1 < c.count {
                        i += 1
                        switch c[i] {
                        case "n": t.append("\n")
                        case "t": t.append("\t")
                        case "r": break
                        case "U", "u":
                            let hex = String(String.UnicodeScalarView(c[(i + 1)..<min(c.count, i + 5)]))
                            if hex.count == 4, let n = UInt32(hex, radix: 16), let u = Unicode.Scalar(n) { t.append(u); i += 4 }
                        default: t.append(c[i])
                        }
                    } else { t.append(c[i]) }
                    i += 1
                }
                i += 1
                if isValue, let k = key { out[k] = String(t); key = nil; isValue = false } else { key = String(t) }
            } else {
                if c[i] == "=" { isValue = key != nil }
                if c[i] == ";" { key = nil; isValue = false }
                i += 1
            }
        }
        return out
    }

    // MARK: a moment

    /// "2026-12-29T21:40+05:30": the clock there and its minutes from UTC (nil: it doesn't say)
    struct Moment: Equatable {
        var day: String
        var clock: String?
        var offset: Int?
        private static let shape = WalletPattern("^(\\d{4}-\\d\\d-\\d\\d)(?:[T ](\\d\\d:\\d\\d)(?::\\d\\d(?:[.,]\\d+)?)?\\s?(?:(Z)|([+-])(\\d\\d):?(\\d\\d)?)?)?$")

        init?(_ t: String) {
            guard let g = Self.shape.first(t.trimmed), Days.parts(g[1]) != nil else { return nil }
            day = g[1]
            clock = g[2].isEmpty ? nil : WalletTimes.clock(g[2])
            if !g[3].isEmpty { offset = 0 }
            else if let h = Int(g[5]), h <= 15 { offset = (h * 60 + (Int(g[6]) ?? 0)) * (g[4] == "-" ? -1 : 1) }
        }
        var text: String { WalletTimes.joined(day, clock) }

        /// The same moment on the clocks of `zone`: some airlines write all their times in UTC.
        func at(_ zone: String?) -> Moment {
            guard let zone, let z = TimeZone(identifier: zone), let offset, clock != nil, let d = WalletTimes.date(text) else { return self }
            let real = d.addingTimeInterval(TimeInterval(-offset * 60)), there = z.secondsFromGMT(for: real)
            let local = real.addingTimeInterval(TimeInterval(there))
            var out = self
            out.day = WalletTimes.day(of: local)
            out.clock = WalletTimes.clock(of: local)
            out.offset = there / 60
            return out
        }
    }

    // MARK: pass.json

    private struct Entry { var key: String; var label: String; var value: String }

    private struct Pass {
        let o: [String: Any]
        let words: [String: String]
        let today: String
        var style = "generic"
        var body: [String: Any] = [:]
        var primary: [Entry] = []
        var entries: [Entry] = []
        var tags: [String: Any] = [:]

        init(_ o: [String: Any], words: [String: String], today: String) {
            self.o = o; self.words = words; self.today = today
            for s in ["boardingPass", "eventTicket", "generic", "coupon", "storeCard"] { if let b = o[s] as? [String: Any] { style = s; body = b; break } }
            tags = o["semantics"] as? [String: Any] ?? [:]
            for part in ["headerFields", "primaryFields", "secondaryFields", "auxiliaryFields", "additionalInfoFields", "backFields"] {
                for f in (body[part] as? [[String: Any]] ?? []).prefix(60) {
                    if let more = f["semantics"] as? [String: Any] { tags.merge(more) { a, _ in a } }
                    guard let v = said(f["value"]), v.count <= 400 else { continue }
                    let e = Entry(key: f["key"] as? String ?? "", label: said(f["label"]) ?? "", value: v)
                    if part == "primaryFields" { primary.append(e) }
                    entries.append(e)
                }
            }
        }

        /// A text or a number, in his language where the pass has it
        func said(_ v: Any?) -> String? {
            if let t = v as? String { let s = (words[t] ?? t).trimmed; return s.isEmpty ? nil : s }
            if let n = v as? NSNumber { return n.stringValue }
            return nil
        }
        func tag(_ names: String...) -> String { names.lazy.compactMap { said(tags[$0]) }.first ?? "" }
        func moment(_ names: String...) -> Moment? { names.lazy.compactMap { said(tags[$0]).flatMap(Moment.init) }.first }

        var isVehicle: Bool { style == "boardingPass" }
        var type: String {
            switch style {
            case "boardingPass":
                switch body["transitType"] as? String {
                case "PKTransitTypeAir": return "flight"
                case "PKTransitTypeTrain": return "train"
                case "PKTransitTypeBus": return "bus"
                default: return "other"
                }
            case "eventTicket": return "event"
            default: return "other"
            }
        }

        // MARK: its code

        private static let formats = ["PKBarcodeFormatQR": "qr", "PKBarcodeFormatPDF417": "pdf417", "PKBarcodeFormatAztec": "aztec", "PKBarcodeFormatCode128": "code128"]
        var code: (text: String, format: String)? {
            let all = (o["barcodes"] as? [[String: Any]] ?? []) + [o["barcode"] as? [String: Any]].compactMap { $0 }
            for b in all { if let t = b["message"] as? String, !t.isEmpty, let f = (b["format"] as? String).flatMap({ Self.formats[$0] }) { return (t, f) } }
            return nil
        }

        // MARK: into forms

        var forms: [WalletForm] {
            // a file that is only called a pass
            guard !body.isEmpty || !tags.isEmpty || code != nil else { return [] }
            let legs = code.map { WalletForm("pass").flights($0.text, format: $0.format, today: today) } ?? []
            if !legs.isEmpty { return flights(legs) }
            var finds = self.finds(zone: nil)
            var f = WalletForm("pass")
            switch type {
            case "flight", "train", "bus": f = journey(type)
            case "event": f = event(finds)
            default:
                // hotels have no kind of their own in Apple's file
                if style != "storeCard", style != "coupon", finds.has(.inDay) { f = stay(finds) } else { f = other(&finds) }
            }
            if let c = code { f.keep(code: c.text, format: c.format) }
            return [f]
        }

        /// The airline's code has a flight or several; the rest of the pass speaks of one of them.
        private func flights(_ legs: [WalletForm]) -> [WalletForm] {
            var legs = legs
            var f = journey("flight")
            func fits(_ l: WalletForm) -> Bool {
                let n = WalletPlain.number(f["carrier"], f["line"]), m = WalletPlain.number(l["carrier"], l["line"])
                if !n.isEmpty, n == m { return true }
                return f["from"].count == 3 && f["from"] == l["from"] && (f["to"] == l["to"] || f["to"].isEmpty)
            }
            // (none fits: a flight sold under another airline's number)
            let i = legs.firstIndex(where: fits) ?? 0, l = legs[i]
            f = journey("flight", day: WalletTimes.day(l["start"]))
            var one = f
            for (n, t) in l.values where !t.isEmpty {
                // the words of the pass name whoever he is as he writes it; the code is right about the flight, but for what Apple's own tags say
                let tagged = ["carrier": tag("airlineCode", "flightCode"), "line": tag("flightNumber", "flightCode"), "from": tag("departureAirportCode"), "to": tag("destinationAirportCode"), "booking": tag("confirmationNumber"),
                              "seat": tags["seats"] == nil ? "" : f["seat"], "name": f["name"], "cabin": f["cabin"], "sequence": tag("boardingSequenceNumber")][n] ?? ""
                if ["barcode", "barcode_format"].contains(n) { continue }
                if one[n].isEmpty || n != "start" && tagged.isEmpty { one[n] = t }
            }
            // the code's day where the pass has none of its own
            if WalletTimes.day(one["start"]) == nil { one["start"] = l["start"] }
            if let c = code { one.keep(code: c.text, format: c.format) }
            if f["zone"].isEmpty { WalletAirports.fill(&one) }
            legs[i] = one
            for k in legs.indices where k != i { WalletAirports.fill(&legs[k]) }
            return legs
        }

        /// The fields by their labels, else by their keys
        private func finds(zone: String?, end: String? = nil) -> WalletFinds {
            var out = WalletFinds(today: today)
            for (i, e) in entries.enumerated() {
                let words = Self.apart(e.key)
                guard let f = WalletLabels.field(e.label) ?? WalletLabels.field(words) ?? WalletLabels.field(Self.end(of: words)) else { continue }
                var v = e.value
                if let m = Moment(v), m.offset != nil { v = m.at(f == .arr ? end : zone).text.replacingOccurrences(of: "T", with: " ") }
                out.take(f, [v], at: i)
            }
            return out
        }
        /// "boardingTime", "boarding_time" -> "boarding time"
        private static func apart(_ key: String) -> String {
            var out = ""
            for c in key.prefix(60) {
                if c.isUppercase, let l = out.last, l.isLowercase { out.append(" ") }
                out.append(c.isLetter ? c : " ")
            }
            return out.split(separator: " ").joined(separator: " ")
        }
        /// "primary gate" -> "gate"
        private static func end(of words: String) -> String { words.split(separator: " ").last.map(String.init) ?? "" }

        private var relevant: Moment? {
            if let m = said(o["relevantDate"]).flatMap(Moment.init) { return m }
            for d in o["relevantDates"] as? [[String: Any]] ?? [] { if let m = (said(d["date"]) ?? said(d["startDate"])).flatMap(Moment.init) { return m } }
            return nil
        }
        private func person(_ n: String) -> String {
            guard let p = tags[n] as? [String: Any] else { return tag(n) }
            return ["givenName", "middleName", "familyName"].compactMap { said(p[$0]) }.joined(separator: " ")
        }
        private func seat(_ type: String) -> String {
            guard let s = (tags["seats"] as? [[String: Any]])?.first else { return "" }
            let row = said(s["seatRow"]) ?? "", number = said(s["seatNumber"]) ?? "", section = said(s["seatSection"]) ?? "", whole = said(s["seatIdentifier"]) ?? ""
            if type == "event" { let t = WalletSheetReader.eventSeat(block: section, row: row, seat: number); return t.isEmpty ? whole : t }
            if type == "flight" { return WalletShapes.planeSeat(number) ?? WalletShapes.planeSeat(row + number) ?? WalletShapes.planeSeat(whole) ?? "" }
            let car = tag("carNumber").isEmpty ? section : tag("carNumber"), at = number.contains(where: \.isLetter) || row.isEmpty ? number : row + number
            return at.isEmpty ? whole : car.isEmpty ? at : (car.allSatisfy(\.isNumber) ? "Car " : "") + car + ", " + at
        }

        /// `day`: what its code says, which counts for more than the words
        private func journey(_ type: String, day: String? = nil) -> WalletForm {
            var f = WalletForm("pass")
            f["type"] = type
            func set(_ n: String, _ t: String) { if f[n].isEmpty, !t.isEmpty { f[n] = t } }
            // where from and to: Apple's tags, then the two large fields, whose labels are the cities
            set("from", tag("departureAirportCode")); set("to", tag("destinationAirportCode"))
            if type != "flight" { set("from", tag("departureStationName", "departureLocationDescription", "departureCityName")); set("to", tag("destinationStationName", "destinationLocationDescription", "destinationCityName")) }
            let ends = primary.filter { Moment($0.value) == nil }
            if ends.count == 2 {
                let codes = ends.map { WalletShapes.airport($0.value, known: false) ?? WalletShapes.airport($0.label, known: false) }
                if type == "flight" { if let a = codes[0], let b = codes[1] { set("from", a); set("to", b) } }
                else if let a = WalletShapes.place(ends[0].value), let b = WalletShapes.place(ends[1].value) {
                    // a station's code stands large, its name over it
                    func name(_ e: Entry, _ v: String) -> String { v.count <= 4 && v == v.uppercased() && WalletLabels.field(e.label) == nil ? WalletShapes.place(e.label) ?? v : v }
                    set("from", name(ends[0], a)); set("to", name(ends[1], b))
                }
            }
            func zone(_ n: String, _ code: String) -> String? { let t = tag(n); return t.isEmpty ? type == "flight" ? WalletAirports.airport(code)?.zone : nil : t }
            var finds = self.finds(zone: zone("departureLocationTimeZone", f["from"]), end: zone("destinationLocationTimeZone", f["to"]))
            func found(_ k: WalletFinds.Key) -> String { finds.of(k).first?.value ?? "" }
            set("from", found(.from)); set("to", found(.to))
            let from = zone("departureLocationTimeZone", f["from"]), to = zone("destinationLocationTimeZone", f["to"])
            finds = self.finds(zone: from, end: to)

            let numbers = [WalletFinds.Key.number, .trainNumber, .busNumber].flatMap(finds.of).first?.value.components(separatedBy: "|") ?? []
            if type == "flight" {
                let whole = WalletShapes.flight(tag("flightCode"), labelled: true)
                set("carrier", tag("airlineCode")); set("line", tag("flightNumber"))
                if f["line"].isEmpty, let whole { f["carrier"] = whole.carrier; f["line"] = whole.line }
            } else {
                set("carrier", tag("transitProvider", "vehicleName")); set("line", tag("vehicleNumber"))
            }
            if f["line"].isEmpty, numbers.count == 2 { f["line"] = numbers[1]; if type == "flight" || f["carrier"].isEmpty { f["carrier"] = numbers[0] } }
            set("carrier", found(.carrier))

            // when: what Apple's tags say, then the fields; the moment it wants to be on the screen may be the boarding
            let leaves = moment("currentDepartureDate", "originalDepartureDate")?.at(from)
            let boards = moment("currentBoardingDate", "originalBoardingDate")?.at(from)
            let lands = moment("currentArrivalDate", "originalArrivalDate")?.at(to)
            let shown = relevant?.at(from)
            var times = WalletJourneyTimes()
            if let m = leaves { f["start"] = m.text; if let z = m.offset { f["zone"] = String(z) } }
            else if let d = finds.of(.day).first { times.day = d.value; if d.unsure, shown == nil { f.unsure.insert("start") } }
            if leaves == nil, let shown { times.day = shown.day; if let z = shown.offset { f["zone"] = String(z) } }
            if leaves == nil, let day { times.day = day; f.unsure.remove("start") }
            times.leaves = found(.start).isEmpty ? found(.time).isEmpty ? nil : found(.time) : found(.start)
            times.boards = boards?.clock ?? (found(.boards).isEmpty ? nil : found(.boards))
            if leaves == nil, times.leaves == nil, let c = shown?.clock, c != times.boards { times.leaves = c }
            let guessed = leaves == nil && found(.start).isEmpty && found(.time).isEmpty && times.leaves != nil
            if let lands { f["end"] = lands.text; if let z = lands.offset { f["zone_end"] = String(z) } }
            else { times.lands = found(.end).isEmpty ? nil : found(.end); times.landsOn = finds.of(.arrivalDay).first?.value; times.plus = finds.has(.plus) }
            let doubt = f.unsure.contains("start") || guessed
            times.fill(&f)
            if doubt { f.unsure.insert("start") }

            set("gate", tag("departureGate", "departurePlatform")); set("gate", found(.gate))
            set("terminal", tag("departureTerminal")); set("terminal", found(.terminal))
            set("boarding_group", tag("boardingGroup", "boardingZone")); set("boarding_group", found(.group))
            set("sequence", tag("boardingSequenceNumber")); set("sequence", found(.sequence))
            set("cabin", tag("ticketFareClass")); set("cabin", found(.cabin))
            set("seat", seat(type))
            if type == "flight" { set("seat", WalletShapes.planeSeat(found(.seat)) ?? "") }
            else if !found(.seat).isEmpty { set("seat", found(.coach).isEmpty ? found(.seat) : (found(.coach).allSatisfy(\.isNumber) ? "Car " : "") + found(.coach) + ", " + found(.seat)) }
            if type == "flight", f["place"].isEmpty { set("place", tag("destinationCityName")) }
            people(&f, finds)
            return f
        }
        private func people(_ f: inout WalletForm, _ finds: WalletFinds) {
            func set(_ n: String, _ t: String) { if f[n].isEmpty, !t.isEmpty { f[n] = t } }
            set("name", person("passengerName")); set("name", tag("attendeeName")); set("name", finds.of(.name).first?.value ?? "")
            set("booking", tag("confirmationNumber")); set("booking", finds.of(.booking).first?.value ?? "")
            set("ticket", finds.of(.ticket).first?.value ?? "")
        }
        private var title: String { said(o["logoText"]) ?? said(o["description"]) ?? said(o["organizationName"]) ?? "" }

        private func event(_ finds: WalletFinds) -> WalletForm {
            var f = WalletForm("pass")
            f["type"] = "event"
            func found(_ k: WalletFinds.Key) -> String { finds.of(k).first?.value ?? "" }
            let largest = primary.first { Moment($0.value) == nil }?.value ?? ""
            f["title"] = [tag("eventName"), found(.event), largest, title].first { !$0.isEmpty } ?? ""
            f["place"] = [tag("venueName"), found(.venue)].first { !$0.isEmpty } ?? ""
            f["address"] = found(.address)
            f["gate"] = [tag("venueEntranceGate", "venueEntrance", "venueEntranceDoor"), found(.gate)].first { !$0.isEmpty } ?? ""
            let s = seat("event")
            f["seat"] = s.isEmpty ? WalletSheetReader.eventSeat(block: found(.block), row: found(.row), seat: found(.seat)) : s
            let info = ((tags["eventStartDateInfo"] as? [String: Any])?["date"]).flatMap(said).flatMap(Moment.init)
            let clock = found(.start).isEmpty ? found(.time) : found(.start)
            if let m = moment("eventStartDate") ?? info ?? relevant { begin(&f, m) }
            else if let d = finds.of(.day).first { f["start"] = WalletTimes.joined(d.value, clock.isEmpty ? nil : clock); if d.unsure { f.unsure.insert("start") } }
            if let m = moment("eventEndDate") { f["end"] = m.text }
            people(&f, finds)
            return f
        }
        /// A pass that says only when it is in UTC has said nothing of the clock there.
        private func begin(_ f: inout WalletForm, _ m: Moment) {
            f["start"] = m.text
            if let z = m.offset, m.clock != nil { f["zone"] = String(z); if z == 0 { f.unsure.insert("start") } }
        }

        private func stay(_ finds: WalletFinds) -> WalletForm {
            var f = WalletForm("pass")
            f["type"] = "hotel"
            func found(_ k: WalletFinds.Key) -> String { finds.of(k).first?.value ?? "" }
            f["title"] = [found(.hotel), said(o["organizationName"]) ?? "", title].first { !$0.isEmpty } ?? ""
            f["address"] = found(.address)
            f["place"] = WalletAirports.city(in: f["address"]) ?? ""
            f["checkin"] = found(.inTime)
            for (k, n) in [(WalletFinds.Key.inDay, "start"), (.outDay, "end")] { if let d = finds.of(k).first { f[n] = d.value; if d.unsure { f.unsure.insert(n) } } }
            people(&f, finds)
            return f
        }
        private func other(_ finds: inout WalletFinds) -> WalletForm {
            var f = WalletForm("pass")
            f["type"] = "other"
            f["title"] = title
            // a ferry has two ends as well, but no boxes for them
            if isVehicle, primary.count == 2, let a = WalletShapes.place(primary[0].value), let b = WalletShapes.place(primary[1].value) { f["title"] = "\(a) to \(b)" }
            f["place"] = [tag("venueName"), finds.of(.venue).first?.value ?? ""].first { !$0.isEmpty } ?? ""
            if let m = moment("currentDepartureDate", "originalDepartureDate", "eventStartDate") ?? relevant { begin(&f, m) }
            else if let d = finds.of(.day).first { f["start"] = WalletTimes.joined(d.value, finds.of(.start).first?.value ?? finds.of(.time).first?.value); if d.unsure { f.unsure.insert("start") } }
            people(&f, finds)
            return f
        }
    }
}
