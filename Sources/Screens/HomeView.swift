import SwiftUI
import NexusCore

/// Home, the laptop's first screen (its `Home.tsx`), in its order: the day as a sky (HomeSky.swift: the greeting, where the day stands,
/// what is on it, Any time today), the class now or next, the morning plan, the day brief in words, Needs you with What changed at its
/// top (WhatChanged.swift), the homework radar, Needs reply (mail and WhatsApp), the projects' questions, the Inbox while it has
/// something in it (tick, add, open it), the key dates, then the evening shutdown and the finals.
struct HomeView: View {
    @Environment(NexusStore.self) private var store
    var go: (Screen) -> Void = { _ in }
    @State private var adding = ""
    @State private var showAll = false
    @FocusState private var addFocused: Bool

    var body: some View {
        let p = store.planning
        GeometryReader { geo in
            let wide = geo.size.width > 760
            ScrollView {
                VStack(alignment: .leading, spacing: wide ? 22 : 16) {
                    HomeSkyView(width: min(geo.size.width, 1100) - (wide ? 56 : 32), go: go)
                    // what Plan with Claude did, with its Undo
                    if PlanWithClaude.shared.run != nil { PlanWithClaudeButton(buttonShown: false) }
                    // this install stops in 2 days or less: reinstall it from the G14 (Sources/Common/ThisInstall.swift)
                    InstallExpiryCard()
                    today
                    DayBriefCard(plain: true, openClaude: { go(.claude) })
                    waiting(p, wide: wide)
                    if !DayLibrary.shared.keyDates(p).isEmpty { keyStrip(p) }
                    // your day (Sources/Screens/YourDay.swift): the evening shutdown, and the finals' countdown on any other day
                    ShutdownStrip()
                    if !paperToday { FinalsStrip(go: go) }
                }
                .padding(wide ? 28 : 16)
                .padding(.bottom, 90) // clear of the iPhone's floating +
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .refreshable { store.reload() }
            .task { await MailService.shared.lookNeedsReply() }
            .task(id: store.today) { await DayLibrary.shared.load(store) }
            // the class card's minute (ClassCard.swift): Next class turns into In class now by itself
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    await DayLibrary.shared.refreshSchool(store)
                }
            }
            .task(id: store.snapshot.loadedAt) { await ProjectQuestionsModel.shared.load(store) }
            // what came in, what Claude changed and what is new since he last looked (WhatChanged.swift)
            .task(id: store.snapshot.loadedAt) { await WhatChangedModel.shared.load(store) }
            // the homework radar's To confirm (RadarCard.swift)
            .task(id: store.snapshot.loadedAt) { await RadarModel.shared.load(store) }
        }
        .background(Kit.page)
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: under the sky

    /// A paper is today: the finals lead, in the class card's place.
    private var paperToday: Bool { DayLibrary.shared.finals.contains { $0["days"]?.int == 0 } }

    /// The class now, next or just ended (ClassCard.swift), or the paper's day, then the morning plan.
    @ViewBuilder
    private var today: some View {
        if paperToday { FinalsStrip(go: go) } else { ClassCard(whereShown: "home") }
        MorningPlanCard()
    }

    @ViewBuilder
    private func waiting(_ p: Planning, wide: Bool) -> some View {
        NeedsYouCard(go: go)
        RadarCard()
        // mail Claude Duet flagged and WhatsApp chats waiting (Sources/Mail/MailClaude.swift; hidden without Mail)
        if !MailService.shared.needsReply.isEmpty { MailNeedsReplyCard(go: go) }
        ProjectQuestionsCard()
        if !inbox(p).isEmpty { inboxCard(p) } else if wide { quietInbox }
    }

    static func kicker(_ iso: String) -> String {
        guard let d = Days.date(iso) else { return iso }
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: d)
    }

    static func hours(_ h: Double) -> String {
        let m = Int((h * 60).rounded())
        return m < 60 ? "\(m)m" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }

    // MARK: key dates

    /// The key dates under their name, as the laptop's Home has them (Dec 4 2026 review: an unnamed row of cards read as stray tasks).
    private func keyStrip(_ p: Planning) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Key dates").font(.nx(.headline))
                Text("starred, soonest first").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            keyCards(p)
        }
    }

    private func keyCards(_ p: Planning) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(DayLibrary.shared.keyDates(p).prefix(6)) { t in
                    let n = Days.between(store.today, t.due!)
                    Button { store.open(t) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(n < 0 ? "\(-n)d late" : n == 0 ? "Today" : n == 1 ? "Tomorrow" : "in \(n) days")
                                .font(.nx(.caption, .semibold))
                                .foregroundStyle(n < 0 ? Theme.late : n <= 2 ? Theme.soon : .secondary)
                            Text("★ " + t.text).font(.nx(.subheadline, .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                            Text(store.workstreamName(t)).font(.nx(.caption)).foregroundStyle(store.color(t))
                        }
                        .frame(width: 180, alignment: .leading)
                        .padding(12)
                        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .topTrailing) { TickRing(task: t, size: 18).padding(10) }
                }
            }
        }
    }

    // MARK: the Inbox

    private func inbox(_ p: Planning) -> [NexusTask] { p.top(of: nil).filter { !$0.done && !$0.someday } }

    private func inboxCard(_ p: Planning) -> some View {
        let rows = inbox(p)
        let shown = showAll ? rows : Array(rows.prefix(7))
        return Card(title: "Inbox", count: rows.count, icon: "tray") {
            ForEach(shown) { t in
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 6) {
                        TaskRow(task: t, showWorkstream: false)
                        InboxFileControls(task: t, compact: true).padding(.top, 2)
                    }
                    Divider().padding(.leading, 32)
                }
            }
            if rows.count > 7 {
                Button(showAll ? "Show fewer" : "Show \(rows.count - shown.count) more") { withAnimation(.snappy) { showAll.toggle() } }
                    .font(.nx(.callout))
            }
            addField
            HStack {
                Button("Open Inbox") { go(.inbox) }.font(.nx(.callout, .medium))
                Spacer()
                FileInboxButton().font(.nx(.callout, .medium)).buttonStyle(.borderless)
            }
            .padding(.top, 4)
        }
    }

    /// The Inbox empty on the iPad: one quiet line where the card would be (the laptop hides it; a wide screen keeps its shape).
    private var quietInbox: some View {
        Card(title: "Inbox", icon: "tray") {
            Text("Nothing to file.").font(.nx(.callout)).foregroundStyle(.secondary)
            addField
        }
    }

    /// "Add a task": read as the add sheet reads it (a #workstream sends it there), landed straight away.
    private var addField: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus").foregroundStyle(Theme.accent).frame(width: 22)
            TextField("Add a task", text: $adding)
                .focused($addFocused)
                .submitLabel(.done)
                .onSubmit(add)
                .accessibilityIdentifier("home-add")
        }
        .padding(.vertical, 8)
        .disabled(store.snapshot.readOnlyReason != nil)
    }

    private func add() {
        let line = adding.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return }
        // the add's own toast says where it went, with Undo
        if QuickAdd.add(line, store: store) != nil {
            adding = ""
            addFocused = true // ready for the next one
        }
    }
}
