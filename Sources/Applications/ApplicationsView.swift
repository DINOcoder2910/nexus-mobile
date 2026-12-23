import SwiftUI
import NexusCore

/// Applications (the laptop's Applications tab): Tracker (the season on one line, SeasonView.swift; the results, SeasonResults.swift; the essay board, the write order) and Research (every school
/// of the universities database and yours). The iPad shows the tracker's parts side by side; the iPhone stacks them, with the less used
/// actions in menus.
struct ApplicationsView: View {
    @Environment(NexusStore.self) private var store
    var go: (Screen) -> Void
    @AppStorage("apps.tab") private var tab = "tracker"
    @State private var adding = false

    var body: some View {
        let data = AppsData.shared
        let m = data.model(store)
        Group {
            if tab == "research" {
                ResearchView(go: go)
            } else {
                TrackerView(model: m, go: go)
            }
        }
        .navigationTitle("Applications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $tab) {
                    Text("Tracker").tag("tracker")
                    Text("Research").tag("research")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
                .accessibilityIdentifier("apps-tab")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { adding = true } label: { Label("Add a school", systemImage: "plus") }
                    if AppsData.askHandler != nil {
                        Button { AppsData.askHandler?("your applications", m.claudeContext(current: nil, notesExist: { notesExist($0) })) } label: { Label("Ask Claude about your list", systemImage: "sparkles") }
                    }
                } label: { Label("More", systemImage: "ellipsis.circle") }
                .disabled(store.snapshot.readOnlyReason != nil)
            }
        }
        .sheet(isPresented: $adding) { AddSchoolSheet(go: go) }
        .task { data.loadDB() }
    }

    private func notesExist(_ s: School) -> Bool { DataFolder.text(store.folder, s.folder + "/notes.md") != nil }
}

// MARK: - the tracker

struct TrackerView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    let model: AppsModel
    var go: (Screen) -> Void

    @AppStorage("apps.tab") private var tab = "tracker"

    var body: some View {
        let season = model.season
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                CapLine(model: model, season: season)
                if model.applying.isEmpty {
                    VStack(spacing: 0) {
                        EmptyNote(title: "No applications yet",
                                  detail: "Choose Start applying on a school in Research, and its deadline, essays and answer day show here.",
                                  icon: "graduationcap")
                        Button("Find schools in Research") { tab = "research" }
                            .mainButton()
                            .accessibilityIdentifier("apps-empty-research")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 30)
                } else {
                    SeasonView(season: season, model: model, go: go)
                    if model.applying.contains(where: { $0.applied != nil || AppsResults.decision($0.raw) != nil }) {
                        ResultsRow(model: model, go: go)
                    }
                    // every applying school's admissions mail (AdmissionsMail.swift)
                    AdmissionsMailCard()
                    // each school sent in full with the final essays it got (SubmittedEssays.swift)
                    SubmittedEssays(model: model, go: go)
                    if size == .regular {
                        HStack(alignment: .top, spacing: 18) {
                            EssayBoard(model: model, go: go).frame(maxWidth: .infinity, alignment: .topLeading)
                            WriteOrder(model: model).frame(width: 360, alignment: .topLeading)
                        }
                    } else {
                        EssayBoard(model: model, go: go)
                        WriteOrder(model: model)
                    }
                }
            }
            .padding(size == .regular ? 20 : 14)
        }
        .background(Kit.page)
        .refreshable { store.reload() }
    }
}

/// "3 of 10 applying" over the season in a sentence: the work open and the next deadline.
struct CapLine: View {
    let model: AppsModel
    let season: AppsSeason

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(model.cap.text).font(.nx(.headline))
                if model.cap.over { Chip(text: "over the cap", icon: "exclamationmark.triangle", color: Theme.late, strong: true) }
                else if model.cap.atMax { Chip(text: "at the cap", color: Theme.soon) }
                Spacer()
                Text("\(model.considering.count) considering").font(.nx(.subheadline)).foregroundStyle(.secondary)
            }
            if !model.applying.isEmpty {
                Text(season.sentence(applications: model.cap.n)).font(.nx(.subheadline)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("apps-sum")
            }
        }
    }
}

// MARK: a deadline's whole list

