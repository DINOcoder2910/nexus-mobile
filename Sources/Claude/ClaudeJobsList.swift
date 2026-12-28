import SwiftUI
import NexusCore

/// what is picked in Claude › On its own
enum ClaudeJobPick: Hashable {
    case auto(String), job(String), cloud(String), windows
}

/// Claude › On its own (new layout Dec 28 2026, the laptop's desktop/src/claude/Jobs.tsx): every job Claude runs by itself in four groups
/// (his automations, what reads his mail and chats on the G14, the laptop's, the cloud's), a line each: name, when, last run, switch.
/// All else about one (what it runs on, model, his words for it, the prompt it last sent, its runs with Undo) is at the side
/// (ClaudeJobPages.swift), a page on the iPhone. With nothing picked the side has All background work: the month's limit and Plan or
/// API; where the side has no room, a line on top of the list opens it. Windows' own tasks are a link at the end.
struct ClaudeJobsList: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    private var now: ClaudeNow { .shared }
    @State private var picked: ClaudeJobPick?
    @State private var panes = PanesState()
    @State private var note: String?
    /// the list's own width: under it, when and the last run go under the name
    @State private var room: CGFloat = 0
    private var columns: Bool { room >= 560 && !type.isAccessibilitySize }

    var body: some View {
        Panes(picked: $picked, state: $panes) {
            list
        } side: { p in
            side(p)
        } rest: {
            ClaudeBackground()
        }
    }

    @ViewBuilder private func side(_ p: ClaudeJobPick) -> some View {
        switch p {
        case .auto(let id): AutomationPage(id: id) { picked = nil }
        case .job(let name):
            if let j = (g14Jobs + laptopJobs).first(where: { $0.name == name }) {
                ClaudeJobPage(job: j, group: g14Jobs.contains { $0.name == name } ? Self.reads : Self.laptop) { picked = nil }
            }
        case .cloud(let name): CloudJobPage(name: name) { picked = nil }
        case .windows: WindowsTasksPage { picked = nil }
        }
    }

    static let reads = "Reads your mail and chats"
    static let laptop = "On the laptop"

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if panes.restHidden { background }
                if let note {
                    Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.top, 10)
                        .accessibilityIdentifier("auto-note")
                }
                ClaudeGroupHead(name: "Yours", count: now.autos.isEmpty ? nil : now.autos.count)
                automations
                ClaudeGroupHead(name: Self.reads, note: "on the G14, also while the laptop is shut")
                ForEach(g14Jobs) { j in jobRow(j) }
                ClaudeGroupHead(name: Self.laptop, note: "while Nexus is open there")
                ForEach(laptopJobs) { j in jobRow(j) }
                ClaudeGroupHead(name: "In the cloud", note: "on your plan" + listed)
                cloudJobs
                if !now.windows.isEmpty { windowsLink }
            }
            .padding(.horizontal, space.colPad)
            .padding(.bottom, Device.isPhone ? 90 : 56)
        }
        .refreshable { await now.load(store) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("claude-jobs-list")
    }

    /// All background work, while the side has no room: what it cost this month, and the way in
    private var background: some View {
        Button { panes.showRest = true } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("All background work").font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    ClaudeCost(now: now)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
            .frame(minHeight: space.row2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
        .accessibilityIdentifier("claude-background")
    }

    // MARK: the user's automations

    @ViewBuilder private var automations: some View {
        if now.autos.isEmpty {
            quiet("None yet. Write one on the laptop, Claude › On its own, in your own words: “When my tutor emails a worksheet, file it and make flashcards.”", "auto-none")
        }
        ForEach(now.autos) { a in
            row(.auto(a.id), id: "auto-\(a.id)", name: a.name, when: AutoWords.when(a), next: a.next.map { AutoWords.next($0, today: store.today) },
                last: lastWords(a.last?.at), failed: a.last?.error != nil,
                on: Binding(get: { a.on }, set: { v in switchAuto(a, v) }), switchId: "auto-on-\(a.id)")
        }
        quiet(now.autos.isEmpty ? "They never send, post, buy or delete, and every run has Undo."
              : "A new one is written on the laptop. They never send, post, buy or delete, and every run has Undo.", "auto-rules")
    }

    private func quiet(_ words: String, _ id: String) -> some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            .accessibilityIdentifier(id)
    }

    private func switchAuto(_ a: Automations.Item, _ on: Bool) {
        Task {
            let problem = await now.switchAuto(store, a, on: on)
            note = problem ?? "“\(a.name)” is \(on ? "on" : "off")"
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
        var on: Binding<Bool>?
        if let key = j.key {
            on = Binding(get: { ClaudeJobs.isOn(now.settings, key) }, set: { v in
                note = now.setPref(store, key, .bool(v)) ?? "“\(j.name)” is \(v ? "on" : "off")"
            })
        }
        let id = j.bg ?? j.key ?? "tell"
        return row(.job(j.name), id: "job-open-\(id)", name: j.name, when: j.when, last: lastWords(j.last), on: on, switchId: "job-on-\(id)")
    }

    /// "8:34 PM" today, else the day; nothing when this device can't know (what Claude did is read three days back)
    private func lastWords(_ at: Double?) -> String {
        guard let at, at > 0 else { return "" }
        let day = ClaudeNow.dayOf(at)
        return day == store.today ? ClaudeNow.hm(at) : ClaudeDay.dayName(day, today: store.today)
    }

    // MARK: the cloud's jobs and Windows' tasks

    @ViewBuilder private var cloudJobs: some View {
        if let c = now.cloud, !c.jobs.isEmpty {
            ForEach(c.jobs) { x in cloudRow(x) }
        } else {
            quiet("The daily run lists them here each morning (through the Nexus connector); none listed yet.", "cloud-none")
        }
    }

    private var listed: String {
        guard let u = now.cloud?.updated, u.count >= 10 else { return "" }
        return ", listed \(Days.label(String(u.prefix(10))))"
    }

    private func cloudRow(_ x: ClaudeJobs.CloudJob) -> some View {
        var on: Binding<Bool>?
        if x.key != nil {
            on = Binding(get: { x.onNow }, set: { v in
                note = now.editCloud(store, x, when: x.whenNow, prompt: x.edit?.prompt ?? x.prompt, on: v) ?? "“\(x.name)” is \(v ? "on" : "off") from the next daily run"
            })
        }
        return row(.cloud(x.name), id: "cloud-job", name: x.name, when: x.whenNow, last: x.last.map { ClaudeDay.dayName($0, today: store.today) } ?? "",
                   failed: x.ok == false, off: !x.onNow, waits: x.edit != nil, on: on, switchId: "cloud-job-on")
    }

    private var windowsLink: some View {
        let failed = now.windows.filter { $0.failed != nil }.count
        return Button { picked = .windows } label: {
            HStack(spacing: 8) {
                Text("Windows’ scheduled tasks").foregroundStyle(Kit.muted)
                if failed > 0 { Text("\(failed) failed").foregroundStyle(.orange) }
            }
            .font(.nx(.footnote, .medium))
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, space.partGap)
        .accessibilityIdentifier("windows-tasks")
    }

    // MARK: a row

    private func row(_ pick: ClaudeJobPick, id: String, name: String, when: String, next: String? = nil, last: String, failed: Bool = false, off: Bool? = nil,
                     waits: Bool = false, on: Binding<Bool>?, switchId: String) -> some View {
        ClaudeJobRow(id: id, name: name, when: when.prefix(1).uppercased() + when.dropFirst(), next: next, last: last, failed: failed,
                     off: off ?? !(on?.wrappedValue ?? true), waits: waits, picked: picked == pick, columns: columns, on: on, switchId: switchId) { picked = pick }
    }
}

