import SwiftUI
import NexusCore

/// Answers being written, one an ask, kept while he looks at another.
@MainActor @Observable
final class RoadmapDrafts { var answers: [String: String] = [:] }

/// The ask or idea he picked, beside the list or as the iPhone's page (the laptop's Picked.tsx): the question waiting on him with its
/// answer box first, then his own words, where it stands, and the facts. Where it stands is the button at its top; what is pressed less
/// is under ⋯, the menu a hold on its row opens. Its area, thread and next step are written on the laptop.
struct RoadmapPicked: View {
    let model: IdeasModel
    let row: RoadmapRow
    let drafts: RoadmapDrafts
    let rename: (Idea) -> Void
    let close: () -> Void

    @Environment(\.space) private var space
    private var x: Idea { row.x }
    private var today: String { Days.today() }
    private var ask: Bool { Roadmap.isAsk(x) }

    var body: some View {
        Detail(WrittenLine.plain(x.shownTitle), id: x.id, onClose: close) {
            if let n = x.note, !n.isEmpty { Text(written: n).font(.nx(.subheadline)).foregroundStyle(Kit.ink) }
            if ask && Roadmap.status(x) == "waiting" { question }
            let quiet = ask ? Roadmap.staleDays(x, today: today) : 0
            if quiet > 0 { gone(quiet) }
            if x.originalShown || !row.repeats.isEmpty { words }
            if Roadmap.get(x, "next") != nil || Roadmap.get(x, "answer") != nil { stands }
            if let reply = x.reply {
                DetailPart("Claude's reply") { Text(written: reply).textSelection(.enabled) }
            }
            facts
            if x.done == nil && !ask {
                Button { track(model, x) } label: { Label("Track it as an ask", systemImage: "flag") }
                    .softButton().controlSize(.small)
                    .disabled(model.error != nil)
                    .accessibilityIdentifier("roadmap.track")
            }
        } head: {
            state
            Spacer(minLength: 8)
            Menu { RoadmapMenu(model: model, x: x, side: true, rename: rename) } label: {
                Image(systemName: "ellipsis").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
                    .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
            }
            .disabled(model.error != nil)
            .accessibilityLabel("More")
            .accessibilityIdentifier("roadmap.menu")
        }
    }

    // MARK: its state

