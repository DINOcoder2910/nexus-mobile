import Foundation

/// Invoices and quotes (Money › Invoices; nexus docs/data-format.md "Invoices and quotes", backend `bills.rs` through SharedBackend):
/// what `bills` answers, the order and words of the rows, the next step of each, and the editor's draft with its sums worked out on
/// the device by the backend's own rule (each line, the tax: rounded half up in the currency's smallest unit). No screen here.
public enum Bills {
    public enum Kind: String, Sendable, CaseIterable {
        case quote, invoice
        public var word: String { self == .quote ? "Quote" : "Invoice" }
    }

    /// Who a bill is from: his own details, printed on every one.
    public struct From: Equatable, Sendable {
        public var name = "", trading = "", address = "", email = "", phone = "", taxId = ""
        public init() {}
        public init(_ v: JSONValue?) {
            let v = v ?? .null
            name = Bills.text(v, "name"); trading = Bills.text(v, "trading"); address = Bills.text(v, "address")
            email = Bills.text(v, "email"); phone = Bills.text(v, "phone"); taxId = Bills.text(v, "taxId")
        }
        fileprivate var fields: [(String, String)] {
            [("name", name), ("trading", trading), ("address", address), ("email", email), ("phone", phone), ("taxId", taxId)]
        }
        /// only what was changed (`billSetup` takes it key by key), a cleared one as null
        public func changes(from was: From) -> [(String, JSONValue)] {
            zip(fields, was.fields).filter { Bills.trim($0.0.1) != $0.1.1 }.map { now, _ in (now.0, Bills.orNull(now.1)) }
        }
    }

    /// One way a customer can pay.
    public struct Pay: Equatable, Sendable, Identifiable {
        public var id: String
        /// upi, bank, link
        public var kind: String
        public var label = "", currency = "", upi = "", payee = "", lines = "", link = ""

        public init(id: String, kind: String) { self.id = id; self.kind = kind }
        public init(_ v: JSONValue) {
            id = Bills.text(v, "id"); kind = Bills.text(v, "kind")
            label = Bills.text(v, "label"); currency = Bills.text(v, "currency"); upi = Bills.text(v, "upi"); payee = Bills.text(v, "payee")
            link = Bills.text(v, "link")
            lines = v["lines"]?.array.map { $0.compactMap(\.string).joined(separator: "\n") } ?? Bills.text(v, "lines")
        }

        public static func word(_ kind: String) -> String { ["upi": "UPI", "bank": "Bank account", "link": "Payment link"][kind] ?? kind }
        /// what it can't do without
        public var missing: String? {
            switch kind {
            case "upi": return Bills.trim(upi).contains("@") ? nil : "Type the UPI id, like name@bank."
            case "bank": return Bills.trim(lines).isEmpty ? "Type the account's details." : nil
            default: return Bills.trim(link).hasPrefix("https://") ? nil : "The link starts with https://"
            }
        }
        public var json: JSONValue {
            var o: [(String, JSONValue)] = [("id", .string(id)), ("kind", .string(kind))]
            let own: [(String, String)] = kind == "upi" ? [("upi", upi), ("payee", payee)] : kind == "bank" ? [("lines", lines)] : [("link", link)]
            for (k, t) in [("label", label), ("currency", currency)] + own where !Bills.trim(t).isEmpty { o.append((k, .string(Bills.trim(t)))) }
            return .object(o)
        }
        /// an id no other way has
        public static func newId(_ kind: String, beside list: [Pay]) -> String {
            var n = 1
            while list.contains(where: { $0.id == (n == 1 ? kind : "\(kind)-\(n)") }) { n += 1 }
            return n == 1 ? kind : "\(kind)-\(n)"
        }
    }

    public struct Party: Equatable, Hashable, Sendable {
        public var name = "", company = "", email = "", address = ""
        public init() {}
        public init(_ v: JSONValue?) {
            let v = v ?? .null
            name = Bills.text(v, "name"); company = Bills.text(v, "company"); email = Bills.text(v, "email"); address = Bills.text(v, "address")
        }
        var trimmed: Party {
            var p = self
            p.name = Bills.trim(name); p.company = Bills.trim(company); p.email = Bills.trim(email); p.address = Bills.trim(address)
            return p
        }
        var json: JSONValue {
            let all: [(String, String)] = [("name", name), ("company", company), ("email", email), ("address", address)]
            return .object(all.map { ($0.0, Bills.orNull($0.1)) })
        }
    }

