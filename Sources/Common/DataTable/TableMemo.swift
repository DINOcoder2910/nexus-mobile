import SwiftUI
import NexusCore

/// A line of the table look. `over`: a heading and the ones above it, the outermost first.
struct TableGridLine<Row: Identifiable>: Identifiable where Row.ID == String {
    let id: String
    let line: TableLine<Row>
    var over: [TableSection<Row>] = []

    static func all(_ lines: [TableLine<Row>]) -> [TableGridLine] {
        var over: [TableSection<Row>] = []
        return lines.map { l in
            switch l {
            case .heading(let g, _):
                over = Array(over.prefix(g.level)) + [g]
                return TableGridLine(id: "g:" + g.key, line: l, over: over)
            case .row(let r, _): return TableGridLine(id: "r:\(over.last?.key ?? "")/\(r.id)", line: l)
            }
        }
    }
}

/// The answer kept until something in it changes: a thousand rows aren't sorted again for every redraw. A long list of a page with
/// `more` is worked out off the main thread, and what was there stays until the new answer has come.
@MainActor @Observable
final class TableMemo<Row: Identifiable & Equatable> where Row.ID == String {
    struct Answer {
        let shown: TableShown<Row>, ctx: TableContext<Row>, hiding: TableHiding?
        let lines: [TableGridLine<Row>]
        /// how many rows, one under two headings counted once
        let count: Int
        /// the columns look, where the view has it
        var placed: TablePlaces<Row>?
        /// the first answer is still being worked out
        var waiting = false
    }
    /// What the columns say besides their ids: a choice with another name or colour is another table.
    private struct Head: Equatable { let id: String, name: String, kind: TableKind, options: [TableOption]? }
    private struct Asked: Equatable { let rows: [Row], look: TableLook, q: String, today: String, heads: [Head], turn: Int }
    /// carried to another thread and only read there
    /// (`all`: asked of the page beforehand, on its own thread)
    private struct Job: @unchecked Sendable { let spec: TableSpec<Row>, asked: Asked; var by: String?, all = false }
    private struct Done: @unchecked Sendable { let answer: Answer }

    private var turn = 0
    @ObservationIgnored private var asked: Asked?
    @ObservationIgnored private var answer: Answer?
    @ObservationIgnored private var job: Task<Void, Never>?

    /// `now`: the whole answer at once, however long the list.
    func answer(_ spec: TableSpec<Row>, _ rows: [Row], _ look: TableLook, _ q: String, now: Bool = false) -> Answer {
        _ = turn
        let new = Asked(rows: rows, look: look, q: q, today: Days.today(), heads: spec.columns.map { Head(id: $0.id, name: $0.name, kind: $0.kind, options: $0.options) }, turn: spec.more?.turn ?? 0)
        if let answer, asked == new { return answer }
        asked = new
        job?.cancel()
        var work = Job(spec: spec, asked: new)
        if look.layout == "board", let more = spec.more, let by = TableRules.placedBy(look, spec.columns, usual: more.usualBy) { (work.by, work.all) = (by.id, more.moves(by)) }
        let told = work
        if now || spec.more == nil || rows.count < 500 {
            let a = Self.work(told)
            answer = a
            return a
        }
        job = Task { [weak self] in
            let done = await Task.detached(priority: .userInitiated) { Done(answer: Self.work(told)) }.value
            guard !Task.isCancelled, let self else { return }
            self.answer = done.answer
            self.turn += 1
        }
        if let answer { return answer }
        let none = Self.work(Job(spec: spec, asked: Asked(rows: [], look: look, q: "", today: new.today, heads: [], turn: 0)))
        answer = Answer(shown: none.shown, ctx: none.ctx, hiding: nil, lines: [], count: 0, placed: nil, waiting: true)
        return answer ?? none
    }

    nonisolated private static func work(_ job: Job) -> Answer {
        let spec = job.spec, rows = job.asked.rows, look = job.asked.look, q = job.asked.q, today = job.asked.today
        let ctx = TableRules.ready(spec.columns, rows, today: today, day: TableDay.words(today: today))
        let some = !q.trimmingCharacters(in: .whitespaces).isEmpty, own = some ? spec.find : nil
        let from = own.map { f in rows.filter { f($0, q) } } ?? rows, words = own == nil ? q : ""
        let shown = TableRules.look(from, look, ctx, q: words)
        var hiding: TableHiding?
        if shown.rows.isEmpty {
            let without = own != nil && !TableRules.look(rows, look, ctx).rows.isEmpty
            hiding = without ? .search : from.isEmpty && !rows.isEmpty ? .all : TableRules.hiding(from, look, ctx, q: words)
        }
        let placed = job.by.flatMap { TableRules.placed(shown.rows, by: $0, all: job.all, ctx) }
        return Answer(shown: shown, ctx: ctx, hiding: hiding, lines: TableGridLine.all(shown.lines), count: Set(shown.rows.map(\.id)).count, placed: placed)
    }
}
