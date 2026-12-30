import SwiftUI
import NexusCore

/// Where the subject's units stand: five with something to go on, the weakest last, in amber while it needs work, as thin lines.
struct ExamStanding: View {
    let model: ExamsModel
    let subject: String
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.examGo) private var go

    var body: some View {
        // (a stack, not a Group: a Group with nothing in it never runs its .task)
        VStack(spacing: 0) {
            if let m = model.mastery[subject] {
                let shown = ExamsPage.standing(m)
                if !shown.isEmpty { units(shown, of: m.units.count) }
            }
        }
        .task(id: "\(subject)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await model.loadMastery(subject) }
    }

    private func units(_ shown: [MasteryMap.Unit], of all: Int) -> some View {
        DetailPart("Where you are") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { u in unit(u, low: u.id == shown.last?.id && u.level != "strong") }
            }
            if all > shown.count {
                Button("All \(all) units") { go(.tool(subject, "mastery")) }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent)
                    .frame(minHeight: space.tap)
                    .accessibilityIdentifier("exam-all-units")
            }
        }
    }

    private func unit(_ u: MasteryMap.Unit, low: Bool) -> some View {
        let part: Double = u.score ?? 0
        return Button { go(.unit(subject, u.code)) } label: {
            HStack(spacing: 14) {
                Text(u.title.isEmpty ? u.code : u.title).foregroundStyle(low ? Theme.soon : Kit.ink).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ExamBar(part: part, color: low ? Theme.soon : store.color(workstream: subject)).frame(width: 96)
            }
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(u.code) \(u.title), \(Int((part * 100).rounded()))%")
        .accessibilityIdentifier("exam-unit")
    }
}

/// The day itself: the paper, when, where, when to leave and what to bring, each changed where it stands. The paper day card shows them.
struct ExamDay: View {
    let model: ExamsModel
    let subject: String
    let e: ExamsPage.Exam

    var body: some View {
        DetailPart("The day") {
            DetailFacts([
                DetailFact("Paper") {
                    ExamField(placeholder: "Paper 1", value: e.paper, name: "Paper", id: "exam-paper") { v in change { $0.paper = v } }
                },
                DetailFact("Day") {
                    DatePicker("Day", selection: day, displayedComponents: .date).labelsHidden().accessibilityIdentifier("exam-date")
                },
                DetailFact("Time") {
                    if e.time != nil {
                        DatePicker("Time", selection: time, displayedComponents: .hourAndMinute).labelsHidden().accessibilityIdentifier("exam-time")
                    } else {
                        Button("Add the time") { change { $0.time = "09:00" } }.softButton().accessibilityIdentifier("exam-time-add")
                    }
                },
                DetailFact("Room") {
                    ExamField(placeholder: "Add it", value: e.room ?? "", name: "Room", id: "exam-room") { v in change { $0.room = v.isEmpty ? nil : v } }
                },
                DetailFact("Leave by") { leave },
                DetailFact("Bring") {
                    ExamField(placeholder: e.bringBy ?? "What to bring", value: e.bring ?? "", name: "What to bring", id: "exam-bring") { v in change { $0.bring = v.isEmpty ? nil : v } }
                },
            ])
        }
    }

    private func change(_ f: (inout ExamsPage.Exam) -> Void) { model.change(subject, e, f) }

    private var day: Binding<Date> {
        Binding(get: { Days.date(e.date) ?? Date() }, set: { d in change { $0.date = Days.iso(d) } })
    }
    private var time: Binding<Date> {
        Binding(get: { ExamClock.time(e.time ?? "09:00") }, set: { d in change { $0.time = ExamClock.words(d) } })
    }

    @ViewBuilder private var leave: some View {
        if let own = e.leave {
            HStack(spacing: 8) {
                DatePicker("Leave by", selection: Binding(get: { ExamClock.time(own) }, set: { d in change { $0.leave = ExamClock.words(d) } }), displayedComponents: .hourAndMinute)
                    .labelsHidden().accessibilityIdentifier("exam-leave")
                Button("Clear") { change { $0.leave = nil } }.softButton()
            }
        } else {
            HStack(spacing: 10) {
                // (45 minutes before it, until he sets his own)
                if let by = e.leaveBy { Text("\(AppsResults.clockAp(by)) for now").foregroundStyle(Kit.muted) }
                Button(e.leaveBy == nil ? "Add it" : "Change") { change { $0.leave = $0.leaveBy ?? "08:00" } }
                    .softButton().accessibilityIdentifier("exam-leave-set")
            }
        }
    }
}

/// A few words changed where they stand, saved when he is done with them.
struct ExamField: View {
    let placeholder: String
    let value: String
    /// read out
    let name: String
    let id: String
    let save: (String) -> Void
    @State private var text = ""
    @State private var shown = false
    @FocusState private var typing: Bool
    @Environment(\.space) private var space

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .foregroundStyle(Kit.ink)
            .focused($typing)
            .submitLabel(.done)
            .onSubmit(keep)
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
            .accessibilityLabel(name)
            .accessibilityIdentifier(id)
            .onAppear { text = value; shown = true }
            .onChange(of: value) { _, now in if !typing { text = now } }
            .onChange(of: typing) { _, now in if !now { keep() } }
            .onDisappear { keep(); shown = false }
    }

    private func keep() {
        let now = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if shown && now != value { save(now) }
    }
}

/// Where one class subject is heading on the 1 to 7 scale and the unit that would move it most (the laptop's Forecast.tsx). `named`:
/// among the others, so it says whose it is.
struct ExamForecastRow: View {
    let r: GradeForecast.Row
    let named: Bool
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.examGo) private var go

    var body: some View {
        let grade: String = r.grade.map { "\($0)" } ?? ""
        let range: String = GradeForecast.range(r)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if named {
                    SubjectDot(color: store.color(workstream: r.id), size: 8)
                    Text(r.name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    Spacer(minLength: 8)
                }
                Text(grade).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("forecast-grade")
                if range != grade { Text(range).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            if let m = r.move {
                Button { go(.unit(r.id, m.code)) } label: {
                    Label("Would move it most: \(m.code) \(m.title)", systemImage: "gauge.with.dots.needle.50percent")
                        .font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent).multilineTextAlignment(.leading)
                        .frame(minHeight: space.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("forecast-move")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var line: String {
        let parts: String = GradeForecast.partsLine(r)
        guard let next = GradeForecast.nextLine(r) else { return parts }
        return parts.isEmpty ? next : "\(parts) · \(next)"
    }
}

/// Every class subject's likely grade: the side once its paper is closed, and a sheet where there is no side.
struct ExamForecasts: View {
    let rows: [GradeForecast.Row]
    @Environment(\.space) private var space

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Grade forecast").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                    Text("From what Nexus keeps, on rough boundaries: a guide.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                ForEach(rows.filter { $0.grade != nil }) { ExamForecastRow(r: $0, named: true) }
                if let none = GradeForecast.noneLine(rows) {
                    Text(none).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("forecast-none")
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, 16).padding(.bottom, Device.isPhone ? 16 : 72)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exam-forecasts")
    }
}