    public struct Item: Equatable, Hashable, Sendable {
        public var what: String
        public var qty: Decimal
        public var price: Decimal
        public init(what: String, qty: Decimal, price: Decimal) { self.what = what; self.qty = qty; self.price = price }
    }

    public struct Payment: Equatable, Hashable, Sendable, Identifiable {
        public let id: String
        public let day: String
        public let amount: Decimal
        public let fee: Decimal
    }

    public struct Bill: Equatable, Hashable, Sendable, Identifiable {
        public let id: String
        public let kind: Kind
        public let number: String
        public let state: String
        /// what the day and the payments make of `state`: part, paid, overdue, lapsed, invoiced too
        public let status: String
        public let to: Party
        /// the customer's name to show
        public let who: String
        public let currency: String
        public let title: String
        public let items: [Item]
        public let discount: Decimal
        public let taxLabel: String
        public let taxPercent: Decimal
        public let date: String
        public let due: String
        public let note: String
        public let payLink: String
        /// the quote it was made from
        public let quote: String
        public let payments: [Payment]
        public let sub: Decimal, off: Decimal, taxed: Decimal, total: Decimal, paid: Decimal, left: Decimal
        /// days over
        public let late: Int
        public let pdf: String?
        public let pdfOld: Bool

        public init?(_ v: JSONValue) {
            let id = Bills.text(v, "id")
            guard !id.isEmpty else { return nil }
            self.id = id
            kind = Kind(rawValue: Bills.text(v, "kind")) ?? .invoice
            number = Bills.text(v, "number"); state = Bills.text(v, "state")
            let status = Bills.text(v, "status")
            self.status = status.isEmpty ? state : status
            to = Party(v["to"])
            let who = Bills.text(v, "who")
            self.who = who.isEmpty ? (to.company.isEmpty ? to.name : to.company) : who
            let cur = Bills.text(v, "currency")
            currency = cur.isEmpty ? "INR" : cur
            title = Bills.text(v, "title")
            items = (v["items"]?.array ?? []).map { x in
                Item(what: Bills.text(x, "what"), qty: Bills.amount(x["qty"]) ?? 1, price: Bills.amount(x["price"]) ?? 0)
            }
            discount = Bills.amount(v["discount"]) ?? 0
            taxLabel = Bills.text(v["tax"] ?? .null, "label"); taxPercent = Bills.amount(v["tax"]?["percent"]) ?? 0
            date = Bills.text(v, "date"); due = Bills.text(v, "due"); note = Bills.text(v, "note")
            payLink = Bills.text(v, "payLink"); quote = Bills.text(v, "quote")
            payments = (v["payments"]?.array ?? []).map { p in
                Payment(id: Bills.text(p, "id"), day: Bills.text(p, "day"), amount: Bills.amount(p["amount"]) ?? 0, fee: Bills.amount(p["fee"]) ?? 0)
            }
            sub = Bills.amount(v["sub"]) ?? 0; off = Bills.amount(v["off"]) ?? 0; taxed = Bills.amount(v["taxed"]) ?? 0
            total = Bills.amount(v["total"]) ?? 0; paid = Bills.amount(v["paid"]) ?? 0; left = Bills.amount(v["left"]) ?? 0
            late = v["late"]?.number.map { Int($0) } ?? 0
            let pdf = Bills.text(v, "pdf")
            self.pdf = pdf.isEmpty ? nil : pdf
            pdfOld = v["pdfOld"]?.bool ?? false
        }
    }

    public struct Sum: Equatable, Sendable {
        public let currency: String
        public let amount: Decimal
        public init(_ currency: String, _ amount: Decimal) { self.currency = currency; self.amount = amount }
    }

    /// Someone who said yes, or a brand that is talking, with no quote or invoice yet.
    public struct Ready: Equatable, Sendable, Identifiable {
        public let email: String, brand: String, who: String, said: String
        public var id: String { email.isEmpty ? "brand-" + brand : "email-" + email }
        init(_ v: JSONValue) {
            email = Bills.text(v, "email"); brand = Bills.text(v, "brand"); who = Bills.text(v, "who"); said = Bills.text(v, "said")
        }
        /// what `billSave` fills the new one in from
        public var source: [(String, JSONValue)] {
            [("email", email), ("brand", brand)].filter { !$0.1.isEmpty }.map { ($0.0, .string($0.1)) }
        }
    }

