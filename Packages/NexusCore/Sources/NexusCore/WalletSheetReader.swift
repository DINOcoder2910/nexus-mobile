import Foundation

/// The lines of a page where they stand: which value belongs to which word. Each line is looked at a few times only, however many there are.
struct WalletLayout {
    struct Cell {
        var text: String
        var x, y, width, height: Double
        var row = 0, column = 0
        var parts: [WalletLabels.Part] = []
        var used = false
        var right: Double { x + width }
        var bottom: Double { y + height }
        var at: Int { row * 4096 + min(column, 4095) }
    }
    private(set) var rows: [[Cell]] = []

    /// More than this on a page is a book, not a pass.
    static let most = 2500

    init?(_ words: [WalletWord]) {
        guard words.count <= Self.most * 4 else { return nil }
        let sane = words.filter { w in
            [w.x, w.y, w.width, w.height].allSatisfy { $0.isFinite && abs($0) < 10 } && w.width >= 0 && w.height > 0 && !w.text.trimmed.isEmpty
        }
        let sorted = sane.sorted { ($0.y + $0.height / 2, $0.x) < ($1.y + $1.height / 2, $1.x) }
        var line: [WalletWord] = [], middle = 0.0, low = 0.0
        func close(_ into: inout [[Cell]]) {
            if !line.isEmpty { into.append(Self.joined(line, row: into.count)) }
            line = []
        }
        var out: [[Cell]] = []
        for w in sorted {
            let m = w.y + w.height / 2
            if line.isEmpty || m - middle > 0.5 * min(low, w.height) {
                close(&out)
                middle = m
                low = w.height
            }
            line.append(w)
            low = min(low, w.height)
        }
        close(&out)
        guard out.reduce(0, { $0 + $1.count }) <= Self.most else { return nil }
        rows = out
    }

    /// A PDF gives single words, a photo whole lines: words a space apart are made one.
    private static func joined(_ line: [WalletWord], row: Int) -> [Cell] {
        var out: [Cell] = []
        for w in line.sorted(by: { $0.x < $1.x }) {
            // full-width letters and "２" as plain ones; nothing that long is a value
            let t = String(w.text.prefix(300)).precomposedStringWithCompatibilityMapping.trimmed
            if let last = out.last, last.text.count + t.count < 300 {
                let wide = (last.width + w.width) / Double(max(1, last.text.count + t.count))
                if w.x - last.right < 0.9 * wide, max(last.height, w.height) < 1.6 * min(last.height, w.height) {
                    let c = out.count - 1, bottom = max(last.bottom, w.y + w.height)
                    out[c].text += (w.x - last.right < 0.05 * wide && !(t.first?.isLetter ?? false) ? "" : " ") + t
                    out[c].width = max(last.right, w.x + w.width) - last.x
                    out[c].y = min(last.y, w.y)
                    out[c].height = bottom - out[c].y
                    continue
                }
            }
            out.append(Cell(text: t, x: w.x, y: w.y, width: w.width, height: w.height, row: row, column: out.count))
        }
        for i in out.indices { out[i].parts = WalletLabels.parts(out[i].text) }
        return out
    }

    /// The lines under a place in the page, until the next label there. `beside`: where the label of a value that stands beside it begins;
    /// a line that has something there again is about something else.
    private func below(_ x: Double, _ right: Double, bottom: Double, height: Double, row: Int, most: Int = 3, beside: Double? = nil) -> [Cell] {
        var out: [Cell] = [], edge = bottom, room = 3.5 * height
        for r in rows[(row + 1)...].prefix(14) {
            guard let c = r.prefix(80).first(where: { $0.x < right && $0.right > x }) else { continue }
            if c.y - edge > room || !c.parts.isEmpty { break }
            if let beside, r.prefix(80).contains(where: { abs($0.x - beside) < 0.02 && $0.right <= c.x }) { break }
            out.append(c)
            if out.count == most { break }
            edge = max(edge, c.bottom)
            room = 1.6 * max(height, min(c.height, 2 * height))
        }
        return out
    }

