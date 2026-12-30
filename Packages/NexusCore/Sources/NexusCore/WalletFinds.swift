import Foundation

/// The words passes put beside a value, and what each asks for.
enum WalletLabels {
    enum Field: String {
        case flight, train, bus, carrier, day, time, dep, arr, boards, from, to, seat, car, row, block, gate, platform, terminal, cabin, group, sequence
        case name, booking, ticket, hotel, address, checkin, checkinTime, checkout, venue, event
        /// a value that must not be taken for another: when the gate closes, when it was booked, what it cost
        case other
    }
    private static let table: [(Field, String)] = [
        (.flight, "FLIGHT NUMBER|FLIGHT NO|FLIGHT|FLT NO|FLT|便名"),
        (.train, "TRAIN NO/NAME|TRAIN NUMBER|TRAIN NO|TRAIN NAME|TRAIN|列車名|列車"),
        (.bus, "BUS NUMBER|BUS NO|BUS|SERVICE NO|SERVICE NUMBER"),
        (.carrier, "AIRLINE|BUS OPERATOR|TRAVELS"),
        (.day, "DATE|DEPARTURE DATE|DATE OF DEPARTURE|DEPART DATE|TRAVEL DATE|DATE OF TRAVEL|DATE OF JOURNEY|JOURNEY DATE|EVENT DATE|DATES|WHEN|搭乗日|乗車日|日付|日時|公演日"),
        (.time, "TIME|EVENT TIME|START TIME|STARTS|STARTS AT|SHOW TIME|START|開演"),
        (.dep, "DEPARTURE TIME|DEPARTURE|DEPARTS|DEPARTS AT|DEPARTING|DEPART|DEP TIME|DEP|ETD|STD|LEAVES|出発時刻|出発"),
        (.arr, "ARRIVAL TIME|ARRIVAL|ARRIVES|ARRIVES AT|ARRIVING|ARRIVE|ARR TIME|ARR|ETA|STA|到着時刻|到着"),
        (.boards, "BOARDING TIME|BOARDING STARTS|BOARDING BEGINS|BOARDING|BOARDS|BOARDS AT|BOARD AT|BOARDING OPENS|BRD TIME|BRDG TIME|搭乗開始|搭乗時刻"),
        (.from, "FROM|ORIGIN|DEPARTURE STATION|DEPARTURE AIRPORT|DEPARTING FROM|BOARDING POINT|BOARDING FROM|BOARDING AT|BOARDING STATION|出発地|乗車駅"),
        (.to, "TO|DESTINATION|ARRIVAL STATION|ARRIVAL AIRPORT|ARRIVING AT|DROPPING POINT|DROP POINT|RESERVATION UPTO|到着地|降車駅"),
        (.seat, "SEAT NUMBER|SEAT NO|SEAT NOS|SEATS|SEAT|SEAT/BERTH|BERTH|BERTH NO|座席番号|座席"),
        (.car, "COACH|COACH NO|CAR NO|CAR NUMBER|CAR|CARRIAGE"),
        (.row, "ROW"), (.block, "SECTION|BLOCK|SEC|STAND"),
        (.gate, "GATE NUMBER|GATE NO|GATE|DEPARTURE GATE|BOARDING GATE|ENTRANCE|搭乗口"), (.platform, "PLATFORM|PLATFORM NO|TRACK|のりば"),
        (.terminal, "TERMINAL|DEPARTURE TERMINAL|TML|ターミナル"),
        (.cabin, "CLASS|CABIN CLASS|TRAVEL CLASS|CABIN|CLASS OF TRAVEL|TICKET FARE CLASS|クラス"),
        (.group, "BOARDING GROUP|BOARDING ZONE|GROUP|GRP|ZONE"),
        (.sequence, "SEQUENCE NUMBER|SEQUENCE NO|SEQUENCE|SEQ NUMBER|SEQ NO|SEQ|CHECK IN NUMBER|CHECK IN NO|BOARDING SEQUENCE NUMBER|BOARDING NO"),
        (.name, "PASSENGER NAME|NAME OF PASSENGER|PASSENGER|PASSENGERS|PAX NAME|PAX|TRAVELLER|TRAVELER|GUEST NAME|MAIN GUEST|LEAD GUEST|GUEST|NAME|ATTENDEE|ATTENDEE NAME|TICKET HOLDER|RESERVED FOR|BOOKED FOR|搭乗者名|宿泊者名|お名前|氏名"),
        (.booking, "BOOKING REFERENCE NUMBER|BOOKING REFERENCE|BOOKING REF|BOOKING CODE|BOOKING ID|BOOKING NUMBER|BOOKING NO|AIRLINE PNR|PNR NUMBER|PNR NO|PNR|RECORD LOCATOR|RESERVATION CODE|RESERVATION NUMBER|RESERVATION NO|CONFIRMATION NUMBER|CONFIRMATION NO|CONFIRMATION CODE|CONFIRMATION|ORDER NUMBER|ORDER NO|ORDER ID|予約番号|確認番号"),
        (.ticket, "TICKET NUMBER|TICKET NO|E TICKET NUMBER|E TICKET NO|E TICKET|ETKT|TKT|TKT NO|TICKET ID|航空券番号"),
        (.hotel, "HOTEL NAME|HOTEL|PROPERTY NAME|PROPERTY|ACCOMMODATION|宿泊施設|ホテル名"),
        (.address, "ADDRESS|HOTEL ADDRESS|PROPERTY ADDRESS|住所"),
        (.checkin, "CHECK IN|CHECK IN DATE|ARRIVAL DATE|チェックイン"), (.checkinTime, "CHECK IN TIME|CHECK IN FROM"),
        (.checkout, "CHECK OUT|CHECK OUT DATE|DEPARTURE DAY|チェックアウト"),
        (.venue, "VENUE|PLACE|LOCATION|WHERE|会場"), (.event, "EVENT|EVENT NAME|SHOW|CONCERT|公演名"),
        (.other, "GATE CLOSES|GATE CLOSES AT|GATES CLOSE|GATE CLOSE|BOARDING CLOSES|BOARDING ENDS|BOARDING PASS|BOARDING CARD|DOORS OPEN|DOORS|開場|CHECK IN CLOSES|CHECK IN OPENS|CHECK OUT TIME|BAG DROP CLOSES|BAGGAGE|CABIN BAGGAGE|CABIN BAG|BOOKING DATE|DATE OF BOOKING|BOOKED ON|BOOKING STATUS|CURRENT STATUS|PURCHASED|DATE OF ISSUE|ISSUE DATE|ISSUED ON|ISSUED|DATE OF BIRTH|DOB|DATE OF EXPIRY|EXPIRY DATE|EXPIRES|VALID UNTIL|VALID THRU|PRINTED|PRICE|TOTAL|FARE|AMOUNT|PHONE|TEL|STATUS|DURATION|DISTANCE|OPERATED BY|AGE|GENDER|ROOM|ROOM TYPE|ROOMS|NIGHTS|GUESTS|CANCELLATION|INVOICE DATE|ORDER DATE|FREQUENT FLYER|REMARKS|SSR|QUOTA"),
    ]
    private static let fields: [String: Field] = {
        var out: [String: Field] = [:]
        for (f, words) in table { for w in words.split(separator: "|") { out[plain(String(w))] = f } }
        return out
    }()
    private static let pattern: WalletPattern = {
        func isCJK(_ t: String) -> Bool { t.unicodeScalars.contains { $0.value > 0x2FFF } }
        let words = table.flatMap { $0.1.split(separator: "|").map(String.init) }.sorted { $0.count > $1.count }
        let latin = words.filter { !isCJK($0) }.map { $0.split { $0 == " " || $0 == "/" }.joined(separator: "\\s?[./-]{0,2}\\s?") }
        return WalletPattern("(?<![\\p{L}\\p{N}])(?:" + latin.joined(separator: "|") + ")(?![\\p{L}\\p{N}])|(?:" + words.filter(isCJK).joined(separator: "|") + ")")
    }()
    private static func plain(_ t: String) -> String { String(t.uppercased().filter { $0.isLetter || $0.isNumber }) }