    @ViewBuilder private var state: some View {
        if ask {
            let s = Roadmap.status(x) ?? "asked"
            Menu { RoadmapStandItems(model: model, x: x) } label: {
                HStack(spacing: 7) {
                    RoadmapMark(mark: Roadmap.mark(x, today: today))
                    Text(Roadmap.word[s] ?? s).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
                }
                .padding(.horizontal, 10).frame(minHeight: space.tap)
                .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
            }
            .disabled(model.error != nil)
            .accessibilityLabel("Where it stands: \(Roadmap.word[s] ?? s)")
            .accessibilityIdentifier("roadmap.state")
        } else {
            Text(kind).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1).accessibilityIdentifier("roadmap.kind")
        }
    }
    private var kind: String {
        if let d = x.done { return (Roadmap.status(x) == "shipped" ? "Shipped " : "Done ") + Roadmap.dayName(d, today: today) }
        if x.isFeedback { return "App feedback" }
        return x.kind.map { Ideas.kindLabel[$0] ?? $0 } ?? "Idea"
    }

    // MARK: what it asks

    private var question: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("The question for you").font(.nx(.footnote, .medium)).foregroundStyle(Theme.soon).accessibilityAddTraits(.isHeader)
            Text(written: Roadmap.get(x, "waits") ?? "It waits on you, and nobody wrote down for what.")
                .font(.nx(.body)).foregroundStyle(Kit.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("roadmap.waits")
            RoadmapAnswerBox(model: model, x: x, drafts: drafts).padding(.top, 4)
        }
        .padding(.leading, 14)
        .overlay(alignment: .leading) { Theme.soon.frame(width: 2).accessibilityHidden(true) }
    }

    private func gone(_ days: Int) -> some View {
        HStack(spacing: 8) {
            Text("No change in \(days) days.").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
            Spacer(minLength: 4)
            Button("Keep") { model.keep(x) }.softButton().accessibilityIdentifier("roadmap.keep")
            Button("Park") { park(model, x) }.buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier("roadmap.park")
        }
        .controlSize(.small)
        .disabled(model.error != nil)
    }

    // MARK: what was said about it

    private var words: some View {
        DetailPart(Roadmap.addedByClaude(x) ? "As it was written" : "What you asked for") {
            if x.originalShown { Text(written: x.text).textSelection(.enabled).accessibilityIdentifier("roadmap.own") }
            ForEach(row.repeats) { r in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(written: "Also written as “\(r.text)”").foregroundStyle(Kit.muted).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Not the same") { model.unmerge(r) }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                }
            }
        }
    }

    private var stands: some View {
        DetailPart("Where it stands") {
            if let n = Roadmap.get(x, "next") { Text(written: n).textSelection(.enabled).accessibilityIdentifier("roadmap.next") }
            if let a = Roadmap.get(x, "answer") {
                if let q = Roadmap.get(x, "waits"), Roadmap.status(x) != "waiting" { Text(written: q).foregroundStyle(Kit.muted) }
                let on = Roadmap.get(x, "answered").map { " " + Roadmap.dayName($0, today: today) } ?? ""
                Text(written: "You answered\(on): \(a)").textSelection(.enabled).accessibilityIdentifier("roadmap.answered")
            }
        }
    }

    // MARK: facts

    private var facts: some View {
        let owner = Roadmap.get(x, "owner"), link = owner.flatMap { $0.hasPrefix("http") ? URL(string: $0) : nil }
        let back = Roadmap.status(x) == "later" ? Roadmap.get(x, "due").map { Roadmap.dayName($0, today: today) } : nil
        return DetailFacts([
            DetailFact("Area", x.topic),
            DetailFact("Who does it", when: x.done == nil) { who },
            DetailFact("Thread", when: owner != nil) {
                if let link {
                    Link(destination: link) { Label("Open its thread", systemImage: "arrow.up.right").labelStyle(.titleAndIcon) }.foregroundStyle(Theme.accent)
                } else { Text(owner ?? "").textSelection(.enabled) }
            },
            DetailFact("Branch", when: Roadmap.get(x, "branch") != nil) {
                Text((Roadmap.get(x, "branch") ?? "").replacingOccurrences(of: "claude/project-thread-", with: "")).monospaced().textSelection(.enabled)
            },
            DetailFact("Comes back", back.map { $0.prefix(1).uppercased() + $0.dropFirst() }),
            DetailFact("Sent from", x.screen),
            DetailFact("Added", Roadmap.addedWords(x, today: today)),
        ])
    }

    @ViewBuilder private var who: some View {
        if model.working.contains(x.id) {
            LoadingNote(what: "Claude is on it…")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                KitSwitch(items: [("claude", "Claude"), ("me", "Me"), ("unclear", "Unclear")], selection: Binding(get: { x.who ?? "" }, set: { give($0) }))
                    .fixedSize()
                    .disabled(model.error != nil)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("roadmap.who")
                if x.who == "claude" && !ask && Ideas.goesToDoor(x) { Text("Send it from the laptop, where Nexus is changed").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
        }
    }
    private func give(_ who: String) {
        switch who {
        case "claude": model.claude(x)
        case "me": model.me(x)
        default: model.unclear(x)
        }
    }
}

/// His answer: it stays on the ask, where the thread on it reads it, and the ask goes back to that thread.
private struct RoadmapAnswerBox: View {
    let model: IdeasModel
    let x: Idea
    let drafts: RoadmapDrafts

