import NexusCore
import SwiftUI

/// A money stream's own page: its next step with Done, when to stop, what Claude thinks of it, what it is, its tests, messages, results
/// and lessons, and everything that happened on it, the newest first.
struct MoneyStreamPage: View {
    let book: MoneyBook
    let id: String
    let today: String
    let colour: String?
    let problem: String?
    let done: () -> Void
    let talk: (MoneyMap.Stream) -> Void
    @State private var place: MoneyPlace?

    var body: some View {
        List {
            if let problem { Section { ProblemNote(what: problem).bareRow() } }
            MoneyTriedProblems(book: book)
            if let s = book.streams.first(where: { $0.id == id }) {
                about(s)
                tried(book.tried?.of(id) ?? MoneyTried())
            } else {
                Text("This stream isn't there any more.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
        }
        .listStyle(.insetGrouped)
        .modifier(MoneyTitle(title: book.title(id) ?? "Stream"))
        .navigationDestination(item: $place) { p in MoneyConversation(book: book, place: p, today: today) }
        .accessibilityIdentifier("money-stream-page")
    }

    private func words(_ t: String) -> some View { Text(t).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true) }
    private func quiet(_ t: String) -> some View { Text(t).font(.nx(.callout)).foregroundStyle(Kit.muted) }

    @ViewBuilder private func about(_ s: MoneyMap.Stream) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                if s.next.isEmpty { quiet("No next step yet.") } else {
                    Text(s.step).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                }
                FlowRow(spacing: 12) {
                    HStack(spacing: 8) {
                        MoneyDot(colour: colour)
                        Text(s.state == "moving" ? s.verdict.word : "\(s.verdict.word), \(s.stateWord.lowercased())")
                    }
                    if !s.next.isEmpty { Text(MoneyMap.whoWord(s.who)) }
                    if let m = s.mins, m > 0 { Text("\(m) min") }
                    if let w = s.worth, w > 0 { Text("could bring \(MoneyMap.rupees(w)) a month") }
                    if !s.waits.isEmpty { Text("Waiting for \(s.waits)") }
                }
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                if !s.next.isEmpty {
                    FlowRow(spacing: 8) {
                        Button(action: done) { Label("Done", systemImage: "checkmark").frame(minHeight: 30) }.mainButton().accessibilityIdentifier("money-page-did")
                        Button { talk(s) } label: { Label("Talk it through", systemImage: "sparkles").frame(minHeight: 30) }.softButton().tint(Theme.claude)
                    }
                }
            }
            .padding(.vertical, 6)
        } header: { SectionTitle(title: "Next step") }
        if !s.kill.isEmpty { Section { words(s.kill) } header: { SectionTitle(title: "Stop when") } }
        Section {
            if s.think.isEmpty { quiet("Claude hasn't written what it thinks yet.") } else { words(s.think).accessibilityIdentifier("money-think") }
        } header: { SectionTitle(title: "What Claude thinks") } footer: {
            if !s.think.isEmpty && Days.isIso(s.thought) { Text("As of \(Days.label(s.thought))").font(.nx(.footnote)) }
        }
        if !s.note.isEmpty { Section { words(s.note) } header: { SectionTitle(title: "What it is") } }
    }

    @ViewBuilder private func tried(_ t: MoneyTried) -> some View {
        if !t.tests.isEmpty {
            Section { ForEach(t.tests) { MoneyTestCard(test: $0, tried: book.tried ?? t, open: { place = $0 }) } } header: { SectionTitle(title: "Tests") }
        }
        let messages = t.messages()
        Section {
            if messages.isEmpty { quiet("No messages on this one yet.") }
            ForEach(messages) { MoneyMessageRow(message: $0, today: today, open: { place = $0 }) }
        } header: { SectionTitle(title: "Messages") }
        let results = t.newest.filter { $0.kind == "result" }
        Section {
            if results.isEmpty && t.learned.isEmpty { quiet("No results yet.") }
            ForEach(results) { happened($0) }
            ForEach(t.learned) { MoneyLessonRow(lesson: $0) }
        } header: { SectionTitle(title: "Results and lessons") }
        Section {
            if t.entries.isEmpty { quiet("Nothing written down yet.") }
            ForEach(t.newest) { happened($0) }
        } header: { SectionTitle(title: "What happened") }
    }

    private func happened(_ e: MoneyTried.Entry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text([Days.label(e.day), e.kindWord, e.with].filter { !$0.isEmpty }.joined(separator: " · ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            words(e.text)
            if let u = MoneyTried.https(e.link) {
                Link(destination: u) { Label("Open the link", systemImage: "arrow.up.right.square").frame(minHeight: 30) }.font(.nx(.subheadline))
            } else if !e.link.isEmpty && !e.link.contains(":") {
                Text("In the folder: \(e.link)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-happened")
    }
}
