import Foundation

/// A pattern whose groups come back as text
struct WalletPattern: @unchecked Sendable {
    struct Hit { var range: NSRange; var groups: [String] }
    private let rx: NSRegularExpression?
    init(_ p: String) { rx = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]) }

    func all(_ t: String) -> [Hit] {
        guard let rx else { return [] }
        let n = t as NSString
        return rx.matches(in: t, range: NSRange(location: 0, length: n.length)).map { m in
            Hit(range: m.range, groups: (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : n.substring(with: m.range(at: $0)) })
        }
    }
    func first(_ t: String) -> [String]? {
        guard let rx else { return nil }
        let n = t as NSString
        guard let m = rx.firstMatch(in: t, range: NSRange(location: 0, length: n.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : n.substring(with: m.range(at: $0)) }
    }
    func hits(_ t: String) -> Bool { rx?.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil }
}

/// What a value has to look like before it is believed. A slip of the reader (O for 0, I for 1) is mended only where the shape asks for a digit.
enum WalletShapes {
    // MARK: days

    struct Day: Equatable { var iso: String; var unsure: Bool }

    private static let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    private static let weekdays = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
    private static let month = "(JAN(?:UARY)?|FEB(?:RUARY)?|MAR(?:CH)?|APR(?:IL)?|MAY|JUNE?|JULY?|AUG(?:UST)?|SEPT?(?:EMBER)?|OCT(?:OBER)?|NOV(?:EMBER)?|DEC(?:EMBER)?)"
    private static let weekday = "(?:(MON|TUE|WED|THU|FRI|SAT|SUN)[A-Z]{0,6}[,.]?\\s*)?"
    private static let isoDay = WalletPattern("(?<!\\d)(20\\d\\d)[-/.](\\d{1,2})[-/.](\\d{1,2})(?!\\d)")
    private static let cjkDay = WalletPattern("(?:(20\\d\\d)\\s*年\\s*)?(\\d{1,2})\\s*月\\s*(\\d{1,2})\\s*日(?:\\s*[(（]?([月火水木金土日])[)）曜])?")
    private static let dayFirst = WalletPattern("(?<![A-Z0-9])" + weekday + "(\\d{1,2})(?:ST|ND|RD|TH)?(?:\\. | |-|/|\\.)?" + month + "(?![A-Z])(?:(?:, ?|\\. | ?'| |-|/|\\.)?(20\\d\\d|\\d\\d)(?![\\dA-Z]|\\s?[:.h]\\d|\\s?[AP]\\.?M))?")
    private static let monthFirst = WalletPattern("(?<![A-Z0-9])" + weekday + month + "\\.? ?(\\d{1,2})(?:ST|ND|RD|TH)?(?![\\dA-Z:])(?:,? ?(20\\d\\d)(?!\\d))?")
    private static let slashed = WalletPattern("(?<![\\d/.-])(\\d{1,2})([/.-])(\\d{1,2})\\2(20\\d\\d|\\d\\d)(?![\\d/-])")