/// One job: its name, when, its last run and its switch. The words pick it; the switch stands beside them.
private struct ClaudeJobRow: View {
    let id: String
    let name: String
    let when: String
    let next: String?
    /// "" when it isn't known
    let last: String
    let failed: Bool
    let off: Bool
    /// a change to it is kept for the daily run
    let waits: Bool
    let picked: Bool
    let columns: Bool
    /// nil when only a computer can switch it
    let on: Binding<Bool>?
    let switchId: String
    let pick: () -> Void
    @Environment(\.space) private var space

    private var lastShown: String { off ? "Off" : failed ? (last.isEmpty ? "Failed" : "\(last), failed") : last }
    private var lastTint: Color { failed && !off ? .orange : Kit.muted }
    private var said: String {
        let run = off || last.isEmpty ? lastShown : "last run \(lastShown)"
        return [name, when, next.map { "next \($0)" } ?? "", run, waits ? "waits for the daily run" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: pick) {
                words.frame(maxWidth: .infinity, minHeight: columns ? space.row : space.row2, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(said)
            .accessibilityIdentifier(id)
            .accessibilityAddTraits(picked ? .isSelected : [])
            if let on {
                Toggle("", isOn: on).labelsHidden()
                    .accessibilityLabel(name)
                    .accessibilityIdentifier(switchId)
            } else if columns {
                Color.clear.frame(width: 51, height: 1)
            }
        }
        // (the light behind a picked row reaches a little past its words)
        .padding(.horizontal, 10)
        .background(picked ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .padding(.horizontal, -10)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.nx(.body)).foregroundStyle(off ? Kit.muted : Kit.ink)
            if waits {
                Text("waits for the daily run").font(.nx(.footnote)).foregroundStyle(Theme.accent)
            }
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private var words: some View {
        if columns {
            HStack(spacing: 14) {
                title.frame(maxWidth: .infinity, alignment: .leading)
                Text(when).foregroundStyle(Kit.muted).lineLimit(2).frame(width: 170, alignment: .leading)
                Text(lastShown).monospacedDigit().foregroundStyle(lastTint).lineLimit(2).frame(width: 84, alignment: .leading)
            }
            .font(.nx(.subheadline))
            .multilineTextAlignment(.leading)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                title
                (Text(when).foregroundStyle(Kit.muted) + Text(when.isEmpty || lastShown.isEmpty ? "" : " · ").foregroundStyle(Kit.muted)
                    + Text(lastShown).foregroundStyle(lastTint))
                    .font(.nx(.footnote)).monospacedDigit()
                    .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 6)
        }
    }
}

/// All background work: what the jobs cost this month and its limit, Plan or API for them all and for his automations, and the G14's
/// model first.
struct ClaudeBackground: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    private var now: ClaudeNow { .shared }
    @State private var note: String?

