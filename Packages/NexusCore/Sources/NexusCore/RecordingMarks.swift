import Foundation

/// What a recording's line pins and what Accept says (the laptop's Recordings.tsx `marksOf` and `filesText`).
extension RecordingTrack {
    /// A moment as the page shows it: Claude's words on it (else what was heard), and its pin's picture.
    public struct MomentRow: Equatable, Sendable {
        public var at: Double
        public var kind: String
        public var text: String
        public var by: String?
        public var picture: String?
        public init(at: Double, kind: String, text: String, by: String? = nil, picture: String? = nil) {
            self.at = at; self.kind = kind; self.text = text; self.by = by; self.picture = picture
        }
    }

    /// Claude's moments with each one's pin (its picture, who pinned it); before Claude has read it, the pins with what was heard.
    public static func moments(_ pins: [Recordings.Pin], _ said: [Recordings.Moment]) -> [MomentRow] {
        if said.isEmpty {
            return pins.map { MomentRow(at: $0.at, kind: $0.kind, text: $0.said.map { "“\($0)”" } ?? "Pinned with the button", by: $0.by, picture: $0.picture) }
        }
        return said.map { s in
            let near = pins.filter { abs($0.at - s.at) < 5 }.min { abs($0.at - s.at) < abs($1.at - s.at) }
            return MomentRow(at: s.at, kind: s.kind, text: s.what, by: near?.by, picture: near?.picture)
        }
    }

    /// Every pin of a recording. `heard`: where a decision or an undated date was heard (`Index.heardAt`); one it doesn't hold has
    /// no pin. A task left out has none either. `day`: a date's words ("Fri 25 Dec").
    public static func marks(_ p: Recordings.Proposal?, moments: [MomentRow], pictures: [Recordings.Picture], heard: [String: Double],
                             day: (String) -> String = { $0 }) -> [Mark] {
        var out: [Mark] = []
        if let p {
            for (i, t) in p.tasks.enumerated() where t.take { if let at = t.at { out.append(Mark(id: "task:\(i)", kind: .task, at: at, label: "Task", text: t.title)) } }
            for (i, w) in p.waiting.enumerated() { if let at = w.at { out.append(Mark(id: "wait:\(i)", kind: .wait, at: at, label: "\(w.who) promised", text: w.title)) } }
            for (i, d) in p.decisions.enumerated() { if let at = heard[d] { out.append(Mark(id: "decision:\(i)", kind: .decision, at: at, label: "Decided", text: d)) } }
            for (i, d) in p.dates.enumerated() {
                if let at = d.at ?? heard[d.what] {
                    out.append(Mark(id: "date:\(i)", kind: .date, at: at, label: day(d.date) + (d.time.map { " \($0)" } ?? ""), text: d.what))
                }
            }
        }
        var shown: Set<String> = []
        for (i, m) in moments.enumerated() {
            if let f = m.picture { shown.insert(f) }
            out.append(Mark(id: "moment:\(i)", kind: .moment, at: m.at, label: Recordings.pinLabel(m.kind), text: m.text, moment: m.kind, picture: m.picture))
        }
        for (i, x) in pictures.enumerated() where !shown.contains(x.file) {
            out.append(Mark(id: "picture:\(i)", kind: .picture, at: x.at, label: "Picture", text: x.note ?? "", picture: x.file))
        }
        return out
    }

    /// The texts with no time of their own that `Index.heardAt` is asked about.
    public static func untimed(_ p: Recordings.Proposal?) -> [String] {
        (p?.decisions ?? []) + (p?.dates ?? []).filter { $0.at == nil }.map(\.what)
    }

    /// "Accept and add 2 tasks, 1 waiting on Ms Rivera and a notebook page": what Accept files. `subject`: it files under one.
    public static func acceptWords(_ p: Recordings.Proposal, subject: Bool) -> String {
        let tasks = p.tasks.filter(\.take).count
        let waits = p.waiting.filter(\.take)
        let who = Set(waits.map(\.who))
        var parts: [String] = []
        if tasks > 0 { parts.append("\(tasks) task\(tasks == 1 ? "" : "s")") }
        if !waits.isEmpty { parts.append("\(waits.count) waiting on \(who.count == 1 ? waits[0].who : "others")") }
        if subject, let c = p.classNotes {
            let cards = c.cards.filter(\.take).count
            if cards > 0 { parts.append("\(cards) card\(cards == 1 ? "" : "s")") }
            if p.takeTeaching && !c.teaching.isEmpty { parts.append("teaching notes") }
            if p.takeBoard { parts.append("a notebook page") }
        }
        guard let last = parts.last else { return "Accept" }
        return "Accept and add " + (parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last)
    }
}