    /// The days in a line, in the order they stand.
    static func days(_ t: String, today: String) -> [Day] {
        guard t.contains(where: \.isNumber) else { return [] }
        var found: [(at: NSRange, day: Day)] = []
        func add(_ r: NSRange, _ d: Day?) {
            if let d, !found.contains(where: { NSIntersectionRange($0.at, r).length > 0 }) { found.append((r, d)) }
        }
        for h in isoDay.all(t) { add(h.range, day(h.groups[1], Int(h.groups[2]), h.groups[3], "", today)) }
        for h in cjkDay.all(t) {
            let w = Array("月火水木金土日").firstIndex { String($0) == h.groups[4] }.map { weekdays[$0] } ?? ""
            add(h.range, day(h.groups[1], Int(h.groups[2]), h.groups[3], w, today))
        }
        for h in dayFirst.all(t) { add(h.range, day(h.groups[4], monthNumber(h.groups[3]), h.groups[2], h.groups[1], today)) }
        for h in monthFirst.all(t) { add(h.range, day(h.groups[4], monthNumber(h.groups[2]), h.groups[3], h.groups[1], today)) }
        for h in slashed.all(t) {
            guard let a = Int(h.groups[1]), let b = Int(h.groups[3]) else { continue }
            // day first, unless only the other way is a date
            let dayIsFirst = b <= 12
            var d = day(h.groups[4], dayIsFirst ? b : a, String(dayIsFirst ? a : b), "", today)
            d?.unsure = a <= 12 && b <= 12 && a != b
            add(h.range, d)
        }
        return found.sorted { $0.at.location < $1.at.location }.map(\.day)
    }
    /// A word that can be part of a day: "Dec", "2026", "Tue,"
    static func isOfDay(_ w: String) -> Bool {
        let t = w.uppercased().trimmingCharacters(in: .punctuationCharacters)
        return Int(t) != nil && (t.count == 4 && t.hasPrefix("20") || t.count <= 2) || t.count >= 3 && t.count <= 9 && (months + weekdays).contains(String(t.prefix(3))) && !t.contains(where: \.isNumber)
    }
    private static func monthNumber(_ t: String) -> Int? { months.firstIndex(of: String(t.uppercased().prefix(3))).map { $0 + 1 } }

    private static func day(_ year: String, _ m: Int?, _ d: String, _ weekday: String, _ today: String) -> Day? {
        guard let m, let n = Int(d), let now = Int(today.prefix(4)) else { return nil }
        func iso(_ y: Int) -> String? {
            let t = String(format: "%04d-%02d-%02d", y, m, n)
            return Days.parts(t) == nil ? nil : t
        }
        if let y = Int(year) {
            // (two digits that are no year near now are something else beside the day)
            if year.count == 2, !(now - 5...now + 5).contains(2000 + y) { return day("", m, d, weekday, today) }
            return iso(year.count == 2 ? 2000 + y : y).map { Day(iso: $0, unsure: false) }
        }
        // no year on it: the one nearest today that isn't over a month ago; a weekday settles it
        func far(_ t: String) -> Int { abs(Days.between(today, t)) }
        let near = (now - 1...now + 1).compactMap(iso).sorted { far($0) < far($1) }
        let ahead = near.filter { $0 >= Days.add(today, -31) }
        if let w = weekdays.firstIndex(of: weekday.uppercased()) {
            func fits(_ t: String) -> Bool { weekdayIndex(t) == w }
            if let t = ahead.first(where: fits) ?? near.first(where: fits) { return Day(iso: t, unsure: false) }
            return (ahead.first ?? near.first).map { Day(iso: $0, unsure: true) }
        }
        return (ahead.first ?? near.first).map { Day(iso: $0, unsure: false) }
    }
    /// Monday is 0
    private static func weekdayIndex(_ iso: String) -> Int { ((Days.between("2024-01-01", iso) % 7) + 7) % 7 }

    // MARK: times

    struct Time: Equatable { var clock: String; var plus: Int }

    private static let digit = "[0-9OIl]"
    private static let clocks = WalletPattern("(?<![\\d:.,A-Z])(\(digit){1,2})(?:\\s?([:h])\\s?|(\\.))(\(digit)\\d|\\d[OIl]|OO)(?::\\d\\d)?(?![\\d:])\\s*(A\\.?M\\.?|P\\.?M\\.?)?(?![A-Z])(?:\\s*(?:hrs?|hours))?(?:\\s*(\\(?\\+\\s?[1Il]\\)?|\\(?next day\\)?|\\(?翌日\\)?))?")
    private static let hours = WalletPattern("(?<![\\d:.,A-Z])(\\d{1,2})\\s?(A\\.?M|P\\.?M)(?![A-Z])")
    private static let bare = WalletPattern("^\\s*([01O]\(digit)|2[0-3O])([0-5O]\(digit))\\s*(?:H|HRS?|HOURS)?\\s*(\\+\\s?[1I])?\\s*$")
    private static let cjkTime = WalletPattern("(\\d{1,2})\\s*時(?:\\s*(\\d{1,2})\\s*分)?")

