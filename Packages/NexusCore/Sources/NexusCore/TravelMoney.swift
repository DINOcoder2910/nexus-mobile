import Foundation

/// Travel's money (Dec 29 2026; Sources/Travel, and Go anywhere's "1000 yen"): the day's rates, turning one currency into another, and
/// reading a typed line. The laptop answers the same lines alike: nexus `dev/shared/currency-words.json`, whose "about" is the rules.
public enum TravelMoney {
    /// Units of each currency for one US dollar, and the day they are from.
    public struct Rates: Codable, Equatable, Sendable {
        /// "2026-12-29"
        public var day: String
        public var rates: [String: Double]
        /// when this device fetched them (seconds since 1970); nil for the ones that come with the app
        public var fetched: Double?
        public init(day: String, rates: [String: Double], fetched: Double? = nil) { self.day = day; self.rates = rates; self.fetched = fetched }

        /// Fetched again once the kept ones are 12 hours old (or the clock went back).
        public func old(now: Double) -> Bool {
            guard let f = fetched else { return true }
            return now - f > 12 * 3600 || f > now + 3600
        }
    }

    public struct Answer: Equatable, Sendable {
        public var amount: Double
        public var from: String
        public var to: String
        public var value: Double
    }

    /// The ones to pick first.
    public static let common = ["JPY", "INR", "USD", "EUR", "GBP", "AED", "SGD", "KRW"]
    public static let address = "https://open.er-api.com/v6/latest/USD"

    // MARK: rates

    /// The file kept here or that comes with the app: {day, rates}.
    public static func kept(_ data: Data) -> Rates? {
        guard let r = try? JSONDecoder().decode(Rates.self, from: data), usable(r.rates) else { return nil }
        return r
    }

    /// The service's answer; nil when it isn't one (a hotel's sign-in page, a service that is down).
    public static func fetched(_ data: Data, now: Double) -> Rates? {
        struct Reply: Decodable {
            var result: String
            var rates: [String: Double]
            var time_last_update_unix: Double
        }
        guard let r = try? JSONDecoder().decode(Reply.self, from: data), r.result == "success", usable(r.rates) else { return nil }
        let good = r.rates.filter { $0.value > 0 && $0.value.isFinite }
        return Rates(day: day(r.time_last_update_unix), rates: good, fetched: now)
    }

    private static func usable(_ r: [String: Double]) -> Bool { (r["USD"] ?? 0) > 0 && (r["JPY"] ?? 0) > 0 && (r["INR"] ?? 0) > 0 }

    private static func day(_ unix: Double) -> String {
        let f = formatter("yyyy-MM-dd")
        return f.string(from: Date(timeIntervalSince1970: unix))
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f
    }

    /// "2026-12-29" -> "29 Dec"
    public static func dayName(_ iso: String) -> String {
        guard let d = formatter("yyyy-MM-dd").date(from: iso) else { return iso }
        return formatter("d MMM").string(from: d)
    }

    // MARK: the sums

    /// No small coins in use: whole numbers.
    public static func decimals(_ code: String) -> Int { ["JPY", "KRW", "VND", "IDR"].contains(code) ? 0 : 2 }

    public static func rounded(_ x: Double, _ code: String) -> Double {
        let p: Double = decimals(code) == 0 ? 1 : 100
        return (x * p).rounded() / p
    }

    /// nil when a currency isn't known.
    public static func convert(_ amount: Double, from: String, to: String, _ rates: [String: Double]) -> Double? {
        guard let a = rates[from], let b = rates[to], a > 0, b > 0, amount.isFinite else { return nil }
        return rounded(amount / a * b, to)
    }

    /// The line under the two rows: "1 JPY = 0.5754 INR". Four figures that count, so a small rate isn't "0.01".
    public static func rateLine(from: String, to: String, _ rates: [String: Double]) -> String? {
        guard let a = rates[from], let b = rates[to], a > 0, b > 0 else { return nil }
        let r = b / a
        let places = r >= 1000 ? 0 : r >= 1 ? 2 : min(8, 3 - Int(log10(r).rounded(.down)))
        return "1 \(from) = \(grouped(r, places: places)) \(to)"
    }

    /// Amounts worth a look at a glance, in steps that suit the currency's size: 100 to 20,000 yen, 1 to 200 dollars.
    public static func rounds(_ code: String, _ rates: [String: Double]) -> [Double] {
        let r = rates[code] ?? 1
        let unit = max(1, pow(10, log10(max(r, 0.0001)).rounded(.down)))
        return [1, 3, 5, 10, 20, 50, 100, 200].map { $0 * unit }
    }

    // MARK: words

    /// "8,690", "575.38"; a whole number without its ".00"; rupees in lakhs (12,34,567).
    public static func written(_ x: Double, _ code: String) -> String {
        let r = rounded(x, code)
        return grouped(r, places: r == r.rounded() ? 0 : decimals(code), lakhs: code == "INR")
    }

    private static func grouped(_ x: Double, places: Int, lakhs: Bool = false) -> String {
        let s = String(format: "%.\(places)f", abs(x))
        let parts = s.split(separator: ".", maxSplits: 1)
        var whole = ""
        for (k, c) in parts[0].reversed().enumerated() {
            if lakhs ? (k >= 3 && k % 2 == 1) : (k > 0 && k % 3 == 0) { whole.append(",") }
            whole.append(c)
        }
        let front = String(whole.reversed())
        return (x < 0 ? "-" : "") + front + (parts.count > 1 ? "." + parts[1] : "")
    }

