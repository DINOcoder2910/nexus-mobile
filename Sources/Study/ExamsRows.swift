import SwiftUI
import NexusCore

/// The list of one tab of Exams: the papers by month with the ones that have no day yet under them, the class tests, or the papers sat.
struct ExamsRows: View {
    let acts: ExamActs
    let tab: ExamsRows.Which
    let over: [ExamsPage.Of<ExamsPage.Exam>]
    let coming: [ExamsPage.Of<ExamsPage.Exam>]
    let tests: [ExamsPage.Of<ExamsPage.Test>]
    let sat: [ExamsPage.Of<ExamsPage.Sat>]
    let on: String?
    let wide: Bool
    /// a subject's own page (nil: nowhere to open it)
    let open: ((Screen) -> Void)?

    enum Which { case finals, tests, sat }

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    private var model: ExamsModel { acts.model }

    var body: some View {
        if model.subjects.isEmpty {
            EmptyNote(title: "No class subjects yet", detail: "Your class subjects show here, each with its exams.", icon: "graduationcap")
        } else {
            switch tab {
            case .finals: finals
            case .tests: classTests
            case .sat: papersSat
            }
        }
    }

    // MARK: finals

    @ViewBuilder private var finals: some View {
        if !over.isEmpty {
            ExamGroup(name: "How did it go?", count: over.count) { ForEach(over) { paper($0, over: true) } }
        }
        let months = ExamsPage.byMonth(coming, today: store.today) { $0.it.date }
        ForEach(months) { m in
            ExamGroup(name: m.name, count: m.rows.count, column: wide && m.id == months.first?.id && !model.forecast.isEmpty ? "How ready" : nil) {
                ForEach(m.rows) { paper($0, over: false) }
            }
        }
        let bare = ExamsPage.unplaced(model.subjects)
        if !bare.isEmpty {
            ExamGroup(name: "No day yet", count: bare.count) { ForEach(bare) { unplaced($0) } }
        }
    }

    private func paper(_ p: ExamsPage.Of<ExamsPage.Exam>, over: Bool) -> some View {
        let e = p.it
        return ExamRow(day: ExamsPage.dayShort(e.date), color: store.color(workstream: p.subject.id), name: p.subject.name, fact: ExamsPage.fact(e.paper, e.time),
                       middle: over ? .none : .ready(model.howReady(p.subject.id)), end: over ? "Say how" : ExamsPage.left(e.days), near: !over && e.days <= 3,
                       on: on == p.id, wide: wide) { acts.pick(.paper(p.id)) }
            .contextMenu { ExamPaperItems(acts: acts, p: p) }
            .accessibilityIdentifier("exam-row")
    }

    @ViewBuilder private func unplaced(_ s: ExamsPage.Subject) -> some View {
        if let f = s.found {
            ExamFoundRow(model: model, subject: s, found: f)
        } else {
            ExamRow(day: "", color: store.color(workstream: s.id), name: s.name, end: "Place it", faint: true, wide: wide) {
                acts.place(ExamRoad.fresh(ExamsPage.road(s, today: store.today)))
            }
            .contextMenu { subject(s) }
            .accessibilityIdentifier("exam-bare")
        }
    }

    @ViewBuilder private func subject(_ s: ExamsPage.Subject) -> some View {
        if let open {
            Button { open(.subject(s.id)) } label: { Label("Open \(s.name)", systemImage: "arrow.up.right.circle") }
        }
    }

    // MARK: tests

    @ViewBuilder private var classTests: some View {
        if tests.isEmpty {
            EmptyNote(title: "No class tests coming", detail: "A task with a deadline that is a test, such as “Chemistry quiz”, shows here with how ready you are for it.")
                .accessibilityIdentifier("tests-none")
        }
        let months = ExamsPage.byMonth(tests, today: store.today) { $0.it.date }
        ForEach(months) { m in
            ExamGroup(name: m.name, count: m.rows.count, column: wide && m.id == months.first?.id && !model.forecast.isEmpty ? "How ready" : nil) {
                ForEach(m.rows) { test($0) }
            }
        }
    }

    private func test(_ t: ExamsPage.Of<ExamsPage.Test>) -> some View {
        ExamRow(day: ExamsPage.dayShort(t.it.date), color: store.color(workstream: t.subject.id), name: t.it.title,
                fact: ExamsPage.fact(ExamsPage.plainName(t.subject.name), t.it.time), middle: .ready(model.howReady(t.subject.id)),
                end: ExamsPage.left(t.it.days), near: t.it.days <= 3, on: on == t.id, wide: wide) { acts.pick(.test(t.id)) }
            .contextMenu {
                if let task = store.task(t.id) { Button { store.open(task) } label: { Label("Open its task", systemImage: "arrow.up.right.square") } }
                subject(t.subject)
            }
            .accessibilityIdentifier("test-row")
    }

    // MARK: sat

    @ViewBuilder private var papersSat: some View {
        if sat.isEmpty {
            EmptyNote(title: "No paper sat yet", detail: "After a paper, how it went and its score stay here.").accessibilityIdentifier("sat-none")
        } else {
            let line = ExamsPage.satLine(sat)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(line.count).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text(line.how).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            .padding(.horizontal, space.colPad).padding(.top, space.partGap)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("exam-summary")
            ForEach(ExamsPage.byMonth(sat, today: store.today) { $0.it.date }) { m in
                ExamGroup(name: m.name, count: m.rows.count) { ForEach(m.rows) { was($0) } }
            }
        }
    }

    private func was(_ x: ExamsPage.Of<ExamsPage.Sat>) -> some View {
        ExamRow(day: ExamsPage.dayShort(x.it.date), color: store.color(workstream: x.subject.id), name: x.subject.name, fact: x.it.paper,
                middle: .words(x.it.felt == nil ? "Not noted" : "Went \(x.it.felt ?? "")", warn: x.it.felt == "badly"), end: x.it.score ?? "No score",
                on: on == x.id, wide: wide) { acts.pick(.sat(x.id)) }
            .contextMenu {
                ExamFeltItems(model: model, x: x.it)
                Divider()
                subject(x.subject)
            }
            .accessibilityIdentifier("exam-sat-row")
    }
}
