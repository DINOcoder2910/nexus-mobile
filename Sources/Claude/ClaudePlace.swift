import SwiftUI
import NexusCore

/// Which tab the Claude place shows. A way in that means a chat (an earlier chat found in Go anywhere, a laptop chat) sets Chats first.
enum ClaudePlaceTab: String, CaseIterable, Identifiable {
    case today, chats, did, jobs, memory, setup
    var id: String { rawValue }
    var label: String {
        switch self {
        case .today: return "Today"
        case .chats: return "Chats"
        case .did: return Device.isPhone ? "Did" : "What it did"
        case .jobs: return Device.isPhone ? "Jobs" : "On its own"
        case .memory: return "Memory"
        case .setup: return "Setup"
        }
    }
    var icon: String {
        switch self {
        case .today: return "sun.max"
        case .chats: return "bubble.left"
        case .did: return "arrow.uturn.backward"
        case .jobs: return "clock"
        case .memory: return "lightbulb"
        case .setup: return "gearshape"
        }
    }
}

@MainActor
@Observable
final class ClaudePlaceRoute {
    static let shared = ClaudePlaceRoute()
    var tab: ClaudePlaceTab = .today
}

/// The Claude place on the iPad and iPhone (Dec 21 2026, the laptop's desktop/src/claude/Place.tsx; his "a separate Claude place …
/// without things scattered everywhere"): everything Claude does on its own in one place, a row in the iPad's sidebar and a tile in
/// the iPhone's Go.
/// - Today: the one brief (Claude's latest sweep of what came in: what needs you, what it did for you with Undo, worth knowing), and
///   beside it what runs next and what the background jobs cost. Home's Claude card shows its top (DayBriefCard).
/// - Chats: the conversation (ClaudeChatView), with its earlier chats and the laptop's.
/// - What it did: History's Claude rows, each with Undo (ActionsView).
/// - On its own: every job Claude runs by itself, where, and its Plan · API chip (the synced claude/background.json; the iPad has
///   no Local: the G14's model first is one switch), the monthly cap, the cloud's scheduled jobs (claude/cloud-jobs.json), and first
///   his automations (automations/), each with its switch and its runs. Every row opens (ClaudeJobPages.swift).
/// - Memory: what every Claude remembers and Claude's rules (NEXUS.md). Setup: Plan or API key, usage, the chat's models.
/// Notifications keeps one row that opens it (the sweep and Done by Claude moved here, not copied).
struct ClaudePlace: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var size
    private var route: ClaudePlaceRoute { .shared }
    private var now: ClaudeNow { .shared }
    @State private var ask = ""

    private var wide: Bool { !Device.isPhone && size == .regular }

    var body: some View {
        VStack(spacing: 0) {
            if route.tab != .chats { header }
            tabs
            Divider()
            content
        }
        .background(Kit.page)
        .navigationTitle("Claude")
        .navigationBarTitleDisplayMode(.inline)
        .titleOnPage()
        .task(id: store.snapshot.loadedAt) { await now.ensure(store) }
        .onAppear { if ClaudeChatSession.shared.laptopOpen != nil { route.tab = .chats } }
    }

    // MARK: head

    private var header: some View {
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMMM"
        return HStack(alignment: .center, spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: wide ? 22 : 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: wide ? 48 : 40, height: wide ? 48 : 40)
                .background(Theme.claude, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(f.string(from: Date())).font(.nx(.caption)).foregroundStyle(Kit.muted)
                Text("Claude").font(.nx(wide ? .largeTitle : .title, .bold))
                Text(status).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(3)
                    .accessibilityIdentifier("claude-status")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, wide ? 28 : 16)
        .padding(.top, wide ? 18 : 10)
        .padding(.bottom, 8)
    }

    private var status: String {
        var parts = ["Watching your mail and WhatsApp on the G14"]
        let next = now.nextBrief
        if !next.isEmpty { parts.append("Next brief \(next)") }
        let s = now.settings
        parts.append(s.mode == .api ? String(format: "Background on API, $%.2f of $%.0f this month", now.spent, s.cap) : "Background on your plan")
        return parts.joined(separator: " · ")
    }

    private var tabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Device.isPhone ? 2 : 6) {
                ForEach(ClaudePlaceTab.allCases) { t in
                    let on = route.tab == t
                    Button { withAnimation(Kit.snap) { route.tab = t } } label: {
                        HStack(spacing: 6) {
                            // the iPhone's row is words only, so all six tabs fit across its width
                            if !Device.isPhone { Image(systemName: t.icon).font(.system(size: 13, weight: .medium)) }
                            Text(t.label).font(.nx(.subheadline, on ? .semibold : .regular))
                            if t == .did, now.doneToday(store.today) > 0 {
                                Text("\(now.doneToday(store.today))").font(.nx(.caption2, .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Kit.selected, in: Capsule())
                            }
                        }
                        .foregroundStyle(on ? Theme.claude : Kit.muted)
                        .padding(.horizontal, Device.isPhone ? 9 : 12)
                        .padding(.vertical, 7)
                        .background(on ? Theme.claudeTint : .clear, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("claude-tab-\(t.rawValue)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, wide ? 24 : 10)
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch route.tab {
        case .today: todayTab
        case .chats: ClaudeChatView()
        case .did: ActionsView(start: .claude)
        case .jobs: ClaudeJobsList()
        case .memory: ClaudeMemoryView(rules: true)
        case .setup:
            Form {
                ClaudeSettings()
                UsageSettings()
                ClaudeChatSettings()
            }
        }
    }

    // MARK: Today

    private var todayTab: some View {
        ScrollView {
            if wide {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 14) {
                        briefCard
                        askBox
                    }
                    .frame(maxWidth: .infinity)
                    sideCards.frame(width: 300)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 16)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    briefCard
                    askBox
                    sideCards
                }
                    .padding(16)
            }
        }
        .refreshable { await now.load(store) }
    }

    private var briefCard: some View {
        let s = now.sweep
        let today = store.today
        let needs = now.needsToday(today).isEmpty ? (s?.needs ?? []) : now.needsToday(today)
        let did = Array(now.did.prefix(8))
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold))
                    Text(s.map { ClaudeJobs.briefName(day: $0.day, slot: $0.slot, today: today) } ?? "The brief").font(.nx(.subheadline, .semibold))
                    if let s { Text("· \(ClaudeNow.hm(s.at))").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                }
                .foregroundStyle(Theme.claude)
                if let s {
                    Text(s.error.isEmpty ? s.headline : "\(s.headline) (\(s.error))")
                        .font(.nx(wide ? .title3 : .body, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("sweep-headline")
                } else {
                    Text("Twice a day Claude reads what came in (mail, WhatsApp, the calendar, what’s due, Schoology) and tells you here what needs you. The first one comes at the next brief time.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("sweep-empty")
                }
            }
            .padding(wide ? 20 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.claudeTint)

            VStack(alignment: .leading, spacing: 14) {
                if !needs.isEmpty {
                    sectionHead("Needs you", "\(needs.count)")
                    ForEach(needs) { n in needRow(n) }
                }
                sectionHead("Done for you", did.isEmpty ? nil : "each with Undo")
                if did.isEmpty {
                    Text("Nothing yet. When a mail or a WhatsApp chat you follow asks for something, Claude adds the task or the date, or drafts a reply (never sent), and it shows here with Undo.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("did-empty")
                } else {
                    ForEach(did) { d in didRow(d) }
                    Button { route.tab = .did } label: { Text("Everything it did").font(.nx(.callout, .medium)) }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("claude-done-all")
                }
                if let note = now.note { Text(note).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("did-note") }
                if let s, !s.fyi.isEmpty {
                    sectionHead("Worth knowing", nil)
                    ForEach(Array(s.fyi.enumerated()), id: \.offset) { _, f in
                        Text(f).font(.nx(.callout)).accessibilityIdentifier("sweep-fyi")
                    }
                }
            }
            .padding(wide ? 20 : 16)
        }
        .background(Kit.rests)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func sectionHead(_ title: String, _ sub: String?) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.nx(.subheadline, .semibold))
            if let sub { Text("· \(sub)").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
        }
        .padding(.top, 2)
    }

    private func needRow(_ n: ClaudeNow.Need) -> some View {
        Button {
            if let u = URL(string: n.link), !n.link.isEmpty { openURL(u) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: n.kind == "reply" ? "arrowshape.turn.up.left" : n.kind == "decide" ? "questionmark" : n.kind == "read" ? "envelope" : "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.claude)
                    .frame(width: 30, height: 30)
                    .background(Theme.claudeTint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(n.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    if !n.why.isEmpty { Text(n.why).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                Spacer(minLength: 0)
                if !n.link.isEmpty { Text("Open").font(.nx(.callout, .medium)).foregroundStyle(Theme.claude) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sweep-need")
    }

    private func didRow(_ d: ClaudeNow.Did) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: d.what == "reply" ? "arrowshape.turn.up.left" : d.what == "wait" ? "person.2" : d.what == "idea" ? "lightbulb" : "checkmark")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                Text(d.words).font(.nx(.body)).strikethrough(d.undone)
            }
            Text(meta(d))
                .font(.nx(.caption)).foregroundStyle(Kit.muted)
            if !d.text.isEmpty {
                Text(d.text).font(.nx(.callout)).padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            }
            HStack(spacing: 16) {
                if !d.link.isEmpty, d.link != "nexus://notices", d.link != "nexus://claude", let u = URL(string: d.link) {
                    Button("Open") { openURL(u) }.accessibilityIdentifier("did-open")
                }
                if d.undone {
                    Text("Undone").font(.nx(.caption)).foregroundStyle(Kit.muted)
                } else if !d.change.isEmpty {
                    Button { Task { await now.undo(d, store: store) } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .disabled(now.busy)
                        .accessibilityIdentifier("did-undo")
                }
            }
            .buttonStyle(.borderless)
            .font(.nx(.callout))
        }
        .foregroundStyle(d.undone ? Kit.muted : Kit.ink)
        .accessibilityElement(children: .contain)
    }

    /// "WhatsApp · Maths AA HL · Mr K asked for it by Friday · 2:32 PM"
    private func meta(_ d: ClaudeNow.Did) -> String {
        let when: String = d.day == store.today ? ClaudeNow.hm(d.at) : d.day
        var parts: [String] = []
        for p in [d.from, d.why, when] where !p.isEmpty { parts.append(p) }
        return parts.joined(separator: " · ")
    }

    /// Ask or tell Claude: the Chats tab with the words sent
    private var askBox: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(Theme.claude)
            TextField("Ask or tell Claude anything…", text: $ask)
                .submitLabel(.send)
                .onSubmit {
                    let t = ask.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }
                    ask = ""
                    route.tab = .chats
                    ClaudeChatSession.shared.conversation("main").send(t)
                }
                .accessibilityIdentifier("claude-ask")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Kit.line))
    }

    // MARK: beside the brief

    private var sideCards: some View {
        let s = now.settings
        return VStack(alignment: .leading, spacing: 14) {
            sideCard("Runs on its own next", "clock") {
                sideRow("The brief", value: now.nextBrief, sub: "Haiku · \(ClaudeJobs.shown(s, "sweep").word)")
                sideRow("Reading new mail", value: "live")
                sideRow("Followed WhatsApp chats", value: "live")
                sideRow("Sorting mail into tabs", value: "live")
                Button { route.tab = .jobs } label: { Text("Every job").font(.nx(.callout, .medium)) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("claude-next-all")
            }
            sideCard("What it costs", "gauge.with.dots.needle.33percent") {
                if s.mode == .api {
                    sideRow("Background", value: String(format: "$%.2f of $%.0f", now.spent, s.cap), sub: "your API key this month; past the limit, your plan")
                        .accessibilityIdentifier("claude-cost-bg")
                } else {
                    sideRow("Background", value: "Plan", sub: "part of your Claude plan")
                        .accessibilityIdentifier("claude-cost-bg")
                }
                NavigationLink { TokenUseView() } label: { Text("Where every token went").font(.nx(.callout, .medium)) }
                    .accessibilityIdentifier("claude-tokens")
            }
        }
    }

    private func sideCard<C: View>(_ title: String, _ icon: String, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(.nx(.subheadline, .semibold))
            rows()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
    }

    private func sideRow(_ label: String, value: String, sub: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.nx(.callout))
                if let sub { Text(sub).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 8)
            Text(value).font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Claude › On its own: the Background switch (Plan · API), G14 first and the monthly cap; every job Claude runs by itself, by where
/// it runs, with its Plan · API chip; the cloud's scheduled jobs; Windows' own tasks. His automations come first. A row opens to what it
/// is made of (ClaudeJobPages.swift): its times and model, his words for it, the prompt it last sent, its runs with Undo.
struct ClaudeJobsList: View {
    @Environment(NexusStore.self) private var store
    private var now: ClaudeNow { .shared }
    @State private var note: String?
    @State private var autoNote: String?

    var body: some View {
        let s = now.settings
        List {
            automations
            Section {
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
            Section {
                ForEach(g14Jobs) { j in jobRow(j) }
            } header: {
                Text("Nexus’s Claude where mail is read")
            } footer: {
                Text("On the G14 when it’s on, so it works while your laptop is shut.")
            }
            Section {
                ForEach(laptopJobs) { j in jobRow(j) }
            } header: {
                Text("On the laptop")
            } footer: {
                Text("Only while Nexus is open there.")
            }
            Section {
                if let c = now.cloud, !c.jobs.isEmpty {
                    ForEach(c.jobs) { x in cloudRow(x) }
                } else {
                    Text("The daily run lists them here each morning (through the Nexus connector); none listed yet.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("cloud-none")
                }
            } header: {
                Text("Claude in the cloud")
            } footer: {
                Text("This project’s scheduled tasks on claude.ai, always on your plan\(listed). A change you make here is applied by the next daily run.")
            }
            if !now.windows.isEmpty {
                Section {
                    ForEach(now.windows) { w in windowsRow(w) }
                } header: {
                    Text("Windows’ scheduled tasks")
                } footer: {
                    Text("Only shown: Windows runs them, so change one in Task Scheduler on that computer.")
                }
            }
        }
        .refreshable { await now.load(store) }
    }

    private var listed: String {
        guard let u = now.cloud?.updated, u.count >= 10 else { return "" }
        return " · listed \(u.prefix(10))"
    }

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

    // MARK: his automations

    private var automations: some View {
        Section {
            if now.autos.isEmpty {
                Text("None yet. Write one on the laptop, Claude › On its own, in your own words: “When my tutor emails a worksheet, file it and make flashcards.”")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("auto-none")
            }
            ForEach(now.autos) { a in autoRow(a) }
            if !now.autos.isEmpty {
                LabeledContent("Their Claude runs on") { ClaudeModeChips(job: "auto") }
            }
            if let autoNote { Text(autoNote).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("auto-note") }
        } header: {
            Text("Your automations")
        } footer: {
            Text("The G14 watches for them when it’s on. They never send, post, buy or delete, and every run has Undo.")
        }
    }

    private func autoRow(_ a: Automations.Item) -> some View {
        HStack(alignment: .center, spacing: 12) {
            NavigationLink {
                AutomationPage(id: a.id)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(a.name).font(.nx(.body, .medium)).foregroundStyle(a.on ? Kit.ink : Kit.muted)
                    Text("\(AutoWords.when(a)): \(a.stepWords.lowercased())").font(.nx(.caption)).foregroundStyle(Kit.muted)
                    Text(AutoWords.state(a, today: store.today)).font(.nx(.caption)).foregroundStyle(a.on && a.last?.error != nil ? .orange : Kit.faint)
                }
            }
            .accessibilityIdentifier("auto-\(a.id)")
            Toggle("", isOn: Binding(get: { a.on }, set: { v in switchAuto(a, v) }))
                .labelsHidden()
                .accessibilityLabel(a.name)
                .accessibilityIdentifier("auto-on-\(a.id)")
        }
        .accessibilityElement(children: .contain)
    }

    private func switchAuto(_ a: Automations.Item, _ on: Bool) {
        Task {
            let problem = await now.switchAuto(store, a, on: on)
            autoNote = problem ?? "“\(a.name)” is \(on ? "on" : "off")"
        }
    }

    private func jobRow(_ j: ClaudeJob) -> some View {
        let s = now.settings
        let on = j.key.map { ClaudeJobs.isOn(s, $0) } ?? true
        return HStack(alignment: .center, spacing: 12) {
            NavigationLink {
                ClaudeJobPage(job: j)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(j.name).font(.nx(.body, .medium)).foregroundStyle(on ? Kit.ink : Kit.muted)
                    Text(j.what).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    Text(on ? lastWords(j) : "off").font(.nx(.caption)).foregroundStyle(Kit.faint)
                }
            }
            .accessibilityIdentifier("job-open-\(j.bg ?? j.key ?? "tell")")
            VStack(alignment: .trailing, spacing: 4) {
                if let bg = j.bg {
                    ClaudeModeChips(job: bg)
                    if bg == "links" && ClaudeJobs.wanted(s, bg) == .local {
                        Text("G14 model first").font(.nx(.caption2)).foregroundStyle(Kit.muted)
                    } else if let why = ClaudeJobs.why(s, bg, spent: now.spent) {
                        Text(why).font(.nx(.caption2)).foregroundStyle(.orange).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("job-why-\(bg)")
                    }
                } else {
                    JobTag(words: j.model)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("job-\(j.bg ?? j.name)")
    }

    private func lastWords(_ j: ClaudeJob) -> String {
        guard let at = j.last, at > 0 else { return j.when }
        let day = ClaudeNow.dayOf(at)
        return "\(j.when) · last \(day == store.today ? ClaudeNow.hm(at) : day)"
    }

    private func cloudRow(_ x: ClaudeJobs.CloudJob) -> some View {
        NavigationLink {
            CloudJobPage(name: x.name)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(x.name).font(.nx(.body, .medium)).foregroundStyle(x.onNow ? Kit.ink : Kit.muted)
                    if let w = x.what { Text(w).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                    Text(cloudWords(x)).font(.nx(.caption)).foregroundStyle(x.ok == false ? .orange : Kit.faint)
                    if x.edit != nil {
                        Label("waits for the daily run", systemImage: "clock").font(.nx(.caption, .medium)).foregroundStyle(Theme.accent)
                            .accessibilityIdentifier("cloud-waits")
                    }
                }
                Spacer(minLength: 8)
                JobTag(words: x.model)
            }
        }
        .accessibilityIdentifier("cloud-job")
    }

    private func cloudWords(_ x: ClaudeJobs.CloudJob) -> String {
        if !x.onNow { return "off" }
        guard let last = x.last else { return x.whenNow }
        return "\(x.whenNow) · last \(last)\(x.ok == false ? " · failed" : "")"
    }

    private func windowsRow(_ w: ClaudeJobs.WindowsTask) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(w.name.replacingOccurrences(of: "\\", with: " › ")).font(.nx(.body, .medium))
            Text("\(w.device) · \(w.runs) run\(w.runs == 1 ? "" : "s") this month · last \(w.last.prefix(10))").font(.nx(.caption)).foregroundStyle(Kit.muted)
            if let f = w.failed { Text(f).font(.nx(.caption)).foregroundStyle(.orange) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("windows-task")
    }

    private func save(mode: ClaudeJobs.Mode? = nil, cap: Double? = nil, g14First: Bool? = nil, job: (name: String, pick: ClaudeJobs.Mode?)? = nil, said: String? = nil) {
        if let e = now.setJobs(store, mode: mode, cap: cap, g14First: g14First, job: job) { note = e } else { note = said }
    }
}

/// Claude's rules (NEXUS.md in the data folder, the laptop's Memory › Claude's rules): what every Claude here is told about how this
/// Nexus works; the built-in text until it is changed. Saved whole (it is his own prose file).
struct ClaudeRulesView: View {
    @Environment(NexusStore.self) private var store
    @State private var text = ""
    @State private var saved = ""
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $text)
                .font(.system(.callout, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                .accessibilityIdentifier("claude-rules-text")
            if let note { Text(note).font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
        .padding(16)
        .navigationTitle("Claude’s rules")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(text == saved).accessibilityIdentifier("claude-rules-save")
            }
        }
        .task {
            let t = (try? FolderAccess.read(store.folder.appendingPathComponent(ClaudeRules.file))).flatMap { $0.isEmpty ? nil : $0 } ?? ClaudeRules.defaultText
            text = t
            saved = t
        }
    }

    private func save() {
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(ClaudeRules.file), text)
            saved = text
            store.didWrite(touched: [ClaudeRules.file])
            note = "Saved: every Claude here reads it from its next message."
        } catch {
            note = "Couldn't save it: \(error)"
        }
    }
}
