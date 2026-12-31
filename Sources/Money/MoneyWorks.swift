import NexusCore
import SwiftUI

/// Messages › What works (nexus `desktop/src/income/Tried.tsx`): how many were sent and answered, the next steps by day, the ideas being
/// tried with what Claude thinks, the tests with their companies, which kinds do best, what was learned and what to try next. A company
/// opens its conversation beside it, an idea its page. On the iPhone each part is a fold.
struct MoneyWorks: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    let model: MoneyModel
    let t: MoneyTried
    let open: (String) -> Void
    let talk: (MoneyTried.Row) -> Void
    /// what the kinds are counted by
    @State private var by = ""
    private let folds = PhoneFolds("money-works")

    private var phone: Bool { Device.isPhonePage(across) }

    var body: some View {
        totals
        steps
        trying
        part("Tests", "tests") {
            if t.tests.isEmpty { quiet("No test is running. A test shows here with who answered.") }
            ForEach(t.tests.filter(\.closed.isEmpty) + t.tests.filter { !$0.closed.isEmpty }) { MoneyTestCard(t: $0, tried: t, talk: talk) }
        }
        let results = t.entries.filter { $0.kind == "test" || $0.kind == "result" }
        if !results.isEmpty { part("Other tests and results", "results") { MoneyLessons(lessons: [], entries: results) } }
        kinds
        let learned = t.entries.filter { $0.kind == "learned" }
        part("Learned so far", "learned") {
            if t.lessons.isEmpty && learned.isEmpty { quiet("Nothing learned yet. The first answer usually teaches something.") }
            MoneyLessons(lessons: t.lessons, entries: learned)
        }
        if !t.toTry.isEmpty {
            part("To try next", "next") {
                ForEach(Array(t.toTry.enumerated()), id: \.offset) { _, n in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.what).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                        if !n.why.isEmpty { Text(n.why).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// a part of the page: a section in its card, on the iPhone a fold of plain rows
    @ViewBuilder
    private func part<Rows: View>(_ title: String, _ id: String, @ViewBuilder rows: () -> Rows) -> some View {
        if phone {
            FoldHead(title, id: "fold-money-\(id)", held: folds(id)).flatRow(true, line: false)
            if folds(id).wrappedValue { Group { rows() }.flatRow(true, top: 8, bottom: 8) }
        } else {
            Section { rows() } header: { SectionTitle(title: title) }
        }
    }

    private func quiet(_ t: String) -> some View { Text(t).font(.nx(.callout)).foregroundStyle(Kit.muted) }

    @ViewBuilder private var totals: some View {
        let words = t.totals + (t.checked.isEmpty ? [] : ["Mail checked \(t.checked.words)"])
        if !words.isEmpty {
            Section {
                Text(words.joined(separator: " · ")).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, phone ? phoneEdge : 16)   // (bareRow takes the row's own edges away)
                    .accessibilityIdentifier("money-totals")
                    .bareRow()
            }
            .flatRow(phone, line: false, top: 6, bottom: 6)
        }
    }

    @ViewBuilder private var steps: some View {
        let days = t.nextSteps(today: store.today)
        if !days.isEmpty {
            part("Next steps", "steps") {
                ForEach(days) { d in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(d.id).font(.nx(.footnote, .semibold)).foregroundStyle(d.late ? Theme.late : Kit.muted).accessibilityAddTraits(.isHeader)
                        ForEach(Array(d.steps.enumerated()), id: \.offset) { _, s in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(s.what).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                                FlowRow(spacing: 8) { ForEach(s.rows) { MoneyCompany(r: $0, said: false, talk: talk) } }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .contain)
                }
            }
        }
    }

    @ViewBuilder private var trying: some View {
        let on = t.trying(model.page.streams)
        if !on.isEmpty {
            part("What we’re trying", "trying") {
                ForEach(on) { x in
                    Button { open(x.id) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(x.stream.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                                Text(x.line).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(2)
                                if !x.stream.think.isEmpty { Text(MoneyTried.firstSentence(x.stream.think)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(3) }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the idea")
                    .accessibilityIdentifier("money-tried-\(x.id)")
                }
            }
        }
    }

    /// the same emails counted by one thing at a time
    @ViewBuilder private var kinds: some View {
        let list = t.compare.filter { !$0.rows.isEmpty }
        if let c = list.first(where: { $0.name == by }) ?? list.first {
            part("Which kinds work best", "kinds") {
                if list.count > 1 {
                    Picker("Compare by", selection: Binding(get: { c.name }, set: { by = $0 })) { ForEach(list, id: \.name) { Text($0.name).tag($0.name) } }
                        .pickerStyle(.menu)
                        .font(.nx(.callout))
                        .accessibilityIdentifier("money-compare")
                }
                ForEach(Array(c.rows.enumerated()), id: \.offset) { MoneyArmLine(a: $1) }
                Text("A hint only: different companies got each kind.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }
}

/// A company, a press from its conversation; `said` adds how it stands.
struct MoneyCompany: View {
    let r: MoneyTried.Row
    let said: Bool
    let talk: (MoneyTried.Row) -> Void

    var body: some View {
        Button { talk(r) } label: {
            HStack(spacing: 6) {
                if said { MoneyMark(tone: r.tone) }
                Text(r.who).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                if said { Text(r.said).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the conversation")
        .accessibilityIdentifier("money-company-\(r.id)")
    }
}

/// One test: what it asks, each version with its companies, what it says so far and how it gets decided.
struct MoneyTestCard: View {
    let t: MoneyTried.Test
    /// where its emails are
    let tried: MoneyTried
    let talk: (MoneyTried.Row) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t.question).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            if !t.closed.isEmpty { Text("Finished \(Days.label(String(t.closed.prefix(10))))").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            ForEach(Array(t.arms.enumerated()), id: \.offset) { _, a in version(a) }
            if !t.says.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    let sure = MoneyTried.sureWord(t.sure)
                    if !sure.isEmpty { Chip(text: sure, color: t.sure == "hint" ? Kit.muted : Theme.accent) }
                    Text(t.says).font(.nx(.callout)).foregroundStyle(Kit.ink)
                }
            }
            line("Guess beforehand", t.guess)
            if t.closed.isEmpty { line("How it gets decided", t.decide) }
            line("Kept the same", t.hold)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-test-\(t.id)")
    }

    private func version(_ a: MoneyTried.Test.Arm) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            FlowRow(spacing: 10) {
                Text(a.name).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                Text(a.score).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                if !a.rest.isEmpty { Text(a.rest).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
            let who = tried.rows(of: a)
            if !who.isEmpty { FlowRow(spacing: 8) { ForEach(who) { MoneyCompany(r: $0, said: true, talk: talk) } } }
        }
    }

    @ViewBuilder private func line(_ name: String, _ words: String) -> some View {
        if !words.isEmpty { Text("\(name): \(words)").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
    }
}

/// a kind of email: how many wrote back, how many of them well, and a bar for the good ones
struct MoneyArmLine: View {
    let a: MoneyTried.Test.Arm
    private var came: String {
        if a.sent == 0 { return "None sent" }
        let wrote = "\(a.replied) of \(a.sent) wrote back"
        return wrote + (a.good > 0 ? ", \(a.good) good" : "") + (a.won > 0 ? ", \(a.won) said yes" : "")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(a.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                Text(came).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Kit.hover)
                    if a.share > 0 { Capsule().fill(Theme.accent).frame(width: max(6, g.size.width * a.share)) }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// what was learned, from the emails' tests and noted by hand
struct MoneyLessons: View {
    let lessons: [MoneyTried.Lesson]
    let entries: [MoneyTried.Entry]
    var body: some View {
        ForEach(Array(lessons.enumerated()), id: \.offset) { _, l in
            one(l.says, [l.use.isEmpty ? "" : "Next emails: \(l.use)", MoneyTried.sureWord(l.sure), l.day.isEmpty ? "" : Days.label(l.day)])
        }
        ForEach(entries) { e in
            VStack(alignment: .leading, spacing: 0) {
                one(e.text, [e.word, Days.label(e.day)])
                if let web = e.web { MoneyWebLink(web: web) }
            }
        }
    }
    private func one(_ says: String, _ under: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(says).font(.nx(.callout)).foregroundStyle(Kit.ink)
            Text(under.filter { !$0.isEmpty }.joined(separator: " · ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// the page something noted points to
struct MoneyWebLink: View {
    let web: URL
    var body: some View {
        Link(destination: web) { Label("Open the link", systemImage: "arrow.up.right.square").frame(minHeight: 44) }
            .font(.nx(.subheadline)).buttonStyle(.plain).foregroundStyle(Theme.accent)
    }
}
