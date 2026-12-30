import SwiftUI
import NexusCore

/// Token use on the iPad and iPhone (the laptop's Settings › Claude › Usage › Where every token went, desktop/src/tools/Tokens.tsx): every
/// token Claude spent for him, in the layers the G14's helpers write to usage/tokens/ (nexus docs/data-format.md "Token use"). The
/// overview first (totals, the plan's week, the last 30 days, which sources are counted and which can't be), then areas, jobs, kinds of
/// work, models and computers; a job opens its runs, a run its models, kinds, tools and where it ran. Read only: this device adds only its
/// own API calls (UsageFile.logTokens).
struct TokenUseView: View {
    @Environment(NexusStore.self) private var store
    @State private var overview: TokenUse.Overview?
    @State private var live: TokenUse.Live?
    @State private var audit: (at: String, saving: Double, findings: [TokenUse.Finding])?
    @State private var view = "areas"
    @State private var area: String?
    @State private var read = false

    private static let views = [("areas", "Areas"), ("jobs", "Jobs"), ("kinds", "Kinds of work"), ("models", "Models"), ("devices", "Computers")]

    @Environment(\.horizontalSizeClass) private var size
    private let folds = PhoneFolds("tokens")

    var body: some View {
        List {
            if let l = live { liveSection(l) }
            if let o = overview {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
                        ForEach(0..<o.totals.count, id: \.self) { i in
                            let t = o.totals[i]
                            figure(t.label, TokenUse.tokens(t.figure.tokens), TokenUse.usd(t.figure.usd)).accessibilityIdentifier("tokens.fig.\(t.key)")
                        }
                        if let w = o.planWeek {
                            figure("Plan this week", "\(Int(w.rounded()))%", "Claude's own meter").accessibilityIdentifier("tokens.plan")
                        }
                    }
                    .padding(.vertical, 4)
                    strip(o.days)
                } footer: {
                    Text("Tokens of every kind (cached reads too) and what the API would charge for them, also for what your plan covers. As of \(o.asOf).")
                        .accessibilityIdentifier("tokens.lede")
                }
                Section {
                    Picker("Show", selection: $view) {
                        ForEach(0..<Self.views.count, id: \.self) { i in Text(Self.views[i].1).tag(Self.views[i].0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("tokens.views")
                    if view == "jobs", let area {
                        Button { self.area = nil } label: { Label("Only \(area): show every area", systemImage: "xmark.circle") }
                            .font(.nx(.caption)).accessibilityIdentifier("tokens.area.clear")
                    }
                    let rows = (o.views[view] ?? []).filter { view != "jobs" || area == nil || $0.area == area }
                    let top = max(rows.map(\.usd).max() ?? 0, 0.0001)
                    if rows.isEmpty { Text("Nothing here in the last 30 days.").foregroundStyle(.secondary) }
                    ForEach(rows) { r in
                        if view == "jobs" {
                            NavigationLink { TokenJobView(key: r.key, months: r.months) } label: { row(r, top) }
                                .accessibilityIdentifier("tokens.row")
                        } else if view == "areas" {
                            Button { area = r.key; view = "jobs" } label: { row(r, top) }
                                .buttonStyle(.plain).accessibilityIdentifier("tokens.row")
                        } else {
                            row(r, top)
                        }
                    }
                } header: {
                    if Device.isPhone { SectionTitle(title: "Last 30 days") } else { Text("Last 30 days") }
                }
                Section {
                    if folds.shows("sources", size) { ForEach(o.sources) { s in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(s.label).font(.nx(.callout))
                                Spacer()
                                Text(s.counted ? (s.tokens > 0 ? TokenUse.tokens(s.tokens) : "Counted") : s.can)
                                    .font(.nx(.caption, .semibold)).foregroundStyle(s.counted ? Theme.accent : .secondary)
                            }
                            Text(s.how).font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("tokens.source")
                    } }
                } header: {
                    if Device.isPhone { FoldTitle("Where it comes from", held: folds("sources")) } else { Text("Where it comes from") }
                }
                if let audit, !audit.findings.isEmpty {
                    Section {
                        if folds.shows("audit", size) { ForEach(audit.findings) { f in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(f.title).font(.nx(.callout, .semibold))
                                    Spacer()
                                    if f.saving > 0 { Text("save ~\(TokenUse.usd(f.saving))").font(.nx(.caption)).foregroundStyle(Theme.accent) }
                                }
                                Text(f.why).font(.nx(.caption)).foregroundStyle(.secondary)
                                if !f.suggestion.isEmpty { Text(f.suggestion).font(.nx(.caption)) }
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("tokens.finding")
                        } }
                    } header: {
                        let name: String = "Audit" + (audit.at.isEmpty ? "" : ", \(audit.at)")
                        if Device.isPhone { FoldTitle(name, held: folds("audit")) } else { Text(name) }
                    } footer: {
                        Text("Weekly by itself on the G14, or ask Claude for one any time.")
                    }
                }
            } else if read {
                Section {
                    Text("Nothing counted yet. The G14 adds up every computer's Claude use about once an hour and it shows here after the next sync.")
                        .foregroundStyle(.secondary).accessibilityIdentifier("tokens.none")
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Your claude.ai chats, other projects and the Claude apps share the plan but show only its %: they can't be counted one by one.")
            }
        }
        .navigationTitle("Token use")
        .phoneName("Token use", taken: 60)
        .contentMargins(.bottom, Device.isPhone ? PhonePlus.room : 0, for: .scrollContent)
        .task { load() }
        .refreshable { load() }
        // the live view keeps itself current: read live.json again each minute while this is open
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if Task.isCancelled { break }
                live = (try? FolderAccess.read(store.folder.appendingPathComponent(TokenUse.dir).appendingPathComponent("live.json"))).flatMap(TokenUse.live)
            }
        }
    }

    /// "Thu 4:10 PM" in local time
    private static func when(_ d: Date?) -> String { d.map { $0.formatted(.dateTime.weekday(.abbreviated).hour().minute()) } ?? "" }

    /// Live (Dec 21 2026): the plan's week as it moves, written by the G14 every 5 minutes (nexus tokenlive.js), no Claude used to keep it
    @ViewBuilder private func liveSection(_ l: TokenUse.Live) -> some View {
        Section {
            if let pct = l.pct {
                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.18))
                            Capsule().fill(pct >= 80 || (l.ahead ?? 0) > 10 ? Theme.soon : Theme.accent).frame(width: g.size.width * min(1, pct / 100))
                            if let e = l.even { Rectangle().fill(Color.primary.opacity(0.55)).frame(width: 2, height: 16).offset(x: g.size.width * min(1, e / 100) - 1) }
                        }
                    }
                    .frame(height: 10)
                    .accessibilityIdentifier("tokens.live.meter")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                        figure("Plan this week", String(format: "%.1f%%", pct), l.ahead.map { $0 > 0 ? String(format: "%.1f%% ahead of even pace", $0) : String(format: "%.1f%% under even pace", -$0) } ?? "")
                            .accessibilityIdentifier("tokens.live.pct")
                        figure("Burning now", TokenUse.rate(l.lastHour), "6 h \(TokenUse.rate(l.last6h)) · 24 h \(TokenUse.rate(l.last24h))")
                            .accessibilityIdentifier("tokens.live.burn")
                        figure("Runs out", l.runOut.map { Self.when($0) } ?? "Lasts the week", l.runOut == nil ? "week's average \(TokenUse.rate(l.weekPace))" : "at the last 6 h pace")
                            .accessibilityIdentifier("tokens.live.runout")
                        if let t = l.countedToday { figure("Counted today", TokenUse.usd(t.usd), "\(TokenUse.tokens(t.tokens)) tokens; cloud threads add theirs daily") }
                    }
                    let top = max(l.hours.max() ?? 0, 0.2)
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(0..<l.hours.count, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 1.5).fill(l.hours[i] > 0 ? Theme.accent.opacity(0.7) : Color.secondary.opacity(0.15))
                                .frame(height: max(2, 30 * l.hours[i] / top))
                        }
                    }
                    .frame(height: 32, alignment: .bottom)
                    .accessibilityIdentifier("tokens.live.hours")
                    let extra = ([l.fiveHour.map { "5-hour limit \(Int($0.rounded()))%" }].compactMap { $0 } + l.models + (l.whereWent.isEmpty ? [] : ["this week: " + l.whereWent])).joined(separator: " · ")
                    if !extra.isEmpty { Text(extra).font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("tokens.live.more") }
                }
                .padding(.vertical, 4)
            }
            if let p = l.problem { Text(p).font(.nx(.caption)).foregroundStyle(Theme.soon).accessibilityIdentifier("tokens.live.problem") }
        } header: {
            Text("Live")
        } footer: {
            Text((l.readAt.map { "Meter read \($0.formatted(.relative(presentation: .named)))" + (l.from.isEmpty ? "" : " by the \(l.from)") + ". " } ?? "")
                 + "Updates itself every 5 minutes, no Claude used. Plan week \(Self.when(l.weekStart)) to \(Self.when(l.resets)); the bars are the last 24 hours.")
                .accessibilityIdentifier("tokens.live.read")
        }
    }

    private func figure(_ label: String, _ big: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.nx(.caption)).foregroundStyle(.secondary)
            Text(big).font(.nx(.title3, .semibold)).monospacedDigit()
            Text(sub).font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func strip(_ days: [(day: String, usd: Double)]) -> some View {
        let top = max(days.map { $0.usd }.max() ?? 0, 0.0001)
        return HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<days.count, id: \.self) { i in
                let d = days[i]
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(d.usd > 0 ? Theme.accent : Color.secondary.opacity(0.2))
                    .frame(height: max(2, 36 * d.usd / top))
                    .accessibilityLabel("\(d.day): \(TokenUse.usd(d.usd))")
            }
        }
        .frame(height: 38, alignment: .bottom)
    }

    private func row(_ r: TokenUse.Row, _ top: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.label).font(.nx(.callout)).lineLimit(2)
                    if view == "jobs" { Text(r.area + (r.ask.isEmpty || r.ask == r.label ? "" : " · Ask: \(r.ask)")).font(.nx(.caption)).foregroundStyle(.secondary) }
                }
                Spacer()
                Text("\(TokenUse.tokens(r.tokens)) · \(TokenUse.usd(r.usd))").font(.nx(.caption)).monospacedDigit().foregroundStyle(.secondary)
            }
            ProgressView(value: min(1, r.usd / top)).tint(Theme.accent)
        }
        .contentShape(Rectangle())
    }

    private func load() {
        let dir = store.folder.appendingPathComponent(TokenUse.dir)
        if IdeasModel.testSeed { Self.seed(dir) }
        overview = (try? FolderAccess.read(dir.appendingPathComponent("index.json"))).flatMap(TokenUse.overview)
        live = (try? FolderAccess.read(dir.appendingPathComponent("live.json"))).flatMap(TokenUse.live)
        audit = (try? FolderAccess.read(dir.appendingPathComponent("audit.json"))).flatMap(TokenUse.audit)
        read = true
    }

    /// The UI check's token use (-NexusTestIdeas): the layers the G14 writes, made by the laptop's own rollup (TokenUseSeed).
    static func seed(_ dir: URL) {
        guard !FileManager.default.fileExists(atPath: dir.appendingPathComponent("index.json").path) else { return }
        for (name, text) in TokenUseSeed.files { try? FolderAccess.write(dir.appendingPathComponent(name), text) }
    }
}