    /// The values a label may mean, the likeliest first.
    private func near(_ c: Cell, _ p: WalletLabels.Part) -> [Cell] {
        let letters = Double(max(1, (c.text as NSString).length)), x = c.x + c.width * Double(p.at) / letters
        let end = c.parts.first { $0.at > p.at }.map { c.x + c.width * Double($0.at) / letters } ?? c.right
        let under = below(x, max(end - c.width * 0.5 / letters, x), bottom: c.bottom, height: c.height, row: c.row)
        let isLast = c.parts.last?.at == p.at
        guard isLast, c.column + 1 < rows[c.row].count else { return under }
        let r = rows[c.row][c.column + 1], gap = r.x - c.right
        guard r.parts.isEmpty, gap < 0.4 else { return under }
        // under it and near beats beside it and far
        if let u = under.first, u.y - c.bottom < 1.5 * c.height, gap > 6 * c.width / letters { return under + [r] }
        let goesOn: Set<WalletLabels.Field> = [.dep, .arr, .checkin, .checkout, .day, .address]
        if goesOn.contains(p.field) { return [r] + below(r.x, r.right, bottom: r.bottom, height: r.height, row: r.row, most: 2, beside: c.x) }
        return [r] + under
    }

    mutating func read(into finds: inout WalletFinds) {
        for r in rows.indices {
            for c in rows[r].indices where !rows[r][c].parts.isEmpty {
                let cell = rows[r][c]
                // "SEAT GATE GROUP" read as one line, "24A 11 2" as the one under it
                if cell.parts.count > 1, cell.parts.allSatisfy({ $0.value.isEmpty }), let u = below(cell.x, cell.right, bottom: cell.bottom, height: cell.height, row: r, most: 1).first {
                    if u.width > 0.5 * cell.width, Self.spread(u.text, over: cell, into: &finds) {
                        rows[u.row][u.column].used = true
                        continue
                    }
                }
                for p in cell.parts {
                    let around = near(cell, p)
                    let isOpen = p.value.isEmpty || p.value.hasPrefix("(")
                    let goesOn: Set<WalletLabels.Field> = [.dep, .arr, .checkin, .checkout, .address]
                    let values = isOpen ? around.map(\.text) : [p.value] + (goesOn.contains(p.field) ? around.map(\.text) : [])
                    let took = finds.take(p.field, values, at: cell.at)
                    if isOpen, took || p.field == .other {
                        for u in around.prefix(took ? 2 : 1) { rows[u.row][u.column].used = true }
                    }
                }
            }
        }
    }
    /// The words of one line given out to the labels of the line over it, in their order. False: they don't fit.
    private static func spread(_ text: String, over cell: Cell, into finds: inout WalletFinds) -> Bool {
        let words = text.split(separator: " ").map(String.init)
        guard words.count >= cell.parts.count, words.count <= 24 else { return false }
        var at = 0, trial = finds, fitted = 0
        for p in cell.parts {
            // a day and a name are more words than one ("29 Dec 2026"), and shorter they would look whole too
            let sizes = [.day, .name, .checkin, .checkout].contains(p.field) ? [4, 3, 2, 1] : [1, 2, 3]
            for n in sizes where at + n <= words.count {
                let v = words[at..<(at + n)].joined(separator: " ")
                if n > 1, p.field == .day, !words[(at + 1)..<(at + n)].allSatisfy({ WalletShapes.isOfDay($0) }) { continue }
                if trial.take(p.field, [v], at: cell.at) { at += n; fitted += 1; break }
            }
        }
        guard fitted == cell.parts.count, at == words.count else { return false }
        finds = trial
        return true
    }
    /// What no label has taken
    var free: [Cell] { rows.flatMap { $0 }.filter { !$0.used && $0.parts.isEmpty } }
}

/// One page's words into passes.
struct WalletSheetReader {
    private var finds: WalletFinds
    private let layout: WalletLayout
    private let whole: String
    private let codes: Int
    private let coded: [WalletForm]

