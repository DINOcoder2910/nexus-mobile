import SwiftUI
import NexusCore

// What a row of Claude › On its own opens to at the side, a page on the iPhone (Dec 22 2026, the laptop's desktop/src/claude/{Jobs,Auto}.tsx; his
// "all of the prompts and all of the details … can be viewed and edited inside that view"): one automation with its runs and Undo, one
// background job with its times, model, his words and the prompt it last sent, and one cloud job, whose change waits for the daily run.
// All of it is synced files (NexusCore Automations and ClaudeJobs), so the G14 and the laptop follow what is set here.

/// One job Claude does by itself, as the list and its own page name it.
struct ClaudeJob: Identifiable {
    var id: String { name }
    /// the background job its turns belong to (its Plan · API pick, his words, its last prompt); nil for one with no Claude of its own
    var bg: String?
    /// its shared switch (ClaudeJobs.shared); nil when only a computer can switch it
    var key: String?
    let name: String
    let what: String
    let when: String
    var last: Double?
    let model: String
    /// why there is no prompt to show
    var noPrompt: String?
}

/// One job's Plan · API switch: the one it asks for lifted; a tap on the switch's own side clears the job's pick.
struct ClaudeModeChips: View {
    @Environment(NexusStore.self) private var store
    let job: String
    /// what a tap did, or what went wrong, for the page's own note
    var said: (String) -> Void = { _ in }
    private var now: ClaudeNow { .shared }

    var body: some View {
        let s = now.settings
        let lit = ClaudeJobs.shown(s, job)
        HStack(spacing: 0) {
            ForEach([ClaudeJobs.Mode.plan, .api], id: \.self) { m in
                Button {
                    guard lit != m else { return }
                    said(now.setJobs(store, job: (job, ClaudeJobs.pick(s, job, m))) ?? (m == .api ? "Your API key for this job" : "Your plan for this job"))
                } label: {
                    ClaudeModeSide(words: m.word, on: lit == m)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("job-mode-\(job)-\(m.rawValue)")
                .accessibilityAddTraits(lit == m ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .background { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(Kit.hover).frame(height: 36) }
    }
}

/// one side of a job's Plan · API switch, a finger tall
private struct ClaudeModeSide: View {
    let words: String
    let on: Bool

    var body: some View {
        Text(words)
            .font(.nx(.subheadline, on ? .semibold : .regular))
            .foregroundStyle(on ? Kit.ink : Kit.muted)
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: 44)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Kit.page)
                        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                        .frame(height: 30)
                }
            }
            .contentShape(Rectangle())
    }
}
/// An automation's times and runs in words, on this device's clock.
@MainActor
enum AutoWords {
    /// "Every Sunday at 6:00 PM", "An email from Ms Rao with a file comes in"
    static func when(_ a: Automations.Item) -> String {
        var w = a.whenWords
        if a.kind == "time", let at = w.range(of: #"\d\d:\d\d$"#, options: .regularExpression) { w.replaceSubrange(at, with: ClaudeNow.timeWords(String(w[at]))) }
        return w.prefix(1).uppercased() + String(w.dropFirst())
    }

    static func time(_ ms: Double, today: String) -> String {
        let day = ClaudeNow.dayOf(ms)
        return day == today ? "today \(ClaudeNow.hm(ms))" : "\(Days.label(day)) \(ClaudeNow.hm(ms))"
    }

    /// "today 6:00 PM", "27 Dec 6:00 PM"
    static func next(_ n: String, today: String) -> String {
        let day = String(n.prefix(10))
        let at = ClaudeNow.timeWords(String(n.suffix(5)))
        return day == today ? "today \(at)" : "\(Days.label(day)) \(at)"
    }
}

// MARK: an automation

/// One automation: what starts it, its steps, his words, its switch, and what each run did with one Undo for the whole run.
struct AutomationPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let id: String
    let close: () -> Void
    private var now: ClaudeNow { .shared }
    @State private var note: String?

