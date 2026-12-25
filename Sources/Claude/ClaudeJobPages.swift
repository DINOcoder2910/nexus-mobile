import SwiftUI
import NexusCore

// What a row of Claude › On its own opens to on the iPad and iPhone (Dec 22 2026, the laptop's desktop/src/claude/{Jobs,Auto}.tsx; his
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

/// "Haiku", "No AI": what a job runs on
struct JobTag: View {
    let words: String

    var body: some View {
        Text(words).font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Kit.hover, in: Capsule())
    }
}

/// One job's Plan · API chips: the one it asks for lit; a tap on the switch's side clears its own pick.
struct ClaudeModeChips: View {
    @Environment(NexusStore.self) private var store
    let job: String
    private var now: ClaudeNow { .shared }

    var body: some View {
        let s = now.settings
        let lit = ClaudeJobs.shown(s, job)
        HStack(spacing: 0) {
            ForEach([ClaudeJobs.Mode.plan, .api], id: \.self) { m in
                let on = lit == m
                Button {
                    guard !on else { return }
                    _ = now.setJobs(store, job: (job, ClaudeJobs.pick(s, job, m)))
                } label: {
                    Text(m.word).font(.nx(.caption, on ? .semibold : .regular))
                        .foregroundStyle(on ? Color.white : Kit.muted)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(on ? Theme.claude : .clear, in: Capsule())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("job-mode-\(job)-\(m.rawValue)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Kit.hover, in: Capsule())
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

    /// the row's last line: "off", "last ran today 2:32 PM", "failed 20 Dec 9:00 AM", "next 27 Dec 6:00 PM"
    static func state(_ a: Automations.Item, today: String) -> String {
        guard a.on else { return "off" }
        var parts: [String] = []
        if let r = a.last { parts.append((r.error == nil ? "last ran " : "failed ") + time(r.at, today: today)) } else { parts.append("not run yet") }
        if let n = a.next { parts.append("next " + next(n, today: today)) }
        return parts.joined(separator: " · ")
    }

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
    private var now: ClaudeNow { .shared }
    @State private var note: String?

    var body: some View {
        List {
            if let a = now.autos.first(where: { $0.id == id }) {
                about(a)
                runs(a)
            } else {
                Text("This automation isn’t here any more.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
        }
        .navigationTitle(now.autos.first { $0.id == id }?.name ?? "Automation")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await now.load(store) }
    }

    @ViewBuilder
    private func about(_ a: Automations.Item) -> some View {
        Section {
            Toggle("On", isOn: Binding(get: { a.on }, set: { v in turn(a, v) }))
                .accessibilityIdentifier("auto-page-on")
            fact("When", AutoWords.when(a))
            if let n = a.next { fact("Next", AutoWords.next(n, today: store.today)) }
            fact("Model", a.model.map { ClaudeJobs.modelName($0) } ?? "Nexus picks")
            if let note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("auto-page-note") }
        }
        Section("Then") {
            ForEach(Array(a.steps.enumerated()), id: \.offset) { i, s in step(i + 1, s) }
        }
        Section {
            Text(a.words).font(.nx(.body)).textSelection(.enabled).accessibilityIdentifier("auto-page-words")
        } header: {
            Text("Your words")
        } footer: {
            Text("Change what starts it, its steps or your words on the laptop, Claude › On its own.")
        }
    }

    private func fact(_ name: String, _ words: String) -> some View {
        LabeledContent(name) { Text(words).multilineTextAlignment(.trailing).foregroundStyle(Kit.muted) }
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
        Section("Runs") {
            if a.runs.isEmpty {
                Text(a.on ? "Not yet. Its first run shows here, with Undo." : "None.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            ForEach(a.runs) { r in run(r) }
        }
    }

    private func run(_ r: Automations.Run) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(r.label.isEmpty ? "A run" : r.label).font(.nx(.body, .medium)).strikethrough(r.undone)
                Spacer(minLength: 8)
                Text(AutoWords.time(r.at, today: store.today)).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            if let e = r.error {
                Text("It didn’t work: \(e)").font(.nx(.callout)).foregroundStyle(.orange)
            } else if !r.fits {
                Text(r.why.isEmpty ? "Left alone" : "Left alone: \(r.why)").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            ForEach(Array(r.did.enumerated()), id: \.offset) { _, d in
                // (not Labels: in a List their icon takes the row's whole icon column)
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
    let job: ClaudeJob
    private var now: ClaudeNow { .shared }
    @State private var words = ""
    @State private var times: [Date] = []
    @State private var prompt: ClaudeJobs.LastPrompt?
    @State private var note: String?

    var body: some View {
        List {
            Section {
                Text(job.what.prefix(1).uppercased() + String(job.what.dropFirst())).font(.nx(.callout)).foregroundStyle(Kit.muted)
                if let key = job.key {
                    Toggle("On", isOn: Binding(get: { ClaudeJobs.isOn(now.settings, key) }, set: { v in save(key, .bool(v), v ? "On" : "Off") }))
                        .accessibilityIdentifier("job-page-on")
                }
                if job.bg != "sweep" { LabeledContent("When", value: job.when) }
                if let bg = job.bg {
                    LabeledContent("Runs on") { ClaudeModeChips(job: bg) }
                    if ClaudeJobs.writing.contains(bg) { model(bg) }
                }
                if let note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("job-page-note") }
            } footer: {
                Text(foot)
            }
            if job.bg == "sweep" { briefTimes }
            if let bg = job.bg { yourWords(bg) }
            lastSent
        }
        .navigationTitle(job.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { read() }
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
        Section("Times") {
            ForEach(Array(times.enumerated()), id: \.offset) { i, _ in
                HStack {
                    DatePicker("Brief \(i + 1)", selection: Binding(get: { i < times.count ? times[i] : Date() }, set: { v in if i < times.count { times[i] = v } }),
                               displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("sweep-time-\(i)")
                    if times.count > 1 {
                        Button { times.remove(at: i) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).foregroundStyle(Kit.muted)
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
        Section {
            TextField("Anything to add to its prompt, e.g. Skip newsletters. Always mention chemistry.", text: $words, axis: .vertical)
                .lineLimit(2...8)
                .accessibilityIdentifier("job-note")
            if words.trimmingCharacters(in: .whitespacesAndNewlines) != now.settings.notes[bg] ?? "" {
                Button("Save") {
                    let empty = words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    note = now.setNote(store, bg, words) ?? (empty ? "Your words are taken out" : "Claude gets your words from its next run")
                }
                .fontWeight(.semibold)
                .accessibilityIdentifier("job-note-save")
            }
        } header: {
            Text("Your words")
        } footer: {
            Text("Added to the end of its prompt, on every computer.")
        }
    }

    private var lastSent: some View {
        Section("Prompt") {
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
    private var now: ClaudeNow { .shared }
    @State private var when = ""
    @State private var prompt = ""
    @State private var note: String?

    private var job: ClaudeJobs.CloudJob? { now.cloud?.jobs.first { $0.name == name } }

    var body: some View {
        List {
            if let x = job {
                if x.key == nil { onlyShown(x) } else { edit(x) }
            } else {
                Text("The daily run doesn’t list this job any more.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task { read() }
    }

    private func read() {
        when = job?.whenNow ?? ""
        prompt = job?.promptNow ?? ""
    }

    private func onlyShown(_ x: ClaudeJobs.CloudJob) -> some View {
        Section {
            if let w = x.what { Text(w).foregroundStyle(Kit.muted) }
            LabeledContent("When", value: x.when)
            LabeledContent("Model", value: x.model)
        } footer: {
            Text("Its prompt and time can be changed here once the daily run has listed it again.")
        }
    }

    @ViewBuilder
    private func edit(_ x: ClaudeJobs.CloudJob) -> some View {
        Section {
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
            if let w = x.what { Text(w).font(.nx(.callout)).foregroundStyle(Kit.muted) }
            Toggle("On", isOn: Binding(get: { x.onNow }, set: { v in put(x, when: x.whenNow, prompt: x.edit?.prompt ?? x.prompt, on: v, "\(v ? "On" : "Off") from the next daily run") }))
                .accessibilityIdentifier("cloud-on")
            LabeledContent("Model", value: x.model)
            if let last = x.last { LabeledContent("Last run", value: x.ok == false ? "\(last), failed" : last) }
            if let note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("cloud-note") }
        }
        Section("When") {
            TextField("Every day at 7:30 AM", text: $when).accessibilityIdentifier("cloud-when")
        }
        Section("Prompt") {
            if x.prompt == nil {
                Text("The daily run hasn’t listed its prompt.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else {
                TextEditor(text: $prompt).font(.system(.footnote, design: .monospaced)).frame(minHeight: 220).accessibilityIdentifier("cloud-prompt")
            }
        }
        if changed(x) {
            Section {
                Button("Save for the next daily run") { put(x, when: when, prompt: x.prompt == nil ? nil : prompt, on: x.onNow, "Kept: the next daily run applies it") }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("cloud-save")
            }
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