    /// `coded`: the flights in the page's codes. Many passes print a time and no day, and the code has the day.
    init?(_ sheet: WalletSheet, coded: [WalletForm] = [], today: String) {
        guard var l = WalletLayout(sheet.words) else { return nil }
        var f = WalletFinds(today: today)
        l.read(into: &f)
        layout = l
        finds = f
        whole = l.rows.map { $0.map(\.text).joined(separator: "  ") }.joined(separator: "\n")
        codes = sheet.codes.count
        self.coded = coded
        lookForRoutes()
        lookForNumbers()
        lookForDays()
        lookForTimes()
    }

    // MARK: what has no label

    private static let threeLetters = WalletPattern("(?<![\\p{L}\\p{N}])[A-Z]{3}(?![\\p{L}\\p{N}])")
    private static let between = WalletPattern("^[^\\p{L}\\p{N}]*(?:TO)?[^\\p{L}\\p{N}]*$")
    private static let arrow = WalletPattern("→|->|⇒|➔|➜|⟶|✈|\\bTO\\b")
    private static let strangers = WalletPattern("(?<![\\p{L}\\p{N}])([A-Z]{3})\\s*(?:→|->|⇒|➔|➜|⟶|✈)\\s*([A-Z]{3})(?![\\p{L}\\p{N}])")

    private mutating func lookForRoutes() {
        for r in layout.rows where !r.isEmpty {
            let t = r.map(\.text).joined(separator: "  "), n = t as NSString
            let hits = Self.threeLetters.all(t).filter { $0.groups[0] == $0.groups[0].uppercased() && WalletAirports.airport($0.groups[0]) != nil }
            var last = -1
            for i in hits.indices.dropLast() {
                let a = hits[i], b = hits[i + 1], from = a.range.location + a.range.length
                let gap = n.substring(with: NSRange(location: from, length: b.range.location - from))
                let hasArrow = Self.arrow.hits(gap), inBrackets = gap.hasPrefix(")") && gap.hasSuffix("(")
                guard gap.count < 60, a.groups[0] != b.groups[0], hasArrow || inBrackets || Self.between.hits(gap) else { continue }
                // the stub of a pass beside it says the same again: only an arrow goes on from where the last one ended
                if last == i, !hasArrow { continue }
                finds.add(.route, a.groups[0] + "|" + b.groups[0], at: r[0].at)
                last = i + 1
            }
            if last < 0, let g = Self.strangers.first(t), g[1] == g[1].uppercased(), g[2] == g[2].uppercased(), g[1] != g[2],
               WalletAirports.airport(g[1]) != nil || WalletAirports.airport(g[2]) != nil { finds.add(.route, g[1] + "|" + g[2], at: r[0].at) }
        }
        if !finds.has(.route), !finds.has(.from) || !finds.has(.to) {
            let alone = layout.free.filter { $0.text.count == 3 && $0.text == $0.text.uppercased() && WalletAirports.airport($0.text) != nil }
            var seen: [WalletLayout.Cell] = []
            for c in alone where !seen.contains(where: { $0.text == c.text }) { seen.append(c); if seen.count > 2 { break } }
            if seen.count == 2 { finds.add(.route, seen[0].text + "|" + seen[1].text, at: seen[0].at) }
        }
    }
    private mutating func lookForNumbers() {
        if !finds.has(.number) {
            for c in layout.free { if let f = WalletShapes.flight(c.text, labelled: false) { finds.add(.number, f.carrier + "|" + f.line, at: c.at) } }
        }
        if !finds.has(.trainNumber), saysTrain {
            for c in layout.free { finds.add(.trainNumber, WalletFinds.namedTrain(c.text), at: c.at) }
        }
        if saysTrain, !finds.has(.seat) {
            // (an Indian ticket has it under "Current status")
            for c in layout.rows.flatMap({ $0 }) { finds.add(.seat, WalletShapes.coachSeat(c.text), at: c.at) }
        }
    }
    private mutating func lookForDays() {
        guard !finds.has(.day), !finds.has(.inDay) else { return }
        let found = layout.free.map { ($0, WalletShapes.days($0.text, today: finds.today)) }.filter { !$0.1.isEmpty }
        if let two = found.first(where: { $0.1.count == 2 && $0.1[0].iso < $0.1[1].iso }), saysHotel, found.count == 1 {
            finds.add(.inDay, two.1[0].iso, at: two.0.at, unsure: two.1[0].unsure)
            finds.add(.outDay, two.1[1].iso, at: two.0.at, unsure: two.1[1].unsure)
            return
        }
        let isOne = Set(found.flatMap { $0.1.map(\.iso) }).count == 1
        let heads = Set((finds.of(.number) + finds.of(.route)).map { $0.at / 4096 })
        // several days and no word for them: only one that stands beside the flight
        for (c, d) in found where isOne || heads.contains(c.row) || heads.contains(c.row - 1) && heads.count > 1 { finds.add(.day, d[0].iso, at: c.at, unsure: d[0].unsure) }
    }
    private mutating func lookForTimes() {
        guard !finds.has(.start), !finds.has(.end) else { return }
        var row = -1, times: [WalletShapes.Time] = []
        func close(_ f: inout WalletFinds) {
            guard times.count == 2 else { return }
            f.add(.start, times[0].clock, at: row * 4096)
            f.add(.end, times[1].clock, at: row * 4096)
            if times[1].plus > 0 { f.add(.plus, "1", at: row * 4096) }
        }
        for c in layout.free {
            if c.row != row { close(&finds); row = c.row; times = [] }
            times += WalletShapes.times(c.text)
        }
        close(&finds)
    }