    var body: some View {
        let a = now.autos.first { $0.id == id }
        Detail(a?.name ?? "Automation", id: id, onClose: close) {
            if let a {
                about(a)
                runs(a)
            } else {
                Text("This automation isn’t here any more.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
        } head: {
            JobGroupName(name: "Yours")
        }
    }

    @ViewBuilder
    private func about(_ a: Automations.Item) -> some View {
        Toggle("On", isOn: Binding(get: { a.on }, set: { v in turn(a, v) })).font(.nx(.subheadline))
            .accessibilityIdentifier("auto-page-on")
        if let note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("auto-page-note") }
        DetailFacts([DetailFact("When", AutoWords.when(a)), DetailFact("Next", a.next.map { AutoWords.next($0, today: store.today) }),
                     DetailFact("Model", a.model.map { ClaudeJobs.modelName($0) } ?? "Nexus picks")])
        DetailPart("Then") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(a.steps.enumerated()), id: \.offset) { i, s in step(i + 1, s) }
            }
        }
        DetailPart("Your words") {
            Text(a.words).textSelection(.enabled).accessibilityIdentifier("auto-page-words")
            Text("Change what starts it, its steps or your words on the laptop, Claude › On its own.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
    }

    private func step(_ n: Int, _ s: Automations.Step) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").font(.nx(.callout, .semibold)).monospacedDigit().foregroundStyle(Kit.muted)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.subject.map { "\(s.label), in \($0)" } ?? s.label)
                if !s.how.isEmpty { Text(s.how).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("auto-step")
    }

    private func runs(_ a: Automations.Item) -> some View {
        DetailPart("Runs") {
            if a.runs.isEmpty {
                Text(a.on ? "Not yet. Its first run shows here, with Undo." : "None.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            ForEach(a.runs) { r in
                run(r)
                if r.id != a.runs.last?.id { Kit.line.frame(height: 1).accessibilityHidden(true) }
            }
        }
    }

    private func run(_ r: Automations.Run) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(r.label.isEmpty ? "A run" : r.label).font(.nx(.subheadline, .medium)).strikethrough(r.undone)
                Spacer(minLength: 8)
                Text(AutoWords.time(r.at, today: store.today)).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            if let e = r.error {
                Text("It didn’t work: \(e)").font(.nx(.callout)).foregroundStyle(.orange)
            } else if !r.fits {
                Text(r.why.isEmpty ? "Left alone" : "Left alone: \(r.why)").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            ForEach(Array(r.did.enumerated()), id: \.offset) { _, d in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "checkmark").foregroundStyle(Kit.muted).accessibilityHidden(true)
                    Text(d.words).strikethrough(r.undone)
                }
                .font(.nx(.callout))
            }
            ForEach(Array(r.left.enumerated()), id: \.offset) { _, l in Text(l).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            HStack(spacing: 16) {
                if !r.link.isEmpty, let u = URL(string: r.link) {
                    Button("Open") { openURL(u) }.accessibilityIdentifier("run-open")
                }
                if r.undone {
                    Text("Undone").foregroundStyle(Kit.muted).accessibilityIdentifier("run-undone")
                } else if !r.standing.isEmpty {
                    Button { Task { note = await now.undoRun(store, r) } } label: {
                        HStack(spacing: 5) { Image(systemName: "arrow.uturn.backward").accessibilityHidden(true); Text("Undo") }
                    }
                        .disabled(now.busy)
                        .accessibilityIdentifier("run-undo")
                }
            }
            .buttonStyle(.borderless)
            .font(.nx(.callout))
        }
        .foregroundStyle(r.undone || !r.fits ? Kit.muted : Kit.ink)
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("auto-run")
    }

    private func turn(_ a: Automations.Item, _ on: Bool) {
        Task { note = await now.switchAuto(store, a, on: on) ?? (on ? "On from now: what came in before isn’t done." : "Off") }
    }
}

