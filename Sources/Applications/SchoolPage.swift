import SwiftUI
import NexusCore

/// A school's page (Dec 23 2026, the laptop's AppsSchool.tsx): one page that changes with where the school stands (NexusCore
/// `SchoolStretch.phase`). Over it the school's own stretch of the season (SchoolHero). Then what matters now: before sending, what is
/// left to write, do and tick off; once sent, the portal and the day of the answer; with an answer, the offer and the next steps. What
/// he sent folds under one line then. What Claude can do is one menu; the less used actions are in ⋯ (a result can always be recorded
/// there). The rounds, facts, notes and sources stand beside it with room, under it on the iPhone.
struct SchoolPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    /// pushed on a stack (from Applications), not the screen's first page (the sidebar, a task's From): SwiftUI's own flag, so
    /// App.swift stays as it is (a change there makes the UI check run every test)
    @Environment(\.isPresented) private var pushed
    let id: String
    var go: (Screen) -> Void

    /// what its boxes and sheets hold, and what this device can record (SchoolDesk.swift)
    @State private var desk = SchoolDesk()
    /// bumped to bring Since you applied into view (a letter step's The facts, or the task panel's Since you applied)
    @State private var jumpSince = 0
    /// the page's width: two columns with room for them (the iPad, but not with Claude beside it in a narrow window)
    @State private var width: CGFloat = 0
    /// Draft it's Claude beside this page (iPad)
    @State private var drafting = false

    var body: some View {
        let data = AppsData.shared
        let m = data.model(store)
        Group {
            if let s = m.school(id) {
                content(s, m)
            } else {
                EmptyNote(title: "This school is not in the folder", detail: "It may have been renamed or removed on the laptop.", icon: "questionmark.folder")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Kit.page)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") {
            data.loadDB()
            if let s = m.school(id) { desk.notes = DataFolder.text(store.folder, s.folder + "/notes.md") }
        }
        .task(id: id) {
            await desk.look(store.folder)
        }
    }

    /// Before the first measure the device's usual shape, so the page doesn't change its columns as it opens.
    private var wide: Bool { width == 0 ? !Device.isPhone : width >= 780 }
    private var roomy: Bool { width == 0 ? !Device.isPhone : width >= 600 }
    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    private func row(_ m: AppsModel, _ s: School) -> UniRow? { m.rows(AppsData.shared.db).first { $0.s?.id == s.id || $0.dropped?.id == s.id } }

    private func content(_ s: School, _ m: AppsModel) -> some View {
        let r = row(m, s)
        // the title and the menu outside Draft it's column: inside it, as the screen's first page, they never reached the
        // navigation bar (train 4 run 9: a task's From opened the page with no menu, while the app's ✦, hung outside, showed)
        return besideClaude(page(s, m, r).schoolSheets(desk, s, m, r))
            .navigationTitle(s.short)
            .toolbar { ToolbarItem(placement: .primaryAction) { SchoolMoreMenu(s: s, m: m, r: r, desk: desk, go: go) } }
    }

    /// Draft it's Claude on the iPad, in this page's own column when the page is pushed: the app's column (ClaudeBeside, on the detail
    /// stack) doesn't show over a pushed page (train 4 run 8: Draft it opened nothing; Learn hangs its own the same way, ci-lessons
    /// Dec 7). As the screen's first page it keeps the app's column: an inspector there took the page's title and menu away (run 9).
    private var ownColumn: Bool { pushed && !Device.isPhone }

    @ViewBuilder
    private func besideClaude(_ v: some View) -> some View {
        if ownColumn {
            v.inspector(isPresented: $drafting) {
                ClaudeChatView(conversation: "main", onClose: { drafting = false }, inColumn: true)
                    .inspectorColumnWidth(min: 320, ideal: 400, max: 520)
            }
        } else {
            v
        }
    }

    private func page(_ s: School, _ m: AppsModel, _ r: UniRow?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(s, m, r)
                    SchoolHero(school: s, mark: m.mark(of: s.id), hours: m.items.filter { $0.school == s.id }.reduce(0) { $0 + $1.hours })
                    if wide {
                        HStack(alignment: .top, spacing: 16) {
                            VStack(alignment: .leading, spacing: 16) { main(s, m) }.frame(maxWidth: .infinity, alignment: .top)
                            VStack(alignment: .leading, spacing: 16) { side(s, r) }.frame(width: 340, alignment: .top)
                        }
                    } else {
                        main(s, m)
                        side(s, r)
                    }
                }
                .padding(roomy ? 20 : 14)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onChange(of: jumpSince) { _, _ in
                withAnimation(Kit.spring) { proxy.scrollTo("school-since", anchor: .top) }
            }
            .task(id: "\(s.id)|since") {
                // opened from a letter step's Since you applied: its facts come a moment after the page, so wait for them once
                guard AppsData.shared.sinceFor == s.id else { return }
                AppsData.shared.sinceFor = nil
                try? await Task.sleep(for: .milliseconds(700))
                jumpSince += 1
            }
        }
        .refreshable { store.reload() }
    }

    // MARK: the head: its name, what Claude can do, the next step

    private func header(_ s: School, _ m: AppsModel, _ r: UniRow?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if roomy {
                HStack(alignment: .top, spacing: 12) {
                    names(s, r)
                    Spacer(minLength: 12)
                    actions(s, m)
                }
            } else {
                names(s, r)
                actions(s, m)
            }
            if !s.dropped && !s.applying && m.cap.n + 1 > Apps.maxApplying {
                Text("Applying here would be over the cap of \(Apps.maxApplying).").font(.nx(.caption)).foregroundStyle(Theme.soon)
            }
        }
    }

    private func names(_ s: School, _ r: UniRow?) -> some View {
        let place = [r?.u?.city, r?.u?.st].compactMap { $0 }.joined(separator: ", ")
        let under = [s.name == s.short ? "" : s.name, place].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 10) {
                Text(s.short).font(.nx(.title, .bold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                if let r { TierChip(row: r) }
            }
            if !under.isEmpty { Text(under).font(.nx(.subheadline)).foregroundStyle(.secondary) }
        }
    }

    /// Claude's menu and the one next step. Large text puts them one under the other.
    private func actions(_ s: School, _ m: AppsModel) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { SchoolClaudeMenu(s: s, m: m, desk: desk); SchoolNextStep(s: s, m: m, desk: desk) }
            VStack(alignment: .leading, spacing: 10) { SchoolNextStep(s: s, m: m, desk: desk); SchoolClaudeMenu(s: s, m: m, desk: desk) }
        }
    }

    // MARK: what matters now, by where the school stands

    @ViewBuilder
    private func main(_ s: School, _ m: AppsModel) -> some View {
        switch SchoolStretch.phase(s) {
        case .considering:
            AboutCard(school: s)
            left(s, m, title: "What it asks for", note: "essays join your board when you start applying")
            outcome(s)
            mail(s)
        case .before:
            left(s, m, title: "What is left", note: "in the order to do it")
            outcome(s)
            mail(s)
            about(s)
        case .sent:
            outcome(s)
            mail(s)
            steps(s, title: "Still to do")
            sent(s, m)
            about(s)
        case .answered:
            outcome(s)
            steps(s, title: "Next steps")
            mail(s)
            sent(s, m)
            about(s)
        }
        counsellor(s)
    }

    /// Every email the school sent, as dated cards (AdmissionsMail.swift). It asks for the day of the decision only where Results come
    /// out can't be set.
    @ViewBuilder
    private func mail(_ s: School) -> some View {
        if !s.dropped {
            AdmissionsMailCard(school: s.id, canSet: s.applying && AppsResults.decision(s.raw) == nil && !desk.canResultsDay && AppsResults.resultsDay(s.raw) == nil)
        }
    }

    /// Nothing researched takes no room once he applies: Ask Claude has it.
    @ViewBuilder
    private func about(_ s: School) -> some View {
        if s.rawResearch["profile"] != nil || AppsData.shared.researching[s.id] != nil || AppsData.shared.researchNote[s.id] != nil { AboutCard(school: s) }
    }

    // MARK: the result, the portal and the offer (the laptop's results to move-in, written through its backend)

    @ViewBuilder
    private func outcome(_ s: School) -> some View {
        let d = AppsResults.decision(s.raw)
        let portal = AppsResults.portal(s.raw)
        let offer = AppsResults.offer(s.raw)
        let admitted = d?.result == "admitted"
        let rday = AppsResults.resultsDay(s.raw)
        if !s.dropped && (s.applying || d != nil || portal != nil || offer != nil || rday != nil) {
            AppsCard(title: outcomeTitle(s, d), count: nil) {
                if let d {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(AppsResults.label(d.result)).font(.nx(.headline)).foregroundStyle(AppsOutcome.color(d.result))
                        Text(resultLine(d)).font(.nx(.caption)).foregroundStyle(.secondary)
                        Spacer()
                        if desk.canDecide && writable { SchoolResultMenu(s: s) }
                    }
                }
                if !desk.canDecide && d == nil && s.applied != nil {
                    Text("Record the result on the laptop: this \(Device.name)'s Nexus is older.").font(.nx(.caption)).foregroundStyle(.secondary)
                }
                if AppsResults.waitsForResult(d) && (rday != nil || (desk.canResultsDay && writable)) {
                    SchoolResultsDay(s: s, desk: desk)
                }
                // deferred or waitlisted: what's new since applying, for his letter (shown once this core has appsSince)
                if AppsSince.shows(result: d?.result) {
                    SinceAppliedPart(school: s)
                        .id("school-since")
                }
                if admitted || offer != nil { SchoolOffer(s: s, desk: desk) }
                if d != nil || rday != nil || desk.canResultsDay { Divider() }
                HStack(spacing: 10) {
                    Text("Portal").font(.nx(.subheadline))
                    Spacer()
                    if let p = portal, let u = URL(string: p) {
                        let host = SiteFacts.hostOf(p)
                        Button(host.isEmpty ? p : host) { openURL(u) }
                            .font(.nx(.subheadline)).lineLimit(1)
                            .accessibilityIdentifier("school-portal-open")
                    }
                    Button(portal == nil ? "Add" : "Change") { desk.portalText = portal ?? ""; desk.editingPortal = true }
                        .font(.nx(.subheadline))
                        .disabled(!writable)
                        .accessibilityIdentifier("school-portal")
                }
                .frame(minHeight: 32)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("school-outcome")
        }
    }

    private func outcomeTitle(_ s: School, _ d: AppsResults.Decision?) -> String {
        if let d { return d.result == "admitted" ? "Your offer" : "The answer" }
        return s.applied == nil ? "Once it is sent" : "While you wait"
    }

    private func resultLine(_ d: AppsResults.Decision) -> String {
        var bits: [String] = []
        if let r = d.round { bits.append(Apps.roundNames[r] ?? r.uppercased()) }
        if let a = d.at { bits.append(SiteFacts.fmtDate(a)) }
        return bits.joined(separator: " · ")
    }

    // MARK: the work: tasks, checklist, essays

    private func addTask(_ s: School) { store.capture = .init(workstream: s.id, parent: nil, plan: nil) }

    /// Its tasks as their own card: once it is sent they are all that is left to do.
    private func steps(_ s: School, title: String) -> some View {
        let tasks = SchoolTasks.open(s, store)
        return AppsCard(title: title, count: tasks.count, action: ("Add", { addTask(s) })) {
            if tasks.isEmpty { Text("Nothing open.").font(.nx(.subheadline)).foregroundStyle(.secondary) }
            SchoolTasks(s: s, tasks: tasks, go: go, draft: draft) { jumpSince += 1 }
        }
    }

    /// What is left, in the order to do it: write, do, tick off.
    private func left(_ s: School, _ m: AppsModel, title: String, note: String) -> some View {
        let tasks = SchoolTasks.open(s, store)
        return AppsCard {
            VStack(alignment: .leading, spacing: 2) {
                SectionTitle(title: title, count: nil)
                Text(note).font(.nx(.caption)).foregroundStyle(.secondary)
            }
            write(s, m)
            SchoolGroup(label: "Do", note: tasks.isEmpty ? "nothing open" : "\(tasks.count) open", beside: roomy, add: ("Add a task", { addTask(s) })) {
                SchoolTasks(s: s, tasks: tasks, go: go, draft: draft) { jumpSince += 1 }
            }
            tick(s)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("school-left")
    }

    /// What he sent, folded: the prompts and the checklist stay to read and change.
    private func sent(_ s: School, _ m: AppsModel) -> some View {
        SchoolSent(said: [writtenWords(s), tickedWords(s)].filter { !$0.isEmpty }.joined(separator: " · ")) {
            write(s, m)
            tick(s)
        }
    }

    private func essays(_ s: School) -> [Essay] {
        let unpicked = Apps.unpickedIds(s)
        return s.essays.filter { !unpicked.contains($0.id) }
    }
    private func writtenWords(_ s: School) -> String {
        let all = essays(s)
        return all.isEmpty ? "" : "\(all.filter(\.done).count) of \(all.count) written"
    }
    private func tickedWords(_ s: School) -> String {
        let all = s.requirements.filter { !$0.na }
        return all.isEmpty ? "" : "\(all.filter(\.done).count) of \(all.count) ticked"
    }

    @ViewBuilder
    private func tick(_ s: School) -> some View {
        if s.applying || !s.requirements.isEmpty {
            SchoolGroup(label: "Tick off", note: tickedWords(s), beside: roomy, add: ("Add a requirement", { desk.addingReq = true })) {
                ForEach(Array(s.requirements.enumerated()), id: \.offset) { i, q in
                    SchoolRequirementRow(school: s, at: i, q: q)
                }
            }
        }

    }

    private func write(_ s: School, _ m: AppsModel) -> some View {
        let mine = essays(s)
        let waiting = s.research.prompts.filter { $0.na == nil }.count
        return SchoolGroup(label: "Write", note: writtenWords(s), beside: roomy, add: ("Add a prompt", { desk.addingEssay = true })) {
            if s.applying {
                YourPicks(model: m, sets: s.system.map { sys in m.picks.filter { $0.sys == sys } } ?? m.picks.filter { $0.sys == nil && $0.school.id == s.id }, one: true)
            }
            if s.essays.isEmpty {
                Text(waiting == 0 ? "No prompts yet. Add the ones the school asks." : "\(waiting) prompt\(waiting == 1 ? "" : "s") in the research; they become essays when you start applying.")
                    .font(.nx(.subheadline)).foregroundStyle(.secondary)
            }
            ForEach(mine) { e in
                EssayLine(essay: { var x = e; x.path = s.path; return x }(), model: m, master: false, cut: "", go: go)
                    .contextMenu {
                        Button(role: .destructive) { AppsData.shared.edit(store) { ed, _ in try ed.removeEssay(e, of: s) } } label: { Label("Remove this prompt", systemImage: "trash") }
                    }
            }
            if !s.essays.isEmpty && !s.applying { Text("Essays show on the board once you apply.").font(.nx(.caption)).foregroundStyle(.secondary) }
            if s.applying { OffBoardPrompts(school: s) }
        }

    }

    @ViewBuilder
    private func counsellor(_ s: School) -> some View {
        let advice = CounsellorAdvice.about(s, store: store)
        if !advice.isEmpty {
            AppsCard(title: "Counsellor", count: nil) {
                ForEach(advice, id: \.line) { a in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.line).font(.nx(.subheadline))
                        Text("\(a.who) · \(SiteFacts.fmtDate(a.date))").font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// Draft it: Claude in this page's own column where it has one
    private func draft(_ t: NexusTask) {
        if !ownColumn {
            CounsellorDraft.open(t, store: store)
        } else if let words = CounsellorDraft.ask(t, store: store) {
            let c = ClaudeChatSession.shared.conversation("main")
            c.looking = "Applications"
            c.draft = words
            drafting = true
        }
    }

    // MARK: beside it: rounds, facts, notes, sources

    @ViewBuilder
    private func side(_ s: School, _ r: UniRow?) -> some View {
        SchoolRounds(school: s, uni: r?.u) { desk.editingRound = $0 }

        AppsCard(title: "Facts", count: nil) {
            ForEach([("acc", "Admit rate"), ("usn", "US News"), ("usne", "US News Engineering"), ("qs", "QS World")], id: \.0) { f in
                Button { desk.editingOwn = f.0; desk.ownText = own(s, f.0).map { JSONValue.format($0) } ?? "" } label: {
                    HStack {
                        Text(f.1).font(.nx(.subheadline))
                        Spacer()
                        Text(figure(s, r, f.0)).font(.nx(.subheadline).monospacedDigit()).foregroundStyle(own(s, f.0) != nil ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let c = s.research.checked { Text("Site checked \(SiteFacts.fmtDate(c))\(s.research.checkedLegacy ? " (old file)" : "")").font(.nx(.caption)).foregroundStyle(.secondary) }
        }

        AppsCard(title: "Notes", count: nil, action: (desk.notes == nil ? "Add" : "Edit", { desk.editingNotes = desk.notes ?? "" })) {
            if let n = desk.notes, !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { NoteText(text: n) }
            else { Text("Nothing yet: notes.md in \(s.folder).").font(.nx(.subheadline)).foregroundStyle(.secondary) }
        }

        AppsCard(title: "Sources", count: s.research.sources.count, action: ("Add", { desk.addingSource = true })) {
            if s.research.sources.isEmpty { Text("No links yet.").font(.nx(.subheadline)).foregroundStyle(.secondary) }
            ForEach(s.research.sources, id: \.0) { k, v in
                HStack {
                    Text(k).font(.nx(.subheadline))
                    Spacer()
                    if let u = URL(string: v) { Button(SiteFacts.hostOf(v).isEmpty ? v : SiteFacts.hostOf(v)) { openURL(u) }.font(.nx(.caption)).lineLimit(1) }
                }
                .contextMenu { Button(role: .destructive) { AppsData.shared.edit(store) { e, _ in try e.removeSource(s, key: k) } } label: { Label("Remove", systemImage: "trash") } }
            }
        }
    }

    private func own(_ s: School, _ f: String) -> Double? {
        switch f { case "acc": return s.research.acc; case "usn": return s.research.usn; case "usne": return s.research.usne; default: return s.research.qs }
    }
    private func figure(_ s: School, _ r: UniRow?, _ f: String) -> String {
        if let v = own(s, f) { return f == "acc" ? pct(v) : "#" + JSONValue.format(v) }
        guard let r else { return "–" }
        switch f {
        case "acc": return Unis.accOf(r).map(pct) ?? "–"
        case "usn": return Unis.rankText(r, "usnNational") ?? "–"
        case "usne": return Unis.rankText(r, Unis.anyEng) ?? "–"
        default: return Unis.rankText(r, "qs") ?? "–"
        }
    }
}

struct RoundKey: Identifiable { let k: String; var id: String { k } }