    /// `loose`: beside a word that asks for a time, "2140" and "21.40" are times too.
    static func times(_ t: String, loose: Bool = false) -> [Time] {
        guard t.contains(where: \.isNumber) || t.contains("O") else { return [] }
        var out: [(Int, Time)] = []
        for h in clocks.all(t) {
            // without a word for it "12.30" is as good a price
            if !loose, h.groups[3] == ".", h.groups[5].isEmpty { continue }
            if let c = clock(h.groups[1], h.groups[4], h.groups[5]) { out.append((h.range.location, Time(clock: c, plus: h.groups[6].isEmpty ? 0 : 1))) }
        }
        for h in hours.all(t) where !out.contains(where: { abs($0.0 - h.range.location) < 6 }) {
            if let c = clock(h.groups[1], "00", h.groups[2]) { out.append((h.range.location, Time(clock: c, plus: 0))) }
        }
        for h in cjkTime.all(t) {
            if let c = clock(h.groups[1], h.groups[2].isEmpty ? "00" : h.groups[2], "") { out.append((h.range.location, Time(clock: c, plus: 0))) }
        }
        if out.isEmpty, loose, let g = bare.first(t), let c = clock(g[1], g[2], "") { out.append((0, Time(clock: c, plus: g[3].isEmpty ? 0 : 1))) }
        return out.sorted { $0.0 < $1.0 }.map(\.1)
    }
    private static func clock(_ h: String, _ m: String, _ half: String) -> String? {
        guard var hour = Int(digits(h)), let minute = Int(digits(m)), minute < 60 else { return nil }
        if !half.isEmpty {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (half.uppercased().hasPrefix("P") ? 12 : 0)
        }
        return hour < 24 ? String(format: "%02d:%02d", hour, minute) : nil
    }
    /// Read as a digit where only a digit can be
    static func digits(_ t: String) -> String {
        String(t.map { $0 == "O" || $0 == "o" ? "0" : $0 == "I" || $0 == "l" || $0 == "i" ? "1" : $0 })
    }

    // MARK: single values

    private static let flightNo = WalletPattern("^([A-Z][A-Z0-9]|[0-9][A-Z])\\s?-?\\s?([0-9OI]{1,4})(?![A-Z0-9])")
    /// words two letters long that stand before a number and are no airline
    private static let notCarriers: Set<String> = ["NO", "ON", "AT", "TO", "IN", "OF", "AM", "PM", "RS", "KG", "BY", "OR", "IS", "ID", "UP", "VS", "PG", "CM", "MM", "KM", "OK", "MY", "WE", "IF", "SR"]
    /// "NX 0412" -> NX, 412
    static func flight(_ t: String, labelled: Bool) -> (carrier: String, line: String)? {
        guard let g = flightNo.first(t.trimmed), g[1] == g[1].uppercased(), !notCarriers.contains(g[1]) else { return nil }
        if !labelled, !(2...4).contains(g[2].count) || g[2].contains(where: \.isLetter) { return nil }
        let n = digits(g[2]).drop { $0 == "0" }
        return n.isEmpty ? nil : (g[1], String(n))
    }

    private static let planeSeat = WalletPattern("^([0-9OIl]{1,3})\\s?-?([A-L])(?![A-Z0-9])")
    static func planeSeat(_ t: String) -> String? {
        guard let g = planeSeat.first(t.trimmed), g[1].contains(where: \.isNumber) else { return nil }
        let row = digits(g[1]).drop { $0 == "0" }
        return row.isEmpty || row.count > 2 ? nil : String(row) + g[2].uppercased()
    }
    private static let berth = WalletPattern("(?:CNF|RAC)\\s?/\\s?([A-Z]{1,2}\\d{1,2})\\s?/\\s?(\\d{1,3})")
    private static let japanSeat = WalletPattern("(\\d{1,2})\\s*号車\\s*(\\d{1,2})\\s*番?\\s*([A-E])\\s*席?")
    /// A train's coach and seat in one: "CNF/B2/45/LOWER", "5号車 12番E席"
    static func coachSeat(_ t: String) -> String? {
        if let g = berth.first(t) { return "\(g[1]), \(g[2])" }
        if let g = japanSeat.first(t) { return "Car \(g[1]), \(g[2])\(g[3])" }
        return nil
    }
    private static let anySeat = WalletPattern("^(?:[A-Z]{0,2}\\s?-?\\d{1,4}\\s?-?[A-Z]?)(?:\\s?[,/&-]\\s?[A-Z]{0,2}\\d{1,4}[A-Z]?){0,5}$")
    static func anySeat(_ t: String) -> String? { t.count <= 24 && anySeat.hits(t.trimmed) ? t.trimmed : nil }
    private static let short = WalletPattern("^[A-Z0-9]{1,5}$")
    static func short(_ t: String) -> String? { short.hits(t.trimmed) && t.trimmed == t.trimmed.uppercased() ? t.trimmed : nil }

