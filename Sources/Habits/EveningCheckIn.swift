import SwiftUI
import NexusCore

/// The evening check-in on the iPad and iPhone (Dec 2026, the laptop's desktop/src/habits/CheckIn.tsx): on the evening shutdown,
/// a few questions about the day, each answered by talking (on-device dictation) or typing, any of them skipped. Then one Claude
/// call turns the answers into a short note of the day (journal/<day>.md, the backend's `checkinSave`, the same file the laptop
/// writes), ticks the habits you said you kept (`habitLog`), and adds only the things you said you'd do (as Say it files them), all
/// with one Undo. Nothing asks for it: it waits on the sheet until pressed.
struct EveningCheckIn: View {
    @Environment(NexusStore.self) private var store
    let day: String
    /// what is still open from today's plan (the second question names it)
    let left: [String]

    @State private var step = -1
    @State private var answers: [String] = []
    @State private var listening = false
    @State private var listener: Listener?
    @State private var busy: String?
    @State private var problem: String?
    @State private var had = false
    @State private var done: Done?

    struct Done {
        var summary: String
        var lines: [String]
        var noteBefore: String
        var habits: [(id: String, was: Double)]
        var files: [SayItSheet.FileBefore]
    }

    var body: some View {
        let qs = CheckInWords.questions(left)
        VStack(alignment: .leading, spacing: 10) {
            SectionHead(title: "Check in", note: step >= 0 ? "\(step + 1) of \(qs.count)" : "optional, out loud or typed")
            VStack(alignment: .leading, spacing: 10) {
                if let done { doneCard(done) } else if step < 0 { startCard } else { question(qs) }
                if let problem {
                    Text(problem).font(.nx(.footnote)).foregroundStyle(Theme.late).accessibilityIdentifier("checkin-problem")
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitSurface(Kit.rests, radius: 14)
        }
        .accessibilityElement(children: .contain)
        .task(id: day) { await readHad() }
        .onDisappear { listener?.cancel(); listening = false }
    }

    private var startCard: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(had ? "You checked in today. Talk again to add to it." : "Talk about your day for a minute. Claude writes it down, ticks the habits you kept and adds what you said you'd do.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("checkin-intro")
            Spacer(minLength: 6)
            Button {
                answers = CheckInWords.questions(left).map { _ in "" }
                step = 0
                problem = nil
            } label: { Label(had ? "Check in again" : "Check in", systemImage: "mic") }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .accessibilityIdentifier("checkin-start")
        }
    }

    private func question(_ qs: [String]) -> some View {
        let last = step == qs.count - 1
        let answer = Binding<String>(get: { step < answers.count ? answers[step] : "" }, set: { if step < answers.count { answers[step] = $0 } })
        return VStack(alignment: .leading, spacing: 10) {
            Text(qs[min(step, qs.count - 1)]).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                .accessibilityIdentifier("checkin-q")
            TextField("Talk, or type here", text: answer, axis: .vertical)
                .lineLimit(3...6)
                .font(.nx(.subheadline))
                .padding(10)
                .background(Kit.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityIdentifier("checkin-a")
            HStack(spacing: 8) {
                Button { Task { await toggleMic() } } label: {
                    Label(listening ? "Done talking" : "Talk", systemImage: listening ? "stop.circle.fill" : "mic.fill")
                }
                .buttonStyle(KitButtonStyle(kind: listening ? .tone : .plain, small: true))
                .disabled(busy != nil)
                .accessibilityIdentifier("checkin-mic")
                if let busy {
                    ProgressView().controlSize(.small)
                    Text(busy).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                Spacer(minLength: 6)
                Button("Not now") { stopMic(); step = -1 }
                    .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityIdentifier("checkin-cancel")
                if last {
                    Button("Write up my day") { stopMic(); Task { await finish(qs) } }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .disabled(busy != nil)
                        .accessibilityIdentifier("checkin-finish")
                } else {
                    Button(answer.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Skip" : "Next") { stopMic(); step += 1 }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .disabled(busy != nil)
                        .accessibilityIdentifier("checkin-next")
                }
            }
        }
    }

    private func doneCard(_ d: Done) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your day, written down in journal/\(day).md").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
            Text(d.summary).font(.nx(.callout)).foregroundStyle(Kit.ink).accessibilityIdentifier("checkin-summary")
            ForEach(d.lines, id: \.self) { l in
                Label(l, systemImage: "checkmark").font(.nx(.footnote)).foregroundStyle(Kit.ink)
            }
            Button("Undo") { Task { await takeBack(d) } }
                .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                .accessibilityIdentifier("checkin-undo")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("checkin-done")
    }

    // MARK: talking

    private func toggleMic() async {
        if listening {
            guard let l = listener else { return }
            listening = false
            let text = await l.stop()
            if !text.isEmpty, step < answers.count { answers[step] = text }
            return
        }
        if let why = await Listener.ask() { problem = why; return }
        let l = Listener()
        let at = step
        let before = step < answers.count ? answers[step].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        l.onPartial = { t in if at < answers.count { answers[at] = before.isEmpty ? t : before + " " + t } }
        if let why = l.start() { problem = why; return }
        listener = l
        listening = true
        problem = nil
    }

    private func stopMic() {
        if listening { listener?.cancel() }
        listening = false
    }

    // MARK: writing up

    private func readHad() async {
        let folder = store.folder
        let d = day
        let v = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("checkin", [("day", .string(d))], folder: folder) }.value
        had = !(v?["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func call(_ cmd: String, _ args: [(String, JSONValue)]) async throws -> JSONValue {
        let folder = store.folder
        let all = args + [("device", .string(Device.isPhone ? "iphone" : "ipad"))]
        return try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, all, folder: folder) }.value
    }

    private func finish(_ qs: [String]) async {
        var qa: [(q: String, a: String)] = []
        for (i, q) in qs.enumerated() {
            let a: String = i < answers.count ? answers[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            qa.append((q: q, a: a))
        }
        guard qa.contains(where: { !$0.a.isEmpty }) else { step = -1; return }
        guard store.snapshot.readOnlyReason == nil else { problem = "The folder is read-only here, so nothing was written."; return }
        busy = "Claude is writing up your day…"
        defer { busy = nil }
        do {
            let hv = try? await call("habits", [("days", .number(7))])
            let habits: [CheckInWords.Habit] = (hv?["habits"]?.array ?? []).compactMap { h in
                guard let id = h["id"]?.string, let kind = h["kind"]?.string, kind != "sleep", kind != "study" else { return nil }
                return CheckInWords.Habit(id: id, name: h["name"]?.string ?? id, kind: kind, goal: h["goal"]?.number ?? 1, unit: h["unit"]?.string ?? "",
                                          avoid: h["avoid"]?.bool == true, today: h["today"]?["value"]?.number ?? 0)
            }
            let s = store.snapshot
            var subjects: [(id: String, name: String)] = []
            for g in s.groups { for w in s.workstreams(in: g) where !w.finished && w.kind != "school" { subjects.append((id: w.id, name: w.name)) } }
            let prompt = CheckInWords.prompt(day: day, qa: qa, habits: habits, subjects: subjects)
            let reply: String
            if ClaudeDemo.active {
                try? await Task.sleep(for: .milliseconds(400))
                reply = CheckInWords.demoReply(habits.first?.id)
            } else {
                BackendClaude.install()
                reply = try await BackendClaude.ask(system: CheckInWords.system, content: [.text(prompt)], model: "sonnet", maxTokens: 1500).0
            }
            guard let p = CheckInWords.read(reply) else { problem = "Claude's answer couldn't be read. Try again."; return }
            // the note (kept to put back on Undo), then the habits (the value said, only when more), then what was said to do
            let noteBefore = (try? await call("checkin", [("day", .string(day))]))?["text"]?.string ?? ""
            let note = CheckInWords.note(day: day, p, qa: qa, before: noteBefore)
            _ = try await call("checkinSave", [("day", .string(day)), ("text", .string(note))])
            var ticked: [(id: String, was: Double)] = []
            var lines: [String] = []
            for h in p.habits {
                guard let hb = habits.first(where: { $0.id == h.id }), h.value > hb.today else { continue }
                if (try? await call("habitLog", [("id", .string(h.id)), ("day", .string(day)), ("set", .number(h.value))])) != nil {
                    ticked.append((id: h.id, was: hb.today))
                    lines.append(CheckInWords.habitLine(hb, h.value))
                }
            }
            let files = SayItSheet.touchable(store.snapshot)
            let before = files.map { (f: String) -> String? in try? FolderAccess.read(store.folder.appendingPathComponent(f)) }
            for t in p.tomorrow { if let a = SayItSheet.addTask(t, store: store) { lines.append("Task: " + a) } }
            for i in p.ideas where IdeasFile.add(i, store: store) { lines.append("Idea: " + i) }
            let changed: [SayItSheet.FileBefore] = zip(files, before).compactMap { f, b in
                guard let a = try? FolderAccess.read(store.folder.appendingPathComponent(f)), a != b else { return nil }
                return SayItSheet.FileBefore(file: f, before: b, after: a)
            }
            store.reload()
            store.didWrite(listChanged: true, touched: ["journal/\(day).md"] + changed.map(\.file))
            done = Done(summary: p.summary.isEmpty ? "Your day is written down." : p.summary, lines: lines, noteBefore: noteBefore, habits: ticked, files: changed)
            had = true
            step = -1
            problem = nil
        } catch {
            problem = "Couldn't write up your day: \((error as? SharedBackend.Failure)?.description ?? error.localizedDescription)"
        }
    }

    /// Everything the check-in wrote, put back: the note as it was, the habits' values, and each file Say it's way changed,
    /// unless it changed again since (then it is left, and said so).
    private func takeBack(_ d: Done) async {
        _ = try? await call("checkinSave", [("day", .string(day)), ("text", .string(d.noteBefore))])
        for h in d.habits { _ = try? await call("habitLog", [("id", .string(h.id)), ("day", .string(day)), ("set", .number(h.was))]) }
        var left: [String] = []
        for k in d.files {
            let url = store.folder.appendingPathComponent(k.file)
            guard (try? FolderAccess.read(url)) == k.after else { left.append(k.file); continue }
            if let b = k.before { try? FolderAccess.write(url, b) } else { try? FileManager.default.removeItem(at: url) }
        }
        store.reload()
        store.didWrite(listChanged: true, touched: ["journal/\(day).md"] + d.files.map(\.file))
        done = nil
        had = !d.noteBefore.isEmpty
        problem = left.isEmpty ? nil : "Undone, except \(left.joined(separator: ", ")), which changed since."
    }
}

/// The check-in's words and Claude's answer, as the laptop's CheckIn.tsx (`questions`, `checkinPrompt`, `readCheckin`, `noteOf`).
enum CheckInWords {
    static let system = "You help the user close their day in Nexus, their planner, from what they said in an evening check-in. Reply with JSON only. Use only what they said: never invent tasks, habits or feelings."

    struct Habit {
        var id: String
        var name: String
        var kind: String
        var goal: Double
        var unit: String
        var avoid: Bool
        /// today's value so far (all devices)
        var today: Double
    }

    struct Plan {
        var summary: String
        var did: [String]
        var tomorrow: [SayIt.Todo]
        var ideas: [String]
        var habits: [(id: String, value: Double)]
        var mood: String
    }

    static func questions(_ left: [String]) -> [String] {
        var open = ""
        if let first = left.first {
            open = left.count > 1 ? "\(first) and \(left.count - 1) more are still open. " : "\(first) is still open. "
        }
        return [
            "What did you get done today?",
            "\(open)How did studying go? Anything that didn't click?",
            "How did you look after yourself: sleep, food, moving, time outside?",
            "Anything on your mind for tomorrow?",
        ]
    }

    static func num(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }

    static func prompt(day: String, qa: [(q: String, a: String)], habits: [Habit], subjects: [(id: String, name: String)]) -> String {
        let said = qa.map { "Q: \($0.q)\nA: \($0.a.isEmpty ? "(skipped)" : $0.a)" }.joined(separator: "\n\n")
        let hs = habits.map { h -> String in
            let how: String
            if h.avoid { how = "one to NOT do: value 1 if they did it today" }
            else if h.kind == "check" { how = "yes/no: value 1" }
            else if h.kind == "count" { how = "a number\(h.unit.isEmpty ? "" : " of \(h.unit)"), goal \(num(h.goal))" }
            else { how = "minutes, goal \(num(h.goal))" }
            return "- \(h.id): \(h.name) (\(how))"
        }.joined(separator: "\n")
        let ss = subjects.map { "- \($0.id): \($0.name)" }.joined(separator: "\n")
        return """
        (Nexus check-in) Today is \(day). The user answered these questions out loud (speech recognition, so expect small mistakes):

        \(said)

        Their habits (id: name, how it is counted):
        \(hs.isEmpty ? "(none)" : hs)

        Subjects:
        \(ss.isEmpty ? "(none)" : ss)

        Reply with JSON: {"summary": two or three warm, plain sentences about their day in the second person, "did": [short things they did], "tomorrow": [{"line", "subject"}] only things they said they will or must do (a short task title then "on tomorrow" or "by <day>" when they said so; "subject" an id above or ""), "ideas": [loose thoughts they want to keep], "habits": [{"id", "value"}] only habits they clearly said they kept (or, for one to NOT do, slipped on) today, "mood": one word for how they said they felt, or ""}.
        """
    }

    static func read(_ text: String) -> Plan? {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b,
              let j = try? JSONValue.parse(String(text[a...b])), j["summary"] != nil || j["did"] != nil else { return nil }
        func strs(_ v: JSONValue?) -> [String] {
            (v?.array ?? []).compactMap { $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        let tomorrow: [SayIt.Todo] = (j["tomorrow"]?.array ?? []).compactMap { t in
            if let s = t.string { return SayIt.Todo(line: s, subject: "") }
            let line = (t["line"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return line.isEmpty ? nil : SayIt.Todo(line: line, subject: t["subject"]?.string ?? "")
        }
        let habits: [(id: String, value: Double)] = (j["habits"]?.array ?? []).compactMap { h in
            guard let id = h["id"]?.string, let v = h["value"]?.number else { return nil }
            return (id: id, value: v)
        }
        return Plan(summary: (j["summary"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines), did: strs(j["did"]), tomorrow: tomorrow,
                    ideas: strs(j["ideas"]), habits: habits, mood: (j["mood"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The day's note: the summary, what was done, then what was said. A second check-in the same day goes under the first.
    static func note(day: String, _ p: Plan, qa: [(q: String, a: String)], before: String) -> String {
        var out: [String] = []
        let old = before.trimmingCharacters(in: .whitespacesAndNewlines)
        if old.isEmpty { out += ["# \(day)", ""] } else { out += [old, "", "## Later"] }
        if !p.summary.isEmpty { out.append(p.summary) }
        if !p.mood.isEmpty { out += ["", "Mood: \(p.mood)"] }
        if !p.did.isEmpty { out += ["", "## Done"] + p.did.map { "- \($0)" } }
        out += ["", "## What I said"]
        for x in qa where !x.a.isEmpty { out += ["**\(x.q)**", x.a, ""] }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func habitLine(_ h: Habit, _ v: Double) -> String {
        if h.avoid { return "\(h.name): slipped" }
        switch h.kind {
        case "check": return "\(h.name): done"
        case "minutes": return "\(h.name): \(num(v)) minutes"
        default: return "\(h.name): \(num(v))\(h.unit.isEmpty ? "" : " \(h.unit)")"
        }
    }

    /// The UI check's Claude (-NexusClaudeDemo): a short day, the first habit kept, one thing for tomorrow and one idea.
    static func demoReply(_ habit: String?) -> String {
        let h = habit.map { "[{\"id\": \"\($0)\", \"value\": 1}]" } ?? "[]"
        return """
        {"summary": "You got through the redox questions and kept going when it got hard. Tomorrow starts with the physics sheet.", "did": ["Redox questions"], "tomorrow": [{"line": "Physics check-in sheet tomorrow 30m", "subject": ""}], "ideas": ["Flashcards for half equations"], "habits": \(h), "mood": "tired"}
        """
    }
}