    var body: some View {
        let said = drafts.answers[x.id] ?? ""
        VStack(alignment: .trailing, spacing: 4) {
            WrittenField(text: Binding(get: { drafts.answers[x.id] ?? "" }, set: { drafts.answers[x.id] = $0.isEmpty ? nil : $0 }),
                         placeholder: "Your answer…", id: "roadmap.answer", hint: "send", onSubmit: send)
            Button("Answer", action: send)
                .mainButton().controlSize(.small)
                .disabled(said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.error != nil)
                .accessibilityIdentifier("roadmap.answer.send")
        }
        .padding(.leading, 12).padding([.trailing, .bottom], 8).padding(.top, 2)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }

    private func send() { if model.answer(x, drafts.answers[x.id] ?? "") { drafts.answers[x.id] = nil } }
}

// MARK: menus

@MainActor private func track(_ model: IdeasModel, _ x: Idea) { model.setAsk(x, ["status": "asked"], message: "On the Roadmap: \(x.shownTitle)") }
@MainActor private func park(_ model: IdeasModel, _ x: Idea) { model.setAsk(x, ["status": "parked"], message: "Parked: \(x.shownTitle)") }

/// Where an ask stands, the one it is at ticked; Later asks for the day it comes back, Shipped ticks it done.
struct RoadmapStandItems: View {
    let model: IdeasModel
    let x: Idea

    var body: some View {
        let now = Roadmap.status(x), today = Days.today()
        ForEach(["waiting", "asked", "building", "built"], id: \.self) { item($0, now) }
        Menu {
            Button("In a week") { later(Days.add(today, 7)) }
            Button("In two weeks") { later(Days.add(today, 14)) }
            Button("In a month") { later(Days.add(today, 30)) }
        } label: { if now == "later" { Label("Later…", systemImage: "checkmark") } else { Text("Later…") } }
        ForEach(["parked", "shipped"], id: \.self) { item($0, now) }
    }

    private func item(_ s: String, _ now: String?) -> some View {
        let word = Roadmap.word[s] ?? s
        return Button { model.setAsk(x, ["status": s], message: "\(word): \(x.shownTitle)") } label: {
            if s == now { Label(word, systemImage: "checkmark") } else { Text(word) }
        }
    }
    private func later(_ day: String) { model.setAsk(x, ["status": "later", "due": day], message: "Later, back \(Days.label(day)): \(x.shownTitle)") }
}

/// A row's hold menu, and ⋯ on what he picked (`side`: where it stands has a button of its own there).
struct RoadmapMenu: View {
    let model: IdeasModel
    let x: Idea
    var side = false
    let rename: (Idea) -> Void

    var body: some View {
        let ask = Roadmap.isAsk(x), done = x.done != nil
        Group {
            if ask && !side { SwiftUI.Section("Where it stands") { RoadmapStandItems(model: model, x: x) } }
            if !done {
                SwiftUI.Section("Who does it") {
                    who("claude", "Claude") { model.claude(x) }
                    who("me", "Me") { model.me(x) }
                    who("unclear", "Owner unclear") { model.unclear(x) }
                }
            }
            SwiftUI.Section {
                if !done && !ask { Button { track(model, x) } label: { Label("Track it as an ask", systemImage: "flag") } }
                if ask && Roadmap.stale(x, today: Days.today()) { Button { model.keep(x) } label: { Label("Keep it", systemImage: "clock") } }
                if ask && side && Roadmap.status(x) != "parked" { Button { park(model, x) } label: { Label("Park it", systemImage: "pause.circle") } }
                Button { rename(x) } label: { Label("Rename…", systemImage: "pencil") }
                Button { model.tick(x) } label: { Label(done ? "Not done after all" : "Done", systemImage: "checkmark.circle") }
            }
            Button(role: .destructive) { model.remove(x) } label: { Label("Remove", systemImage: "trash") }
        }
        .disabled(model.error != nil)
    }

    private func who(_ id: String, _ name: String, _ give: @escaping () -> Void) -> some View {
        Button(action: give) { if x.who == id { Label(name, systemImage: "checkmark") } else { Text(name) } }
            .disabled(model.working.contains(x.id))
    }
}