    /// What one whole label asks for ("Departure time"), as a .pkpass has them
    static func field(_ label: String) -> Field? { fields[plain(label)] }

    /// These are words of every day too: they count with a colon or alone on their line, not in "Hotel Sample" or "Name your price".
    private static let strict: Set<Field> = [.hotel, .event, .venue, .name, .time, .carrier, .other, .address]

    struct Part { var field: Field; var at: Int; var value: String }
    /// The labels in a line, each with what follows it. The first has to begin the line; after it others may follow ("Flight NX 412 Seat 24A").
    static func parts(_ t: String) -> [Part] {
        let hits = pattern.all(t)
        guard let first = hits.first else { return [] }
        let n = t as NSString
        let lead = n.substring(to: first.range.location)
        if lead.contains(where: { $0.isLetter || $0.isNumber }) {
            // "Tokyo · Terminal: 3": a label in the middle needs its colon
            guard hits.contains(where: { colon(n, after: $0) }) else { return [] }
        }
        var kept: [(field: Field, hit: WalletPattern.Hit)] = [], open = !lead.contains(where: { $0.isLetter || $0.isNumber })
        for (i, h) in hits.enumerated() {
            guard let f = fields[plain(h.groups[0])] else { continue }
            let hasColon = colon(n, after: h)
            if !open && !hasColon { continue }
            let value = text(n, h, until: i + 1 < hits.count ? hits[i + 1] : nil)
            // "from 3 pm", "to 11:00": a time of something else
            if f == .from || f == .to, !hasColon, value.first?.isNumber == true { continue }
            if strict.contains(f), !hasColon, !value.isEmpty {
                let fits = f == .name ? value.contains("/") : f != .hotel && f != .event && value.contains(where: \.isNumber)
                if !fits { if i == 0 { open = false }; continue }
            }
            open = true
            kept.append((f, h))
        }
        // (a word that turned out to be none belongs to the value before it: "Hotel: Hotel Sample")
        return kept.indices.map { i in Part(field: kept[i].field, at: kept[i].hit.range.location, value: text(n, kept[i].hit, until: i + 1 < kept.count ? kept[i + 1].hit : nil)) }
    }
    private static func text(_ t: NSString, _ h: WalletPattern.Hit, until next: WalletPattern.Hit?) -> String {
        let from = h.range.location + h.range.length
        return t.substring(with: NSRange(location: from, length: (next?.range.location ?? t.length) - from)).trimmingCharacters(in: CharacterSet(charactersIn: " :.·•|/-–—=#\t"))
    }
    private static func colon(_ t: NSString, after h: WalletPattern.Hit) -> Bool {
        let at = h.range.location + h.range.length
        return t.substring(with: NSRange(location: at, length: min(3, t.length - at))).trimmed.hasPrefix(":")
    }
}