    /// The whole answer of `bills`.
    public struct Page: Equatable, Sendable {
        public let from: From
        public let pay: [Pay]
        public let currency: String
        public let days: Int
        public let validDays: Int
        public let note: String
        public let bills: [Bill]
        public let owed: [Sum], overdue: [Sum], paidYear: [Sum]
        public let ready: [Ready]
        /// why the file couldn't be read
        public let broken: String?

        public init(_ v: JSONValue) {
            from = From(v["from"])
            pay = (v["pay"]?.array ?? []).map { Pay($0) }
            let usual = v["usual"] ?? .null
            currency = Bills.text(usual, "currency")
            days = usual["days"]?.number.map { Int($0) } ?? 14
            validDays = usual["validDays"]?.number.map { Int($0) } ?? 30
            note = Bills.text(usual, "note")
            bills = (v["bills"]?.array ?? []).compactMap { Bill($0) }
            func sums(_ k: String) -> [Sum] {
                (v[k]?.object ?? []).compactMap { cur, n in Bills.amount(n).flatMap { $0 > 0 ? Sum(cur, $0) : nil } }
            }
            owed = sums("owed"); overdue = sums("overdue"); paidYear = sums("paidYear")
            ready = (v["ready"]?.array ?? []).map { Ready($0) }
            broken = v["broken"]?.string
        }

        /// a way to be paid that prints on a bill in this currency
        public func canBePaid(in cur: String) -> Bool {
            pay.contains { ($0.currency.isEmpty || $0.currency == cur) && ($0.kind != "upi" || cur == "INR") }
        }
    }

    // MARK: rows