    // MARK: is it a pass, and which

    private static let flightWords = WalletPattern("\\b(?:BOARDING PASS|BOARDING CARD|FLIGHT|FLIGHTS|AIRLINES?|AIRWAYS)\\b|搭乗|便名|航空")
    private static let boardingWords = WalletPattern("\\b(?:BOARDING PASS|BOARDING CARD)\\b|搭乗券")
    private static let trainWords = WalletPattern("\\b(?:TRAIN|TRAINS|RAIL|RAILWAYS?|IRCTC|SHINKANSEN|EUROSTAR|AMTRAK)\\b|新幹線|乗車券|特急券|号車")
    private static let busWords = WalletPattern("\\b(?:BUS|BUSES)\\b|高速バス|バス")
    private static let hotelWords = WalletPattern("\\b(?:HOTEL|INN|RESORT|HOSTEL|RYOKAN|SUITES|LODGE|GUEST ?HOUSE|APARTMENTS?|HOMESTAY|VILLA|ROOM|STAY|NIGHTS?)\\b|ホテル|旅館|宿泊")
    private static let ticketWords = WalletPattern("\\b(?:E-?TICKETS?|TICKETS?|ADMIT|ADMISSION|ENTRY PASS)\\b|入場券|チケット")
    private var saysTrain: Bool { Self.trainWords.hits(whole) || finds.has(.trainNumber) }
    private var saysHotel: Bool { Self.hotelWords.hits(whole) }

