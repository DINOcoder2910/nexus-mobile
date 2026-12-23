import SwiftUI
import NexusCore

/// Claude › On its own: the Background switch (Plan · API), G14 first and the monthly cap; every job Claude runs by itself, by where
/// it runs, with its Plan · API chip; the user's own automations; and the cloud's scheduled jobs. In the laptop's order (Jobs.tsx, Dec 23
/// 2026): the job, when, last run, runs on; columns where there is room, else each on its own line under the job. The jobs' on and off
/// switches stay on the laptop (its own prefs), and so do the automations.
struct ClaudeJobsList: View {
    /// the room the Claude place has (0: not measured yet)
    let width: CGFloat
    @Environment(NexusStore.self) private var store
    private var now: ClaudeNow { .shared }
    @State private var note: String?
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    private var columns: Bool { !Device.isPhone && size == .regular && !type.isAccessibilitySize && (width == 0 || width >= 740) }

    private struct Job: Identifiable {
        var id: String { name }
        let bg: String?
        let name: String
        let what: String
        let when: String
        let last: Double?
        let model: String
    }

    var body: some View {
        List {
            background
            if !now.autos.isEmpty { automations }
            Section {
                ForEach(g14Jobs) { j in jobRow(j) }
            } header: {
                head("Nexus’s Claude where mail is read", first: now.autos.isEmpty)
            } footer: {
                Text("On the G14 when it’s on, so it works while your laptop is shut. Turn a job on or off on the laptop, Claude › On its own.")
            }
            Section {
                ForEach(laptopJobs) { j in jobRow(j) }
            } header: {
                head("On the laptop")
            } footer: {
                Text("Only while Nexus is open there.")
            }
            cloudJobs
        }
        .refreshable { await now.load(store) }
    }

