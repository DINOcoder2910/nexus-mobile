import SwiftUI
import UserNotifications
import NexusCore

/// Live help while a meeting records on the iPad or iPhone: the device's own speech recognition hears it, and a laptop answers
/// through the hub (`POST /v2/ask {kind: "live-duo" | "live-g14", what, args}`, run by that laptop's Nexus like its own Live column):
/// English for Hindi or Hinglish lines, a card for each thing named with its figures, answers to questions asked, tasks as said,
/// Ask Live and Catch me up. "Runs on" Auto asks the Duo first and the G14 when the Duo is closed. At Stop it is kept as `live.json`
/// in the recording's folder, the laptop's format, so Claude reads it when it prepares the recording.
enum LiveHelpSettings {
    static let onKey = "live.help"
    static let machineKey = "live.machine"
    static var on: Bool { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }
    /// "auto" (the Duo, else the G14), "duo" or "g14"
    static var machine: String { UserDefaults.standard.string(forKey: machineKey) ?? "auto" }
    /// your first name: a line that says it pings you
    static let nameKey = "live.name"
    @MainActor static var name: String {
        let n = (UserDefaults.standard.string(forKey: nameKey) ?? "").trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { return n }
        return RecordingDemo.on ? "Ayaan" : ""
    }
}

@MainActor @Observable
final class LiveHelp {
    static let shared = LiveHelp()

    struct Line: Identifiable {
        var id: Int
        var at: Double
        var text: String
        var en: String?
        var answer: String?
        var named = false
    }
    struct Fact: Identifiable {
        var label: String
        var value: String
        var id: String { label }
    }
    struct Answer: Identifiable {
        var about: String
        var answer: String
        var id: String { about }
    }
    struct Card: Identifiable {
        var name: String
        var kind: String
        var at: Double
        var about: String
        var facts: [Fact]
        var answers: [Answer]
        var id: String { name }
    }
    struct Todo: Identifiable {
        var text: String
        var who: String
        var due: String?
        var at: Double
        var kept: Bool
        var id: String { text }
    }
    struct Note: Identifiable {
        var at: Double
        var text: String
        var id: String { "\(at)" + text }
    }
    struct QA: Identifiable {
        var q: String
        var a: String?
        var at: Double
        var id: String { q + "\(at)" }
    }

    var running = false
    var lines: [Line] = []
    var cards: [Card] = []
    var todos: [Todo] = []
    var suggest: [String] = []
    var asked: [QA] = []
    var catchup: String?
    var notes: [Note] = []
    var catching = false
    /// the last line that said your name
    var named: Line?
    /// Catch me up came by itself as you came back to the app
    var back = false
    /// show only the English of a translated line
    var englishOnly = false
    /// "Duo" or "G14": the computer that answered last
    var via: String?
    var problem: String?
    @ObservationIgnored private var sent = 0
    @ObservationIgnored private var pump: Task<Void, Never>?
    @ObservationIgnored private var clock: @MainActor () -> Double = { 0 }
    @ObservationIgnored private var awayAt: Date?