    private func count(_ keys: WalletFinds.Key...) -> Int { keys.filter(finds.has).count }
    private var ends: Bool { finds.has(.route) || finds.has(.from) && finds.has(.to) }
    private var airEnds: Bool {
        if finds.has(.route) { return true }
        func known(_ k: WalletFinds.Key) -> Bool { finds.of(k).contains { WalletAirports.airport($0.value) != nil || WalletAirports.only(in: $0.value) != nil } }
        return ends && (known(.from) || known(.to))
    }
    /// Whether there are signs enough, each by itself. One is never enough: a receipt has a date, a page of notes a flight number.
    private var isFlight: Bool {
        let signs = count(.seat, .gate, .boards, .sequence, .group) + (finds.of(.booking).isEmpty ? 0 : 1) + (Self.boardingWords.hits(whole) ? 1 : 0) + (finds.has(.start) && finds.has(.day) ? 1 : 0)
        if finds.has(.number) && airEnds { return signs >= 1 }
        if finds.has(.trainNumber) || finds.has(.busNumber) { return false }
        return (finds.has(.number) || airEnds) && signs >= 2 && Self.flightWords.hits(whole)
    }
    private func isRide(_ number: WalletFinds.Key, _ says: Bool) -> Bool {
        guard says || finds.has(number) else { return false }
        let known = (finds.has(number) ? 1 : 0) + (ends || ride != nil ? 1 : 0) + (finds.has(.day) ? 1 : 0)
        return known >= 2 && (finds.has(number) || says && (ends || ride != nil)) && count(.seat, .coach, .booking, .start) >= 1
    }
    private var isStay: Bool {
        guard finds.has(.inDay) else { return false }
        let more = count(.booking, .name, .hotel, .address, .inTime) + (saysHotel ? 1 : 0)
        return finds.has(.outDay) ? more >= 1 : more >= 2 && saysHotel && finds.has(.booking)
    }
    private var isEvent: Bool {
        guard finds.has(.day), finds.has(.venue) || finds.has(.event) else { return false }
        // a meeting has a place and a day as well: something has to let him in
        return count(.seat, .booking, .ticket) + (codes > 0 ? 1 : 0) >= 1 && (Self.ticketWords.hits(whole) || finds.has(.ticket) || finds.has(.seat) && codes > 0)
    }

    private static let ride = WalletPattern("^(.{2,40}?)\\s*(?:→|->|⇒|➔|➜|⟶|\\sTO\\s)\\s*(.{2,40})$")
    private static let noStation: Set<String> = ["WELCOME", "DIRECTIONS", "TRANSFER", "HOW", "GUIDE", "TRIP", "TICKET", "TRAIN", "BUS", "THANKS", "ADD", "GO", "NEED", "WANT"]
    /// "Kyoto → Tokyo" where stations have no codes
    private var ride: String? {
        for c in layout.free {
            guard let g = Self.ride.first(c.text), let a = WalletShapes.place(g[1]), let b = WalletShapes.place(g[2]) else { continue }
            if !WalletPlain.letters(a).split(separator: " ").contains(where: { Self.noStation.contains(String($0)) }) { return a + "|" + b }
        }
        return nil
    }

    var forms: [WalletForm] {
        var out: [WalletForm] = []
        if isFlight { out = journeys("flight", .number) }
        else if isRide(.trainNumber, saysTrain) { out = journeys("train", .trainNumber) }
        else if isRide(.busNumber, Self.busWords.hits(whole)) { out = journeys("bus", .busNumber) }
        if isStay {
            // two hotels on one page: each with its own days
            let days = finds.of(.inDay), heads = Set(days.map(\.value)).count == days.count && finds.of(.outDay).count == days.count ? days.prefix(8).map(\.at) : [0]
            let alone = out.isEmpty
            out += heads.indices.map { stay($0, heads, alone: alone) }
        }
        if out.isEmpty, isEvent { out = [event()] }
        return out
    }

    // MARK: journeys

    /// Which of several of one kind is meant for pass `i` of `n`: the i-th where there are as many, else the last one that stands after its head.
    private func pick(_ k: WalletFinds.Key, _ i: Int, _ heads: [Int], shared: Bool) -> WalletFinds.Find? {
        let f = finds.of(k), n = heads.count
        if n == 1 || f.isEmpty { return f.first }
        if f.count % n == 0 { return f[i * (f.count / n)] }
        if f.count == 1, shared { return f[0] }
        return f.first { x in (heads.lastIndex { $0 <= x.at } ?? 0) == i }
    }