    /// What is still going on first (late, the longest first; to be paid, by its day; quotes with someone, the ones that said yes
    /// first; drafts), and what is settled, newest first, for the fold.
    public static func rows(_ bills: [Bill]) -> (open: [Bill], settled: [Bill]) {
        var groups: [[Bill]] = [[], [], [], [], []]
        var settled: [Bill] = []
        for b in bills {
            switch b.status {
            case "overdue": groups[0].append(b)
            case "part": groups[1].append(b)
            case "sent": groups[b.kind == .invoice ? 1 : 3].append(b)
            case "accepted": groups[2].append(b)
            case "draft": groups[4].append(b)
            default: settled.append(b)
            }
        }
        func byDay(_ list: [Bill]) -> [Bill] {
            // one with no day comes after those that have one; the same day keeps the newest first
            let keyed = list.enumerated().map { ($0.offset, $0.element.due.isEmpty ? "9999" : $0.element.due, $0.element) }
            return keyed.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }.map { $0.2 }
        }
        let open = byDay(groups[0]) + byDay(groups[1]) + groups[2] + byDay(groups[3]) + groups[4]
        return (open, settled)
    }

    /// "4 Jan", with its year once that is another one and half a year off
    public static func day(_ iso: String, today: String) -> String {
        guard Days.isIso(iso) else { return iso }
        let short = String(Days.label(iso).dropFirst(4))
        let far = iso.prefix(4) != today.prefix(4) && abs(Days.between(iso, today)) > 180
        return far ? "\(short) \(iso.prefix(4))" : short
    }

    /// Where a bill stands, in a few words.
    public static func status(_ b: Bill, today: String) -> String {
        switch b.status {
        case "draft": return "Draft"
        case "sent":
            guard b.kind == .invoice, !b.due.isEmpty else { return "Sent" }
            return b.due == today ? "Due today" : "Due \(day(b.due, today: today))"
        case "part": return "\(money(b.paid, b.currency)) of \(money(b.total, b.currency)) paid"
        case "paid":
            let last = b.payments.map(\.day).max() ?? ""
            return last.isEmpty ? "Paid" : "Paid \(day(last, today: today))"
        case "overdue":
            let n = b.late > 0 ? b.late : max(1, Days.between(b.due, today))
            return n == 1 ? "1 day late" : "\(n) days late"
        case "accepted": return "Accepted"
        case "declined": return "Said no"
        case "lapsed": return b.due.isEmpty ? "Ran out" : "Ran out \(day(b.due, today: today))"
        case "invoiced": return "Invoice made"
        case "void": return "Void"
        default: return b.status
        }
    }

    /// The amount on a row: what is left of an invoice still to be paid, else all of it.
    public static func shown(_ b: Bill) -> String { money(["overdue", "part"].contains(b.status) ? b.left : b.total, b.currency) }

    /// "₹12,000 to come in, ₹4,000 of it late"; with nothing to come in, what came in this year; nil when there is neither.
    public static func facts(_ p: Page) -> String? {
        guard let owed = sums(p.owed) else {
            return sums(p.paidYear).map { "Nothing to come in. \($0) paid this year" }
        }
        guard let late = sums(p.overdue) else { return "\(owed) to come in" }
        return p.owed == p.overdue ? "\(owed) to come in, all of it late" : "\(owed) to come in, \(late) of it late"
    }

    /// The same in two, for the top of the page: the sum in large and what it is under it ("₹12,000", "to come in, ₹4,000 of it late").
    public static func headline(_ p: Page) -> (sum: String, says: String)? {
        guard let said = facts(p) else { return nil }
        guard let owed = sums(p.owed) else { return sums(p.paidYear).map { ($0, "paid this year, nothing to come in") } }
        return (owed, String(said.dropFirst(owed.count + 1)))
    }

    // MARK: what comes next

    public enum Step: Equatable, Sendable {
        case makePdf, markSent, answer, invoice, paid
        public var word: String {
            switch self {
            case .makePdf: return "Make the PDF"
            case .markSent: return "Mark as sent"
            case .answer: return "They said yes"
            case .invoice: return "Make the invoice"
            case .paid: return "Money came in"
            }
        }
    }

    /// The one main button of a bill's page; nil when nothing is left to do.
    public static func step(_ b: Bill) -> Step? {
        switch b.status {
        case "draft": return b.pdf == nil || b.pdfOld ? .makePdf : .markSent
        case "sent": return b.kind == .quote ? .answer : .paid
        case "lapsed": return .answer
        case "part", "overdue": return .paid
        case "accepted": return .invoice
        default: return nil
        }
    }

    /// Back to a draft: anything but one with money on it, or a quote whose invoice stands.
    public static func canReopen(_ b: Bill) -> Bool { b.state != "draft" && b.payments.isEmpty && b.status != "invoiced" }
    public static func canVoid(_ b: Bill) -> Bool { b.state != "void" && b.state != "draft" && b.payments.isEmpty && b.status != "invoiced" }

    /// which words `billWords` writes for it now
    public static func wordsFor(_ b: Bill) -> String { b.status == "overdue" ? "remind" : b.status == "paid" ? "thanks" : "send" }

    /// The letters a PDF can't print, as a line; nil when it prints them all.
    public static func missing(_ v: JSONValue?) -> String? {
        let list = v?.array?.compactMap(\.string) ?? v?.string.map { $0.map(String.init) } ?? []
        let letters = list.filter { !trim($0).isEmpty }
        guard !letters.isEmpty else { return nil }
        let some = letters.prefix(12).joined(separator: " ")
        return "The PDF can't print \(some)\(letters.count > 12 ? " and \(letters.count - 12) more" : ""). Write \(letters.count == 1 ? "it" : "them") another way."
    }

    // MARK: money

    /// currencies offered first; any other code can be typed
    public static let currencies = ["USD", "INR", "EUR", "GBP", "AUD", "CAD", "SGD", "AED"]
    /// digits after the point in a currency's smallest unit
    public static func places(_ cur: String) -> Int { ["JPY", "KRW", "VND"].contains(cur) ? 0 : 2 }

    public static func isCode(_ t: String) -> Bool { t.count == 3 && t.allSatisfy { $0.isASCII && $0.isLetter } }

    /// Half up, in the currency's smallest unit.
    public static func rounded(_ n: Decimal, _ cur: String) -> Decimal {
        var x = n, out = Decimal()
        NSDecimalRound(&out, &x, places(cur), .plain)
        return out
    }

    /// "₹1,50,000", "$12.50", "1,200 AUD", as Money in writes them.
    public static func money(_ n: Decimal, _ cur: String) -> String {
        let r = rounded(n, cur), cents = NSDecimalNumber(decimal: (r < 0 ? -r : r) * 100).intValue
        let whole = (r < 0 ? "-" : "") + MoneyMap.grouped(cents / 100, indian: cur == "INR"), part = cents % 100
        let text = part == 0 ? whole : whole + (part < 10 ? ".0\(part)" : ".\(part)")
        guard let sign = ["USD": "$", "EUR": "€", "GBP": "£", "INR": "₹", "JPY": "¥"][cur] else { return "\(text) \(cur)" }
        return sign + text
    }

    static func sums(_ list: [Sum]) -> String? {
        let parts = list.filter { $0.amount != 0 }.map { money($0.amount, $0.currency) }
        return parts.isEmpty ? nil : parts.joined(separator: " + ")
    }

    /// A number typed on a keyboard whose decimal key is `point` ("." or ","): "1,200.50", "1.200,50", "4,50", "₹ 500". Nil when it
    /// isn't one, or is below 0.
    public static func typed(_ text: String, point: String) -> Decimal? {
        var t = text.filter { !$0.isWhitespace && !"$₹€£'’".contains($0) }
        let mark: Character = point == "," ? "," : ".", other: Character = mark == "," ? "." : ","
        let others = t.filter { $0 == other }.count
        if others == 1, !t.contains(mark), let i = t.firstIndex(of: other) {
            // the other mark on its own is a decimal one unless three digits follow it ("1,200")
            let after = t.distance(from: i, to: t.endIndex) - 1
            if after != 3 || t[..<i] == "0" { t.replaceSubrange(i...i, with: String(mark)) }
        }
        t.removeAll { $0 == other }
        if mark != "." { t = t.replacingOccurrences(of: ",", with: ".") }
        guard t.contains(where: \.isNumber), t.count <= 16, t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              t.filter({ $0 == "." }).count <= 1 else { return nil }
        return Decimal(string: t, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// A number as a field shows it, ready to be typed on: no grouping, the keyboard's own decimal mark.
    public static func field(_ n: Decimal, point: String) -> String { plain(n).replacingOccurrences(of: ".", with: point == "," ? "," : ".") }

    /// whether an amount has more after its point than its currency does
    static func tooFine(_ n: Decimal, _ cur: String) -> Bool { rounded(n, cur) != n }

    static func plain(_ n: Decimal) -> String { NSDecimalNumber(decimal: n).description(withLocale: Locale(identifier: "en_US_POSIX")) }
    public static func json(_ n: Decimal) -> JSONValue { .number(Double(plain(n)) ?? 0) }

    /// an amount of the file, a number or one written by hand
    static func amount(_ v: JSONValue?) -> Decimal? {
        if let n = v?.number { return Decimal(string: "\(n)", locale: Locale(identifier: "en_US_POSIX")) }
        return v?.string.flatMap { typed($0, point: ".") }
    }

    // MARK: sums

    public struct Sums: Equatable, Sendable {
        public var lines: [Decimal]
        public var sub: Decimal
        public var off: Decimal
        public var taxed: Decimal
        public var total: Decimal
    }

    /// The backend's rule: each line rounded, the discount off their sum (never below nothing), the tax on what is left rounded.
    public static func sums(_ items: [Item], discount: Decimal, percent: Decimal, _ cur: String) -> Sums {
        let lines: [Decimal] = items.map { rounded($0.qty * $0.price, cur) }
        let sub: Decimal = lines.reduce(0, +)
        let off: Decimal = min(rounded(discount, cur), sub)
        let taxed: Decimal = rounded((sub - off) * percent / 100, cur)
        return Sums(lines: lines, sub: sub, off: off, taxed: taxed, total: sub - off + taxed)
    }

    // MARK: small things

    static func text(_ v: JSONValue, _ k: String) -> String {
        if let s = v[k]?.string { return s }
        // a number written bare (a phone, a tax id)
        return v[k]?.number.map { JSONValue.number($0).text } ?? ""
    }
    static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func orNull(_ s: String) -> JSONValue { trim(s).isEmpty ? .null : .string(trim(s)) }
}
