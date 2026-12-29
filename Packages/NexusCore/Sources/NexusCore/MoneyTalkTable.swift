import Foundation

/// Money's messages (emails, bids and talks) as rows of the one table (TableRules): what is asked of each and the views Messages opens
/// with, with the laptop's ids and choices (nexus `desktop/src/income/talktable.tsx`), so a view saved on one (views/money-messages.json)
/// says the same on the other. The rows come newest first, what isn't sent after them (MoneyTried.rows).
public enum MoneyTalkTable {
    public typealias Row = MoneyTried.Row

    /// what came of it, by its id, in the order the groups stand
    public static let backs: [(id: String, name: String)] = [("back", "Wrote back"), ("waiting", "Waiting for an answer"), ("unsent", "Not sent yet"), ("ended", "Finished")]

    /// a column's choices, from the rows themselves
    private static func named(_ l: [String]) -> [TableOption] {
        let all = Set(l.filter { !$0.isEmpty })
        return all.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.map { TableOption($0, $0) }
    }

    /// a price is in the words it was written in ("₹45,000"): its first number
    static func amount(_ price: String) -> Double? {
        var digits = ""
        for c in price where c != "," {
            if c.isASCII && c.isNumber { digits.append(c) } else if c == "." && !digits.isEmpty && !digits.contains(".") { digits.append(c) } else if !digits.isEmpty { break }
        }
        guard let n = Double(digits), n > 0 else { return nil }
        return n
    }

    public static func columns(_ rows: [Row]) -> [DataColumn<Row>] {
        typealias C = DataColumn<Row>
        func some(_ s: String?) -> TableValue {
            guard let s, !s.isEmpty else { return .none }
            return .text(s)
        }
        func day(_ s: String?) -> TableValue { some(s.map { String($0.prefix(10)) }) }
        var price = C("price", "Price", .number, none: "No price", width: 100, show: { $0.price }) { r in amount(r.price).map { .number($0) } ?? .none }
        price.say = { MoneyMap.rupees(Int($0.rounded())) }
        let answers = backs.map { TableOption($0.id, $0.name, mark: $0.id == "ended" ? "done" : nil) }
        let tones = [TableOption("good", "Good"), TableOption("out", "Out of office"), TableOption("none", "Nothing yet"), TableOption("no", "No"), TableOption("bad", "Failed")]
        let how = [TableOption("email", "Email"), TableOption("bid", "Bid"), TableOption("talk", "Call or chat")]
        let shown: [C] = [
            C("company", "Company", .text, width: 200) { some($0.who) },
            C("subject", "Subject", .text, width: 210) { some($0.subject) },
            C("idea", "Idea", .choice, options: named(rows.map(\.idea)), none: "No idea named", width: 180) { some($0.idea) },
            price,
            C("at", "Last message", .date, none: "Not sent", width: 130) { day($0.at) },
            C("said", "What happened", .choice, options: named(rows.map(\.said)), width: 170) { some($0.said) },
            // (searched and filtered by everything said on both sides; what shows is their newest)
            C("words", "Words", .text, width: 300, show: { $0.words }) { some($0.find) },
        ]
        let more: [C] = [
            C("back", "Answer", .choice, options: answers, hide: true, width: 150) { .text($0.back.rawValue) },
            C("tone", "How it went", .choice, options: tones, hide: true, width: 120) { .text($0.tone.rawValue) },
            C("person", "Person", .text, hide: true, width: 150) { some($0.email?.person) },
            C("to", "Address", .text, hide: true, width: 200) { some($0.email?.to) },
            C("by", "How", .choice, options: how, hide: true, width: 110) { .text($0.email != nil ? "email" : $0.bid != nil ? "bid" : "talk") },
            C("site", "Job site", .choice, options: named(rows.map { $0.bid?.site ?? "" }), none: "Not a job", hide: true, width: 130) { some($0.bid?.site) },
            C("closes", "Closes", .date, none: "No day", hide: true, width: 120) { day($0.bid?.closes) },
            C("offer", "Offer", .choice, options: named(rows.map { $0.email?.offer ?? "" }), none: "No offer", hide: true, width: 170) { some($0.email?.offer) },
            C("sent", "Sent", .date, none: "Not sent", hide: true, width: 110) { day($0.email?.sent ?? $0.bid?.sent) },
            C("planned", "Planned for", .date, none: "No day", hide: true, width: 120) { day($0.planned) },
            C("next", "Next step", .text, hide: true, width: 220) { some($0.email?.next) },
            C("due", "Next step due", .date, none: "No day", hide: true, width: 130) { day($0.email?.due) },
            C("messages", "Messages", .number, hide: true, width: 100) { r in r.email.map { .number(Double($0.talk.count)) } ?? .none },
        ]
        return shown + more
    }

    private static func only(_ back: String) -> TableLook {
        TableLook(filter: TableFilter(rules: [.one(TableCondition(col: "back", op: "any", v: .list([.text(back)])))]))
    }

    /// The views the page opens with, the laptop's: by what came of each, then one of them alone.
    public static let views: [(id: String, name: String, look: TableLook, empty: String?)] = [
        ("all", "By answer", TableLook(group: [TableGroup("back")]), nil),
        ("back", "Wrote back", only("back"), "Nobody has written back yet."),
        ("waiting", "Waiting", only("waiting"), "You are not waiting for an answer from anybody."),
        ("unsent", "Not sent", only("unsent"), "Everything written has been sent."),
    ]
}