    /// A meeting starts: `now` gives the recording's moment in seconds.
    func begin(now: @escaping @MainActor () -> Double) {
        lines = []; cards = []; todos = []; suggest = []; asked = []; notes = []
        catchup = nil; via = nil; problem = nil; sent = 0
        named = nil; back = false; awayAt = nil
        clock = now
        running = true
        LiveCoach.shared.begin()
        pump?.cancel()
        pump = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(RecordingDemo.on ? 1 : 6))
                guard !Task.isCancelled else { return }
                await self.turn()
            }
        }
    }

    /// The line that said your name as it is now (its English comes a moment after it's heard); English only shows just that.
    func namedText(_ l: Line) -> String {
        var cur: Line = l
        for x in lines where x.id == l.id { cur = x }
        if englishOnly, let en = cur.en { return en }
        return cur.text
    }

    /// A line heard.
    func heard(_ at: Double, _ text: String) {
        guard running else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var l = Line(id: lines.count, at: at, text: t)
        if saysName(t) {
            l.named = true
            named = l
            ping(t)
        }
        lines.append(l)
    }

    private func saysName(_ t: String) -> Bool {
        let n = LiveHelpSettings.name.split(separator: " ").first.map(String.init) ?? ""
        guard n.count >= 3 else { return false }
        let words = t.lowercased().split { !$0.isLetter }
        return words.contains { $0 == n.lowercased() }
    }

    /// a notification when the app isn't in front (the recording goes on in the background)
    private func ping(_ t: String) {
        guard !RecordingDemo.on, UIApplication.shared.applicationState != .active else { return }
        let c = UNMutableNotificationContent()
        c.title = "Your name came up"
        c.body = t
        c.sound = .default
        let told = NoticeEntry(nid: "live-name-\(lines.count)", at: NoticeBook.ms(), kind: "live", title: c.title, body: t)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: told.nid, content: c, trigger: nil)) { e in
            if e == nil { NoticeBook.shared.told(told) }
        }
    }

    /// the app went to the background / came back: away two minutes or more during a meeting, Catch me up comes by itself
    func left() { if running { awayAt = Date() } }
    func returned() async {
        guard let a = awayAt else { return }
        awayAt = nil
        let gone: Double = Date().timeIntervalSince(a)
        let least: Double = RecordingDemo.on ? 0 : 120
        guard running, lines.count >= 2, gone >= least else { return }
        await catchUp()
        back = true
    }

    /// a card's figures and answers as a pinned note: Claude's summary of the recording gets it
    func keep(_ c: Card) {
        var parts: [String] = []
        for a in c.answers { parts.append(a.about + ": " + a.answer) }
        for f in c.facts { parts.append(f.label + " " + f.value) }
        let body = parts.isEmpty ? c.about : parts.joined(separator: "; ")
        notes.append(Note(at: clock(), text: c.name + ": " + body))
    }

    /// The meeting ends: what was found goes into `live.json` beside the recording (when there is anything).
    func end(folder: URL) async {
        pump?.cancel(); pump = nil
        guard running else { return }
        running = false
        LiveCoach.shared.end(recording: Recordings.dir + "/" + folder.lastPathComponent)
        if lines.isEmpty && cards.isEmpty { return }
        try? FolderAccess.write(folder.appendingPathComponent("live.json"), saved.pretty + "\n")
    }

    // MARK: asking the laptop

    private func turn() async {
        guard running, lines.count > sent else { return }
        let first = sent
        sent = lines.count
        let before = max(0, first - 6)
        var args: [(String, JSONValue)] = []
        args.append(("lines", .array(lines[first...].map(json))))
        args.append(("before", .array(lines[before..<first].map(json))))
        args.append(("known", .array(cards.map { .string($0.name) })))
        do {
            apply(try await ask("meetingTurn", .object(args)))
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Ask Live: a question only the user sees, answered from what was said so far.
    func askLive(_ q: String) async {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        asked.append(QA(q: q, a: nil, at: clock()))
        let i = asked.count - 1
        let args: JSONValue = .object([("lines", .array(lines.map(json))), ("notes", .array(notesJSON)), ("question", .string(q))])
        do {
            let r = try await ask("meetingAsk", args)
            if i < asked.count { asked[i].a = r["text"]?.string ?? "No answer." }
        } catch {
            if i < asked.count { asked[i].a = error.localizedDescription }
        }
    }

    /// Catch me up: where the meeting stands, in three lines.
    func catchUp() async {
        back = false
        catching = true
        defer { catching = false }
        let args: JSONValue = .object([("lines", .array(lines.map(json))), ("notes", .array(notesJSON))])
        do {
            let r = try await ask("meetingCatchup", args)
            catchup = r["text"]?.string
        } catch {
            catchup = error.localizedDescription
        }
    }

    private func ask(_ what: String, _ args: JSONValue) async throws -> JSONValue {
        let r = await answer(what, args)
        if let v = r.value { return v }
        throw HubAsk.Failure(kind: "hub", words: r.said.last ?? "No computer answered: open Nexus on the Duo or the G14.")
    }

    /// The first computer that answers, in the order Settings gives; without one, what each of them said.
    func answer(_ what: String, _ args: JSONValue) async -> (value: JSONValue?, said: [String]) {
        if RecordingDemo.on {
            via = "Duo"
            return (LiveHelp.demo(what, args), [])
        }
        let order: [String] = LiveHelpSettings.machine == "auto" ? ["duo", "g14"] : [LiveHelpSettings.machine]
        var said: [String] = []
        for m in order {
            do {
                let body: JSONValue = .object([("kind", .string("live-" + m)), ("what", .string(what)), ("args", args)])
                let r = try await HubAsk.call("POST", "/v2/ask", body: body, timeout: 30)
                if let e = r["error"]?.string {
                    said.append(e)
                    continue
                }
                via = m == "duo" ? "Duo" : "G14"
                return (r["result"] ?? .null, [])
            } catch {
                said.append(error.localizedDescription)
            }
        }
        return (nil, said)
    }

    private var notesJSON: [JSONValue] {
        var out: [JSONValue] = []
        for n in notes { out.append(.object([("at", .number(n.at)), ("text", .string(n.text))])) }
        return out
    }

    /// one microphone hears everyone in the room
    static let who = "Room"

    private func json(_ l: Line) -> JSONValue {
        var o: [(String, JSONValue)] = [("i", .number(Double(l.id))), ("at", .number(l.at)), ("who", .string(LiveHelp.who)), ("text", .string(l.text))]
        if let en = l.en { o.append(("en", .string(en))) }
        return .object(o)
    }

    private func at(_ line: JSONValue?) -> Double {
        guard let n = line?.number else { return clock() }
        let i = Int(n)
        return i >= 0 && i < lines.count ? lines[i].at : clock()
    }

    private func apply(_ r: JSONValue) {
        for l in r["lines"]?.array ?? [] {
            guard let n = l["i"]?.number, let en = l["en"]?.string else { continue }
            let i = Int(n)
            if i >= 0 && i < lines.count { lines[i].en = en }
        }
        for t in r["topics"]?.array ?? [] {
            guard let name = t["name"]?.string, !cards.contains(where: { $0.name.lowercased() == name.lowercased() }) else { continue }
            var facts: [Fact] = []
            for f in t["facts"]?.array ?? [] {
                if let l = f["label"]?.string, let v = f["value"]?.string { facts.append(Fact(label: l, value: v)) }
            }
            cards.insert(Card(name: name, kind: t["kind"]?.string ?? "other", at: at(t["line"]), about: t["about"]?.string ?? "", facts: facts, answers: []), at: 0)
        }
        for a in r["asks"]?.array ?? [] {
            guard let about = a["about"]?.string, let answer = a["answer"]?.string else { continue }
            let topic = a["topic"]?.string ?? ""
            if !topic.isEmpty, let c = cards.firstIndex(where: { $0.name.lowercased() == topic.lowercased() }) {
                cards[c].answers.append(Answer(about: about, answer: answer))
            } else if let n = a["line"]?.number, Int(n) >= 0, Int(n) < lines.count {
                lines[Int(n)].answer = answer
            }
        }
        for t in r["todos"]?.array ?? [] {
            guard let text = t["text"]?.string, !todos.contains(where: { $0.text == text }) else { continue }
            todos.append(Todo(text: text, who: t["who"]?.string ?? "", due: t["due"]?.string, at: at(t["line"]), kept: false))
        }
        let s = (r["suggest"]?.array ?? []).compactMap { $0.string }
        if !s.isEmpty { suggest = s }
    }

    /// `live.json` as the laptop writes it (`meetingSave`)
    private var saved: JSONValue {
        var cs: [JSONValue] = []
        for c in cards {
            var facts: [JSONValue] = []
            for f in c.facts { facts.append(.object([("label", .string(f.label)), ("value", .string(f.value))])) }
            var asks: [JSONValue] = []
            for a in c.answers { asks.append(.object([("about", .string(a.about)), ("at", .number(c.at)), ("answer", .string(a.answer))])) }
            let known: JSONValue = .object([("about", .string(c.about)), ("facts", .array(facts))])
            cs.append(.object([("name", .string(c.name)), ("kind", .string(c.kind)), ("at", .number(c.at)), ("line", .null), ("asks", .array(asks)), ("known", known)]))
        }
        var ts: [JSONValue] = []
        for t in todos {
            var o: [(String, JSONValue)] = [("text", .string(t.text)), ("who", .string(t.who)), ("at", .number(t.at)), ("kept", .bool(t.kept))]
            if let d = t.due { o.append(("due", .string(d))) }
            ts.append(.object(o))
        }
        var qs: [JSONValue] = []
        for q in asked { qs.append(.object([("q", .string(q.q)), ("a", q.a.map { JSONValue.string($0) } ?? JSONValue.null), ("at", .number(q.at))])) }
        var o: [(String, JSONValue)] = [("format", .string("nexus-live/1")), ("lines", .array(lines.map(json))), ("notes", .array(notesJSON))]
        o.append(("cards", .array(cs)))
        o.append(("todos", .array(ts)))
        o.append(("asked", .array(qs)))
        o.append(("device", .string(Device.name)))
        if let v = via { o.append(("answeredBy", .string(v))) }
        return .object(o)
    }

    // MARK: the UI check's answers (no hub, no Claude)

    static func demo(_ what: String, _ args: JSONValue) -> JSONValue {
        switch what {
        case "meetingCoach", "callPlans", "callPlanUsed": return LiveCoach.demo(what, args)
        case "meetingAsk": return .object([("text", .string("Thu 10 Dec: the econ unit test, chapters 8 to 10."))])
        case "meetingCatchup": return .object([("text", .string("- Ms Rivera is writing your counsellor letter\n- She wants your activities list by Friday\n- Virginia Tech came up: about 57% get in"))])
        default: break
        }
        var lines: [JSONValue] = []
        var topics: [JSONValue] = []
        var asks: [JSONValue] = []
        var todos: [JSONValue] = []
        for l in args["lines"]?.array ?? [] {
            let text = (l["text"]?.string ?? "").lowercased()
            let i = l["i"] ?? .null
            if text.contains("virginia tech") {
                lines.append(.object([("i", i), ("en", .string("What is Virginia Tech's acceptance rate?"))]))
                let facts: JSONValue = .array([
                    .object([("label", .string("Acceptance rate")), ("value", .string("About 57%"))]),
                    .object([("label", .string("Students")), ("value", .string("About 38,000"))]),
                    .object([("label", .string("Where")), ("value", .string("Blacksburg, Virginia"))]),
                ])
                topics.append(.object([("name", .string("Virginia Tech")), ("kind", .string("university")), ("line", i), ("about", .string("A public research university, strong in engineering.")), ("facts", facts)]))
                asks.append(.object([("topic", .string("Virginia Tech")), ("about", .string("acceptance rate")), ("answer", .string("About 57% of applicants get in.")), ("line", i)]))
            }
            if text.contains("activities list") {
                todos.append(.object([("text", .string("Send Ms Rivera the activities list")), ("who", .string("You")), ("due", .string("Friday")), ("line", i)]))
            }
        }
        return .object([("lines", .array(lines)), ("topics", .array(topics)), ("asks", .array(asks)), ("suggest", .array([.string("Which essay should the letter mention?")])), ("todos", .array(todos))])
    }
}

/// What live help found, under the recording's buttons while a meeting records.
struct LiveHelpView: View {
    @State private var help = LiveHelp.shared
    @State private var question = ""
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LiveCoachView()
            HStack {
                Label(heading, systemImage: "sparkles")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button(help.catching ? "Catching up…" : "Catch me up") { Task { await help.catchUp() } }
                    .font(.caption).softButton().disabled(help.catching)
                    .accessibilityIdentifier("live-catchup")
            }
            if let p = help.problem {
                Text(p).font(.caption).foregroundStyle(.orange).accessibilityIdentifier("live-problem")
            }
            if let n = help.named {
                HStack(alignment: .top) {
                    Image(systemName: "bell.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your name, at " + Recordings.clock(n.at)).font(.caption.weight(.semibold))
                        Text(help.namedText(n)).font(.callout)
                    }
                    Spacer()
                    Button { help.named = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                }
                .padding(10)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("live-named")
            }
            if let c = help.catchup {
                if help.back { Text("While you were away").font(.caption.weight(.semibold)).accessibilityIdentifier("live-away") }
                Text(c).font(.callout).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("live-catch")
            }
            ForEach(help.cards) { c in LiveHelpCard(card: c) { help.keep(c) } }
            if help.lines.contains(where: { $0.en != nil }) {
                Toggle("English only", isOn: $help.englishOnly).font(.caption).toggleStyle(.button).softButton()
                    .accessibilityIdentifier("live-english")
            }
            ForEach(help.lines.suffix(4)) { l in
                VStack(alignment: .leading, spacing: 2) {
                    if !(help.englishOnly && l.en != nil) {
                        Text(l.text).font(.callout).foregroundStyle(l.en == nil ? .primary : .secondary)
                    }
                    if let en = l.en { Text(en).font(.callout.weight(.medium)).accessibilityIdentifier("live-en") }
                    if let a = l.answer { Text(a).font(.caption).foregroundStyle(Theme.accent) }
                }
                .padding(.leading, l.named ? 6 : 0)
                .overlay(alignment: .leading) { if l.named { Rectangle().fill(.orange).frame(width: 3) } }
            }
            if !help.todos.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tasks said").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach($help.todos) { $t in
                        Toggle(isOn: $t.kept) {
                            Text(todoLine(t)).font(.callout)
                        }
                        .toggleStyle(.button).softButton().tint(t.kept ? Theme.accent : .secondary)
                        .accessibilityIdentifier("live-todo")
                    }
                }
            }
            ForEach(help.suggest, id: \.self) { s in
                Button { Task { await help.askLive(s) } } label: { Label(s, systemImage: "questionmark.bubble").font(.caption) }
                    .buttonStyle(.borderless).accessibilityIdentifier("live-suggest")
            }
            ForEach(help.notes) { n in
                Label(n.text, systemImage: "pin.fill").font(.caption).accessibilityIdentifier("live-note")
            }
            ForEach(help.asked) { q in
                VStack(alignment: .leading, spacing: 2) {
                    Text(q.q).font(.caption).foregroundStyle(.secondary)
                    Text(q.a ?? "…").font(.callout).accessibilityIdentifier("live-answer")
                }
            }
            HStack {
                WrittenField(text: $question, placeholder: "Ask Live", boxed: true, id: "live-ask-field", hint: "send", staysOpen: true, onSubmit: send)
                Button("Ask", action: send).softButton().disabled(question.isEmpty).accessibilityIdentifier("live-ask")
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: phase) { _, p in
            if p == .background { help.left() }
            if p == .active { Task { await help.returned() } }
        }
    }

    private var heading: String {
        guard let v = help.via else { return "Live help · listening" }
        return "Live help · answered by the " + v
    }

    private func todoLine(_ t: LiveHelp.Todo) -> String {
        guard let d = t.due else { return t.text }
        return t.text + " · " + d
    }

    private func send() {
        let q = question
        question = ""
        Task { await help.askLive(q) }
    }
}