    private static let signs = ["JPY": "¥", "INR": "₹", "USD": "$", "EUR": "€", "GBP": "£", "KRW": "₩"]

    /// "¥1,000", "AED 20"
    public static func money(_ x: Double, _ code: String) -> String { (signs[code] ?? code + " ") + written(x, code) }

    /// "Japanese Yen"
    public static func name(_ code: String) -> String {
        Locale(identifier: "en_US").localizedString(forCurrencyCode: code) ?? code
    }

    /// What was typed in an amount's box; nil when it isn't a number. A comma alone is what a European keyboard has for the point.
    public static func amount(_ typed: String) -> Double? {
        var t = typed.filter { !$0.isWhitespace }
        let commas = t.filter { $0 == "," }.count
        if commas == 1, !t.contains("."), let at = t.firstIndex(of: ","), t.distance(from: at, to: t.endIndex) < 4 {
            t.replaceSubrange(at...at, with: ".")
        }
        t.removeAll { $0 == "," }
        guard !t.isEmpty, t.allSatisfy({ ("0"..."9").contains($0) || $0 == "." }), let x = Double(t), x.isFinite, x < 1e15 else { return nil }
        return x
    }

    /// The codes to pick from: the common ones, then the rest by name; with words, only what they name.
    public static func pick(_ words: String, _ rates: [String: Double]) -> [String] {
        let first = common.filter { rates[$0] != nil }
        let others: [String] = rates.keys.filter { !common.contains($0) }
        var names: [String: String] = [:]
        for c in others { names[c] = name(c) }
        let rest: [String] = others.sorted { (names[$0] ?? "", $0) < (names[$1] ?? "", $1) }
        let all: [String] = first + rest
        let q = words.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return all }
        let named = currency(q).map(\.code)
        return all.filter { $0 == named || $0.lowercased().hasPrefix(q) || name($0).lowercased().contains(q) }
    }

    // MARK: a typed line

    /// How a currency was written: a code alone ("cad") needs a second currency beside it, a sign or a name doesn't.
    private struct Word { var code: String; var alone: Bool }

    private static let named: [String: String] = [
        "yen": "JPY", "円": "JPY", "rupee": "INR", "rupees": "INR", "rs": "INR", "rs.": "INR",
        "dollar": "USD", "dollars": "USD", "buck": "USD", "bucks": "USD", "euro": "EUR", "euros": "EUR",
        "pound": "GBP", "pounds": "GBP", "quid": "GBP", "dirham": "AED", "dirhams": "AED", "won": "KRW",
        "yuan": "CNY", "rmb": "CNY", "baht": "THB",
    ]
    private static let marks: [Character: String] = ["¥": "JPY", "￥": "JPY", "₹": "INR", "$": "USD", "€": "EUR", "£": "GBP", "₩": "KRW"]

    private static func currency(_ w: String) -> Word? {
        if w.count == 1, let c = w.first, let code = marks[c] { return Word(code: code, alone: true) }
        if let code = named[w] { return Word(code: code, alone: w != "pound" && w != "pounds") }
        guard w.count == 3, w.allSatisfy({ ("a"..."z").contains($0) }) else { return nil }
        return Word(code: w.uppercased(), alone: ["usd", "eur", "gbp", "jpy"].contains(w))
    }

    /// "1000 yen", "5000 rupees in yen", "₹5000 to ¥": its answer, nil for any other line.
    public static func line(_ typed: String, home: String = "INR", rates: [String: Double]) -> Answer? {
        guard typed.count <= 60 else { return nil }
        // signs and "=" stand as words of their own
        var spaced = ""
        for c in typed.lowercased() {
            if marks[c] != nil || c == "=" || c == "円" { spaced += " \(c) " } else { spaced.append(c) }
        }
        var words = spaced.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return nil }

        var first: Word?
        if let c = currency(words[0]) {
            first = c
            words.removeFirst()
        } else if words[0].hasPrefix("rs"), let at = words[0].firstIndex(where: \.isNumber) {
            // "rs5000", "rs.5000"
            guard let c = currency(String(words[0][..<at])) else { return nil }
            first = c
            words[0] = String(words[0][at...])
        }
        guard let head = words.first else { return nil }
        words.removeFirst()

        // the amount, with k or m and a currency written against it ("10k", "100jpy")
        let digits = String(head.prefix { ("0"..."9").contains($0) || $0 == "," || $0 == "." })
        var tail = String(head.dropFirst(digits.count))
        guard digits.first != ",", var amount = Double(digits.replacingOccurrences(of: ",", with: "")) else { return nil }
        if tail == "k" { amount *= 1000; tail = "" } else if tail == "m" { amount *= 1_000_000; tail = "" }
        if !tail.isEmpty { words.insert(tail, at: 0) }

        if first == nil {
            guard let w = words.first, let c = currency(w) else { return nil }
            first = c
            words.removeFirst()
        }
        guard let from = first else { return nil }
        if words.isEmpty {
            guard from.alone, from.code != home else { return nil }
            return answer(amount, from.code, home, rates)
        }
        if ["to", "in", "into", "="].contains(words[0]) { words.removeFirst() }
        guard words.count == 1, let to = currency(words[0]) else { return nil }
        return answer(amount, from.code, to.code, rates)
    }

    private static func answer(_ amount: Double, _ from: String, _ to: String, _ rates: [String: Double]) -> Answer? {
        guard let v = convert(amount, from: from, to: to, rates) else { return nil }
        return Answer(amount: amount, from: from, to: to, value: v)
    }
}