/// What was found on a page or in a .pkpass, in the order it stands there: a value may be there twice (a pass and its stub, two people).
struct WalletFinds {
    enum Key: String {
        case number, trainNumber, busNumber, carrier, day, day2, start, boards, end, arrivalDay, plus, from, to, route, seat, coach, row, block, gate, terminal, cabin, group, sequence
        case name, booking, ticket, hotel, address, inDay, inTime, outDay, venue, event, time
    }
    struct Find { var key: Key; var value: String; var at: Int; var unsure = false }
    private(set) var all: [Find] = []
    let today: String

    init(today: String) { self.today = today }

    mutating func add(_ k: Key, _ v: String?, at: Int, unsure: Bool = false) {
        if let v, !v.isEmpty { all.append(Find(key: k, value: v, at: at, unsure: unsure)) }
    }
    func has(_ k: Key) -> Bool { all.contains { $0.key == k } }
    func of(_ k: Key) -> [Find] { all.filter { $0.key == k }.sorted { $0.at < $1.at } }

    private static let trainNo = WalletPattern("^([A-Z]{0,4})\\s?(\\d{1,5})(?![\\d:])(?:\\s*[/·–-]\\s*([\\p{L}][\\p{L} ]{2,30}))?")
    private static let named = WalletPattern("(NOZOMI|HIKARI|KODAMA|SAKURA|MIZUHO|TSUBAME|HAYABUSA|HAYATE|YAMABIKO|KAGAYAKI|HAKUTAKA|KOMACHI|THUNDERBIRD|HARUKA|のぞみ|ひかり|こだま|さくら|みずほ|つばめ|はやぶさ|はやて|やまびこ|かがやき|はくたか|こまち|サンダーバード|はるか)\\s*(?:SUPEREXPRESS\\s*)?(?:NO\\.?\\s*)?(\\d{1,3})\\s*号?")
    /// "NOZOMI 12", "のぞみ12号"
    static func namedTrain(_ t: String) -> String? { named.first(t).map { $0[1].capitalized + "|" + $0[2] } }

