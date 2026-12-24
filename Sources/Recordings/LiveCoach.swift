import SwiftUI
import NexusCore

/// The Coach in Live help: a mode to turn on during a recorded call, off again at the next one. It says the next thing to say, answers
/// what they just asked and warns when something is slipping, from a call plan (`calls/`, talked through with Claude on the laptop),
/// one typed sentence, or the call alone. The laptop answers through the hub as for the rest of Live help (`meetingCoach`), in a loop
/// of its own, so neither waits for the other. What counts, what is sent and what folds: NexusCore CallCoach.
@MainActor @Observable
final class LiveCoach {
    static let shared = LiveCoach()

    private(set) var state = CallCoach()
    private(set) var problem: String?
    private(set) var loading = false
    @ObservationIgnored private var pump: Task<Void, Never>?
    @ObservationIgnored private var demoAt = 0

    /// A recording starts: Coach is off, with nothing from the last call.
    func begin() {
        pump?.cancel(); pump = nil
        state = CallCoach()
        problem = nil
        loading = false
        demoAt = 0
    }

    func set(_ on: Bool) {
        guard on != state.on else { return }
        problem = nil
        pump?.cancel(); pump = nil
        guard on else {
            state.turnOff()
            tell(false)
            return
        }
        state.turnOn(lines: LiveHelp.shared.lines.count)
        tell(true)
        Task { await loadPlans() }
        pump = Task {
            while !Task.isCancelled {
                self.look()
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
    }

    /// The recording ends (`recording` is its folder from the data folder): the plan it went by is used up.
    func end(recording: String) {
        pump?.cancel(); pump = nil
        guard state.on || state.planUsed else { return }
        if state.on { tell(false) }
        if state.planUsed, let p = state.picked, !RecordingDemo.on {
            // kept here too: a laptop that doesn't take callPlanUsed from a phone leaves the plan's file as it was
            UserDefaults.standard.set(Array((Self.usedHere + [p]).suffix(50)), forKey: Self.usedKey)
            Task { _ = await LiveHelp.shared.answer("callPlanUsed", .object([("path", .string(p)), ("recording", .string(recording))])) }
        }
        state.turnOff()
    }

    private static let usedKey = "live.coach.used"
    private static var usedHere: [String] { UserDefaults.standard.stringArray(forKey: usedKey) ?? [] }

    // MARK: what the call is for

    func choose(_ path: String?) {
        state.choose(path)
        readWants()
    }

    func setGoal(_ text: String) { state.setGoal(text) }

    private func loadPlans() async {
        loading = true
        defer { loading = false }
        let r = await LiveHelp.shared.answer("callPlans", .object([]))
        guard state.on else { return }
        guard let v = r.value else {
            problem = CallCoach.problem(r.said)
            return
        }
        let plans = (v["plans"]?.array ?? []).compactMap { CallCoach.Plan(json: $0) }
        let today = AppServices.store.today
        let event = RecordingService.shared.active.flatMap { RecordingPrep.eventAt($0.meta) }
        let before = state.picked
        state.setPlans(plans, event: event, today: today, yesterday: Days.add(today, -1), usedHere: Set(Self.usedHere))
        if state.picked != before { readWants() }
    }

    /// Every line of the plan's "What I want", from its file when it has synced here (the list holds only the first).
    private func readWants() {
        guard let p = state.picked, p.hasPrefix("calls/"), !p.contains(".."),
              let text = try? FolderAccess.read(AppServices.store.folder.appendingPathComponent(p)) else { return }
        let w = CallCoach.wants(in: text)
        if !w.isEmpty { state.setWants(w) }
    }

    // MARK: asking

    private func look() {
        // one microphone hears everyone, so every line is the room's: the laptop's coach tells from the words who is speaking
        // (nexus coach.rs SYSTEM, "Room"), and stays quiet when it can't
        let lines = LiveHelp.shared.lines.map { CallCoach.Line(i: $0.id, who: LiveHelp.who, text: $0.text) }
        var notes = RecordingService.shared.notes.map { CallCoach.Note(at: $0.at, text: $0.text) }
        for n in LiveHelp.shared.notes { notes.append(CallCoach.Note(at: n.at, text: n.text)) }
        guard let q = state.next(lines, notes: notes) else { return }
        Task { await ask(q) }
    }

    private func ask(_ q: CallCoach.Question) async {
        let r = await LiveHelp.shared.answer("meetingCoach", q.args)
        if let v = r.value {
            guard state.answered(q.number, v) else { return }
            problem = nil
            demoNext()
        } else if state.failed(q.number) {
            problem = CallCoach.problem(r.said)
        }
    }

    /// Coach on or off, so the laptop keeps a Claude started for the first question, or lets it go.
    private func tell(_ on: Bool) {
        Task { _ = await LiveHelp.shared.answer("meetingCoach", .object([("ready", .bool(on))])) }
    }

    // MARK: the UI check's call (-NexusCoachDemo beside -NexusTestRecordings): a line, its answer, the next line

    static let demoActive = ProcessInfo.processInfo.arguments.contains("-NexusCoachDemo")
    static let demoLines = [
        "Thanks for calling. What would you charge for the website?",
        "That's a lot. Could you do it for 60,000 with the app as well?",
        "Fine, 80,000 for the website then.",
    ]

    private func demoNext() {
        guard Self.demoActive, demoAt + 1 < Self.demoLines.count else { return }
        demoAt += 1
        let words = Self.demoLines[demoAt]
        Task {
            try? await Task.sleep(for: .seconds(12))
            RecordingService.shared.heard(RecordingService.shared.elapsed, words)
        }
    }

    static func demo(_ what: String, _ args: JSONValue) -> JSONValue {
        func plan(_ path: String, _ title: String, _ made: String, _ want: String, used: [JSONValue]) -> JSONValue {
            .object([("path", .string(path)), ("title", .string(title)), ("made", .string(made)), ("for", .string("")), ("want", .string(want)), ("used", .array(used))])
        }
        if what == "callPlans" {
            let today = AppServices.store.today
            let site = plan("calls/demo Website price.md", "Website price", today, "Rs 80,000 or more for the website", used: [])
            let rent = plan("calls/demo Rent.md", "Rent for the studio", Days.add(today, -9), "Rent under 20,000", used: [.string("recordings/demo")])
            return .object([("plans", .array([site, rent]))])
        }
        guard what == "meetingCoach", args["ready"] == nil else { return .object([("ok", .bool(true))]) }
        func tip(_ say: String, _ why: String, answer: String = "", about: String = "", watch: String = "", done: [JSONValue] = []) -> JSONValue {
            .object([("say", .string(say)), ("why", .string(why)), ("answer", .string(answer)), ("about", .string(about)), ("watch", .string(watch)), ("done", .array(done))])
        }
        let last = args["lines"]?.array?.last?["text"]?.string ?? ""
        switch demoLines.firstIndex(of: last) {
        case 0: return tip("", "Your opening price, with what it covers", answer: "It's 90,000 rupees for the whole site, with a year of hosting.", about: "the price")
        case 1: return tip("I can do 80,000 for the website, and price the app on its own.", "Keeps the app separate", watch: "60,000 is below your limit, and they just added the app.")
        case 2: return tip("Great. Shall we say half now and half when it goes live?", "Settle how you are paid", done: [.string("Rs 80,000 or more for the website")])
        default: return tip("", "")
        }
    }
}

/// Coach at the top of Live help: what to say, the switch, and what the call is for.
struct LiveCoachView: View {
    @State private var coach = LiveCoach.shared
    @State private var earlierOpen = false

    private var state: CallCoach { coach.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.on { card }
            HStack(spacing: 8) {
                Toggle(isOn: Binding(get: { coach.state.on }, set: { coach.set($0) })) {
                    Label("Coach", systemImage: "person.wave.2")
                }
                .toggleStyle(.button).softButton()
                .accessibilityIdentifier("live-coach")
                if state.on {
                    planMenu
                } else {
                    Text("What to say next, as they talk").font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 0)
            }
            if state.on {
                TextField("What's this call for? (optional)", text: Binding(get: { coach.state.goal }, set: { coach.setGoal($0) }))
                    .textFieldStyle(.kit).submitLabel(.done)
                    .accessibilityIdentifier("live-coach-goal")
                if let p = coach.problem {
                    Text(p).font(.nx(.caption)).foregroundStyle(Theme.dynamic(Tok.warn)).accessibilityIdentifier("live-coach-problem")
                }
                if state.planUnread {
                    Text("The laptop couldn't read that plan, so Coach goes by the call alone.").font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
                wants
                earlier
            }
        }
    }

    // MARK: what to say

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let t = state.tip {
                if !t.watch.isEmpty { warning(t.watch) }
                if !t.answer.isEmpty { answer(t) }
                if !t.say.isEmpty { say(t) }
                if !t.why.isEmpty {
                    Text(t.why).font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityIdentifier("live-coach-why")
                }
            } else {
                Text("Listening. What to say shows here.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("live-coach-listening")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface(Kit.accentWash)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("live-coach-card")
    }

    @ViewBuilder private func answer(_ t: CallCoach.Tip) -> some View {
        if !t.about.isEmpty {
            Text("They asked: " + t.about).font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("live-coach-asked")
        }
        Text(t.answer).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("live-coach-answer")
    }

    /// The line to say; after an answer it comes second, a size down.
    private func say(_ t: CallCoach.Tip) -> some View {
        Text(t.say).font(t.answer.isEmpty ? .nx(.title2, .semibold) : .nx(.headline)).foregroundStyle(Kit.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("live-coach-say")
    }

    private func warning(_ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
            Text(words).font(.nx(.callout, .semibold)).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("live-coach-watch")
        }
        .foregroundStyle(Theme.dynamic(Tok.warn))
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface(Kit.warnWash, radius: Kit.controlRadius)
    }

    // MARK: the plan, its wants, the lines before

    private var planMenu: some View {
        Menu {
            Picker("Plan", selection: Binding(get: { coach.state.picked ?? "" }, set: { coach.choose($0.isEmpty ? nil : $0) })) {
                Text("No plan").tag("")
                ForEach(state.plans) { p in Text(p.title).tag(p.path) }
            }
            .pickerStyle(.inline)
            if state.plans.isEmpty && !coach.loading { Text("Talk a call through with Claude on the laptop and its plan shows here.") }
        } label: {
            Label(planName, systemImage: "doc.text").lineLimit(1)
        }
        .softButton()
        .accessibilityLabel("Plan: " + planName)
        .accessibilityIdentifier("live-coach-plan")
    }

    private var planName: String {
        if let p = state.plan { return p.title }
        return coach.loading ? "Looking for plans" : "No plan"
    }

    @ViewBuilder private var wants: some View {
        ForEach(state.wants) { w in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: w.done ? "checkmark.circle.fill" : "circle").foregroundStyle(w.done ? Theme.accent : Kit.faint)
                Text(w.text).font(.nx(.callout)).foregroundStyle(w.done ? Kit.muted : Kit.ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(w.text)
            .accessibilityValue(w.done ? "Agreed" : "Not yet")
            .accessibilityIdentifier("live-coach-want")
        }
    }

    @ViewBuilder private var earlier: some View {
        if !state.earlier.isEmpty {
            Button { withAnimation(Kit.spring) { earlierOpen.toggle() } } label: {
                Label("Earlier (\(state.earlier.count))", systemImage: earlierOpen ? "chevron.down" : "chevron.right")
                    .font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Earlier")
            .accessibilityIdentifier("live-coach-earlier")
            if earlierOpen {
                ForEach(state.earlier) { t in
                    VStack(alignment: .leading, spacing: 2) {
                        if !t.about.isEmpty { Text("They asked: " + t.about).font(.nx(.caption)).foregroundStyle(Kit.faint) }
                        Text(t.words).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("live-coach-old")
                    }
                }
            }
        }
    }
}