    private func journeys(_ type: String, _ number: WalletFinds.Key) -> [WalletForm] {
        func different(_ f: [WalletFinds.Find], _ same: (String, String) -> Bool) -> [WalletFinds.Find] {
            var out: [WalletFinds.Find] = []
            for x in f where !out.contains(where: { same($0.value, x.value) }) { out.append(x); if out.count == 8 { break } }
            return out
        }
        let numbers = different(finds.of(number), ==), routes = different(finds.of(.route), ==)
        let names = different(finds.of(.name), WalletPlain.samePerson)
        let legs = numbers.count > 1 ? numbers : numbers.isEmpty && routes.count > 1 ? routes : []
        if !legs.isEmpty {
            let heads = legs.map(\.at)
            // a list of who flies, over or under all the flights: each of them flies each
            let list = names.count > 1 && (names.allSatisfy { $0.at < heads[0] } || names.allSatisfy { $0.at > heads[heads.count - 1] } && names.count != heads.count)
            let all = heads.indices.map { journey(type, number, $0, heads, legs: true) }
            guard list else { return Self.oneTrip(all) }
            return names.flatMap { who in Self.oneTrip(all.map { f in var f = f; f["name"] = who.value; f["seat"] = ""; return f }) }
        }
        // two people on one flight: a pass each, if each has a seat or the flight is printed for each
        if names.count > 1, max(finds.of(.seat).count, finds.of(number).count) >= names.count {
            let heads = names.map(\.at)
            return heads.indices.map { journey(type, number, $0, heads, legs: false) }
        }
        return [journey(type, number, 0, [0], legs: true)]
    }
    static func oneTrip(_ all: [WalletForm]) -> [WalletForm] {
        guard all.count > 1, all.allSatisfy({ !$0["from"].isEmpty && !$0["to"].isEmpty }) else { return all }
        let sorted = all.sorted { $0["start"] < $1["start"] }
        let trip = WalletForm.trip(sorted.map(\.values))
        return all.map { f in var f = f; if f["trip"].isEmpty { f["trip"] = trip }; return f }
    }

    private func journey(_ type: String, _ number: WalletFinds.Key, _ i: Int, _ heads: [Int], legs: Bool) -> WalletForm {
        func one(_ k: WalletFinds.Key, shared: Bool) -> WalletFinds.Find? { pick(k, i, heads, shared: shared) }
        var f = WalletForm("pass")
        f["type"] = type
        if let n = one(number, shared: true)?.value.components(separatedBy: "|"), n.count == 2 { f["carrier"] = n[0]; f["line"] = n[1] }
        if type != "flight", f["carrier"].isEmpty, let c = one(.carrier, shared: true) { f["carrier"] = c.value }

        // both ends: a code before a city's name, and the line with both of them before a single one
        let route = (one(.route, shared: !legs)?.value ?? (type == "flight" ? nil : ride))?.components(separatedBy: "|") ?? []
        func end(_ k: WalletFinds.Key, _ at: Int) -> String {
            let v = one(k, shared: !legs)?.value ?? ""
            if type != "flight" { return v.isEmpty && route.count == 2 ? route[at] : v }
            if v.count == 3, v == v.uppercased() { return v }
            return route.count == 2 ? route[at] : WalletAirports.only(in: v)?.code ?? v
        }
        f["from"] = end(.from, 0)
        f["to"] = end(.to, 1)
        if f["from"] == f["to"] { f["to"] = "" }

        for (k, n) in [(WalletFinds.Key.gate, "gate"), (.terminal, "terminal"), (.group, "boarding_group"), (.cabin, "cabin")] { if let v = one(k, shared: !legs || k == .cabin) { f[n] = v.value } }
        for (k, n) in [(WalletFinds.Key.name, "name"), (.booking, "booking"), (.ticket, "ticket")] {
            guard let v = one(k, shared: k != .name || legs) else { continue }
            // an airline's booking code is never a long number with dots
            f[n] = k == .booking ? WalletShapes.booking(v.value, stay: type != "flight") ?? "" : v.value
        }
        if let s = one(.sequence, shared: false) { f["sequence"] = s.value }
        if let s = one(.seat, shared: false)?.value {
            if type == "flight" { f["seat"] = WalletShapes.planeSeat(s) ?? "" }
            else if let c = one(.coach, shared: false)?.value, !s.contains(",") { f["seat"] = (c.allSatisfy(\.isNumber) ? "Car " : "") + c + ", " + s }
            else { f["seat"] = s }
        }
        let day = one(.day, shared: true)
        var times = WalletJourneyTimes()
        times.day = day?.value ?? codedDay(f)
        times.leaves = (one(.start, shared: !legs) ?? (type != "flight" || finds.has(.boards) ? one(.time, shared: !legs) : nil))?.value
        times.boards = one(.boards, shared: !legs)?.value
        times.lands = one(.end, shared: !legs)?.value
        times.landsOn = one(.arrivalDay, shared: !legs)?.value
        times.plus = one(.plus, shared: false).map { p in one(.end, shared: !legs)?.at == p.at } ?? false
        times.fill(&f)
        if day?.unsure == true || (heads.count > 1 && legs && finds.of(.day).count == 1), !f["start"].isEmpty { f.unsure.insert("start") }
        return f
    }

