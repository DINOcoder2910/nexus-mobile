import NexusCore
import SwiftUI

enum MoneyPart: Hashable { case streams, experiments, messages }

/// a page of Money's: a stream's own, an email's conversation, a call or message kept as an entry
enum MoneyPlace: Hashable {
    case stream(String), email(String), entry(String)
}

/// What Money's parts and pages all show, so a change on one is on the others: the streams and what is being tried on them.
@MainActor @Observable final class MoneyBook {
    var streams: [MoneyMap.Stream] = []
    var tried: MoneyTried?
    var problem: String?

    func title(_ id: String) -> String? { streams.first { $0.id == id }?.title }
}

/// Money › Experiments (nexus docs/data-format.md "What is being tried"): the totals, the next steps by day, every stream being tried
/// with what Claude thinks of it, the tests and what they show, which kinds do best, what was learned and what to try next.
struct MoneyExperiments: View {
    let book: MoneyBook
    let today: String
    let colours: [String: String]
    let open: (MoneyPlace) -> Void
    @State private var by = ""

    var body: some View {
        List {
            MoneyTriedProblems(book: book)
            if let t = book.tried {
                Section { totals(t).bareRow() }
                steps(t)
                trying(t)
                tests(t)
                kinds(t)
                learned(t)
                ideas(t)
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("money-experiments")
    }

    private func quiet(_ words: String) -> some View { Text(words).font(.nx(.callout)).foregroundStyle(Kit.muted) }

    private func totals(_ t: MoneyTried) -> some View {
        FlowRow(spacing: 14) {
            if t.totals.isEmpty { Text("No emails written yet").foregroundStyle(Kit.muted) }
            ForEach(t.totals, id: \.self) { Text($0).foregroundStyle(Kit.ink) }
            if !t.checked.isEmpty { Text("Mail checked \(t.checked.words)").foregroundStyle(Kit.muted) }
        }
        .font(.nx(.subheadline)).monospacedDigit()
        .padding(.horizontal, 16).padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-totals")
    }

    private func steps(_ t: MoneyTried) -> some View {
        let days = t.nextSteps(today: today)
        return Section {
            if days.isEmpty { quiet("Nothing to do right now.") }
            ForEach(days) { d in
                VStack(alignment: .leading, spacing: 10) {
                    Text(d.id).font(.nx(.subheadline, .semibold)).foregroundStyle(d.late ? Theme.late : Kit.muted).accessibilityAddTraits(.isHeader)
                    ForEach(Array(d.steps.enumerated()), id: \.offset) { _, s in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.what).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                            FlowRow(spacing: 8) { ForEach(s.emails) { MoneyCompany(email: $0, open: open) } }
                        }
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .contain)
            }
        } header: { SectionTitle(title: "Next steps") }
    }

    private func trying(_ t: MoneyTried) -> some View {
        let rows = t.trying(book.streams)
        return Section {
            if rows.isEmpty { quiet("Nothing is being tried yet.") }
            ForEach(rows) { r in
                Button { open(.stream(r.id)) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        MoneyDot(colour: colours[r.id])
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.stream.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                            Text(r.line).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(3)
                            if !r.stream.think.isEmpty { Text(MoneyTried.firstSentence(r.stream.think)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(4) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("money-trying-\(r.id)")
            }
        } header: { SectionTitle(title: "What we're trying") }
    }

    @ViewBuilder private func tests(_ t: MoneyTried) -> some View {
        let list = t.tests.filter { !$0.isClosed } + t.tests.filter(\.isClosed)
        Section {
            if list.isEmpty { quiet("No tests yet. A test sends two versions and counts who writes back.") }
            ForEach(list) { MoneyTestCard(test: $0, tried: t, open: open) }
        } header: { SectionTitle(title: "Tests") }
    }

    @ViewBuilder private func kinds(_ t: MoneyTried) -> some View {
        if let first = t.compare.first {
            let c = t.compare.first { $0.id == by } ?? first
            Section {
                if t.compare.count > 1 {
                    Picker("Compare by", selection: Binding(get: { c.id }, set: { by = $0 })) { ForEach(t.compare) { Text($0.name).tag($0.id) } }
                        .font(.nx(.callout))
                        .accessibilityIdentifier("money-compare")
                }
                ForEach(Array(c.rows.enumerated()), id: \.offset) { _, k in kind(k) }
            } header: { SectionTitle(title: "Which kinds work best") }
        }
    }

    private func kind(_ k: MoneyTried.Kind) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowRow(spacing: 10) {
                Text(k.kind).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                Text(k.words).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Kit.hover)
                    if k.share > 0 { Capsule().fill(Theme.accent).frame(width: max(8, g.size.width * k.share)) }
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func learned(_ t: MoneyTried) -> some View {
        Section {
            if t.learned.isEmpty { quiet("Nothing learned yet. It fills as people answer.") }
            ForEach(t.learned) { MoneyLessonRow(lesson: $0, stream: book.title($0.stream)) }
        } header: { SectionTitle(title: "Learned so far") }
    }

    @ViewBuilder private func ideas(_ t: MoneyTried) -> some View {
        Section {
            if t.ideas.isEmpty { quiet("No ideas waiting.") }
            ForEach(t.ideas) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.what).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    if !i.why.isEmpty { Text(i.why).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        } header: { SectionTitle(title: "To try next") }
    }
}

/// what of it couldn't be read, over what could
struct MoneyTriedProblems: View {
    let book: MoneyBook
    var body: some View {
        let words = [book.problem].compactMap { $0 } + (book.tried?.broken ?? [])
        if !words.isEmpty {
            Section { ForEach(words, id: \.self) { ProblemNote(what: $0).padding(.bottom, 8).bareRow() } }
        }
    }
}

/// how a conversation stands, as a mark; its words are always beside it
struct MoneyToneMark: View {
    let tone: MoneyTried.Tone
    var body: some View {
        Image(systemName: look.0).font(.nx(.footnote, .semibold)).foregroundStyle(look.1).accessibilityHidden(true)
    }

    private var look: (String, Color) {
        switch tone {
        case .good: return ("checkmark.circle.fill", Theme.accent)
        case .no: return ("xmark.circle", Theme.late)
        case .bad: return ("exclamationmark.triangle", Theme.soon)
        case .out: return ("clock", Kit.muted)
        case .none: return ("circle.dashed", Kit.muted)
        }
    }
}

/// a company, a press from its conversation; `said` adds what happened
struct MoneyCompany: View {
    let email: MoneyTried.Email
    var said = false
    let open: (MoneyPlace) -> Void

    var body: some View {
        Button { open(.email(email.id)) } label: {
            HStack(spacing: 6) {
                if said { MoneyToneMark(tone: email.tone) }
                Text(email.name).font(.nx(.subheadline, .medium)).foregroundStyle(said ? Kit.ink : Theme.accent)
                if said { Text(email.stateWords).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the conversation")
        .accessibilityIdentifier("money-company-\(email.id)")
    }
}

/// One test: what it asks, how each version does and with whom, what it shows so far and how it gets decided.
struct MoneyTestCard: View {
    let test: MoneyTried.Test
    let tried: MoneyTried
    let open: (MoneyPlace) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(test.question.isEmpty ? test.by : test.question).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
            if test.isClosed { line("What we found", test.verdict.isEmpty ? "Closed \(test.closed.words)" : test.verdict) }
            ForEach(Array(test.versions.enumerated()), id: \.offset) { _, v in version(v) }
            if !test.says.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    FlowRow(spacing: 8) {
                        Text(test.isClosed ? "What it showed" : "What it shows so far").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                        MoneySure(sure: test.sure)
                    }
                    Text(test.says).font(.nx(.callout)).foregroundStyle(Kit.ink)
                }
            }
            line("Our guess", test.guess)
            if !test.isClosed { line("How it gets decided", test.decide) }
            line("Kept the same", test.hold)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-test-\(test.id)")
    }

    private func version(_ v: MoneyTried.Version) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            FlowRow(spacing: 10) {
                Text(v.name).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                Text(v.score).font(.nx(.callout)).foregroundStyle(Kit.ink)
                if !v.rest.isEmpty { Text(v.rest).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .monospacedDigit()
            ForEach(v.emails.compactMap { tried.email($0) }) { MoneyCompany(email: $0, said: true, open: open) }
        }
    }

    @ViewBuilder private func line(_ name: String, _ words: String) -> some View {
        if !words.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                Text(words).font(.nx(.callout)).foregroundStyle(Kit.ink)
            }
        }
    }
}

/// how sure it is, when it says so
struct MoneySure: View {
    let sure: String
    var body: some View {
        let word = MoneyTried.sureWord(sure)
        if !word.isEmpty { Chip(text: word, color: sure == "hint" ? Kit.muted : Theme.accent) }
    }
}

struct MoneyLessonRow: View {
    let lesson: MoneyTried.Lesson
    var stream: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(lesson.says).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
            if !lesson.use.isEmpty { Text("So: \(lesson.use)").font(.nx(.subheadline)).foregroundStyle(Kit.ink) }
            FlowRow(spacing: 8) {
                MoneySure(sure: lesson.sure)
                if !lesson.at.isEmpty { Text(Days.label(lesson.at.day)) }
                if let stream { Text(stream) }
            }
            .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
