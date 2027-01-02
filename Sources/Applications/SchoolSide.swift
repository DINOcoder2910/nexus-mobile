import NexusCore
import SwiftUI

/// The picked school beside the list, a page of its own on the iPhone (the laptop's `SchoolSide`): when it is due, what is left and
/// ticked there, what is done, the facts, its result and offer, and its mail. A part with nothing to say isn't drawn. Its boxes, menus
/// and rows are the school page's own (SchoolDesk, SchoolActions, SchoolWork); Open goes to that page, which has all the rest.
struct SchoolSide: View {
    let school: School
    let page: AppsPage
    let pick: (AppsPick) -> Void
    let close: () -> Void
    var go: (Screen) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    @Environment(\.detailPushed) private var pushed
    @State private var desk = SchoolDesk()
    /// its whole page, over this one on the iPhone (a page that was itself pushed opens its own next one: docs/ci-lessons.md)
    @State private var whole: String?

    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        let s = school, m = page.model, r = page.row(s.id)
        Detail(s.short, id: s.id, onClose: close) {
            stands(s, r)
            campuses(s, m)
            SchoolSideWork(school: s, model: m, go: go, facts: facts)
            SchoolSideFacts(school: s, row: r, desk: desk, facts: facts)
            offer(s)
            if !s.dropped {
                AdmissionsMailCard(school: s.id, canSet: asksDay(s), brief: true)
            }
        } head: {
            Circle().fill(store.schoolColor(s.id)).frame(width: 8, height: 8)
            Text(round(s)).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).lineLimit(1).padding(.leading, 4)
                .accessibilityIdentifier("side-round")
            Spacer(minLength: 8)
            Button(action: open) { icon("arrow.up.forward.square") }
                .buttonStyle(.plain).hoverEffect()
                .accessibilityLabel("Open its page").accessibilityIdentifier("side-open")
            Menu {
                Section { SchoolClaudeItems(s: s, m: m, desk: desk) }
                SchoolMoreItems(s: s, m: m, r: r, desk: desk, go: go)
            } label: { icon("ellipsis") }
                .disabled(!writable)
                .accessibilityLabel("More").accessibilityIdentifier("side-more")
        } foot: {
            SchoolNextStep(s: s, m: m, desk: desk)
            Button { desk.editingNotes = desk.notes ?? "" } label: { Label("Notes", systemImage: "square.and.pencil") }
                .buttonStyle(KitButtonStyle(kind: .plain))
                .disabled(!writable)
                .accessibilityIdentifier("side-notes")
        }
        .schoolSheets(desk, s, m, r)
        .navigationDestination(item: $whole) { id in SchoolPage(id: id, go: go) }
        .task(id: "\(s.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { desk.readNotes(s, store) }
        .task(id: s.id) { await desk.look(store.folder) }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            .frame(width: space.tap, height: space.tap)
            .contentShape(Rectangle())
    }

    private func open() { if pushed { whole = school.id } else { go(.school(school.id)) } }
    /// its page, at Since you applied
    private func facts() { AppsData.shared.sinceFor = school.id; open() }

    private func asksDay(_ s: School) -> Bool {
        s.applying && AppsResults.decision(s.raw) == nil && !desk.canResultsDay && AppsResults.resultsDay(s.raw) == nil
    }

    private func round(_ s: School) -> String {
        if let k = s.round, let name = SchoolStretch.roundLong[k] { return name }
        return s.applying ? "No round yet" : "Considering"
    }

    /// "Due Thu 31 Dec, in 4 days"; once sent, that; once answered, the answer
    private func stands(_ s: School, _ r: UniRow?) -> some View {
        let w = SchoolStretch.stands(s, today: store.today)
        var words = w.lead + w.rest, near = false
        if SchoolStretch.phase(s) == .before, let due = s.deadline {
            let n = Days.between(store.today, due)
            words = "\(n < 0 ? "Was due" : "Due") \(Days.label(due)), \(AppsSeason.inDays(n))"
            near = n <= 7
        }
        return VStack(alignment: .leading, spacing: 6) {
            Text(words).font(.nx(.subheadline)).foregroundStyle(w.late ? Theme.late : near ? Theme.soon : Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("side-stands")
            SchoolCloses(school: s, state: r?.u?.st, today: store.today)
            if let now = AppsData.shared.researching[s.id] ?? AppsData.shared.researchNote[s.id] {
                Text(now).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .padding(.top, 6 - space.partGap)
    }

    /// a system's campuses are one application: the others are a press away
    @ViewBuilder private func campuses(_ s: School, _ m: AppsModel) -> some View {
        let all = m.mark(of: s.id)?.campuses ?? []
        if all.count > 1 {
            FlowRow(spacing: 6) {
                ForEach(all) { c in
                    Button(c.short) { pick(.school(c.id)) }
                        .buttonStyle(KitButtonStyle(kind: c.id == s.id ? .tone : .plain, small: true))
                        .accessibilityAddTraits(c.id == s.id ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private func offer(_ s: School) -> some View {
        if AppsResults.offer(s.raw) != nil || AppsResults.decision(s.raw)?.result == "admitted" {
            DetailPart("Its offer") { VStack(alignment: .leading, spacing: 8) { SchoolOffer(s: s, desk: desk) } }
        }
    }
}

/// What is left on it, each thing ticked there, then what is done.
private struct SchoolSideWork: View {
    let school: School
    let model: AppsModel
    var go: (Screen) -> Void
    let facts: () -> Void
    @Environment(NexusStore.self) private var store
    @State private var all = false
    /// its done rows before "3 more"
    private static let few = 5

    private typealias Asked = (at: Int, q: Requirement)

    var body: some View {
        let phase = SchoolStretch.phase(school), left = phase == .before || phase == .considering
        let off = Apps.unpickedIds(school)
        let mine = school.essays.filter { !off.contains($0.id) }
        let asked: [Asked] = school.requirements.enumerated().map { (at: $0.offset, q: $0.element) }
        // once it is sent only its open tasks are still to do: a prompt left unticked is not
        let write = left ? mine.filter { !$0.done } : [], tick = left ? asked.filter { !$0.q.done && !$0.q.na } : []
        let tasks = SchoolTasks.open(school, store), sets = left ? toPick : []
        if !(write.isEmpty && tick.isEmpty && tasks.isEmpty && sets.isEmpty) {
            DetailPart(title(phase)) {
                VStack(alignment: .leading, spacing: 2) {
                    YourPicks(model: model, sets: sets, one: true)
                    ForEach(write) { e in line(e) }
                    SchoolTasks(s: school, tasks: tasks, go: go, draft: { CounsellorDraft.open($0, store: store) }, facts: facts)
                    ForEach(tick, id: \.at) { a in SchoolRequirementRow(school: school, at: a.at, q: a.q) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("side-left")
        }
        done(mine.filter(\.done), asked.filter { $0.q.done })
    }

    private func title(_ p: SchoolStretch.Phase) -> String {
        switch p {
        case .considering: return "What it asks for"
        case .before: return "Left to do"
        case .sent: return "Still to do"
        case .answered: return "Next steps"
        }
    }

    /// the sets of prompts he still has to pick from
    private var toPick: [PickSet] {
        guard school.applying else { return [] }
        return model.picks.filter { g in g.open && !g.sent && (school.system != nil ? g.sys == school.system : g.sys == nil && g.school.id == school.id) }
    }

    private func line(_ e: Essay) -> some View {
        EssayLine(essay: { var x = e; x.path = school.path; return x }(), model: model, place: .side, cut: "", go: go)
    }

    @ViewBuilder private func done(_ essays: [Essay], _ asked: [Asked]) -> some View {
        let count = essays.count + asked.count
        if count > 0 {
            let most = all || count <= Self.few + 1 ? count : Self.few
            DetailPart(school.applied != nil || AppsResults.decision(school.raw) != nil ? "Sent already" : "Done already") {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(essays.prefix(most)) { e in line(e) }
                    ForEach(asked.prefix(max(0, most - essays.count)), id: \.at) { a in SchoolRequirementRow(school: school, at: a.at, q: a.q) }
                    if most < count {
                        Button("\(count - most) more") { all = true }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("side-done")
        }
    }
}

/// About it: its result, the day of the answer, its tier, and what he looks up most.
private struct SchoolSideFacts: View {
    let school: School
    let row: UniRow?
    let desk: SchoolDesk
    let facts: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL

    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        DetailPart("About it") { DetailFacts(answer + about) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("side-facts")
    }

    private var answer: [DetailFact] {
        let s = school, d = AppsResults.decision(s.raw), waits = s.applying && AppsResults.waitsForResult(d)
        let day = AppsSeason.answerDay(s), at = AppsResults.resultsDay(s.raw)?.at.map { ", " + AppsResults.clockAp($0) } ?? ""
        let said = day.map { Days.label($0) + at }
        let sets = desk.canResultsDay && writable
        return [
            DetailFact("Result", when: d != nil) { result(d) },
            DetailFact("Your letter", when: AppsSince.shows(result: d?.result)) { link("Since you applied", "side-since", facts) },
            DetailFact("Answer", when: waits && (said != nil || sets)) {
                if sets { link(said ?? "Set the day", "side-answer") { desk.askResultsDay(s) } } else { Text(said ?? "") }
            },
        ]
    }

    private var about: [DetailFact] {
        let s = school, portal = AppsResults.portal(s.raw)
        let before = SchoolStretch.phase(s) == .before
        let place = [row?.u?.city, row?.u?.st].compactMap { $0 }.joined(separator: ", ")
        return [
            DetailFact("Own date", before && s.internalDate != s.deadline ? s.internalDate.map { Days.label($0) } : nil),
            DetailFact("Tier", when: row != nil) { if let row { TierChip(row: row) } },
            DetailFact("Takes in", row.flatMap { Unis.accOf($0) }.map { pct($0) }),
            DetailFact("Where", place),
            DetailFact("Portal", when: portal != nil || (s.applying && writable)) {
                if let portal, let u = URL(string: portal) { link("Open", "side-portal-open") { openURL(u) } } else { link("Add its address", "side-portal") { desk.askPortal(s) } }
            },
            DetailFact("Final essays", when: !s.finalDocs.isEmpty) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(s.finalDocs, id: \.url) { f in
                        if let u = URL(string: f.url) { link(f.title.isEmpty ? "Open the doc" : f.title, "side-final") { openURL(u) } }
                    }
                }
            },
        ]
    }

    @ViewBuilder private func result(_ d: AppsResults.Decision?) -> some View {
        if let d {
            let words = Text(AppsSeason.resultText(school)).foregroundStyle(AppsOutcome.color(d.result)).fontWeight(.medium)
            if desk.canDecide && writable {
                Menu { ResultChoices(school: school) } label: {
                    HStack(spacing: 4) { words; Image(systemName: "chevron.down").font(.nx(.caption2)).foregroundStyle(Kit.muted) }.contentShape(Rectangle())
                }
                .accessibilityIdentifier("side-result")
            } else { words }
        }
    }

    private func link(_ words: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(words).foregroundStyle(Theme.accent).multilineTextAlignment(.leading).contentShape(Rectangle().inset(by: -8)) }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
    }
}
