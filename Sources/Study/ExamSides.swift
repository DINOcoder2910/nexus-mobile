import SwiftUI
import NexusCore

/// What is at the side of Exams: the paper, test or sat paper he picked, or the calendar to place one.
enum ExamSide: Hashable {
    case paper(String), test(String), sat(String), place
}

/// What can be asked of the page from a row or the side.
struct ExamActs {
    let model: ExamsModel
    /// the calendar, with this paper ready (nil: whatever has no day yet)
    let place: (ExamRoad.Pick?) -> Void
    let pick: (ExamSide) -> Void
    let close: () -> Void
}

/// A paper's own actions: its ⋯, and a hold on its row.
struct ExamPaperItems: View {
    let acts: ExamActs
    let p: ExamsPage.Of<ExamsPage.Exam>
    @Environment(NexusStore.self) private var store
    @Environment(\.examGo) private var go

    var body: some View {
        let s = p.subject, e = p.it
        Button { go(.tool(s.id, "cram")) } label: { Label("Cram", systemImage: "lightbulb") }.accessibilityIdentifier("exam-cram")
        Button { go(.tool(s.id, "mistakes")) } label: { Label("Mistakes", systemImage: "arrow.uturn.backward") }
        Button { go(.study(s.id)) } label: { Label("Open \(s.name)", systemImage: "arrow.up.right.circle") }
        if let t = store.task(e.id) {
            Button { store.open(t) } label: { Label("Open its task", systemImage: "arrow.up.right.square") }.accessibilityIdentifier("exam-open-task")
        }
        Divider()
        Button { acts.place(ExamRoad.Pick(subject: s.id, id: e.id, paper: e.paper, time: e.time ?? "")) } label: { Label("Move it on the calendar", systemImage: "calendar") }
            .accessibilityIdentifier("exam-move")
        Button { acts.place(ExamRoad.fresh(ExamsPage.road(s, today: store.today))) } label: { Label("Another paper of \(ExamsPage.plainName(s.name))", systemImage: "plus") }
            .accessibilityIdentifier("exam-add-paper")
        if e.time != nil {
            Button { acts.model.change(s.id, e) { $0.time = nil } } label: { Label("No time", systemImage: "clock.badge.xmark") }
        }
        Divider()
        Button(role: .destructive) { acts.model.clear(s, e) } label: { Label("Take this exam away", systemImage: "xmark") }
            .accessibilityIdentifier("exam-clear")
    }
}

