import SwiftUI
import NexusCore

/// A school's page (the laptop's appsschool.js): where it stands and what to do next, its open tasks, checklist and essays, Claude's research
/// (About), its numbers and deadlines, notes.md and sources. The iPad shows two columns; the iPhone one, with the less used actions in the
/// toolbar's menu.
struct SchoolPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.openURL) private var openURL
    /// pushed on a stack (from Applications), not the screen's first page (the sidebar, a task's From): SwiftUI's own flag, so
    /// App.swift stays as it is (a change there makes the UI check run every test)
    @Environment(\.isPresented) private var pushed
    let id: String
    var go: (Screen) -> Void

    @State private var notes: String?
    @State private var editingNotes: String?
    @State private var addingReq = false
    @State private var reqText = ""
    @State private var addingEssay = false
    @State private var checking = false
    @State private var editingRound: String?
    @State private var editingOwn: String?
    @State private var ownText = ""
    @State private var addingSource = false
    @State private var sourceText = ""
    @State private var confirmStart: String?
    @State private var settingDate = false
    @State private var dateText = ""
    /// what this iPad's core can record (a core older than the laptop's has no results or offers: the page shows what the file holds)
    @State private var canDecide = false
    @State private var canOffer = false
    @State private var editingPortal = false
    @State private var portalText = ""
    @State private var offering = false
    /// the results day (`results_on`, `results_at`): set through the backend when this core keeps its key date, else read-only
    @State private var canResultsDay = false
    @State private var editingResultsDay = false
    @State private var resultsDayText = ""
    @State private var resultsAtText = ""
    /// bumped to bring Since you applied into view (a letter step's The facts, or the task panel's Since you applied)
    @State private var jumpSince = 0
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
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") {
            data.loadDB()
            if let s = m.school(id) { notes = DataFolder.text(store.folder, s.folder + "/notes.md") }
        }
        .task(id: id) {
            let folder = store.folder
            let can = await Task.detached(priority: .utility) { () -> (Bool, Bool, Bool) in
                let b = SharedBackend.shared
                // appsSet with no items writes nothing; a core that keeps the results day's key date answers resultsTasks
                let probe: JSONValue? = try? b.call("appsSet", [("items", .array([]))], folder: folder)
                return (b.knows("appDecisionSet", folder: folder), b.knows("appsOffer", folder: folder), AppsResults.keepsResultsDay(probe))
            }.value
            canDecide = can.0
            canOffer = can.1
            canResultsDay = can.2
        }
    }

    private func row(_ m: AppsModel, _ s: School) -> UniRow? { m.rows(AppsData.shared.db).first { $0.s?.id == s.id || $0.dropped?.id == s.id } }

    // in three parts: one chain of all the sheets and alerts was too long for the type checker (train 4 run 3)
    private func content(_ s: School, _ m: AppsModel) -> some View {
        let r = row(m, s)
        // the title and the menu outside Draft it's column: inside it, as the screen's first page, they never reached the
        // navigation bar (train 4 run 9: a task's From opened the page with no menu, while the app's ✦, hung outside, showed)
        return besideClaude(lastModals(laterModals(page(s, m, r), s, m, r), s, m))
            .navigationTitle(s.short)
            .toolbar { ToolbarItem(placement: .primaryAction) { moreMenu(s, m, r) } }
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
                VStack(alignment: .leading, spacing: 14) {
                    header(s, m, r)
                    outcome(s)
                    // every email the school sent, as dated cards (AdmissionsMail.swift)
                    if !s.dropped { AdmissionsMailCard(school: s.id, canSet: s.applying && AppsResults.decision(s.raw) == nil) }
                    if size == .regular {
                        HStack(alignment: .top, spacing: 14) {
                            VStack(alignment: .leading, spacing: 14) { work(s, m) }.frame(maxWidth: .infinity, alignment: .top)
                            VStack(alignment: .leading, spacing: 14) { facts(s, m, r) }.frame(maxWidth: .infinity, alignment: .top)
                        }
                    } else {
                        work(s, m)
                        facts(s, m, r)
                    }
                }
                .padding(size == .regular ? 20 : 14)
            }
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
        .sheet(isPresented: Binding(get: { editingNotes != nil }, set: { if !$0 { editingNotes = nil } })) {
            let base = editingNotes ?? ""
            NotesEditor(title: "\(s.short) notes", text: base) { new in
                let note = store.writeText(s.folder + "/notes.md", new, base: base, message: "Notes saved: \(s.short)")
                notes = DataFolder.text(store.folder, s.folder + "/notes.md")
                return note
            }
        }
        .sheet(isPresented: $addingEssay) { AddEssaySheet(school: s) }
        .sheet(isPresented: $offering) { OfferSheet(school: s, save: { args in saveOffer(s, args) }) }
        .alert("\(s.short)'s applicant portal", isPresented: $editingPortal) {
            TextField("https://…", text: $portalText).keyboardType(.URL).textInputAutocapitalization(.never)
            Button("Save") { savePortal(s) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Where the school posts its decision. Empty takes it away.") }
    }

    private func laterModals(_ v: some View, _ s: School, _ m: AppsModel, _ r: UniRow?) -> some View {
        v
        .alert("When \(s.short)'s results come out", isPresented: $editingResultsDay) {
            TextField("15 Dec, or 2026-12-15 (empty: no day)", text: $resultsDayText)
            TextField("At: 19:00 or 7pm (optional)", text: $resultsAtText)
            Button("Save") { saveResultsDay(s) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The day goes on your key dates, with a reminder at the time.") }
        .sheet(isPresented: $checking) { SiteCheckSheet(school: s, start: r?.u?.admissionsUrl ?? r?.u?.url ?? "") }
        .sheet(item: Binding(get: { editingRound.map { RoundKey(k: $0) } }, set: { editingRound = $0?.k })) { k in RoundSheet(school: s, k: k.k) }
        .alert("Add to the checklist", isPresented: $addingReq) {
            TextField("Interview, portfolio…", text: $reqText)
            Button("Add") { let t = reqText; AppsData.shared.edit(store) { e, _ in try e.addRequirement(s, t) }; reqText = "" }
            Button("Cancel", role: .cancel) { reqText = "" }
        }
        .alert(ownLabel(editingOwn), isPresented: Binding(get: { editingOwn != nil }, set: { if !$0 { editingOwn = nil } })) {
            TextField("Number (empty clears it)", text: $ownText).keyboardType(.decimalPad)
            Button("Save") {
                let f = editingOwn ?? "", v = Double(ownText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: ""))
                AppsData.shared.edit(store) { e, _ in try e.setOwn(s, field: f, value: v) }
                editingOwn = nil
            }
            Button("Cancel", role: .cancel) { editingOwn = nil }
        } message: { Text("Your own figure wins over the database's.") }
    }

    private func lastModals(_ v: some View, _ s: School, _ m: AppsModel) -> some View {
        v
        .alert("Add a source", isPresented: $addingSource) {
            TextField("https://…", text: $sourceText).keyboardType(.URL).textInputAutocapitalization(.never)
            Button("Add") { let u = sourceText.trimmingCharacters(in: .whitespaces); if !u.isEmpty { AppsData.shared.edit(store) { e, _ in try e.addSource(s, url: u) } }; sourceText = "" }
            Button("Cancel", role: .cancel) { sourceText = "" }
        }
        .alert("Your own date for \(s.short)", isPresented: $settingDate) {
            TextField("1 Nov, or 2026-11-01 (empty clears it)", text: $dateText)
            Button("Save") {
                let d = dateText.trimmingCharacters(in: .whitespaces)
                let iso = d.isEmpty ? nil : Apps.parseDateInput(d, today: store.today)
                if !d.isEmpty && iso == nil { store.problem = "\"\(d)\" is not a date Nexus can read." }
                else { AppsData.shared.edit(store) { e, _ in try e.setInternal(s, iso) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The day you want it done by, before the real deadline.") }
        .confirmationDialog("Applying ED to \(s.short)?", isPresented: Binding(get: { confirmStart != nil }, set: { if !$0 { confirmStart = nil } }), titleVisibility: .visible) {
            Button("Start applying anyway") { if let k = confirmStart { start(s, k) } }
        } message: { Text(confirmStart.flatMap { Apps.edConflict(m.schools, schoolId: s.id, round: $0) } ?? "") }
    }

    private func ownLabel(_ f: String?) -> String {
        switch f { case "acc": return "Admit rate %"; case "usn": return "US News rank"; case "usne": return "US News Engineering rank"; case "qs": return "QS World rank"; default: return "" }
    }

    // MARK: the header: status and the next step

    private func header(_ s: School, _ m: AppsModel, _ r: UniRow?) -> some View {
        AppsCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Circle().fill(store.schoolColor(s.id)).frame(width: 10, height: 10)
                            Text(s.name).font(.nx(.title3, .semibold))
                        }
                        Text(statusLine(s)).font(.nx(.subheadline)).foregroundStyle(.secondary)
                        if let u = r?.u { Text([u.city, u.st].compactMap { $0 }.joined(separator: ", ")).font(.nx(.caption)).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if let r { TierChip(row: r) }
                }
                if s.dropped {
                    Button { AppsData.shared.edit(store) { e, _ in try e.restore(s) } } label: { Label("Put back on the list", systemImage: "arrow.uturn.backward") }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                } else if !s.applying {
                    HStack {
                        Menu {
                            ForEach(Apps.roundKeys, id: \.self) { k in
                                Button { ask(s, k, m) } label: {
                                    Text("\(Apps.roundLong[k] ?? k)\(s.research.rounds[k]?.dl.map { ", due \(Apps.short($0))" } ?? "")")
                                }
                            }
                        } label: { Label("Start applying", systemImage: "flag.checkered").frame(maxWidth: size == .regular ? nil : .infinity) }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                        if m.cap.n + 1 > Apps.maxApplying { Text("That would be over the cap of \(Apps.maxApplying).").font(.nx(.caption)).foregroundStyle(Theme.soon) }
                    }
                } else {
                    HStack(spacing: 10) {
                        if s.applied == nil {
                            Button { AppsData.shared.edit(store) { e, m in try e.setApplied(s, true, model: m, today: store.today) } } label: { Label("Mark as applied", systemImage: "paperplane") }
                                .buttonStyle(.borderedProminent).tint(Theme.accent)
                        } else {
                            Label("Applied \(SiteFacts.fmtDate(s.applied!))", systemImage: "paperplane.fill").foregroundStyle(Theme.planned).font(.nx(.subheadline, .semibold))
                        }
                        if let d = s.deadline {
                            let days = Days.between(store.today, d)
                            Chip(text: days < 0 ? "deadline passed" : days == 0 ? "due today" : "\(days) days to the deadline", color: days < 7 ? Theme.late : days < 21 ? Theme.soon : .secondary)
                        }
                    }
                }
            }
        }
    }

    private func statusLine(_ s: School) -> String {
        if s.dropped { return "Removed from your list" }
        if !s.applying { return "Considering" + (s.nextDeadline.map { " · next deadline \(SiteFacts.fmtDate($0))" } ?? "") }
        var bits = ["Applying"]
        if let r = s.round { bits.append(Apps.roundLong[r] ?? s.roundLabel(r)) }
        if let d = s.deadline { bits.append("due \(SiteFacts.fmtDate(d))") }
        if let i = s.internalDate { bits.append("own date \(Apps.short(i))") }
        return bits.joined(separator: " · ")
    }

    private func ask(_ s: School, _ k: String, _ m: AppsModel) {
        if Apps.edConflict(m.schools, schoolId: s.id, round: k) != nil { confirmStart = k } else { start(s, k) }
    }
    private func start(_ s: School, _ k: String) {
        AppsData.shared.edit(store) { e, m in try e.startApplying(s, round: k, model: m, snapshot: store.snapshot, today: store.today) }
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
            AppsCard(title: "Result", count: nil) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if let d {
                        Text(AppsResults.label(d.result)).font(.nx(.headline)).foregroundStyle(resultColor(d.result))
                        Text(resultLine(d)).font(.nx(.caption)).foregroundStyle(.secondary)
                    } else {
                        Text(s.applied == nil ? "Not applied yet" : "No result yet").font(.nx(.subheadline)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if canDecide && store.snapshot.readOnlyReason == nil { resultMenu(s, d) }
                }
                if !canDecide && d == nil && s.applied != nil {
                    Text("Record the result on the laptop: this \(Device.name)'s Nexus is older.").font(.nx(.caption)).foregroundStyle(.secondary)
                }
                if AppsResults.waitsForResult(d) && (rday != nil || (canResultsDay && store.snapshot.readOnlyReason == nil)) {
                    resultsDayRow(s, rday)
                }
                // deferred or waitlisted: what's new since applying, for his letter (shown once this core has appsSince)
                if AppsSince.shows(result: d?.result) {
                    SinceAppliedPart(school: s)
                        .id("school-since")
                }
                Divider()
                HStack(spacing: 10) {
                    Text("Portal").font(.nx(.subheadline))
                    Spacer()
                    if let p = portal, let u = URL(string: p) {
                        let host = SiteFacts.hostOf(p)
                        Button(host.isEmpty ? p : host) { openURL(u) }
                            .font(.nx(.subheadline)).lineLimit(1)
                            .accessibilityIdentifier("school-portal-open")
                    }
                    Button(portal == nil ? "Add" : "Change") { portalText = portal ?? ""; editingPortal = true }
                        .font(.nx(.subheadline))
                        .disabled(store.snapshot.readOnlyReason != nil)
                        .accessibilityIdentifier("school-portal")
                }
                if admitted || offer != nil {
                    Divider()
                    HStack {
                        Text("Offer").font(.nx(.subheadline, .semibold))
                        Spacer()
                        if canOffer && store.snapshot.readOnlyReason == nil {
                            Button(offer == nil ? "Add the offer" : "Change") { offering = true }
                                .font(.nx(.subheadline))
                                .accessibilityIdentifier("school-offer")
                        }
                    }
                    if let o = offer {
                        ForEach(offerLines(o), id: \.0) { line in
                            HStack {
                                Text(line.0).font(.nx(.subheadline)).foregroundStyle(.secondary)
                                Spacer()
                                Text(line.1).font(.nx(.subheadline).monospacedDigit())
                            }
                        }
                        if !o.note.isEmpty { Text(o.note).font(.nx(.caption)).foregroundStyle(.secondary) }
                    } else {
                        Text(canOffer ? "The cost, grants and reply day from the aid letter." : "Add the offer on the laptop: this \(Device.name)'s Nexus is older.")
                            .font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// "Results come out Tue 15 Dec at 7pm · 8 days left" until the result is in (and after a deferral or a waitlist), as the
    /// laptop's school page; Set the day / Change where this core keeps its key date.
    private func resultsDayRow(_ s: School, _ r: AppsResults.ResultsDay?) -> some View {
        let editable = canResultsDay && store.snapshot.readOnlyReason == nil
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "calendar.badge.clock").foregroundStyle(.secondary)
            if let r {
                Text(AppsResults.resultsLine(r, today: store.today)).font(.nx(.subheadline))
                    .accessibilityIdentifier("school-results-day")
            } else {
                Text("Results come out: the day, from the portal or email").font(.nx(.subheadline)).foregroundStyle(.secondary)
            }
            Spacer()
            if editable {
                Button(r == nil ? "Set the day" : "Change") {
                    resultsDayText = r?.on ?? ""
                    resultsAtText = r?.at ?? ""
                    editingResultsDay = true
                }
                .font(.nx(.subheadline))
                .accessibilityIdentifier("school-results-set")
            }
        }
    }

    /// The results day through the laptop's backend (`appsSet` results_on / results_at): its "<School> results" key date is made,
    /// moved or, with no day, parked.
    private func saveResultsDay(_ s: School) {
        let r = AppsResults.resultsDayValues(day: resultsDayText, time: resultsAtText, today: store.today)
        if let p = r.problem { store.problem = p; return }
        let item: JSONValue = .object([("id", .string(s.id)), ("values", .object(r.values))])
        let on: String? = r.values.first?.1.string
        var words = "\(s.short): no results day"
        if let on { words = "\(s.short)'s results: \(Days.label(on)), on your key dates" }
        let message = words
        write("appsSet", [("items", .array([item]))], s) { _ in store.toast = .init(message: message) }
    }

    private func resultMenu(_ s: School, _ d: AppsResults.Decision?) -> some View {
        Menu {
            ForEach(AppsResults.results, id: \.id) { r in
                Button { record(s, r.id) } label: {
                    if d?.result == r.id { Label(r.label, systemImage: "checkmark") } else { Text(r.label) }
                }
            }
            if d != nil {
                Divider()
                Button(role: .destructive) { clearResult(s) } label: { Label("No result", systemImage: "xmark.circle") }
            }
        } label: { Label(d == nil ? "Record the result" : "Change", systemImage: "envelope.open") }
        .font(.nx(.subheadline))
        .accessibilityIdentifier("school-result")
    }

    private func resultColor(_ r: String) -> Color {
        switch r {
        case "admitted": return Theme.planned
        case "deferred", "waitlisted": return Theme.soon
        default: return .secondary
        }
    }

    private func resultLine(_ d: AppsResults.Decision) -> String {
        var bits: [String] = []
        if let r = d.round { bits.append(Apps.roundNames[r] ?? r.uppercased()) }
        if let a = d.at { bits.append(SiteFacts.fmtDate(a)) }
        return bits.joined(separator: " · ")
    }

    private func offerLines(_ o: AppsResults.Offer) -> [(String, String)] {
        var out: [(String, String)] = []
        if let c = o.cost { out.append(("Cost a year", AppsResults.money(c))) }
        if let g = o.grants { out.append(("Grants a year", AppsResults.money(g))) }
        if let n = o.net { out.append(("Net a year", AppsResults.money(n))) }
        if let l = o.loans { out.append(("Loans a year", AppsResults.money(l))) }
        if let w = o.work { out.append(("Work-study a year", AppsResults.money(w))) }
        if let r = o.reply { out.append(("Reply by", SiteFacts.fmtDate(r))) }
        if let p = o.deposit { out.append(("Deposit", AppsResults.money(p))) }
        if let st = o.start { out.append(("Starts", SiteFacts.fmtDate(st))) }
        return out
    }

    /// A result by hand, as the laptop's school page records it: the decision and its next steps as the school's tasks.
    private func record(_ s: School, _ result: String) {
        write("appDecisionSet", [("id", .string(s.id)), ("result", .string(result))], s) { v in
            let n = v["tasks"]?.array?.count ?? 0
            let steps = n == 0 ? "" : n == 1 ? ", 1 next step added" : ", \(n) next steps added"
            store.toast = .init(message: "\(s.short): \(AppsResults.label(result).lowercased())\(steps)")
        }
    }

    /// The result taken away (its steps stay: they are tasks, his to tick or remove), as the laptop's.
    private func clearResult(_ s: School) {
        let item: JSONValue = .object([("id", .string(s.id)), ("values", .object([("decision", .null)]))])
        write("appsSet", [("items", .array([item]))], s) { _ in store.toast = .init(message: "\(s.short): no result") }
    }

    private func savePortal(_ s: School) {
        var u = portalText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.isEmpty && !u.lowercased().hasPrefix("http://") && !u.lowercased().hasPrefix("https://") { u = "https://" + u }
        let value: JSONValue = u.isEmpty ? .null : .string(u)
        let item: JSONValue = .object([("id", .string(s.id)), ("values", .object([("portal", value)]))])
        let words = u.isEmpty ? "\(s.short)'s portal removed" : "\(s.short)'s portal saved"
        write("appsSet", [("items", .array([item]))], s) { _ in store.toast = .init(message: words) }
    }

    /// The offer sheet's fields that changed (`values` null: no offer), as the laptop's Offers save it (its "add the offer" step
    /// is ticked then).
    private func saveOffer(_ s: School, _ args: [(String, JSONValue)]) {
        let gone = args.contains { $0.0 == "values" && $0.1 == .null }
        let words = gone ? "\(s.short)'s offer removed" : "\(s.short)'s offer saved"
        write("appsOffer", args, s) { _ in store.toast = .init(message: words) }
    }

    /// One write through the laptop's backend, off the main thread; the backend reads the school's files again first (this
    /// app's own edits write them too).
    private func write(_ cmd: String, _ args: [(String, JSONValue)], _ s: School, done: @escaping (JSONValue) -> Void) {
        let folder = store.folder
        let touched = [s.path, s.tasksPath]
        Task {
            do {
                let v = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    SharedBackend.shared.changed(touched)
                    return try SharedBackend.shared.call(cmd, args, folder: folder)
                }.value
                store.reload()
                store.didWrite(listChanged: true, touched: touched)
                done(v)
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
        }
    }

    private func moreMenu(_ s: School, _ m: AppsModel, _ r: UniRow?) -> some View {
        Menu {
            Section {
                Button { checking = true } label: { Label("Check the school's site", systemImage: "checkmark.seal") }
                Button { AppsData.shared.research(s, store: store) } label: { Label("Research with Claude", systemImage: "sparkles") }
                    .disabled(AppsData.shared.researching[s.id] != nil)
                if AppsData.askHandler != nil {
                    Button { AppsData.askHandler?("\(s.name)'s page", m.claudeContext(current: s, notesExist: { DataFolder.text(store.folder, $0.folder + "/notes.md") != nil })) } label: { Label("Ask Claude", systemImage: "bubble.left.and.text.bubble.right") }
                }
            }
            Section {
                if s.applying {
                    Menu("Round") {
                        ForEach(Apps.roundKeys, id: \.self) { k in
                            Button { AppsData.shared.edit(store) { e, _ in try e.setRound(s, k) } } label: { if s.round == k { Label(Apps.roundLong[k] ?? k, systemImage: "checkmark") } else { Text(Apps.roundLong[k] ?? k) } }
                        }
                    }
                    Button { dateText = s.internalDate ?? ""; settingDate = true } label: { Label("Your own date", systemImage: "calendar") }
                    if s.applied != nil {
                        Button { AppsData.shared.edit(store) { e, m in try e.setApplied(s, false, model: m, today: store.today) } } label: { Label("Not applied yet", systemImage: "arrow.uturn.backward") }
                    }
                    Button { AppsData.shared.edit(store) { e, m in try e.moveBack(s, model: m) } } label: { Label("Back to Considering", systemImage: "arrow.down.to.line") }
                }
                Button { go(.workstream(s.id)) } label: { Label("Its tasks and files", systemImage: "folder") }
                if let u = r?.u?.url, let url = URL(string: u) { Button { openURL(url) } label: { Label("Website", systemImage: "safari") } }
            }
            if let r, r.u == nil, AppsData.shared.db != nil {
                let cands = Unis.link(s, AppsData.shared.db).cands
                if !cands.isEmpty {
                    Menu("Link to the database") {
                        ForEach(cands) { u in Button(u.full) { AppsData.shared.edit(store) { e, _ in try e.link(s, to: u) } } }
                    }
                }
            }
            if !s.dropped {
                Section {
                    Button(role: .destructive) { AppsData.shared.edit(store) { e, m in try e.remove(s, model: m) } } label: { Label("Remove from the list", systemImage: "minus.circle") }
                }
            }
        } label: { Label("More", systemImage: "ellipsis.circle") }
        .disabled(store.snapshot.readOnlyReason != nil)
        .accessibilityIdentifier("school-more")
    }

    // MARK: the work: tasks, checklist, essays

    @ViewBuilder
    private func work(_ s: School, _ m: AppsModel) -> some View {
        let snap = store.snapshot
        let tasks = snap.order.compactMap { snap.tasks[$0] }.filter { $0.shows(in: s.id) && !$0.done && !$0.someday }
        AppsCard(title: "Tasks", count: tasks.count, action: ("Add", { store.capture = .init(workstream: s.id, parent: nil, plan: nil) })) {
            if tasks.isEmpty { Text("Nothing open.").font(.nx(.subheadline)).foregroundStyle(.secondary) }
            let result: String? = AppsResults.decision(s.raw)?.result
            ForEach(tasks.prefix(12)) { t in
                TaskRow(task: t, showWorkstream: false, showCrumb: false, compact: true)
                stepButton(t, s, result: result)
            }
            if tasks.count > 12 { Button("All \(tasks.count) tasks") { go(.workstream(s.id)) }.font(.nx(.subheadline)) }
        }

        if s.applying || !s.requirements.isEmpty {
            let done = s.requirements.filter { $0.done || $0.na }.count
            AppsCard(title: "Checklist", count: nil, trailing: s.requirements.isEmpty ? nil : "\(done) of \(s.requirements.count)", action: ("Add", { addingReq = true })) {
                ForEach(Array(s.requirements.enumerated()), id: \.offset) { i, q in
                    HStack(alignment: .top, spacing: 10) {
                        Button { AppsData.shared.edit(store) { e, _ in try e.toggleRequirement(s, at: i) } } label: {
                            Image(systemName: q.done ? "checkmark.circle.fill" : q.na ? "minus.circle" : "circle")
                                .foregroundStyle(q.done ? Theme.accent : .secondary).imageScale(.large)
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(q.t).strikethrough(q.na).foregroundStyle(q.na ? .secondary : .primary)
                            if !q.note.isEmpty { Text(q.note).font(.nx(.caption)).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 0)
                        if !q.src.isEmpty, let u = URL(string: q.src) { Button { openURL(u) } label: { Image(systemName: "link").font(.nx(.caption)) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Open the source") }
                    }
                    .contextMenu {
                        Button { AppsData.shared.edit(store) { e, _ in try e.toggleRequirement(s, at: i, na: true) } } label: { Label(q.na ? "Needed after all" : "Not needed", systemImage: "minus.circle") }
                        Button(role: .destructive) { AppsData.shared.edit(store) { e, _ in try e.removeRequirement(s, at: i) } } label: { Label("Remove", systemImage: "trash") }
                    }
                }
            }
        }

        let unpicked = Apps.unpickedIds(s)
        let mine = s.essays.filter { !unpicked.contains($0.id) }
        let waiting = s.research.prompts.filter { $0.na == nil }.count
        AppsCard(title: "Essays", count: mine.count, action: ("Add a prompt", { addingEssay = true })) {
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

    /// Under a next step, as the laptop's school page has it: a word to the counsellor gets Draft it (Claude opens with the ask
    /// filled in, for him to send and then edit; Nexus never sends it), the letter of continued interest gets The facts (Since
    /// you applied, on this page).
    @ViewBuilder
    private func stepButton(_ t: NexusTask, _ s: School, result: String?) -> some View {
        if AppsDraft.drafts(step: t.step) && !t.done {
            Button {
                if !ownColumn {
                    CounsellorDraft.open(t, store: store)
                } else if let words = CounsellorDraft.ask(t, store: store) {
                    let c = ClaudeChatSession.shared.conversation("main")
                    c.looking = "Applications"
                    c.draft = words
                    drafting = true
                }
            } label: {
                Label("Draft it", systemImage: "square.and.pencil").font(.nx(.caption, .semibold))
            }
            .buttonStyle(KitButtonStyle(kind: .tone, small: true))
            .padding(.leading, 34)
            .accessibilityIdentifier("school-task-voice")
        } else if AppsDraft.letter(step: t.step, result: result) && !t.done {
            Button { jumpSince += 1 } label: {
                Label("The facts", systemImage: "graduationcap").font(.nx(.caption, .semibold))
            }
            .buttonStyle(KitButtonStyle(kind: .tone, small: true))
            .padding(.leading, 34)
            .accessibilityIdentifier("school-task-since")
        }
    }

    // MARK: the facts: About, numbers, notes, sources

    @ViewBuilder
    private func facts(_ s: School, _ m: AppsModel, _ r: UniRow?) -> some View {
        AboutCard(school: s)

        AppsCard(title: "Rounds and numbers", count: nil) {
            ForEach(Apps.roundKeys, id: \.self) { k in
                let info = Apps.roundInfo(s, r?.u, k)
                Button { editingRound = k } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(s.roundLabel(k)).font(.nx(.subheadline, .semibold)).frame(width: 44, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(info?.dl.map { SiteFacts.fmtDate($0) } ?? "No deadline").font(.nx(.subheadline)).foregroundStyle(info?.dl == nil ? .secondary : .primary)
                            if let w = info?.whence, !w.isEmpty { Text(w).font(.nx(.caption2)).foregroundStyle(.secondary).lineLimit(2) }
                        }
                        Spacer()
                        Text(info?.rate.map(pct) ?? "–").font(.nx(.subheadline).monospacedDigit())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Divider()
            ForEach([("acc", "Admit rate"), ("usn", "US News"), ("usne", "US News Engineering"), ("qs", "QS World")], id: \.0) { f in
                Button { editingOwn = f.0; ownText = own(s, f.0).map { JSONValue.format($0) } ?? "" } label: {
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

        AppsCard(title: "Notes", count: nil, action: (notes == nil ? "Add" : "Edit", { editingNotes = notes ?? "" })) {
            if let n = notes, !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { NoteText(text: n) }
            else { Text("Nothing yet: notes.md in \(s.folder).").font(.nx(.subheadline)).foregroundStyle(.secondary) }
        }

        AppsCard(title: "Sources", count: s.research.sources.count, action: ("Add", { addingSource = true })) {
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

// MARK: - a card

/// A titled card, the school page's and the tracker's unit.
struct AppsCard<Content: View>: View {
    var title: String?
    var count: Int?
    var trailing: String?
    var action: (String, () -> Void)?
    @ViewBuilder var content: Content

    init(title: String? = nil, count: Int? = nil, trailing: String? = nil, action: (String, () -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.count = count; self.trailing = trailing; self.action = action; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack {
                    SectionTitle(title: title, count: count == 0 ? nil : count)
                    if let trailing { Text(trailing).font(.nx(.caption)).foregroundStyle(.secondary) }
                    Spacer()
                    if let a = action { Button(a.0, action: a.1).font(.nx(.subheadline)) }
                }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - About: Claude's research

struct AboutCard: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let school: School
    @State private var more = false

    var body: some View {
        let data = AppsData.shared
        let p = SchoolProfile(school.rawResearch["profile"])
        let busy = data.researching[school.id]
        AppsCard(title: "About", count: nil, action: busy == nil ? (p == nil ? "Research with Claude" : "Research again", { data.research(school, store: store) }) : nil) {
            if let busy { HStack(spacing: 8) { ProgressView(); Text(busy).font(.nx(.subheadline)).foregroundStyle(.secondary) } }
            if let n = data.researchNote[school.id] { Text(n).font(.nx(.caption)).foregroundStyle(.secondary) }
            if let p {
                if !p.brief.isEmpty { Text(p.brief).font(.nx(.subheadline)) }
                if !p.city.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.city.name.isEmpty ? "The city" : p.city.name).font(.nx(.subheadline, .semibold))
                        if !p.city.about.isEmpty { Text(p.city.about).font(.nx(.subheadline)) }
                        let bits = [p.city.metro, p.city.population.isEmpty ? "" : "population \(p.city.population)", p.city.weather, p.city.cost.isEmpty ? "" : "cost of living \(p.city.cost)"].filter { !$0.isEmpty }
                        if !bits.isEmpty { Text(bits.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(.secondary) }
                    }
                }
                if !p.concerns.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Concerns").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.soon)
                        ForEach(p.concerns, id: \.l) { c in
                            Text("**\(c.l)**\(c.v.isEmpty ? "" : ": \(c.v)")").font(.nx(.subheadline))
                        }
                    }
                }
                if more || UIDevice.current.userInterfaceIdiom == .pad {
                    list("Opportunities", p.opportunities)
                    list("Things to do", p.todo)
                    if let g = p.greek, let v = SchoolProfile.greekOf(g) {
                        let lv = SchoolProfile.greekLevel(v)
                        HStack {
                            Text("Greek life").font(.nx(.subheadline, .semibold))
                            Spacer()
                            Text(pct(v) + (g.of.isEmpty ? "" : " (\(g.of))")).font(.nx(.subheadline)).foregroundStyle(lv < 0 ? Theme.soon : lv > 0 ? Theme.planned : .primary)
                        }
                    }
                    ForEach(p.extras, id: \.l) { x in
                        VStack(alignment: .leading, spacing: 1) { Text(x.l).font(.nx(.caption, .semibold)).foregroundStyle(.secondary); Text(x.v).font(.nx(.subheadline)) }
                    }
                    if !p.sources.isEmpty {
                        Text("From " + p.sources.map { SiteFacts.hostOf($0) }.filter { !$0.isEmpty }.prefix(6).joined(separator: ", ")).font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                } else {
                    Button("More about \(school.short)") { more = true }.font(.nx(.subheadline))
                }
                if let c = p.checked { Text("Researched \(SiteFacts.fmtDate(c))\(p.v < SchoolProfile.version ? ": research again for the concerns" : "")").font(.nx(.caption)).foregroundStyle(.secondary) }
            } else if busy == nil {
                Text("Claude can look up what the school is like for an engineering student: each round's admit rate, the city, opportunities, Greek life and the concerns, every figure with its page.")
                    .font(.nx(.subheadline)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func list(_ title: String, _ items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.nx(.subheadline, .semibold))
                ForEach(items, id: \.self) { Text("• " + $0).font(.nx(.subheadline)) }
            }
        }
    }
}

// MARK: - a round's deadline and rate

struct RoundSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let school: School
    let k: String
    @State private var dl = ""
    @State private var rate = ""
    @State private var label = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Deadline: 1 Nov or 2026-11-01", text: $dl)
                    TextField("Admit rate %", text: $rate).keyboardType(.decimalPad)
                    TextField("Name on the school's site (REA, EA I…)", text: $label)
                } footer: { Text("A rate typed here is yours: Claude's research never replaces it. Leave a field empty to clear it.") }
            }
            .navigationTitle(Apps.roundLong[k] ?? k)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear {
                let r = school.research.rounds[k]
                dl = r?.dl ?? ""; rate = r?.rate.map { JSONValue.format($0) } ?? ""; label = r?.label ?? ""
            }
        }
    }

    private func save() {
        let d = dl.trimmingCharacters(in: .whitespaces)
        let iso = d.isEmpty ? nil : Apps.parseDateInput(d, today: store.today)
        if !d.isEmpty && iso == nil { store.problem = "\"\(d)\" is not a date Nexus can read."; return }
        let old = school.research.rounds[k]
        let rv = Double(rate.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: ""))
        let rateChange: Double?? = rv == old?.rate ? .none : .some(rv)
        let l = label.trimmingCharacters(in: .whitespaces)
        AppsData.shared.edit(store) { e, _ in
            try e.setRound(school, k, dl: .some(iso), rate: rateChange, label: .some(l.isEmpty ? nil : l))
        }
        dismiss()
    }
}

// MARK: - an admit's offer

/// An admit's offer from the aid letter, as the laptop's Applications › Offers keep it: the fields that changed go to `appsOffer`.
struct OfferSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let school: School
    let save: ([(String, JSONValue)]) -> Void
    @State private var typed: [String: String] = [:]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(AppsResults.offerFields, id: \.key) { f in
                        TextField(f.label, text: field(f.key))
                            .keyboardType(OfferSheet.isAmount(f.key) ? .decimalPad : .default)
                            .accessibilityIdentifier("offer-\(f.key)")
                    }
                } footer: { Text("Amounts in US dollars; days as 1 May or 2027-05-01. An empty field takes it away.") }
                if AppsResults.offer(school.raw) != nil {
                    Section {
                        Button("Remove the offer", role: .destructive) {
                            save([("id", .string(school.id)), ("values", .null)])
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("\(school.short)'s offer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { done() }.accessibilityIdentifier("offer-save") }
            }
            .onAppear {
                let o = AppsResults.offer(school.raw)
                var t: [String: String] = [:]
                for f in AppsResults.offerFields { t[f.key] = o?.typed(f.key) ?? "" }
                typed = t
            }
        }
    }

    static func isAmount(_ k: String) -> Bool { !["reply", "start", "note"].contains(k) }

    private func field(_ k: String) -> Binding<String> { Binding(get: { typed[k] ?? "" }, set: { typed[k] = $0 }) }

    private func done() {
        var fields: [(key: String, text: String)] = []
        for f in AppsResults.offerFields { fields.append((key: f.key, text: typed[f.key] ?? "")) }
        let r = AppsResults.offerValues(fields, was: AppsResults.offer(school.raw), today: store.today)
        if let p = r.problem { store.problem = p; return }
        if !r.values.isEmpty { save([("id", .string(school.id)), ("values", .object(r.values))]) }
        dismiss()
    }
}

// MARK: - a prompt of your own

struct AddEssaySheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let school: School
    @State private var title = ""
    @State private var lim = ""
    @State private var unit = "words"

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("The prompt", text: $title, axis: .vertical).lineLimit(2...6) }
                Section {
                    TextField("Limit", text: $lim).keyboardType(.numberPad)
                    Picker("Counted in", selection: $unit) { Text("Words").tag("words"); Text("Characters").tag("characters") }
                } footer: { Text("Its kind (why us, community…) is guessed from the words; change it on the board.") }
            }
            .navigationTitle("Add a prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let t = title, l = Int(lim), u = unit
                        AppsData.shared.edit(store) { e, _ in try e.addEssay(school, title: t, lim: l, unit: u) }
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - the counsellor's words

/// Lines of the meeting notes (a person's dated notes, "2026-10-01 meeting.md") that name the school, newest first.
/// A decision step's word to the counsellor (Draft it, on the school page and in the task's panel): the laptop's ask, its "To:"
/// line from the counsellor's People page (a person whose role says counsellor), opened in Claude ready to send. The draft is his
/// to edit and send; nothing is sent from here.
enum CounsellorDraft {
    @MainActor
    static func ask(_ t: NexusTask, store: NexusStore) -> String? {
        guard let step = t.step, let ws = t.workstream, let s = AppsData.shared.model(store).school(ws) else { return nil }
        let d = AppsResults.decision(s.raw)
        let round: String = d?.round ?? s.round ?? ""
        return AppsDraft.ask(step: step, title: t.title, school: s.short, result: d?.result ?? "", round: round, counsellor: counsellor(store))
    }

    @MainActor
    static func open(_ t: NexusTask, store: NexusStore) {
        guard let words = ask(t, store: store) else { return }
        ClaudeChatSession.open(looking: "Applications", draft: words)
    }

    /// The People pages (workstreams of kind person) with their role and `people:` (names, addresses), read from their files.
    @MainActor
    static func counsellor(_ store: NexusStore) -> AppsDraft.Counsellor? {
        var pages: [(name: String, role: String, people: [String])] = []
        for w in store.snapshot.workstreams.values where w.kind == "person" {
            let text: String = DataFolder.text(store.folder, w.folder + "/workstream.yaml") ?? ""
            let yaml = (try? TaskFile.settings(text)) ?? [:]
            let role: String = TaskFile.string(yaml["role"]) ?? ""
            pages.append((name: w.name, role: role, people: TaskFile.list(yaml["people"])))
        }
        pages.sort { $0.name < $1.name }
        return AppsDraft.counsellor(pages)
    }
}

enum CounsellorAdvice {
    struct Line { var line, who, date: String }

    @MainActor
    static func about(_ s: School, store: NexusStore) -> [Line] {
        let names = [s.short, s.name.replacingOccurrences(of: #"\s*\(.*\)\s*$"#, with: "", options: .regularExpression)].filter { $0.count > 2 }
        guard !names.isEmpty else { return [] }
        let pattern = "\\b(" + names.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")\\b"
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        var out: [Line] = []
        let fm = FileManager.default
        for w in store.snapshot.workstreams.values where w.kind == "person" {
            let dir = store.folder.appendingPathComponent(w.folder)
            guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            for f in files where f.lowercased().hasSuffix(".md") && f.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil {
                guard let text = DataFolder.text(store.folder, w.folder + "/" + f) else { continue }
                let date = String(f.prefix(10))
                for raw in text.components(separatedBy: "\n") {
                    if raw.trimmingCharacters(in: .whitespaces).hasPrefix("|") { continue }
                    let line = raw.replacingOccurrences(of: #"^[\s>*\-+#\d.]+"#, with: "", options: .regularExpression)
                        .replacingOccurrences(of: #"\[\[([^\]|]+\|)?([^\]]+)\]\]"#, with: "$2", options: .regularExpression)
                        .trimmingCharacters(in: .whitespaces)
                    if line.count > 12 && line.count < 400 && re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                        out.append(Line(line: line, who: w.name, date: date))
                    }
                }
            }
        }
        return Array(out.sorted { $0.date > $1.date }.prefix(8))
    }
}