/// A gate opened: its work, each a task you can tick or open.
struct GateSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let gate: Gate
    let model: AppsModel
    var go: (Screen) -> Void

    var body: some View {
        NavigationStack {
            List {
                if !gate.deadlineOf.isEmpty || !gate.internalOf.isEmpty {
                    Section("Schools") {
                        ForEach(gate.deadlineOf + gate.internalOf.filter { !gate.deadlineOf.contains($0) }, id: \.self) { id in
                            if let s = model.school(id) {
                                Button { dismiss(); go(.school(id)) } label: {
                                    HStack {
                                        Text(s.name)
                                        Spacer()
                                        Text(gate.deadlineOf.contains(id) ? "\(s.round.map { s.roundLabel($0) } ?? "") deadline" : "own date").foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                Section("Work") {
                    if gate.items.isEmpty { Text("Nothing open.").foregroundStyle(.secondary) }
                    ForEach(gate.items) { it in
                        if let t = store.snapshot.tasks[it.id] { TaskRow(task: t) } else { Text(it.title) }
                    }
                }
            }
            .navigationTitle(gate.date.map { SiteFacts.fmtDate($0) } ?? "No date yet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: the essay board

/// One row per kind of essay: the longest is the master you write first, the others are cut from it.
struct EssayBoard: View {
    @Environment(NexusStore.self) private var store
    let model: AppsModel
    var go: (Screen) -> Void
    @State private var picking: Apps.AppSystem?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(title: "Essay board", count: model.essays.count)
                if !model.sentRows.isEmpty {
                    HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(Theme.sent).frame(width: 10, height: 10); Text("sent") }
                        .font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("apps-board-sent-key")
                }
                Spacer()
                ForEach(Apps.systems.filter { sys in model.applying.contains { $0.system == sys.id } }, id: \.id) { sys in
                    Button { picking = sys } label: { Label("\(sys.short) questions", systemImage: "checklist") }.font(.nx(.subheadline))
                }
            }
            if model.board.isEmpty {
                Text("No essays yet. A school's prompts become essays when it starts applying; add your own on its page.").font(.nx(.subheadline)).foregroundStyle(.secondary)
            }
            ForEach(model.board) { row in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(row.fam.name).font(.nx(.subheadline, .semibold))
                        Text("\(row.count) essay\(row.count == 1 ? "" : "s")").font(.nx(.caption)).foregroundStyle(.secondary)
                        Spacer()
                        FamilyWritten(row: row)
                    }
                    EssayLine(essay: row.master, model: model, master: true, cut: "", go: go)
                    ForEach(row.ladder, id: \.essay.id) { r in EssayLine(essay: r.essay, model: model, master: false, cut: r.cut, go: go) }
                    if !row.fam.tip.isEmpty { Text(row.fam.tip).font(.nx(.caption)).foregroundStyle(.secondary) }
                }
                .padding(12)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .sheet(item: $picking) { sys in SystemPicksSheet(system: sys, model: model) }
    }
}

/// How many of a kind of essay are written: a short bar and its words.
private struct FamilyWritten: View {
    let row: BoardRow

    var body: some View {
        let essays = [row.master] + row.ladder.map(\.essay)
        let got = essays.filter(\.done).count
        let part = Double(got) / Double(essays.count)
        HStack(spacing: 6) {
            Capsule().fill(Kit.selected).frame(width: 44, height: 4)
                .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: 44 * part, height: 4) }
                .accessibilityHidden(true)
            Text(got == essays.count ? "all written" : "\(got) of \(essays.count) written").font(.nx(.caption)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("apps-fam-written")
    }
}

/// An essay: its written tick (the laptop's too: `done` on its entry), its school, title, limit and Google Doc; the menu links a doc,
/// changes its kind or marks it picked.
struct EssayLine: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let essay: Essay
    let model: AppsModel
    var master: Bool
    var cut: String
    var go: (Screen) -> Void
    @State private var linking = false
    @State private var docText = ""

    var body: some View {
        // a prompt of a school sent in full: violet, and its final essays doc a tap away (the laptop's `.essay.sent`)
        let sent = essay.general ? nil : model.sentDocs(essay.school)
        HStack(alignment: .top, spacing: 8) {
            Button { change(essay.done ? "Not written yet: \(essay.title)" : "Written: \(essay.title)") { $0.done.toggle() } } label: {
                Image(systemName: essay.done ? "checkmark.circle.fill" : "circle").font(.system(size: 18))
                    .foregroundStyle(essay.done ? Theme.accent : .secondary)
            }
            .buttonStyle(.plain).padding(.top, 1)
            .accessibilityIdentifier("essay-written").accessibilityLabel(essay.done ? "Written" : "Not written")
            .disabled(store.snapshot.readOnlyReason != nil)
            Circle().fill(store.schoolColor(essay.general ? "common-app" : essay.school)).frame(width: 8, height: 8).padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(essay.general ? essay.generalName : model.school(essay.school)?.short ?? essay.school).font(.nx(.caption, .semibold))
                        .foregroundStyle(sent != nil ? Theme.sent : .secondary)
                    if sent != nil { Chip(text: "sent", color: Theme.sent) }
                    if master { Chip(text: "master", color: Theme.accent, strong: true) }
                    if !cut.isEmpty { Chip(text: cut, color: .secondary) }
                    if !essay.limitText.isEmpty { Text(essay.limitText).font(.nx(.caption)).foregroundStyle(.secondary) }
                }
                Text(essay.title).font(.nx(.subheadline)).lineLimit(3).foregroundStyle(essay.done ? .secondary : .primary)
            }
            Spacer(minLength: 0)
            if let fin = sent?.first, let u = URL(string: fin.url) {
                Button { openURL(u) } label: { Image(systemName: "doc.text.fill").foregroundStyle(Theme.sent) }.buttonStyle(.plain)
                    .accessibilityLabel("Open the final essays you sent").accessibilityIdentifier("essay-final-open")
            }
            if !essay.doc.isEmpty, let u = URL(string: essay.doc) {
                Button { openURL(u) } label: { Image(systemName: "doc.text").foregroundStyle(Theme.accent) }.buttonStyle(.plain)
                    .accessibilityLabel("Open its Google Doc")
            }
            Menu {
                if !essay.general { Button { go(.school(essay.school)) } label: { Label("Open the school", systemImage: "building.columns") } }
                Button { docText = essay.doc; linking = true } label: { Label(essay.doc.isEmpty ? "Link a Google Doc" : "Change the doc link", systemImage: "link") }
                if !essay.doc.isEmpty {
                    Button(role: .destructive) { change("Doc link removed") { $0.doc = ""; $0.docTitle = "" } } label: { Label("Remove the doc link", systemImage: "link.badge.plus") }
                }
                Menu("Kind of essay") {
                    ForEach(Apps.families, id: \.id) { f in
                        Button { change("\(essay.title): \(f.name)") { $0.fam = f.id } } label: { if f.id == essay.fam { Label(f.name, systemImage: "checkmark") } else { Text(f.name) } }
                    }
                }
            } label: { Image(systemName: "ellipsis").frame(width: 28, height: 24) }.accessibilityLabel("More")
            .disabled(store.snapshot.readOnlyReason != nil)
        }
        .padding(.vertical, sent != nil ? 4 : 0).padding(.horizontal, sent != nil ? 6 : 0)
        .background { if sent != nil { RoundedRectangle(cornerRadius: 8).fill(Theme.sent.opacity(0.12)) } }
        .overlay(alignment: .leading) { if sent != nil { RoundedRectangle(cornerRadius: 1.5).fill(Theme.sent).frame(width: 3) } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(sent != nil ? "essay-sent" : "essay-line")
        .alert("Google Doc link", isPresented: $linking) {
            TextField("https://docs.google.com/…", text: $docText).textInputAutocapitalization(.never).keyboardType(.URL)
            Button("Save") {
                let u = docText.trimmingCharacters(in: .whitespaces)
                change("Doc linked: \(essay.title)") { $0.doc = u }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Only the link is kept, never anything from the doc.") }
    }

    private func change(_ message: String, _ f: @escaping (inout Essay) -> Void) {
        AppsData.shared.edit(store) { e, m in try e.editEssay(essay, model: m, message: message, f) }
    }
}

/// A system's questions (the UC's Personal Insight Questions): pick the ones you answer.
struct SystemPicksSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let system: Apps.AppSystem
    let model: AppsModel
    @State private var picked: Set<String> = []

    var body: some View {
        let es = Apps.systemEssays[system.id]
        NavigationStack {
            List {
                if let es {
                    Section {
                        ForEach(es.list, id: \.id) { q in
                            Button { if picked.contains(q.id) { picked.remove(q.id) } else { picked.insert(q.id) } } label: {
                                HStack(alignment: .top) {
                                    Image(systemName: picked.contains(q.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(picked.contains(q.id) ? Theme.accent : .secondary)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(q.short).font(.nx(.subheadline, .semibold))
                                        Text(q.title).font(.nx(.caption)).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } footer: {
                        Text("Pick \(es.pick) of \(es.list.count), \(es.lim) \(es.unit) each. They are one set for every \(system.short) campus on your list.")
                    }
                }
            }
            .navigationTitle(es?.name ?? system.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let order = es?.list.map(\.id).filter { picked.contains($0) } ?? []
                        AppsData.shared.edit(store) { e, m in try e.setSystemPicks(system.id, order, model: m) }
                        dismiss()
                    }
                    .disabled(picked.count > (es?.pick ?? 99))
                }
            }
            .onAppear { picked = Set(Apps.systemPicked(model.schools, system.id)) }
        }
    }
}

// MARK: the write order

/// The open work in the order to do it (the soonest date first; a master before its cuts), with a suggested pace. Accept plans the days.
struct WriteOrder: View {
    @Environment(NexusStore.self) private var store
    let model: AppsModel
    @State private var hours: Double?
    @State private var showAll = false

    var body: some View {
        let sg = model.suggestion(hoursPerDay: hours)
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Write order", count: model.ordered.count)
            if model.ordered.isEmpty {
                Text("No open work with a date or an estimate.").font(.nx(.subheadline)).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Stepper(value: Binding(get: { sg.hoursPerDay }, set: { hours = max(0.25, $0) }), in: 0.25...12, step: 0.25) {
                            Text("\(Apps.dur(sg.hoursPerDay)) a day").font(.nx(.subheadline, .semibold))
                        }
                    }
                    if let p = model.pace {
                        Text("To finish what is due \(Apps.short(p.forDate)) you need about \(Apps.dur(p.hoursPerDay)) a day.").font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                    let days = sg.schedule.days
                    if let first = days.first, let last = days.last {
                        Text("\(sg.schedule.byItem.count) pieces over \(days.count) day\(days.count == 1 ? "" : "s"), \(Apps.short(first)) to \(Apps.short(last)).\(sg.schedule.late.isEmpty ? "" : " \(sg.schedule.late.count) would finish late.")")
                            .font(.nx(.caption)).foregroundStyle(sg.schedule.late.isEmpty ? Color.secondary : Theme.soon)
                    }
                    Button {
                        AppsData.shared.edit(store) { e, m in try e.acceptSchedule(m, schedule: sg.schedule, hoursPerDay: sg.hoursPerDay, snapshot: store.snapshot) }
                    } label: { Label("Accept: plan these days", systemImage: "calendar.badge.plus").frame(maxWidth: .infinity) }
                    .mainButton()
                    .tint(Theme.accent)
                    .disabled(sg.schedule.byItem.isEmpty || store.snapshot.readOnlyReason != nil)
                }
                .padding(12)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))

                let list = showAll ? model.ordered : Array(model.ordered.prefix(8))
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, it in
                        HStack(alignment: .top, spacing: 10) {
                            Group {
                                if i == 0 { Image(systemName: "pencil").font(.nx(.subheadline)).foregroundStyle(Theme.accent) }
                                else { Text("\(i + 1)").font(.nx(.caption).monospacedDigit()).foregroundStyle(.secondary) }
                            }
                            .frame(width: 18, alignment: .trailing)
                            Circle().fill(store.schoolColor(it.school)).frame(width: 8, height: 8).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 2) {
                                if i == 0 { Text("Write next").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent) }
                                Text(it.title).font(.nx(.subheadline, i == 0 ? .semibold : .regular)).lineLimit(2)
                                Text(it.why).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            VStack(alignment: .trailing, spacing: 2) {
                                if let d = it.due { Text(Apps.short(d)).font(.nx(.caption)).foregroundStyle(it.overdue ? Theme.late : .secondary) }
                                if it.hours > 0 { Text(Apps.dur(it.hours)).font(.nx(.caption)).foregroundStyle(.secondary) }
                            }
                        }
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                        .onTapGesture { if store.snapshot.tasks[it.id] != nil { store.openTaskId = it.id } }
                        if i < list.count - 1 { Divider().padding(.leading, 46) }
                    }
                }
                .padding(.horizontal, 12)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
                if model.ordered.count > 8 {
                    Button(showAll ? "Show fewer" : "Show all \(model.ordered.count)") { showAll.toggle() }.font(.nx(.subheadline))
                }
            }
        }
    }
}