/// Whose it is, at the head of the side: opens the subject's Study page.
struct ExamWhose: View {
    let subject: ExamsPage.Subject
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.examGo) private var go

    var body: some View {
        Button { go(.study(subject.id)) } label: {
            HStack(spacing: 8) {
                SubjectDot(color: store.color(workstream: subject.id), size: 8)
                Text(subject.name).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens its Study page")
        .accessibilityIdentifier("exam-subject")
    }
}

/// The paper he picked: practise it, where its subject's units stand (the weakest last, in amber), what to do next, its day, and the
/// likely grade. Each piece shows only when it has something to say.
struct ExamPaperSide: View {
    let acts: ExamActs
    let p: ExamsPage.Of<ExamsPage.Exam>
    let close: () -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.examGo) private var go
    private var model: ExamsModel { acts.model }
    private var s: ExamsPage.Subject { p.subject }
    private var e: ExamsPage.Exam { p.it }

    var body: some View {
        let ask = model.ask(e.id), row = model.final(e.id)
        Detail(e.paper, id: e.id, onClose: close) {
            Text(ExamsPage.whenLine(e.date, e.time, days: e.days)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .padding(.top, -space.partGap + 6)
                .accessibilityIdentifier("exam-when")
            if let ask {
                FinalsAsk(a: ask, note: note, hard: hard, bare: true) { await model.refresh() }
            } else {
                doing(row)
                ExamStanding(model: model, subject: s.id)
                if let row { next(row) }
            }
            ExamDay(model: model, subject: s.id, e: e)
            if ask == nil, let g = model.grade(s.id) { DetailPart("Grade forecast") { ExamForecastRow(r: g, named: false) } }
            if !s.sat.isEmpty { already }
        } head: {
            ExamWhose(subject: s)
            Spacer(minLength: 8)
            Menu { ExamPaperItems(acts: acts, p: p) } label: { ExamDots() }
                .accessibilityLabel("More for \(s.name)'s \(e.paper)")
                .accessibilityIdentifier("exam-more")
        }
    }

    private var note: Binding<String> { Binding(get: { model.notes[e.id] ?? "" }, set: { model.notes[e.id] = $0 }) }
    private var hard: Binding<[String]> { Binding(get: { model.hard[e.id] ?? [] }, set: { model.hard[e.id] = $0 }) }

    private func doing(_ row: JSONValue?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // the last two days are for Cram
            let soon: Bool = e.days <= 2
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons(soon, row) }
                VStack(alignment: .leading, spacing: 8) { buttons(soon, row) }
            }
            if let r = s.ready {
                Text(ExamReadinessSection.line(due: r.due, done: r.done, hard: r.hard, minutes: r.minutes))
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("exam-ready")
            }
        }
    }

    @ViewBuilder private func buttons(_ soon: Bool, _ row: JSONValue?) -> some View {
        if soon {
            Button { go(.tool(s.id, "cram")) } label: { Label("Cram", systemImage: "lightbulb") }.mainButton().accessibilityIdentifier("exam-cram-now")
            practise.softButton()
        } else {
            practise.mainButton()
        }
        if let row { PlanRevision(r: row, added: planned, side: true) { await model.refresh() } }
    }

    private var planned: Binding<[String: [String]]> { Binding(get: { model.planned }, set: { model.planned = $0 }) }

    private var practise: some View {
        Button { go(.study(s.id)) } label: { Label("Practise now", systemImage: "play.fill") }.accessibilityIdentifier("exam-practise")
    }

    /// its weakest unit now (Cram's list), and the unit's own page, where its lessons and its bank questions are
    @ViewBuilder private func next(_ row: JSONValue) -> some View {
        if let label = row["weak"]?["label"]?.string {
            let sub: String = row["weak"]?["sub"]?.string.map { " (\($0))" } ?? ""
            let lesson: String = row["weak"]?["lesson"]?["title"]?.string.map { " Its lesson is “\($0)”." } ?? ""
            DetailPart("Do next") {
                Text("\(label) is your weakest unit\(sub).\(lesson)").foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("exam-next")
                if let code = row["weak"]?["code"]?.string, !code.isEmpty {
                    Button("Practise it") { go(.unit(s.id, code)) }.softButton().padding(.top, 4).accessibilityIdentifier("exam-weak")
                }
            }
        }
    }

    private var already: some View {
        DetailPart("Sat already") {
            ForEach(s.sat) { x in
                Button { acts.pick(.sat(x.id)) } label: {
                    HStack(spacing: 8) {
                        Text("\(x.paper), \(Days.label(x.date))\(x.felt.map { ", went \($0)" } ?? "")").foregroundStyle(Kit.ink)
                        Spacer(minLength: 8)
                        Text(x.score ?? "").foregroundStyle(Kit.muted)
                    }
                    .frame(minHeight: space.tap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("exam-sat")
            }
        }
    }
}

struct ExamDots: View {
    @Environment(\.space) private var space
    var body: some View {
        Image(systemName: "ellipsis").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
            .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
    }
}

/// A class test: his own task with a deadline that is one.
struct ExamTestSide: View {
    let model: ExamsModel
    let t: ExamsPage.Of<ExamsPage.Test>
    let close: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.examGo) private var go

    var body: some View {
        let id = t.subject.id
        Detail(t.it.title, id: t.id, onClose: close) {
            Text(ExamsPage.whenLine(t.it.date, t.it.time, days: t.it.days)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .padding(.top, -space.partGap + 6)
            HStack(spacing: 8) {
                Button { go(.study(id)) } label: { Label("Practise now", systemImage: "play.fill") }.mainButton().accessibilityIdentifier("test-practise")
                if let task = store.task(t.id) {
                    Button("Open its task") { store.open(task) }.softButton().accessibilityIdentifier("test-open")
                }
            }
            ExamStanding(model: model, subject: id)
            if let m = model.mastery[id], !m.nowLabel.isEmpty {
                DetailPart("Do next") { Text(m.nowWhy.isEmpty ? m.nowLabel : "\(m.nowLabel) (\(m.nowWhy))").fixedSize(horizontal: false, vertical: true) }
            }
        } head: {
            ExamWhose(subject: t.subject)
        }
    }
}

/// A paper sat: how it went and its score, both set here, and what he said of it.
struct ExamSatSide: View {
    let model: ExamsModel
    let x: ExamsPage.Of<ExamsPage.Sat>
    let close: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        Detail(x.it.paper, id: x.id, onClose: close) {
            Text("Sat on \(ExamRoad.dayWords(x.it.date))").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .padding(.top, -space.partGap + 6)
            DetailFacts([
                DetailFact("Went") { went },
                DetailFact("Score") {
                    ExamField(placeholder: "Add it", value: x.it.score ?? "", name: "Score", id: "exam-score") { model.score(x.id, $0) }
                },
                DetailFact("Felt hard", x.it.hard.joined(separator: ", ")),
                DetailFact("You said", when: x.it.note != nil) { Text(written: x.it.note ?? "").textSelection(.enabled) },
            ])
            ExamStanding(model: model, subject: x.subject.id)
        } head: {
            ExamWhose(subject: x.subject)
        }
    }

    static let felt = [("well", "Well"), ("okay", "Okay"), ("badly", "Badly")]
    static func word(_ felt: String?) -> String { Self.felt.first { $0.0 == felt }?.1 ?? "Not noted" }

    private var went: some View {
        Menu { ExamFeltItems(model: model, x: x.it) } label: {
            HStack(spacing: 6) {
                Text(Self.word(x.it.felt)).foregroundStyle(x.it.felt == nil ? Kit.muted : Kit.ink)
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
            }
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("It went: \(Self.word(x.it.felt))")
        .accessibilityIdentifier("exam-felt")
    }
}

/// How a sat paper went: in its side, and a hold on its row.
struct ExamFeltItems: View {
    let model: ExamsModel
    let x: ExamsPage.Sat

    var body: some View {
        ForEach(ExamSatSide.felt, id: \.0) { f in
            Button(f.1) { model.sat(x.id, felt: f.0) }
        }
        if x.felt != nil { Button("Not noted") { model.sat(x.id, felt: nil) } }
    }
}