    /// The day the code gives this same flight; nil for another one, or where the codes have it on two days.
    private func codedDay(_ f: WalletForm) -> String? {
        guard f["type"] == "flight" else { return nil }
        let n = WalletPlain.number(f["carrier"], f["line"])
        func isIt(_ c: WalletForm) -> Bool {
            if WalletPlain.number(c["carrier"], c["line"]) == n { return true }
            return n.isEmpty && !f["from"].isEmpty && f["from"] == c["from"] && f["to"] == c["to"]
        }
        let days = Set(coded.filter(isIt).compactMap { WalletTimes.day($0["start"]) })
        return days.count == 1 ? days.first : nil
    }

    // MARK: stays and events

    private static let stayAt = WalletPattern("(?:stay|booking|reservation) (?:at|with) (.{3,60}?)(?: is confirmed| has been| in |[.!,]|$)")
    private static let isHotel = WalletPattern("\\b(?:HOTEL|INN|RESORT|HOSTEL|RYOKAN|SUITES|LODGE|GUEST ?HOUSE|HOMESTAY|VILLA)\\b|ホテル|旅館")
    private func stay(_ i: Int, _ heads: [Int], alone: Bool) -> WalletForm {
        var f = WalletForm("pass")
        f["type"] = "hotel"
        let isOne = heads.count == 1
        func v(_ k: WalletFinds.Key) -> String { pick(k, i, heads, shared: k == .name)?.value ?? "" }
        var name = v(.hotel)
        if name.isEmpty {
            // the largest line that calls itself one
            let named = layout.free.filter { c in Self.isHotel.hits(c.text) && c.text.count <= 50 && c.text.split(separator: " ").count <= 6 && !c.text.hasSuffix(".") && WalletShapes.place(c.text) != nil }
            name = named.max { $0.height < $1.height }?.text ?? ""
            // of several, the one that stands over these days
            if !isOne { name = named.last { $0.at < heads[i] && (i == 0 || $0.at > heads[i - 1]) }?.text ?? "" }
        }
        if isOne, let g = Self.stayAt.first(whole), g[1].first?.isUppercase == true, name.isEmpty || name.count > g[1].count { name = g[1].trimmed }
        f["title"] = name
        f["address"] = v(.address)
        f["place"] = WalletAirports.city(in: f["address"]) ?? ""
        if alone { f["name"] = v(.name) }
        // (beside a flight the only code there may be the airline's)
        if alone || finds.of(.booking).count > 1 { f["booking"] = finds.of(.booking).last.map { alone || !isOne ? v(.booking) : $0.value } ?? "" }
        f["checkin"] = v(.inTime)
        for (k, n) in [(WalletFinds.Key.inDay, "start"), (.outDay, "end")] {
            if let d = pick(k, i, heads, shared: false) { f[n] = d.value; if d.unsure { f.unsure.insert(n) } }
        }
        if !f["end"].isEmpty, f["end"] < f["start"] { f["end"] = "" }
        return f
    }

