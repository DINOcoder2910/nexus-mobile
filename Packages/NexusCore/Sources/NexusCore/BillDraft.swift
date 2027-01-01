import Foundation

/// A quote or an invoice while it is written (the editor sheet of Money › Invoices): the words as typed, the sums they make, what is
/// still wrong with them, and what `billSave` gets.
public struct BillDraft: Equatable, Sendable {
    public struct Line: Equatable, Sendable, Identifiable {
        public let id: Int
        public var what = "", qty = "1", price = ""
        public init(id: Int) { self.id = id }
        var isEmpty: Bool { Bills.trim(what).isEmpty && Bills.trim(price).isEmpty }
    }

    /// nil: a new one
    public let id: String?
    public var kind: Bills.Kind
    public var to = Bills.Party()
    public var title = ""
    public var lines: [Line] = [Line(id: 0)]
    public var currency: String
    public var date: String
    /// "": no day to pay by
    public var due: String
    public var discount = ""
    public var taxLabel = ""
    public var taxPercent = ""
    public var note = ""
    public var payLink = ""
    /// the keyboard's decimal mark
    let point: String

    public init(new kind: Bills.Kind, _ page: Bills.Page?, today: String, point: String) {
        id = nil
        self.kind = kind
        self.point = point
        let usual = page?.currency ?? ""
        currency = usual.isEmpty ? "INR" : usual
        date = today
        due = Days.add(today, kind == .quote ? page?.validDays ?? 30 : page?.days ?? 14)
        note = page?.note ?? ""
    }

    public init(_ b: Bills.Bill, point: String) {
        id = b.id
        kind = b.kind
        self.point = point
        to = b.to
        title = b.title
        lines = b.items.enumerated().map { i, x in
            var l = Line(id: i)
            l.what = x.what
            l.qty = Bills.field(x.qty, point: point)
            l.price = Bills.field(x.price, point: point)
            return l
        }
        if lines.isEmpty { lines = [Line(id: 0)] }
        currency = b.currency
        date = b.date
        due = b.due
        discount = b.discount > 0 ? Bills.field(b.discount, point: point) : ""
        taxLabel = b.taxLabel
        taxPercent = b.taxPercent > 0 ? Bills.field(b.taxPercent, point: point) : ""
        note = b.note
        payLink = b.payLink
    }

    public mutating func addLine() { lines.append(Line(id: (lines.map(\.id).max() ?? 0) + 1)) }
    public mutating func removeLine(_ id: Int) {
        lines.removeAll { $0.id == id }
        if lines.isEmpty { addLine() }
    }

    private func number(_ t: String) -> Decimal? { Bills.typed(t, point: point) }
    private func item(_ l: Line) -> Bills.Item { .init(what: Bills.trim(l.what), qty: number(l.qty) ?? 0, price: number(l.price) ?? 0) }
    private var filled: [Line] { lines.filter { !$0.isEmpty } }

    /// what one line comes to, nil while it isn't a sum
    public func worth(_ l: Line) -> Decimal? {
        guard let q = number(l.qty), let p = number(l.price) else { return nil }
        return Bills.rounded(q * p, currency)
    }

    public var sums: Bills.Sums {
        Bills.sums(filled.map { item($0) }, discount: number(discount) ?? 0, percent: number(taxPercent) ?? 0, currency)
    }

    /// What has to be put right before it can be kept, in words; nil when it can.
    public var problem: String? {
        if Bills.trim(to.name).isEmpty && Bills.trim(to.company).isEmpty { return "Say who it is for." }
        if !Bills.isCode(currency) { return "A currency is three letters, like USD." }
        for l in filled {
            let name = Bills.trim(l.what).isEmpty ? "a line" : "“\(Bills.trim(l.what))”"
            if (number(l.qty) ?? 0) == 0 { return "How many of \(name)? Type a number." }
            guard let price = number(l.price) else { return "Type a price for \(name)." }
            if Bills.tooFine(price, currency) { return fine("The price of \(name)") }
            if Bills.trim(l.what).isEmpty { return "Say what the \(Bills.money(price, currency)) is for." }
        }
        if !Bills.trim(discount).isEmpty && number(discount) == nil { return "The discount is an amount, like 500." }
        if let off = number(discount) {
            if Bills.tooFine(off, currency) { return fine("The discount") }
            if off > sums.sub { return "The discount is more than it all comes to." }
        }
        if !Bills.trim(taxPercent).isEmpty && (number(taxPercent) ?? 101) > 100 { return "The tax is a percent, like 18." }
        if !due.isEmpty && due < date { return kind == .quote ? "It runs out before its own date." : "The day to pay by is before its own date." }
        let link = Bills.trim(payLink)
        if !link.isEmpty && !link.hasPrefix("https://") { return "The payment link starts with https://" }
        return nil
    }

    private func fine(_ what: String) -> String {
        Bills.places(currency) == 0 ? "\(what) has decimals, and \(currency) has none." : "\(what) has more than two decimals."
    }

    /// `billSave`'s fields: all that is filled in for a new one, only what changed (cleared ones as null) for one that was there.
    public func args(was: BillDraft?) -> [(String, JSONValue)] {
        let old = id == nil ? nil : was
        var out: [(String, JSONValue)] = []
        if let id { out.append(("id", .string(id))) } else { out.append(("kind", .string(kind.rawValue))) }
        func put(_ key: String, _ value: JSONValue, _ before: JSONValue?) {
            if let before { if before != value { out.append((key, value)) } } else if value != .null { out.append((key, value)) }
        }
        put("to", to.trimmed.json, old?.to.trimmed.json)
        put("currency", .string(currency.uppercased()), old.map { .string($0.currency.uppercased()) })
        put("title", Bills.orNull(title), old.map { Bills.orNull($0.title) })
        put("items", itemsJson, old?.itemsJson)
        put("discount", amount(discount), old.map { $0.amount($0.discount) })
        put("tax", taxJson, old?.taxJson)
        put("date", .string(date), old.map { .string($0.date) })
        put("due", Bills.orNull(due), old.map { Bills.orNull($0.due) })
        put("note", Bills.orNull(note), old.map { Bills.orNull($0.note) })
        put("payLink", Bills.orNull(payLink), old.map { Bills.orNull($0.payLink) })
        // "no day" and "no note" have to be said for a new one, or the usual ones are filled in
        if id == nil {
            if due.isEmpty { out.append(("due", .null)) }
            if Bills.trim(note).isEmpty { out.append(("note", .null)) }
        }
        return out
    }

    private func amount(_ t: String) -> JSONValue {
        guard let n = number(t), n > 0 else { return .null }
        return Bills.json(n)
    }
    private var itemsJson: JSONValue {
        .array(filled.map { l in
            let x = item(l)
            return .object([("what", .string(x.what)), ("qty", Bills.json(x.qty)), ("price", Bills.json(x.price))])
        })
    }
    private var taxJson: JSONValue {
        guard let n = number(taxPercent), n > 0 else { return .null }
        let label = Bills.trim(taxLabel)
        return .object([("label", .string(label.isEmpty ? "Tax" : label)), ("percent", Bills.json(n))])
    }
}