    /// a section's name, and over the first one the columns' names
    @ViewBuilder
    private func head(_ title: String, first: Bool = false) -> some View {
        if first && columns {
            HStack(spacing: 14) {
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
                Text("When").frame(width: ClaudeJobColumns.when, alignment: .leading)
                Text("Last run").frame(width: ClaudeJobColumns.last, alignment: .leading)
                Text("Runs on").frame(width: ClaudeJobColumns.runs, alignment: .leading)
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
            Text("Writing jobs (the brief, reading mail and chats, the morning plan) use Haiku. API keeps your plan for everything else and costs well under a dollar a month; the G14 and the laptop follow what you pick here.")
        }
    }

    private var automations: some View {
        Section {
            ForEach(now.autos) { a in
                ClaudeJobRow(columns: columns, name: a.name, what: a.steps, when: a.when, last: lastWords(a.last), off: !a.on) { ClaudeRunsOn(words: "Haiku") }
                    .accessibilityIdentifier("auto-job")
            }
        } header: {
            head("Your automations", first: true)
        } footer: {
            Text("Set up and changed on the laptop, Claude › On its own. They run there while Nexus is open, or on the G14 when it’s on.")
        }
    }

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
            Text("This project’s scheduled tasks on claude.ai, always on your plan\(listed).")
        }
    }

    private var listed: String {
        guard let u = now.cloud?.updated, u.count >= 10 else { return "" }
        return " · listed \(u.prefix(10))"
    }

    private var g14Jobs: [Job] {
        let times = now.times.map { ClaudeNow.timeWords($0) }.joined(separator: ", ")
        return [
            Job(bg: "sweep", name: "Morning and evening brief", what: "a headline, what needs you, what it did for you", when: times, last: now.sweep?.at, model: "Haiku"),
            Job(bg: "mail", name: "Read new mail", what: "suggestions beside each mail: a task, a date, a reply", when: "as mail arrives", last: lastDid("mail"), model: "Haiku"),
            Job(bg: "whatsapp", name: "Followed WhatsApp chats", what: "asks become tasks, drafts wait beside WhatsApp", when: "as they come", last: lastDid("whatsapp"), model: "Haiku"),
            Job(bg: nil, name: "Act on what mail and WhatsApp ask", what: "adds tasks, dates and ideas, files mail, drafts replies; never sends", when: "as messages come", last: now.did.first?.at, model: "with the two above"),
            Job(bg: nil, name: "Sort mail into tabs", what: "important first; the G14’s own model, no Claude tokens", when: "as mail arrives", last: nil, model: "G14 model"),
            Job(bg: nil, name: "Tell me what Claude did", what: "one card on each device, once", when: "after each job", last: nil, model: "No AI"),
        ]
    }

    private var laptopJobs: [Job] {
        [
            Job(bg: "dayBrief", name: "Day brief on Home", what: "written from your tasks and calendar", when: "first open each day", last: nil, model: "Haiku"),
            Job(bg: "morning", name: "Draft a morning plan by itself", what: "a draft you keep or drop; off: only when you ask", when: "first open each day", last: nil, model: "Haiku"),
            Job(bg: "links", name: "Brain links", what: "which unit, person or topic a file belongs to: the G14’s model picks, Claude only when it isn’t sure", when: "when you press Find links in Brain", last: nil, model: "Haiku"),
        ]
    }

    private func lastDid(_ from: String) -> Double? {
        var best: Double?
        for d in now.did where d.from.lowercased().contains(from) { best = max(best ?? 0, d.at) }
        return best
    }

    private func jobRow(_ j: Job) -> some View {
        ClaudeJobRow(columns: columns, name: j.name, what: j.what, when: j.when, last: lastWords(j.last)) {
            if let bg = j.bg { runsOn(bg) } else { ClaudeRunsOn(words: j.model) }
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
            modeChips(bg)
            if bg == "links" && ClaudeJobs.wanted(s, bg) == .local {
                Text("G14 model first").font(.nx(.caption)).foregroundStyle(Kit.muted)
            } else if let why = ClaudeJobs.why(s, bg, spent: now.spent) {
                Text(why).font(.nx(.caption)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("job-why-\(bg)")
            }
        }
    }

    /// one job's Plan · API switch: the one it asks for lifted; a tap on the switch's own side clears the job's pick
    private func modeChips(_ job: String) -> some View {
        let s = now.settings
        let lit = ClaudeJobs.shown(s, job)
        return HStack(spacing: 0) {
            ForEach([ClaudeJobs.Mode.plan, .api], id: \.self) { m in
                Button {
                    guard lit != m else { return }
                    save(job: (job, ClaudeJobs.pick(s, job, m)), said: m == .api ? "Your API key for this job" : "Your plan for this job")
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

    private func cloudRow(_ x: ClaudeJobs.CloudJob) -> some View {
        let last = x.last.map { ClaudeDay.dayName($0, today: store.today) } ?? ""
        return ClaudeJobRow(columns: columns, name: x.name, what: x.what ?? "", when: x.when, last: last, failed: x.ok == false, off: !x.on) {
            ClaudeRunsOn(words: x.model)
        }
        .accessibilityIdentifier("cloud-job")
    }

    private func save(mode: ClaudeJobs.Mode? = nil, cap: Double? = nil, g14First: Bool? = nil, job: (name: String, pick: ClaudeJobs.Mode?)? = nil, said: String? = nil) {
        if let e = now.setJobs(store, mode: mode, cap: cap, g14First: g14First, job: job) { note = e } else { note = said }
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

/// what a job runs on when there is nothing to pick: plain words
private struct ClaudeRunsOn: View {
    let words: String
    var body: some View { Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
}

/// the columns beside a job's name, where there is room for them
private enum ClaudeJobColumns {
    static let when: CGFloat = 150
    static let last: CGFloat = 84
    static let runs: CGFloat = 124
}

/// One job, in the laptop's order: its name and what it does, when, its last run, what it runs on.
private struct ClaudeJobRow<Runs: View>: View {
    let columns: Bool
    let name: String
    let what: String
    let when: String
    /// "" when it isn't known
    let last: String
    var failed = false
    var off = false
    @ViewBuilder let runs: () -> Runs

    var body: some View {
        Group {
            if columns { wide } else { narrow }
        }
        .opacity(off ? 0.6 : 1)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
            if !what.isEmpty { Text(what).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var lastShown: String { off ? "Off" : failed ? (last.isEmpty ? "Failed" : "\(last), failed") : last }

    private var wide: some View {
        HStack(alignment: .center, spacing: 14) {
            title.frame(maxWidth: .infinity, alignment: .leading)
            Text(when).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                .frame(width: ClaudeJobColumns.when, alignment: .leading)
            Text(lastShown).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(failed && !off ? .orange : Kit.muted)
                .frame(width: ClaudeJobColumns.last, alignment: .leading)
            runs().frame(width: ClaudeJobColumns.runs, alignment: .leading)
        }
    }

    private var narrow: some View {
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
                Spacer(minLength: 8)
                runs()
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