/// One thing named in the meeting: what it is, its figures, answers to what was asked about it.
struct LiveHelpCard: View {
    var card: LiveHelp.Card
    var keep: () -> Void = {}
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(card.name).font(.headline)
                Text(card.kind).font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text(Recordings.clock(card.at)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Button(action: keep) { Image(systemName: "pin") }.buttonStyle(.borderless)
                    .accessibilityLabel("Keep in notes").accessibilityIdentifier("live-card-keep")
            }
            if !card.about.isEmpty { Text(card.about).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            ForEach(card.answers) { a in
                Text(a.answer).font(.callout.weight(.semibold)).foregroundStyle(Theme.accent).accessibilityIdentifier("live-card-answer")
            }
            if !card.facts.isEmpty {
                // plain rows, not a lazy grid: this card is in a list's row, which is as tall as it says, and a lazy grid guesses first
                let across = sizeClass == .regular ? 4 : 2
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(stride(from: 0, to: card.facts.count, by: across)), id: \.self) { from in
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(card.facts[from..<min(from + across, card.facts.count)]) { f in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(f.label).font(.caption2).foregroundStyle(.secondary)
                                    Text(f.value).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            // a short last row keeps the others' columns
                            ForEach(0..<max(0, from + across - card.facts.count), id: \.self) { _ in
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                            }
                        }
                    }
                }
            }
            Text("Figures from Claude").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live-card")
    }
}