    private static let gate = WalletPattern("^(?:GATE\\s*)?([A-Z]?)\\s?([0-9OI]{1,3})([A-Z]?)(?![A-Z0-9:/])")
    static func gate(_ t: String) -> String? {
        guard let g = gate.first(t.trimmed), g[2].contains(where: \.isNumber) else { return nil }
        let n = digits(g[2]).drop { $0 == "0" }
        return n.isEmpty ? nil : g[1].uppercased() + String(n) + g[3].uppercased()
    }
    private static let terminal = WalletPattern("^(?:TERMINAL|T)?[\\s-]*(\\d[A-Z]?|[A-Z])(?![A-Z0-9:/])")
    static func terminal(_ t: String) -> String? { terminal.first(t.trimmed)?[1].uppercased() }
    private static let group = WalletPattern("^(?:GROUP|ZONE|GRP)?\\s*([A-Z]|\\d{1,2}|[A-Z]\\d)$")
    static func group(_ t: String) -> String? { group.first(t.trimmed)?[1].uppercased() }
    private static let sequence = WalletPattern("^#?\\s?0*([1-9]\\d{0,3})$")
    static func sequence(_ t: String) -> String? { sequence.first(t.trimmed)?[1] }

    private static let cabin = WalletPattern("^(?:[A-Z]|SL|CC|EC|EA|2S|[123][AE]|.*(?:ECONOMY|BUSINESS|FIRST|PREMIUM|STANDARD|SLEEPER|TIER|CHAIR CAR|ORDINARY|GREEN|RESERVED|SEATER|普通|グリーン|指定).*)$")
    static func cabin(_ t: String) -> String? { t.count <= 30 && cabin.hits(t.trimmed) ? t.trimmed : nil }

    /// words that stand where a code or a name could, and are neither
    private static let notValues: Set<String> = ["DETAIL", "DETAILS", "NUMBER", "STATUS", "TICKET", "SELECT", "FLIGHT", "ONLINE", "PLEASE", "RETURN", "CODE", "DATE", "TIME", "NAME", "SEAT", "GATE", "CLASS", "CHECK",
                                                 "BOARDING", "PASS", "PASSENGER", "BOOKING", "ECONOMY", "BUSINESS", "TERMINAL", "GROUP", "SERVICE", "TOTAL", "AMOUNT", "CHARGE", "CHARGES", "DEPARTURE", "ARRIVAL", "AGE", "SEX",
                                                 "GENDER", "ADULT", "ADULTS", "CHILD", "CONFIRMED", "INFORMATION", "POLICY", "RIGHTS", "NOTICE", "RECEIPT", "INVOICE", "AIRPORT", "TYPE", "NIGHTS", "NIGHT", "ROOM", "GUESTS", "PAID", "OPENED", "CLOSED", "OFFICE", "TRAVEL", "FAMILY"]
    private static let codeFirst = WalletPattern("^#?\\s?([A-Z0-9][A-Z0-9.-]{3,19})(?![A-Z0-9])")
    private static let tenDigits = WalletPattern("^(\\d{3})[\\s-]?(\\d{7})(?!\\d)")
    /// A booking code. One of letters alone is believed only at six long, as an airline's is.
    static func booking(_ t: String, stay: Bool) -> String? {
        let t = t.trimmed
        if let g = tenDigits.first(t) { return g[1] + g[2] }
        guard let code = codeFirst.first(t)?[1].trimmingCharacters(in: .punctuationCharacters), code == code.uppercased(), code.count >= 4, !notValues.contains(code) else { return nil }
        let hasDigit = code.contains(where: \.isNumber)
        if !hasDigit && code.count != 6 { return nil }
        if !days(code, today: "2026-01-01").isEmpty { return nil }
        return stay || (5...16).contains(code.count) && !code.contains(".") ? code : nil
    }
    private static let ticket = WalletPattern("^#?\\s?([A-Z]{0,4}[\\s-]?\\d[\\d -]{4,18}\\d|[A-Z0-9-]*\\d[A-Z0-9-]{3,})(?![A-Z0-9])")
    static func ticket(_ t: String) -> String? {
        guard let g = ticket.first(t.trimmed), g[1] == g[1].uppercased(), days(g[1], today: "2026-01-01").isEmpty else { return nil }
        return g[1].trimmed
    }

