import SwiftUI
import NexusCore

/// One listening paper: how to sit it (exam or practice), the sitting, its marking, and the result with the script. The state is
/// ListenSitting's (ListenLibrary.swift), so an exam goes on while you look elsewhere.
struct ListenPaperPage: View {
    let workstreamId: String
    let paperId: String
    @Environment(NexusStore.self) private var store
    @Environment(\.scenePhase) private var scene
    @State private var sit: ListenSitting
    @State private var stopping = false
    @State private var handing = false
    @State private var card: SpanishCardTarget?

    init(workstreamId: String, paperId: String) {
        self.workstreamId = workstreamId
        self.paperId = paperId
        _sit = State(initialValue: ListenSitting.take(workstreamId, paperId))
    }

    var body: some View {
        ScrollView {
            content.padding(16).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Kit.page)
        .safeAreaInset(edge: .top, spacing: 0) {
            if sit.phase == .sitting, let r = sit.run, let p = sit.paper { bar(r, p) }
        }
        .navigationTitle(sit.paper?.title ?? "Listening paper")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if sit.phase == .sitting {
                ToolbarItem(placement: .primaryAction) {
                    Button("Stop", role: .destructive) { stopping = true }.accessibilityIdentifier("listen-stop")
                }
            }
        }
        .confirmationDialog("Stop without marks? Your answers are thrown away.", isPresented: $stopping, titleVisibility: .visible) {
            Button("Stop and throw away", role: .destructive) { sit.quit() }
        }
        .alert("Listening", isPresented: Binding(get: { sit.problem != nil }, set: { if !$0 { sit.problem = nil } })) {
            Button("OK") { sit.problem = nil }
        } message: { Text(sit.problem ?? "") }
        .sheet(item: $card) { t in SpanishAddCardSheet(workstreamId: workstreamId, draft: t.draft) }
        .task {
            SpanishLibrary.shared.refreshIfChanged(store)
            if sit.phase == .loading || sit.phase == .start { await sit.load(store) }
        }
        .onAppear { sit.appeared() }
        .onDisappear { sit.disappeared() }
        .onChange(of: scene) { _, now in if now == .active { ListenVoice.shared.wake() } }
    }

    @ViewBuilder
    private var content: some View {
        switch sit.phase {
        case .loading: ProgressView().frame(maxWidth: .infinity)
        case .failed(let why): box { Text(why).font(.nx(.callout)).foregroundStyle(Theme.late) }
        case .start: if let p = sit.paper { start(p) }
        case .sitting: if let p = sit.paper, let r = sit.run { sitting(p, r) }
        case .marking:
            box {
                HStack(spacing: 10) { ProgressView(); Text("Marking. Claude reads the written answers that aren't word for word…").font(.nx(.callout)) }
            }
        case .result: if let p = sit.solved, let a = sit.attempt { ListenResult(sit: sit, paper: p, attempt: a, addCard: addCard) }
        }
    }

    private func addCard(_ w: ListenPaper.Word) {
        card = SpanishCardTarget(draft: SpanishCards.Draft(front: w.es, back: w.en, deck: SpanishLibrary.shared.defaultDeck(workstreamId)))
    }

    private func box<C: View>(@ViewBuilder _ c: @escaping () -> C) -> some View { ListenBox(content: c) }

    // MARK: before it

    private func start(_ p: ListenPaper) -> some View {
        let left = sit.left
        let can = OralLibrary.shared.canWrite(store)
        return VStack(alignment: .leading, spacing: 14) {
            Text(Self.about(p)).font(.nx(.callout)).foregroundStyle(.secondary)
            if let left {
                box {
                    Text("You were in the middle of it").font(.nx(.headline))
                    Text(left.exam ? "Exam · " + left.label(p.texts.map(\.letter)) : "Practice").font(.nx(.callout)).foregroundStyle(.secondary)
                    Button { sit.carryOn() } label: { Label("Carry on", systemImage: "play.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!can)
                        .accessibilityIdentifier("listen-carry-on")
                }
            }
            box {
                Text("Exam").font(.nx(.headline))
                Text("As in the real paper: 3 minutes to read, then the text three times with 2 minutes between, and on to the next by itself. It can't be paused, slowed or played again.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                Button { sit.begin(exam: true) } label: { Label(left == nil ? "Start the exam" : "Start the exam from the beginning", systemImage: "timer").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .disabled(!can)
                    .accessibilityIdentifier("listen-exam")
            }
            box {
                Text("Practice").font(.nx(.headline))
                Text("No clock: play and pause, hear any line again, slow the voice down, and turn the words on when you are stuck.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                Button { sit.begin(exam: false) } label: { Label(left == nil ? "Practise" : "Practise from the beginning", systemImage: "headphones").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .disabled(!can)
                    .accessibilityIdentifier("listen-practice")
            }
            if !sit.tries.isEmpty {
                Text("Earlier tries").font(.nx(.headline))
                ForEach(Array(sit.tries.enumerated()), id: \.offset) { _, t in tryRow(t) }
            }
        }
    }

    private func tryRow(_ t: JSONValue) -> some View {
        let stamp = t["stamp"]?.string ?? ""
        let at = t["at"]?.string ?? stamp
        let mode = t["mode"]?.string == "exam" ? "Exam" : "Practice"
        let minutes = Int(t["minutes"]?.number ?? 0)
        let got = Int(t["got"]?.number ?? 0)
        let max = Int(t["max"]?.number ?? 0)
        return Button { Task { await sit.show(store, attempt: stamp) } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Days.label(String(at.prefix(10)))).font(.nx(.body, .medium)).foregroundStyle(Color.primary)
                    Text("\(mode) · \(minutes) min").font(.nx(.caption)).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(got)/\(max)").font(.nx(.body, .semibold)).monospacedDigit().foregroundStyle(Color.primary)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("listen-try")
    }

    static func about(_ p: ListenPaper) -> String {
        var parts: [String] = [ListenPage.kind(p.kind)]
        if !p.themeName.isEmpty { parts.append(p.themeName) }
        parts.append("\(p.max) marks")
        return parts.joined(separator: " · ")
    }

    // MARK: the bar over it: where the exam is, or the player

    private func bar(_ r: ListenRun, _ p: ListenPaper) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if r.exam { examBar(r, p) } else { player(r, p) }
            if p.texts.count > 1 {
                Picker("Text", selection: Binding(get: { r.open }, set: { open($0) })) {
                    ForEach(Array(p.texts.enumerated()), id: \.offset) { i, t in Text("Text \(t.letter)").tag(i) }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func open(_ i: Int) {
        guard sit.run?.open != i else { return }
        if sit.run?.exam == false { sit.hush() }
        sit.edit { r in
            r.open = i
            if !r.exam { r.line = 0 }
        }
    }

    private func examBar(_ r: ListenRun, _ p: ListenPaper) -> some View {
        HStack(spacing: 10) {
            Image(systemName: r.toSay == nil ? "timer" : "speaker.wave.2.fill").foregroundStyle(Theme.accent)
            Text(r.label(p.texts.map(\.letter))).font(.nx(.callout, .semibold)).accessibilityIdentifier("listen-step")
            Spacer(minLength: 4)
            if let ends = r.ends {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(ListenRun.clock(ends - ctx.date.timeIntervalSince1970)).font(.nx(.title3, .semibold)).monospacedDigit()
                }
            }
            if r.canGoOn {
                Button("Go on") { sit.goOn() }.buttonStyle(.bordered).accessibilityIdentifier("listen-go-on")
            }
        }
    }

    private func player(_ r: ListenRun, _ p: ListenPaper) -> some View {
        let playing = sit.saying != nil
        return HStack(spacing: 14) {
            Button { if playing { sit.hush() } else { sit.play(r.open, from: r.line, in: p) } } label: {
                Label(playing ? "Pause" : r.line > 0 ? "Go on" : "Play", systemImage: playing ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("listen-play")
            Button { sit.play(r.open, from: 0, in: p) } label: { Label("From the start", systemImage: "backward.end.fill").labelStyle(.iconOnly) }
                .accessibilityIdentifier("listen-restart")
            Menu {
                Picker("Speed", selection: Binding(get: { r.speed }, set: { v in sit.edit { $0.speed = v } })) {
                    ForEach(ListenRun.speeds, id: \.self) { s in Text(Self.speed(s)).tag(s) }
                }
            } label: { Text(Self.speed(r.speed)).font(.nx(.callout)).monospacedDigit() }
            .accessibilityIdentifier("listen-speed")
            Spacer(minLength: 4)
            Button { sit.edit { $0.words.toggle() } } label: { Text(r.words ? "Hide the words" : "Show the words").font(.nx(.callout)) }
                .accessibilityIdentifier("listen-words")
        }
    }

    static func speed(_ s: Double) -> String { s == 1 ? "1×" : "\(JSONValue.format(s))×" }

    // MARK: the sitting

    @ViewBuilder
    private func sitting(_ p: ListenPaper, _ r: ListenRun) -> some View {
        let i = r.open < p.texts.count ? r.open : 0
        let part = p.texts[i]
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Text \(part.letter) · \(part.title)").font(.nx(.title3, .semibold))
                if !part.about.isEmpty { Text(part.about).font(.nx(.callout)).foregroundStyle(.secondary) }
                Text("\(r.answered(part)) of \(part.max) answered").font(.nx(.caption)).monospacedDigit().foregroundStyle(.secondary)
            }
            if !r.exam {
                box { ListenScript(sit: sit, paper: p, text: i, words: r.words, whys: []) }
            }
            ForEach(Array(part.questions.enumerated()), id: \.offset) { _, q in
                box { ListenQuestion(sit: sit, question: q) }
            }
            Button { if r.exam && r.step != .over { handing = true } else { sit.handIn(store) } } label: {
                Label("Hand in and mark", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("listen-hand-in")
            .confirmationDialog("Hand in before the end? The exam stops here.", isPresented: $handing, titleVisibility: .visible) {
                Button("Hand in now") { sit.handIn(store) }
            }
        }
        // a new text starts at its own fields
        .id(i)
    }
}

/// A resting block, as the oral's screens have.
struct ListenBox<C: View>: View {
    @ViewBuilder var content: () -> C
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: a question being answered

private struct ListenQuestion: View {
    let sit: ListenSitting
    let question: ListenPaper.Question

    var body: some View {
        Text(question.ask).font(.nx(.callout, .semibold))
        ForEach(question.items, id: \.n) { i in item(i) }
    }

    @ViewBuilder
    private func item(_ i: ListenPaper.Item) -> some View {
        let given = sit.run?.answers[i.n] ?? []
        VStack(alignment: .leading, spacing: 6) {
            if !i.text.isEmpty { ListenItemText(item: i) }
            if question.written {
                TextField(question.type == "gaps" ? "Up to three words" : "Tu respuesta", text: Binding(get: { sit.run?.text(i.n) ?? "" }, set: { v in sit.edit { $0.write(i.n, v) } }))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .accessibilityIdentifier("listen-answer-\(i.n)")
            } else {
                let most = question.most(i)
                if most > 1 {
                    Text("\(given.count) of \(most) chosen").font(.nx(.caption)).monospacedDigit().foregroundStyle(given.count == most ? Theme.accent : .secondary)
                }
                ForEach(question.choices(i), id: \.k) { o in
                    option(o, item: i, on: given.contains(o.k), most: most)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func option(_ o: ListenPaper.Option, item: ListenPaper.Item, on: Bool, most: Int) -> some View {
        let icon: String = most > 1 ? (on ? "checkmark.square.fill" : "square") : (on ? "largecircle.fill.circle" : "circle")
        return Button { sit.edit { $0.tick(item.n, o.k, most: most) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: icon).foregroundStyle(on ? Theme.accent : Color.secondary)
                Text(o.k).font(.nx(.callout, .semibold)).foregroundStyle(.secondary)
                Text(o.t).font(.nx(.callout)).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("listen-opt-\(item.n)-\(o.k)")
    }
}

private struct ListenItemText: View {
    let item: ListenPaper.Item
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(item.n)").font(.nx(.callout, .semibold)).monospacedDigit().foregroundStyle(.secondary)
            Text(item.text.replacingOccurrences(of: "___", with: "______")).font(.nx(.body))
        }
    }
}

// MARK: the script

/// The lines, each played on its own. Without `words` only who speaks shows; `whys` are the words that gave the answers, marked.
private struct ListenScript: View {
    let sit: ListenSitting
    let paper: ListenPaper
    let text: Int
    var words: Bool
    var whys: [String]

    var body: some View {
        let part = paper.texts[text]
        Text(words ? "The script" : "Hear a line again").font(.nx(.callout, .semibold))
        ForEach(Array(part.lines.enumerated()), id: \.offset) { i, l in line(i, l) }
    }

    private func line(_ i: Int, _ l: ListenPaper.Line) -> some View {
        let on = sit.saying == ListenSitting.Spot(text: text, line: i)
        return Button { if on { sit.hush() } else { sit.play(text, from: i, only: true, in: paper) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: on ? "stop.fill" : "play.fill").font(.caption).foregroundStyle(Theme.accent).frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(words ? l.who : "\(i + 1) · \(l.who)").font(.nx(.caption, .medium)).foregroundStyle(.secondary)
                    if words { Text(Self.marked(l.text, whys)).font(.nx(.callout)).foregroundStyle(Color.primary).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("listen-line-\(i)")
    }

    static func marked(_ line: String, _ whys: [String]) -> AttributedString {
        var a = AttributedString(line)
        for r in ListenPaper.heard(whys, in: line) {
            if let at = Range(r, in: a) {
                a[at].swiftUI.backgroundColor = Theme.accent.opacity(0.18)
                a[at].swiftUI.foregroundColor = Theme.accent
            }
        }
        return a
    }
}

// MARK: the result

private struct ListenResult: View {
    let sit: ListenSitting
    let paper: ListenPaper
    let attempt: ListenPaper.Attempt
    let addCard: (ListenPaper.Word) -> Void
    @Environment(NexusStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ListenBox {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(attempt.got) of \(attempt.max)").font(.nx(.title2, .semibold)).monospacedDigit().accessibilityIdentifier("listen-mark")
                    Spacer()
                    Text((attempt.mode == "exam" ? "Exam" : "Practice") + " · \(attempt.minutes) min").font(.nx(.callout)).foregroundStyle(.secondary)
                }
                if paper.texts.count > 1 {
                    ForEach(paper.texts, id: \.letter) { t in
                        HStack {
                            Text("Text \(t.letter) · \(t.title)").font(.nx(.callout))
                            Spacer()
                            Text("\(attempt.got(t))/\(t.max)").font(.nx(.callout, .medium)).monospacedDigit()
                        }
                    }
                }
                Button { sit.again() } label: { Label("Do it again", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("listen-again")
            }
            ForEach(Array(paper.texts.enumerated()), id: \.offset) { i, t in text(i, t) }
        }
    }

    @ViewBuilder
    private func text(_ i: Int, _ t: ListenPaper.Part) -> some View {
        let whys = t.questions.flatMap(\.items).map(\.why).filter { !$0.isEmpty }
        Text("Text \(t.letter) · \(t.title)").font(.nx(.title3, .semibold)).padding(.top, 6)
        ForEach(Array(t.questions.enumerated()), id: \.offset) { _, q in
            ListenBox {
                Text(q.ask).font(.nx(.callout, .semibold))
                ForEach(q.items, id: \.n) { item in answer(q, item) }
            }
        }
        ListenBox { ListenScript(sit: sit, paper: paper, text: i, words: true, whys: whys) }
        if !t.words.isEmpty {
            ListenBox {
                Text("Useful words").font(.nx(.callout, .semibold))
                ForEach(Array(t.words.enumerated()), id: \.offset) { _, w in
                    HStack(alignment: .firstTextBaseline) {
                        Text(w.es).font(.nx(.callout, .medium))
                        Text(w.en).font(.nx(.callout)).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button("Add to deck") { addCard(w) }.font(.nx(.caption)).buttonStyle(.borderless).accessibilityIdentifier("listen-add-card")
                    }
                }
            }
        }
    }

    private func answer(_ q: ListenPaper.Question, _ item: ListenPaper.Item) -> some View {
        let mark = attempt.marks[item.n] ?? ListenPaper.Mark(got: 0, max: item.marks, by: "code")
        let given = attempt.answers[item.n] ?? []
        let whole = mark.got >= mark.max
        let mine = given.isEmpty ? "No answer" : ListenPaper.shown(given, q, item)
        let right = q.written ? item.answers.joined(separator: " / ") : ListenPaper.shown(item.answers, q, item)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                if !item.text.isEmpty { ListenItemText(item: item) }
                Spacer(minLength: 8)
                Text("\(mark.got)/\(mark.max)").font(.nx(.callout, .semibold)).monospacedDigit().foregroundStyle(whole ? Theme.accent : Theme.late)
            }
            Label {
                Text(mine).font(.nx(.callout))
            } icon: { Image(systemName: whole ? "checkmark.circle.fill" : "xmark.circle").foregroundStyle(whole ? Theme.accent : Theme.late) }
            if !whole { Text("Right: " + right).font(.nx(.callout, .medium)) }
            if !item.why.isEmpty { Text("Heard: " + item.why).font(.nx(.caption)).foregroundStyle(.secondary) }
            if !mark.note.isEmpty { Text(mark.note).font(.nx(.caption)).foregroundStyle(Theme.claude) }
            if mark.by == "unread" { Text("Claude couldn't read this one. Count it yourself if it is right.").font(.nx(.caption)).foregroundStyle(Theme.soon) }
            if mark.by == "you" { Text("You counted this one.").font(.nx(.caption)).foregroundStyle(.secondary) }
            if attempt.canCount(q, item) {
                Button("That should count") { sit.count(store, item) }
                    .font(.nx(.callout)).buttonStyle(.borderless)
                    .disabled(!OralLibrary.shared.canWrite(store))
                    .accessibilityIdentifier("listen-count-\(item.n)")
            }
        }
        .padding(.vertical, 4)
    }
}
