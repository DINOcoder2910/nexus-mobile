import SwiftUI
import NexusCore

/// Claude › On its own: the Background switch (Plan · API), G14 first and the monthly cap; the user's own automations, each with its
/// switch; every job Claude runs by itself, by where it runs, with its Plan · API chip; the cloud's scheduled jobs; Windows' own tasks.
/// In the laptop's order (Jobs.tsx, Dec 23 2026): the job, when, last run, runs on; columns where there is room, else each on its own
/// line under the job. A row opens to what it is made of (ClaudeJobPages.swift): its switch, times and model, the user's words for it, the
/// prompt it last sent, its runs with Undo.
struct ClaudeJobsList: View {
    /// the room the Claude place has (0: not measured yet)
    let width: CGFloat
    @Environment(NexusStore.self) private var store
    private var now: ClaudeNow { .shared }
    @State private var note: String?
    @State private var autoNote: String?
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    private var columns: Bool { !Device.isPhone && size == .regular && !type.isAccessibilitySize && (width == 0 || width >= 740) }

    var body: some View {
        List {
            background
            automations
            Section {
                ForEach(g14Jobs) { j in jobRow(j) }
            } header: {
                head("Nexus’s Claude where mail is read", runs: "Runs on")
            } footer: {
                Text("On the G14 when it’s on, so it works while your laptop is shut.")
            }
            Section {
                ForEach(laptopJobs) { j in jobRow(j) }
            } header: {
                head("On the laptop")
            } footer: {
                Text("Only while Nexus is open there.")
            }
            cloudJobs
            if !now.windows.isEmpty { windowsTasks }
        }
        .refreshable { await now.load(store) }
    }

    /// a section's name; with `runs` (the last column's name) the columns' names too
    @ViewBuilder
    private func head(_ title: String, runs: String? = nil) -> some View {
        if let runs, columns {
            HStack(spacing: 14) {
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
                Text("When").frame(width: ClaudeJobColumns.when, alignment: .leading)
                Text("Last run").frame(width: ClaudeJobColumns.last + ClaudeJobColumns.opens, alignment: .leading)
                Text(runs).frame(width: ClaudeJobColumns.runs, alignment: .leading)
            }
        } else {
            Text(title)
        }
    }