    private static let rowNumber = WalletPattern("^\\d{1,2}\\s*[.)]?\\s+(?=\\p{L})")
    private static let afterName = WalletPattern("(?:\\s{2,}|\\s+\\d|\\s*[(,|]|\\s*様).*$")
    static func name(_ t: String) -> String? {
        var t = t.trimmed
        if let h = rowNumber.all(t).first { t = (t as NSString).substring(from: h.range.length) }
        if let h = afterName.all(t).first { t = (t as NSString).substring(to: h.range.location) }
        t = t.trimmed
        guard (3...50).contains(t.count), let f = t.first, f.isLetter, t.allSatisfy({ $0.isLetter || " /.'’-".contains($0) }) else { return nil }
        let parts = WalletPlain.letters(t).split(separator: " ").map(String.init)
        guard parts.count <= 6, !parts.contains(where: notValues.contains) else { return nil }
        let isCJK = t.unicodeScalars.contains { (0x3040...0x9FFF).contains($0.value) }
        // one word alone is as likely a heading
        guard parts.count >= 2 || isCJK else { return nil }
        // a person's name has capitals: "of the hotel" is none
        guard isCJK || t.split(whereSeparator: { " /".contains($0) }).contains(where: { $0.first?.isUppercase == true && $0.count > 1 }) else { return nil }
        return t
    }

    private static let inBrackets = WalletPattern("[(\\[]([A-Z]{3})(?:[\\s,-][^)\\]]*)?[)\\]]")
    private static let alone = WalletPattern("^([A-Z]{3})(?:$|\\s*[-–,/|(]\\s*\\p{L}|\\s+\\p{Lu}[\\p{Ll}\\p{Lu}])")
    /// An airport's code in "Delhi (DEL)", "DEL", "DEL - Delhi". `known`: only one of the table's.
    static func airport(_ t: String, known: Bool) -> String? {
        for g in inBrackets.all(t).map(\.groups) where g[1] == g[1].uppercased() && (!known || WalletAirports.airport(g[1]) != nil) { return g[1] }
        if let g = alone.first(t.trimmed), g[1] == g[1].uppercased(), WalletAirports.airport(g[1]) != nil || (!known && t.trimmed.count == 3) { return g[1] }
        return nil
    }
    /// A station or a city: a few words that begin with a capital
    static func place(_ t: String) -> String? {
        let t = t.trimmed
        guard (2...40).contains(t.count), let f = t.first, f.isLetter, f.isUppercase || !f.isCased, !t.hasSuffix("."), !t.contains(":"), t.split(separator: " ").count <= 5 else { return nil }
        guard !WalletPlain.letters(t).split(separator: " ").contains(where: { $0 != "AIRPORT" && notValues.contains(String($0)) }) else { return nil }
        return days(t, today: "2026-01-01").isEmpty && times(t).isEmpty ? t : nil
    }
}

private extension Character { var isCased: Bool { isUppercase || isLowercase } }