// MARK: a background job

/// One of Nexus's own jobs: its switch, the brief's times, the model, his words for it, and the prompt it last sent.
struct ClaudeJobPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let job: ClaudeJob
    /// the list's group it stands in
    let group: String
    let close: () -> Void
    private var now: ClaudeNow { .shared }
    @State private var words = ""
    @State private var times: [Date] = []
    @State private var prompt: ClaudeJobs.LastPrompt?
    @State private var note: String?

    var body: some View {
        Detail(job.name, id: job.name, onClose: close) {
            Text(job.what.prefix(1).uppercased() + String(job.what.dropFirst())).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            if let key = job.key {
                Toggle("On", isOn: Binding(get: { ClaudeJobs.isOn(now.settings, key) }, set: { v in save(key, .bool(v), v ? "On" : "Off") })).font(.nx(.subheadline))
                    .accessibilityIdentifier("job-page-on")
            }
            if let note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("job-page-note") }
            if job.bg == "sweep" { briefTimes }
            facts
            if !foot.isEmpty { Text(foot).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if let bg = job.bg { yourWords(bg) }
            lastSent
        } head: {
            JobGroupName(name: group)
        }
        .task { read() }
    }

    private var facts: some View {
        DetailFacts([
            DetailFact("When", job.bg == "sweep" ? nil : job.when),
            DetailFact("Runs on", when: job.bg != nil) { if let bg = job.bg { runsOn(bg) } },
            DetailFact("Model", when: job.bg.map { ClaudeJobs.writing.contains($0) } ?? false) { if let bg = job.bg { model(bg) } },
            DetailFact("Model", job.bg.map { ClaudeJobs.writing.contains($0) } ?? false ? nil : job.model),
        ])
    }

    private func runsOn(_ bg: String) -> some View {
        let s = now.settings
        return VStack(alignment: .leading, spacing: 2) {
            ClaudeModeChips(job: bg) { note = $0 }
            if bg == "links" && ClaudeJobs.wanted(s, bg) == .local {
                Text("G14 model first").font(.nx(.caption)).foregroundStyle(Kit.muted)
            } else if let why = ClaudeJobs.why(s, bg, spent: now.spent) {
                Text(why).font(.nx(.caption)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("job-why-\(bg)")
            }
        }
    }

    private var foot: String {
        guard let bg = job.bg else { return "" }
        if bg == "sweep" || bg == "links" { return "" }
        let shared = "The model is shared by reading mail, WhatsApp, the day brief and the morning plan."
        return job.key == nil ? "Turn it on or off on the laptop, Claude › On its own. " + shared : shared
    }

    private func read() {
        guard let bg = job.bg else { return }
        words = now.settings.notes[bg] ?? ""
        times = now.times.map(Self.clock)
        prompt = now.lastPrompt(bg, store.folder)
    }

    private func save(_ key: String, _ value: JSONValue, _ said: String) {
        note = now.setPref(store, key, value) ?? said
    }

    private func model(_ bg: String) -> some View {
        let key = bg == "sweep" ? "sweepModel" : "claudeBgModel"
        return Picker("Model", selection: Binding(get: { ClaudeJobs.model(now.settings, bg) }, set: { v in save(key, .string(v), "\(ClaudeJobs.modelName(v)) from its next run") })) {
            ForEach(ClaudeJobs.models, id: \.id) { m in Text(m.name).tag(m.id) }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .accessibilityLabel("Model")
        .accessibilityIdentifier("job-page-model")
    }

    // MARK: the brief's times

    private static func clock(_ t: String) -> Date {
        Calendar.current.date(bySettingHour: Int(t.prefix(2)) ?? 0, minute: Int(t.suffix(2)) ?? 0, second: 0, of: Date()) ?? Date()
    }

    private static func words(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private var picked: [String] { ClaudeJobs.cleanTimes(times.map(Self.words)) }

    private var briefTimes: some View {
        DetailPart("When") {
            ForEach(Array(times.enumerated()), id: \.offset) { i, _ in
                HStack {
                    DatePicker("Brief \(i + 1)", selection: Binding(get: { i < times.count ? times[i] : Date() }, set: { v in if i < times.count { times[i] = v } }),
                               displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("sweep-time-\(i)")
                    if times.count > 1 {
                        Button { times.remove(at: i) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).foregroundStyle(Kit.muted)
                            .frame(width: space.tap, height: space.tap)
                            .contentShape(Rectangle())
                            .accessibilityLabel("Take out brief \(i + 1)")
                    }
                }
            }
            if times.count < ClaudeJobs.maxTimes {
                Button { times.append(Self.clock(picked.contains("13:00") ? "17:00" : "13:00")) } label: { Label("Add a time", systemImage: "plus") }
                    .accessibilityIdentifier("sweep-time-add")
            }
            if picked != now.times.sorted() {
                Button("Save the times") { saveTimes() }.fontWeight(.semibold).accessibilityIdentifier("sweep-times-save")
            }
        }
    }

    private func saveTimes() {
        let t = picked
        save("sweepTimes", .array(t.map { .string($0) }), "The brief comes at " + t.map { ClaudeNow.timeWords($0) }.joined(separator: ", "))
        times = t.map(Self.clock)
    }

    // MARK: his words and the prompt

    private func yourWords(_ bg: String) -> some View {
        DetailPart("Your words for it") {
            TextField("Anything to add to its prompt, e.g. Skip newsletters. Always mention chemistry.", text: $words, axis: .vertical)
                .lineLimit(2...8)
                .textFieldStyle(KitFieldStyle())
                .accessibilityIdentifier("job-note")
            if words.trimmingCharacters(in: .whitespacesAndNewlines) != now.settings.notes[bg] ?? "" {
                Button("Save") {
                    let empty = words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    note = now.setNote(store, bg, words) ?? (empty ? "Your words are taken out" : "Claude gets your words from its next run")
                }
                .fontWeight(.semibold)
                .accessibilityIdentifier("job-note-save")
            }
            Text("Added to the end of its prompt, on every computer.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
    }

    private var lastSent: some View {
        DetailPart("Prompt") {
            if let why = job.noPrompt {
                Text(why).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("job-prompt-none")
            } else if let p = prompt {
                Fold(title: "What it sent \(AutoWords.time(p.at, today: store.today))\(p.device.isEmpty ? "" : " from \(p.device)")", icon: "text.alignleft", id: "job-prompt") {
                    Text(p.text).font(.system(.footnote, design: .monospaced)).foregroundStyle(Kit.muted).textSelection(.enabled)
                        .accessibilityIdentifier("job-prompt-text")
                }
            } else {
                Text("Shown here after its next run.").font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("job-prompt-none")
            }
        }
    }
}

// MARK: a cloud job

/// A scheduled job on claude.ai: its time, prompt and switch. Nexus can't reach those schedules, so a change is kept and the next daily
/// run applies it; until then it says so, and can be dropped.
struct CloudJobPage: View {
    @Environment(NexusStore.self) private var store
    let name: String
    let close: () -> Void
    private var now: ClaudeNow { .shared }
    @State private var when = ""
    @State private var prompt = ""
    @State private var note: String?

    private var job: ClaudeJobs.CloudJob? { now.cloud?.jobs.first { $0.name == name } }

    var body: some View {
        Detail(name, id: name, onClose: close) {
            if let x = job {
                if x.key == nil { onlyShown(x) } else { edit(x) }
            } else {
                Text("The daily run doesn’t list this job any more.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
        } head: {
            JobGroupName(name: "In the cloud")
        }
        .task { read() }
    }

    private func read() {
        when = job?.whenNow ?? ""
        prompt = job?.promptNow ?? ""
    }

    @ViewBuilder
    private func onlyShown(_ x: ClaudeJobs.CloudJob) -> some View {
        if let w = x.what { Text(w).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
        DetailFacts([DetailFact("When", x.when), DetailFact("Model", x.model)])
        Text("Its prompt and time can be changed here once the daily run has listed it again.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
    }

    @ViewBuilder
    private func edit(_ x: ClaudeJobs.CloudJob) -> some View {
        if x.edit != nil {
            VStack(alignment: .leading, spacing: 8) {
                Label("Your change is kept here. The next daily run applies it on claude.ai, because Nexus can’t reach those schedules itself.", systemImage: "clock")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("cloud-pending")
                Button("Drop the change") { put(x, when: x.when, prompt: x.prompt, on: x.enabled, "Left as it was") }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("cloud-drop")
            }
        }
        if let w = x.what { Text(w).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
        Toggle("On", isOn: Binding(get: { x.onNow }, set: { v in put(x, when: x.whenNow, prompt: x.edit?.prompt ?? x.prompt, on: v, "\(v ? "On" : "Off") from the next daily run") }))
            .font(.nx(.subheadline))
            .accessibilityIdentifier("cloud-on")
        if let note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("cloud-note") }
        DetailFacts([DetailFact("Model", x.model), DetailFact("Last run", x.last.map { x.ok == false ? "\($0), failed" : $0 })])
        DetailPart("When") {
            TextField("Every day at 7:30 AM", text: $when).textFieldStyle(KitFieldStyle()).accessibilityIdentifier("cloud-when")
        }
        DetailPart("Prompt") {
            if x.prompt == nil {
                Text("The daily run hasn’t listed its prompt.").foregroundStyle(Kit.muted)
            } else {
                TextEditor(text: $prompt).font(.system(.footnote, design: .monospaced)).frame(minHeight: 220)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .accessibilityIdentifier("cloud-prompt")
            }
        }
        if changed(x) {
            Button("Save for the next daily run") { put(x, when: when, prompt: x.prompt == nil ? nil : prompt, on: x.onNow, "Kept: the next daily run applies it") }
                .softButton()
                .accessibilityIdentifier("cloud-save")
        }
    }

    private func changed(_ x: ClaudeJobs.CloudJob) -> Bool {
        let w = when.trimmingCharacters(in: .whitespacesAndNewlines)
        if !w.isEmpty && w != x.whenNow { return true }
        return x.prompt != nil && prompt.trimmingCharacters(in: .whitespacesAndNewlines) != x.promptNow
    }

    private func put(_ x: ClaudeJobs.CloudJob, when w: String, prompt p: String?, on: Bool, _ said: String) {
        if let problem = now.editCloud(store, x, when: w, prompt: p, on: on) {
            note = problem
            return
        }
        note = said
        read()
    }
}

// MARK: Windows' tasks

/// The computers' own scheduled tasks, only to read.
struct WindowsTasksPage: View {
    @Environment(NexusStore.self) private var store
    let close: () -> Void
    private var now: ClaudeNow { .shared }

    var body: some View {
        Detail("Windows’ scheduled tasks", id: "windows", onClose: close) {
            Text("Only shown: Windows runs them, so change one in Task Scheduler on that computer.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            ForEach(now.windows) { w in
                VStack(alignment: .leading, spacing: 2) {
                    Text(w.name.replacingOccurrences(of: "\\", with: " › ")).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    Text("\(w.device) · \(w.runs) run\(w.runs == 1 ? "" : "s") this month · last \(ClaudeDay.dayName(String(w.last.prefix(10)), today: store.today))")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    if let f = w.failed { Text(f).font(.nx(.footnote)).foregroundStyle(.orange) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("windows-task")
            }
        }
    }
}

/// the list's group a job stands in, over its name at the side
private struct JobGroupName: View {
    let name: String
    var body: some View { Text(name).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
}