    private var background: some View {
        let s = now.settings
        return Section {
            Picker("Background Claude", selection: Binding(get: { s.mode == .plan ? ClaudeJobs.Mode.plan : .api }, set: { m in save(mode: m, said: m == .api ? "Background jobs run on your API key" : "Background jobs run on your plan") })) {
                Text("Plan").tag(ClaudeJobs.Mode.plan)
                Text("API").tag(ClaudeJobs.Mode.api)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bg-mode")
            Toggle(isOn: Binding(get: { s.g14First }, set: { v in save(g14First: v) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("G14 local model first")
                    Text("picking jobs; Claude only when it isn’t sure").font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
            }
            .accessibilityIdentifier("bg-g14First")
            VStack(alignment: .leading, spacing: 6) {
                Text(String(format: "$%.2f of $%.0f this month", now.spent, s.cap)).font(.nx(.body, .medium))
                    .accessibilityIdentifier("bg-cap-spent")
                ProgressView(value: min(1, s.cap > 0 ? now.spent / s.cap : 0)).tint(now.spent >= s.cap ? .orange : Theme.claude)
                Text(now.spent >= s.cap ? "Past it: the API jobs are on your plan until the month turns." : String(format: "At $%.0f the API jobs move to your plan by themselves.", s.cap))
                    .font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            Stepper(String(format: "Monthly limit $%.0f", s.cap), value: Binding(get: { s.cap }, set: { v in save(cap: v, said: String(format: "Background API limit: $%.0f a month", v)) }), in: 0...100, step: 1)
                .accessibilityIdentifier("bg-cap")
            if let note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("bg-note") }
        } header: {
            Text("Background Claude")
        } footer: {
            Text("Writing jobs (the brief, reading mail and chats, the morning plan) use Haiku unless you pick another. API keeps your plan for everything else and costs well under a dollar a month; the G14 and the laptop follow what you pick here.")
        }
    }

    // MARK: the user's automations

    private var automations: some View {
        Section {
            if now.autos.isEmpty {
                Text("None yet. Write one on the laptop, Claude › On its own, in your own words: “When my tutor emails a worksheet, file it and make flashcards.”")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("auto-none")
            }
            ForEach(now.autos) { a in autoRow(a) }
            if !now.autos.isEmpty {
                LabeledContent("Their Claude runs on") { ClaudeModeChips(job: "auto") { autoNote = $0 } }
            }
            if let autoNote { Text(autoNote).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("auto-note") }
        } header: {
            head("Your automations", runs: now.autos.isEmpty ? nil : "On")
        } footer: {
            Text("The G14 watches for them when it’s on, else the laptop while Nexus is open. They never send, post, buy or delete, and every run has Undo.")
        }
    }

    private func autoRow(_ a: Automations.Item) -> some View {
        let next = a.next.map { " · next \(AutoWords.next($0, today: store.today))" } ?? ""
        return ClaudeJobRow(columns: columns, id: "auto-\(a.id)", name: a.name, what: a.stepWords + next, when: AutoWords.when(a), last: lastWords(a.last?.at),
                            failed: a.last?.error != nil, off: !a.on, beside: true) {
            AutomationPage(id: a.id)
        } runs: {
            Toggle("", isOn: Binding(get: { a.on }, set: { v in switchAuto(a, v) }))
                .labelsHidden()
                .accessibilityLabel(a.name)
                .accessibilityIdentifier("auto-on-\(a.id)")
        }
    }

    private func switchAuto(_ a: Automations.Item, _ on: Bool) {
        Task {
            let problem = await now.switchAuto(store, a, on: on)
            autoNote = problem ?? "“\(a.name)” is \(on ? "on" : "off")"
        }
    }

    // MARK: Nexus's own jobs

    private var g14Jobs: [ClaudeJob] {
        let s = now.settings
        let times = now.times.map { ClaudeNow.timeWords($0) }.joined(separator: ", ")
        let small = ClaudeJobs.modelName(ClaudeJobs.model(s, "mail"))
        return [
            ClaudeJob(bg: "sweep", key: "claudeSweep", name: "Morning and evening brief", what: "a headline, what needs you, what it did for you", when: times,
                      last: now.sweep?.at, model: ClaudeJobs.modelName(ClaudeJobs.model(s, "sweep"))),
            ClaudeJob(bg: "mail", key: "mailSuggest", name: "Read new mail", what: "suggestions beside each mail: a task, a date, a reply", when: "as mail arrives",
                      last: lastDid("mail"), model: small),
            ClaudeJob(bg: "whatsapp", key: "waFollowAuto", name: "Followed WhatsApp chats", what: "asks become tasks, drafts wait beside WhatsApp", when: "as they come",
                      last: lastDid("whatsapp"), model: small),
            ClaudeJob(key: "claudeActs", name: "Act on what mail and WhatsApp ask", what: "adds tasks, dates and ideas, files mail, drafts replies; never sends",
                      when: "as messages come", last: now.did.first { !$0.from.hasPrefix("Automation") }?.at, model: "with the two above",
                      noPrompt: "It does what the two jobs above find, so it has no prompt of its own. Off: they only suggest, beside each mail and chat."),
            ClaudeJob(key: "mailSort", name: "Sort mail into tabs", what: "important first; the G14’s own model, no Claude tokens", when: "as mail arrives",
                      model: "G14 model", noPrompt: "No Claude and no prompt: rules, then the G14’s own small model, pick the tab."),
            ClaudeJob(name: "Tell me what Claude did", what: "one card on each device, once", when: "after each job", model: "No AI",
                      noPrompt: "No AI: it shows a card when one of these jobs has done something. Turn it on or off on the laptop, Claude › On its own."),
        ]
    }

    private var laptopJobs: [ClaudeJob] {
        let small = ClaudeJobs.modelName(ClaudeJobs.model(now.settings, "dayBrief"))
        return [
            ClaudeJob(bg: "dayBrief", name: "Day brief on Home", what: "written from your tasks and calendar", when: "first open each day", model: small),
            ClaudeJob(bg: "morning", name: "Draft a morning plan by itself", what: "a draft you keep or drop; off: only when you ask", when: "first open each day", model: small),
            ClaudeJob(bg: "links", name: "Brain links", what: "which unit, person or topic a file belongs to: the G14’s model picks, Claude only when it isn’t sure",
                      when: "when you press Find links in Brain", model: "Haiku"),
        ]
    }

    private func lastDid(_ from: String) -> Double? {
        var best: Double?
        for d in now.did where d.from.lowercased().contains(from) { best = max(best ?? 0, d.at) }
        return best
    }

    private func jobRow(_ j: ClaudeJob) -> some View {
        let on = j.key.map { ClaudeJobs.isOn(now.settings, $0) } ?? true
        return ClaudeJobRow(columns: columns, id: "job-open-\(j.bg ?? j.key ?? "tell")", name: j.name, what: j.what, when: j.when, last: lastWords(j.last),
                            off: !on, words: j.bg == nil ? j.model : nil) {
            ClaudeJobPage(job: j)
        } runs: {
            if let bg = j.bg { runsOn(bg) }
        }
        .accessibilityIdentifier("job-\(j.bg ?? j.name)")
    }

    /// "8:34 PM" today, else the day; nothing when this device can't know (what Claude did is read three days back)
    private func lastWords(_ at: Double?) -> String {
        guard let at, at > 0 else { return "" }
        let day = ClaudeNow.dayOf(at)
        return day == store.today ? ClaudeNow.hm(at) : ClaudeDay.dayName(day, today: store.today)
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

    // MARK: the cloud's jobs and Windows' tasks

    private var cloudJobs: some View {
        Section {
            if let c = now.cloud, !c.jobs.isEmpty {
                ForEach(c.jobs) { x in cloudRow(x) }
            } else {
                Text("The daily run lists them here each morning (through the Nexus connector); none listed yet.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("cloud-none")
            }
        } header: {
            head("Claude in the cloud")
        } footer: {
            Text("This project’s scheduled tasks on claude.ai, always on your plan\(listed). A change you make here is applied by the next daily run.")
        }
    }

    private var listed: String {
        guard let u = now.cloud?.updated, u.count >= 10 else { return "" }
        return " · listed \(u.prefix(10))"
    }

    private func cloudRow(_ x: ClaudeJobs.CloudJob) -> some View {
        let last = x.last.map { ClaudeDay.dayName($0, today: store.today) } ?? ""
        return ClaudeJobRow(columns: columns, id: "cloud-job", name: x.name, what: x.what ?? "", when: x.whenNow, last: last, failed: x.ok == false, off: !x.onNow,
                            waits: x.edit != nil, words: x.model) {
            CloudJobPage(name: x.name)
        } runs: {
            EmptyView()
        }
    }

    private var windowsTasks: some View {
        Section {
            ForEach(now.windows) { w in windowsRow(w) }
        } header: {
            head("Windows’ scheduled tasks")
        } footer: {
            Text("Only shown: Windows runs them, so change one in Task Scheduler on that computer.")
        }
    }

    private func windowsRow(_ w: ClaudeJobs.WindowsTask) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(w.name.replacingOccurrences(of: "\\", with: " › ")).font(.nx(.body, .medium))
            Text("\(w.device) · \(w.runs) run\(w.runs == 1 ? "" : "s") this month · last \(ClaudeDay.dayName(String(w.last.prefix(10)), today: store.today))")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            if let f = w.failed { Text(f).font(.nx(.footnote)).foregroundStyle(.orange) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("windows-task")
    }

    private func save(mode: ClaudeJobs.Mode? = nil, cap: Double? = nil, g14First: Bool? = nil, said: String? = nil) {
        if let e = now.setJobs(store, mode: mode, cap: cap, g14First: g14First) { note = e } else { note = said }
    }
}

/// the columns beside a job's name, where there is room for them
private enum ClaudeJobColumns {
    static let when: CGFloat = 150
    static let last: CGFloat = 84
    static let runs: CGFloat = 124
    /// what the list's own arrow takes at the end of a row that opens
    static let opens: CGFloat = 18
}

/// One job, in the laptop's order: its name and what it does, when, its last run, what it runs on. The words open its page; what can be
/// pressed (its Plan · API chips, an automation's switch) stands beside them, or under them where it is narrow.
private struct ClaudeJobRow<Page: View, Runs: View>: View {
    let columns: Bool
    /// the opening part's id
    let id: String
    let name: String
    let what: String
    let when: String
    /// "" when it isn't known
    let last: String
    var failed = false
    var off = false
    /// a change to it is kept for the daily run
    var waits = false
    /// what it runs on when there is nothing to press
    var words: String?
    /// one switch, which fits beside the words where it is narrow too
    var beside = false
    @ViewBuilder let page: () -> Page
    @ViewBuilder let runs: () -> Runs

    var body: some View {
        Group {
            if columns { wide } else { narrow }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
            if !what.isEmpty { Text(what).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if waits {
                Label("waits for the daily run", systemImage: "clock").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent)
                    .accessibilityIdentifier("cloud-waits")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var lastShown: String { off ? "Off" : failed ? (last.isEmpty ? "Failed" : "\(last), failed") : last }

    private var wide: some View {
        HStack(alignment: .center, spacing: 14) {
            NavigationLink { page() } label: {
                HStack(alignment: .center, spacing: 14) {
                    title.frame(maxWidth: .infinity, alignment: .leading)
                    Text(when).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                        .frame(width: ClaudeJobColumns.when, alignment: .leading)
                    Text(lastShown).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(failed && !off ? .orange : Kit.muted)
                        .frame(width: ClaudeJobColumns.last, alignment: .leading)
                }
                .opacity(off ? 0.6 : 1)
            }
            .accessibilityIdentifier(id)
            Group {
                if let words { Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted).opacity(off ? 0.6 : 1) } else { runs() }
            }
            .frame(width: ClaudeJobColumns.runs, alignment: .leading)
        }
    }

    private var narrow: some View {
        Group {
            if beside {
                HStack(alignment: .center, spacing: 12) {
                    opens
                    runs()
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    opens
                    if words == nil { runs() }
                }
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var opens: some View {
        NavigationLink { page() } label: {
            VStack(alignment: .leading, spacing: 6) {
                title
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        if !when.isEmpty { Text(when.prefix(1).uppercased() + when.dropFirst()).foregroundStyle(Kit.ink) }
                        if !lastShown.isEmpty {
                            Text(off || last.isEmpty ? lastShown : "Last run \(lastShown)")
                                .monospacedDigit()
                                .foregroundStyle(failed && !off ? .orange : Kit.muted)
                        }
                    }
                    .font(.nx(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
                    if let words {
                        Spacer(minLength: 8)
                        Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(off ? 0.6 : 1)
        }
        .accessibilityIdentifier(id)
    }
}