/// One job: its Roadmap asks, branches, kinds of work and runs (jobs-<YYYY-MM>.json).
struct TokenJobView: View {
    @Environment(NexusStore.self) private var store
    let key: String
    let months: [String]
    @State private var job: TokenUse.Job?
    @State private var read = false

    var body: some View {
        List {
            if let j = job {
                Section {
                    LabeledContent("Area", value: j.area)
                    LabeledContent("Spent", value: "\(TokenUse.tokens(j.tokens)) tokens · \(TokenUse.usd(j.usd))")
                    ForEach(j.asks, id: \.self) { a in LabeledContent("Ask", value: a) }
                    ForEach(j.branches, id: \.self) { b in LabeledContent("Branch", value: b).font(.nx(.caption)) }
                }
                if !j.kinds.isEmpty {
                    Section("Kinds of work") {
                        let top = max(j.kinds.map(\.tokens).max() ?? 0, 1)
                        ForEach(j.kinds) { k in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack { Text(k.label).font(.nx(.callout)); Spacer(); Text(TokenUse.tokens(k.tokens)).font(.nx(.caption)).monospacedDigit().foregroundStyle(.secondary) }
                                ProgressView(value: k.tokens / top).tint(Theme.accent)
                            }
                        }
                    }
                }
                Section("Runs") {
                    ForEach(j.runs) { r in
                        NavigationLink { TokenRunView(file: r.file, id: r.id) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.nx(.callout)).lineLimit(2)
                                Text("\(TokenUse.deviceName(r.device)) · \(r.day)\(r.turns > 0 ? " · \(r.turns) turns" : "") · \(TokenUse.tokens(r.tokens)) · \(TokenUse.usd(r.usd))")
                                    .font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .accessibilityIdentifier("tokens.job.run")
                    }
                }
            } else if read {
                Text("This job isn't in its month's file yet.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(job?.job ?? "Job")
        .task {
            let dir = store.folder.appendingPathComponent(TokenUse.dir)
            for m in (months.isEmpty ? [ClaudeSpend.monthKey(Date())] : months) {
                if let t = try? FolderAccess.read(dir.appendingPathComponent("jobs-\(m).json")), let j = TokenUse.job(t, key: key) { job = j; break }
            }
            read = true
        }
    }
}

/// One run: its models (tokens by kind and what they cost), kinds of work, tools and where it ran (runs/<file>).
struct TokenRunView: View {
    @Environment(NexusStore.self) private var store
    let file: String
    let id: String
    @State private var run: TokenUse.Run?
    @State private var read = false

    var body: some View {
        List {
            if let r = run {
                Section {
                    LabeledContent("Where", value: TokenUse.deviceName(r.device))
                    LabeledContent("Day", value: r.day)
                    if r.turns > 0 { LabeledContent("Turns", value: "\(r.turns)") }
                    LabeledContent("Spent", value: "\(TokenUse.tokens(r.tokens)) tokens · \(TokenUse.usd(r.usd))")
                    if !r.where_.isEmpty { Text(r.where_).font(.nx(.caption)).foregroundStyle(.secondary).textSelection(.enabled).accessibilityIdentifier("tokens.run.where") }
                }
                Section("Models") {
                    ForEach(r.models) { m in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(m.model.replacingOccurrences(of: "claude-", with: "")).font(.nx(.callout)); Spacer(); Text(TokenUse.usd(m.usd)).font(.nx(.callout)).monospacedDigit() }
                            Text("in \(TokenUse.tokens(m.input)) · out \(TokenUse.tokens(m.output)) · cache write \(TokenUse.tokens(m.cacheWrite)) · cache read \(TokenUse.tokens(m.cacheRead))")
                                .font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                if !r.kinds.isEmpty {
                    Section("Kinds of work") {
                        ForEach(r.kinds) { k in LabeledContent(k.label, value: TokenUse.tokens(k.tokens)) }
                    }
                }
                if !r.tools.isEmpty {
                    Section("Tools") {
                        Text(r.tools.prefix(12).map { "\($0.name) ×\($0.count)" }.joined(separator: "  ·  ")).font(.nx(.caption))
                    }
                }
            } else if read {
                Text("That run is not in its file yet.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(run?.title ?? "Run")
        .task {
            let url = store.folder.appendingPathComponent(TokenUse.dir).appendingPathComponent("runs").appendingPathComponent(file)
            run = (try? FolderAccess.read(url)).flatMap { TokenUse.run($0, id: id) }
            read = true
        }
    }
}