    var body: some View {
        let s = now.settings
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                Text("All background work").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(format: "$%.2f of $%.0f this month", now.spent, s.cap)).font(.nx(.body, .medium)).monospacedDigit().foregroundStyle(Kit.ink)
                        .accessibilityIdentifier("bg-cap-spent")
                    ProgressView(value: min(1, s.cap > 0 ? now.spent / s.cap : 0)).tint(now.spent >= s.cap ? .orange : Theme.claude)
                    hint(now.spent >= s.cap ? "Past it: the API jobs are on your plan until the month turns." : "Then the API jobs move to your plan by themselves.")
                    Stepper(String(format: "Monthly limit $%.0f", s.cap),
                            value: Binding(get: { s.cap }, set: { v in save(cap: v, said: String(format: "Background API limit: $%.0f a month", v)) }), in: 0...100, step: 1)
                        .accessibilityIdentifier("bg-cap")
                }
                VStack(alignment: .leading, spacing: 8) {
                    named("Background Claude", "the brief, reading mail and chats, the morning plan")
                    Picker("Background Claude", selection: Binding(get: { s.mode == .plan ? ClaudeJobs.Mode.plan : .api },
                                                                   set: { m in save(mode: m, said: m == .api ? "Background jobs run on your API key" : "Background jobs run on your plan") })) {
                        Text("Plan").tag(ClaudeJobs.Mode.plan)
                        Text("API").tag(ClaudeJobs.Mode.api)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("bg-mode")
                }
                if !now.autos.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { named("Your automations", "all of them together"); Spacer(minLength: 0); ClaudeModeChips(job: "auto") { note = $0 } }
                        VStack(alignment: .leading, spacing: 8) { named("Your automations", "all of them together"); ClaudeModeChips(job: "auto") { note = $0 } }
                    }
                }
                Toggle(isOn: Binding(get: { s.g14First }, set: { v in save(g14First: v) })) {
                    named("G14 local model first", "for picking; Claude only when it isn’t sure")
                }
                .accessibilityIdentifier("bg-g14First")
                if let note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("bg-note") }
                hint("Writing jobs use Haiku unless you pick another. API keeps your plan for everything else and costs well under a dollar a month; the G14 and the laptop follow what you pick here.")
                hint("The G14 watches for your automations when it’s on, else the laptop while Nexus is open.")
            }
            .font(.nx(.subheadline))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, space.colPad)
            .padding(.top, space.colPad)
            .padding(.bottom, 56)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("claude-background-side")
    }

    private func named(_ name: String, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            hint(words)
        }
    }

    private func hint(_ words: String) -> some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }

    private func save(mode: ClaudeJobs.Mode? = nil, cap: Double? = nil, g14First: Bool? = nil, said: String? = nil) {
        if let e = now.setJobs(store, mode: mode, cap: cap, g14First: g14First) { note = e } else { note = said }
    }
}