    private func event() -> WalletForm {
        var f = WalletForm("pass")
        f["type"] = "event"
        func v(_ k: WalletFinds.Key) -> String { finds.of(k).first?.value ?? "" }
        f["title"] = v(.event)
        if f["title"].isEmpty {
            // its name is what is printed largest, if anything is
            let heights = layout.rows.flatMap { $0.map(\.height) }.sorted(), usual = heights[heights.count / 2]
            let large = layout.free.filter { c in c.height > 1.25 * usual && c.text.filter(\.isLetter).count >= 3 && !Self.ticketWords.hits(c.text) && WalletShapes.days(c.text, today: finds.today).isEmpty }
            f["title"] = large.max { $0.height < $1.height }?.text ?? ""
        }
        f["place"] = v(.venue)
        f["address"] = v(.address)
        f["name"] = v(.name)
        f["booking"] = v(.booking)
        f["ticket"] = v(.ticket)
        f["gate"] = v(.gate)
        f["seat"] = Self.eventSeat(block: v(.block), row: v(.row), seat: v(.seat))
        let clock = v(.start).isEmpty ? v(.time) : v(.start)
        if let d = finds.of(.day).first { f["start"] = WalletTimes.joined(d.value, clock.isEmpty ? nil : clock); if d.unsure { f.unsure.insert("start") } }
        return f
    }
    static func eventSeat(block: String, row: String, seat: String) -> String {
        [(block, "Block "), (row, "Row "), (seat, block.isEmpty && row.isEmpty ? "" : "Seat ")].filter { !$0.0.isEmpty }.map { $0.1 + $0.0 }.joined(separator: ", ")
    }
}

/// A journey's day and clocks put together, the arrival on the day it can be.
struct WalletJourneyTimes {
    var day: String?, leaves: String?, boards: String?, lands: String?, landsOn: String?
    var plus = false

    func fill(_ f: inout WalletForm) {
        let known = WalletTimes.day(f["start"])
        if let d = known ?? day {
            // the barcode's day wins; another day in the words is another flight's
            if known == nil || WalletTimes.clock(f["start"]) == nil { f["start"] = WalletTimes.joined(d, known != nil && day != nil && day != known ? nil : leaves) }
            if f["boards"].isEmpty, let boards { f["boards"] = boards }
        }
        WalletAirports.fill(&f)
        guard f["end"].isEmpty, let d = WalletTimes.day(f["start"]), let lands else { return }
        if let landsOn { f["end"] = WalletTimes.joined(landsOn, lands) }
        else if plus { f["end"] = WalletTimes.joined(Days.add(d, 1), lands) }
        else if let on = Self.arrival(f, lands) { f["end"] = WalletTimes.joined(on, lands) }
        // (summer time may begin on the way)
        if !f["end"].isEmpty, f.type == "flight", let to = WalletAirports.airport(f["to"]), let m = WalletAirports.offset(to.zone, at: f["end"]) { f["zone_end"] = String(m) }
    }
    /// The day it lands: the first that makes the journey longer than nothing and shorter than a day. Nil where the clocks don't say.
    private static func arrival(_ f: WalletForm, _ lands: String) -> String? {
        guard let d = WalletTimes.day(f["start"]) else { return nil }
        let isFlight = f.type == "flight", from = Int(f["zone"]), to = Int(f["zone_end"])
        guard let leaves = WalletTimes.clock(f["start"]) else { return isFlight ? nil : d }
        if isFlight && (from == nil || to == nil) { return lands > leaves ? d : nil }
        guard let a = WalletTimes.minutes(f["start"], zone: isFlight ? from ?? 0 : 0) else { return nil }
        for n in [-1, 0, 1, 2] {
            let on = Days.add(d, n)
            if let b = WalletTimes.minutes(WalletTimes.joined(on, lands), zone: isFlight ? to ?? 0 : 0), b > a, b - a < 24 * 60 { return on }
        }
        return nil
    }
}