    /// Takes what a label asks for from the values near it, the nearest first. False: none of them looks like it.
    @discardableResult
    mutating func take(_ f: WalletLabels.Field, _ near: [String], at: Int) -> Bool {
        let before = all.count
        func first(_ shape: (String) -> String?) -> String? {
            for t in near { if let v = shape(t) { return v } }
            return nil
        }
        switch f {
        case .flight: add(.number, first { t in WalletShapes.flight(t, labelled: true).map { $0.carrier + "|" + $0.line } }, at: at)
        case .train, .bus:
            add(f == .train ? .trainNumber : .busNumber, first { t in
                if let n = Self.namedTrain(t) { return n }
                guard let g = Self.trainNo.first(t.trimmed), g[1] == g[1].uppercased(), WalletShapes.days(t, today: today).isEmpty else { return nil }
                return (g[1].isEmpty ? g[3].trimmed : g[1]) + "|" + g[2]
            }, at: at)
        case .carrier: add(.carrier, first(WalletShapes.place), at: at)
        case .day: moment(near, at: at, day: .day, clock: .time, second: .day2)
        case .time: moment(near, at: at, day: .day, clock: .time)
        case .dep: moment(near, at: at, day: .day, clock: .start); port(.from, near, at: at)
        case .arr: moment(near, at: at, day: .arrivalDay, clock: .end); port(.to, near, at: at)
        case .boards: moment(Array(near.prefix(2)), at: at, day: nil, clock: .boards)
        case .checkin: moment(near, at: at, day: .inDay, clock: .inTime)
        case .checkinTime: moment(near, at: at, day: nil, clock: .inTime)
        case .checkout: moment(near, at: at, day: .outDay, clock: nil)
        case .from, .to:
            let k: Key = f == .from ? .from : .to
            // a code anywhere near is better than the city's name that stands before it
            if let v = first({ WalletShapes.airport($0, known: false) }) ?? first(WalletShapes.place) { add(k, v, at: at) }
        case .seat: add(.seat, first { WalletShapes.coachSeat($0) ?? WalletShapes.planeSeat($0) ?? WalletShapes.anySeat($0) }, at: at)
        case .car: add(.coach, first(WalletShapes.short), at: at)
        case .row: add(.row, first(WalletShapes.short), at: at)
        case .block: add(.block, first(WalletShapes.short), at: at)
        case .gate, .platform: add(.gate, first(WalletShapes.gate), at: at)
        case .terminal: add(.terminal, first(WalletShapes.terminal), at: at)
        case .cabin: add(.cabin, first(WalletShapes.cabin), at: at)
        case .group: add(.group, first(WalletShapes.group), at: at)
        case .sequence: add(.sequence, first(WalletShapes.sequence), at: at)
        case .name: add(.name, first(WalletShapes.name), at: at)
        case .booking: add(.booking, first { WalletShapes.booking($0, stay: true) }, at: at)
        case .ticket: add(.ticket, first(WalletShapes.ticket), at: at)
        case .hotel: add(.hotel, first(Self.title), at: at)
        case .event: add(.event, first(Self.title), at: at)
        case .venue: add(.venue, first(Self.title), at: at)
        case .address: address(near, at: at)
        case .other: break
        }
        return all.count > before
    }

    static func title(_ t: String) -> String? {
        let t = t.trimmed
        return (2...70).contains(t.count) && t.contains(where: \.isLetter) && !t.contains("://") ? t : nil
    }
    private mutating func address(_ near: [String], at: Int) {
        guard let first = near.first, first.count >= 4, first.contains(where: \.isLetter) else { return }
        // it goes on under itself while the lines look like one
        var lines = [first.trimmed]
        for t in near.dropFirst().prefix(2) where t.contains(where: { $0.isNumber || $0 == "," }) && t.count <= 80 && WalletShapes.days(t, today: today).isEmpty { lines.append(t.trimmed) }
        let whole = lines.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ", ")) }.joined(separator: ", ")
        if whole.count >= 8 { add(.address, whole, at: at) }
    }
    private mutating func port(_ k: Key, _ near: [String], at: Int) {
        for t in near.prefix(3) { if let c = WalletShapes.airport(t, known: true) { return add(k, c, at: at) } }
    }
    /// A day and a time, in one value or in two under each other
    private mutating func moment(_ near: [String], at: Int, day: Key?, clock: Key?, second: Key? = nil) {
        var needDay = day != nil, needClock = clock != nil
        for (i, t) in near.enumerated() where needDay || needClock {
            let days = day == nil ? [] : WalletShapes.days(t, today: today), times = clock == nil ? [] : WalletShapes.times(t, loose: true)
            // (what comes after something else belongs to that)
            if i > 1, days.isEmpty, times.isEmpty { break }
            if needDay, let day, let d = days.first {
                add(day, d.iso, at: at, unsure: d.unsure)
                needDay = false
                if let second, days.count > 1, days[1].iso > d.iso { add(second, days[1].iso, at: at, unsure: days[1].unsure) }
            }
            if needClock, let clock, let c = times.first {
                add(clock, c.clock, at: at)
                if clock == .end, c.plus > 0 { add(.plus, "1", at: at) }
                needClock = false
            }
        }
    }
}
