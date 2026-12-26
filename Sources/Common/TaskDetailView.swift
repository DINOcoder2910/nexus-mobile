import SwiftUI
import NexusCore

/// The task panel, as the new laptop app has it (switch-over step 4b, Nov 21 2026; nexus `desktop/src/screens/TaskPanel.tsx`): the
/// subject (a menu that moves it), the title with its tick and ★, then Deadline, Planned, Estimate, Repeats, Waiting on, Tags and
/// Someday as rows, the subtasks as a checklist, the time tracked, the notes, and the file with Delete. Dates are typed as capture
/// reads them ("fri", "12 nov", "thu 4pm"), or picked. Every change is saved at once (Undo on the bar for each).
struct TaskDetailView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let taskId: String
    /// shown inside something else (the drawer, Dec 19 2026) rather than as a sheet: Done, Close and Delete call this instead
    var onClose: (() -> Void)? = nil
    /// where it shows, his pick (Open as, TaskOpen.swift): it then has the Open as switch on top; nil (the drawer, a place's own
    /// sheet) has none
    var place: TaskOpenAs? = nil
    private func close() { if let onClose { onClose() } else { dismiss() } }

    @State private var title = ""
    @FocusState private var titleFocused: Bool
    @State private var dueText = ""
    @State private var planText = ""
    @State private var untilText = ""
    @State private var badDate: String?
    @State private var waitingText = ""
    @State private var tagText = ""
    @State private var noteText = ""
    @State private var sure = false
    @State private var pickDue = false
    @FocusState private var focus: Field?
    /// typing in the note (the rich text box isn't a SwiftUI field, so it isn't in `focus`)
    @State private var noteTyping = false
    @Environment(\.scenePhase) private var phase

    private enum Field { case waiting, note }
    static let estimates = ["15m", "30m", "45m", "1h", "1h30m", "2h", "3h"]

    var body: some View {
        if place == .inline { inList } else { stacked }
    }

    /// Opened in the list (Open as): under its own row, the same fields, with Open as and a fold button on top.
    private var inList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                OpenAsSwitch(taskId: taskId)
                Spacer(minLength: 0)
                Button {
                    if let t = store.task(taskId) { commitTitle(t); commitFields(t) }
                    close()
                } label: {
                    Image(systemName: "chevron.up").font(.system(size: 13, weight: .semibold)).foregroundStyle(Kit.muted)
                        .frame(width: 32, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fold it")
                .accessibilityIdentifier("panel-fold")
            }
            .padding(.horizontal, 12).padding(.top, 10)
            if let t = store.task(taskId) {
                watched(panel(t, scrolls: false), t)
            } else {
                Text("This task is gone: it was removed or moved since.").font(.nx(.callout)).foregroundStyle(Kit.muted).padding(16)
            }
        }
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(store.task(taskId).map { store.color($0) }?.opacity(0.45) ?? Kit.line, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task-inline")
    }

    /// keeps the fields in step with the task and saves what was typed as focus leaves a field
    private func watched<V: View>(_ v: V, _ t: NexusTask) -> some View {
        v.onAppear { title = t.title; fill(t) }
            .onChange(of: t.title) { _, new in if !titleFocused { title = new } }
            .onChange(of: store.snapshot.loadedAt) { _, _ in if focus == nil, !noteTyping, let now = store.task(taskId) { fill(now) } }
            .onChange(of: focus) { old, _ in if let old, let now = store.task(taskId) { commit(old, now) } }
            .onChange(of: titleFocused) { _, now in if !now, let cur = store.task(taskId) { commitTitle(cur) } }
            // gone or left while he still types (swiped down, another task beside the screen, the app put away): no field says its
            // typing ended then, so what is in them is saved here (Dec 26 2026: a note lost its last words, and a /task its chip)
            .onDisappear { keepTyped() }
            .onChange(of: phase) { _, now in if now == .background { keepTyped() } }
    }

    private func keepTyped() {
        guard let now = store.task(taskId) else { return }
        commitTitle(now)
        commitFields(now)
    }

    private var stacked: some View {
        NavigationStack {
            if let t = store.task(taskId) {
                watched(panel(t), t)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        // where it opens (TaskOpen.swift): beside the screen, in the list, over the page, full screen
                        // (beside the screen the bar is the screen's own, whose title took the switch's place: it stands in the panel there)
                        if place != nil && place != .side { ToolbarItem(placement: .principal) { OpenAsSwitch(taskId: taskId) } }
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { commitTitle(t); commitFields(t); close() } }
                        // beside the screen that bar has the screen's own ✦ already: the task's stands in the panel too, by the switch
                        if place != .side { ToolbarItem(placement: .topBarLeading) { askClaude(t) } }
                    }
            } else {
                EmptyNote(title: "This task is gone", detail: "It was removed or moved since.", icon: "questionmark.circle")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { close() } } }
            }
        }
        // its own Undo bar: the window's sits under this sheet, and a tap there closes the sheet instead (train 3, Dec 6 2026);
        // beside the screen the window's own bar is in view
        .overlay(alignment: .bottom) { if place != .side { UndoBar().animation(.snappy, value: store.toast) } }
    }

    /// the laptop's "drag a task onto Claude": the conversation, told which task this is
    private func askClaude(_ t: NexusTask) -> some View {
        Button {
            commitTitle(t); commitFields(t)
            let looking = "the task “\(t.text)” (id \(t.id) in \(t.file))"
            close()
            DispatchQueue.main.asyncAfter(deadline: .now() + (Device.isPhone ? 0.45 : 0.1)) { ClaudeChatSession.open(looking: looking) }
        } label: {
            Label("Ask Claude", systemImage: "sparkles")
        }
        .accessibilityIdentifier("task-ask-claude")
    }

    /// the laptop's backend gives every task in that list with no id one (`taskIds`), here
    private func giveIds(_ t: NexusTask) {
        do {
            try SharedBackend.shared.call("taskIds", [("file", .string(t.file))], folder: store.folder)
            store.didWrite(listChanged: true, touched: [t.file])
            close()
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    // MARK: the panel

    /// in a sheet, beside the screen or full screen it scrolls by itself; in the list it is as tall as it is, in the list's scroll
    @ViewBuilder
    private func panel(_ t: NexusTask, scrolls: Bool = true) -> some View {
        if scrolls {
            ScrollView { fields(t).padding(.top, 4).padding(.bottom, 30) }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if place == .side {
                        HStack {
                            OpenAsSwitch(taskId: taskId)
                            Spacer(minLength: 8)
                            askClaude(t).font(.nx(.footnote)).softButton()
                        }
                        .padding(.horizontal, 20).padding(.vertical, 8)
                        .background(Kit.page)
                    }
                }
                .background(Kit.page)
        } else {
            fields(t).padding(.bottom, 14)
        }
    }

    private func fields(_ t: NexusTask) -> some View {
        let editable = store.canEdit(t)
        return VStack(alignment: .leading, spacing: 18) {
                if !editable {
                    Label(t.hasId ? (store.snapshot.readOnlyReason ?? "\(t.file) does not parse, so it is read-only here.")
                                  : "This task was typed in without an id, so it can't be changed yet. Give it one (and any others in its list) and open it again.",
                          systemImage: "lock")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    if !t.hasId {
                        Button { giveIds(t) } label: { Label("Give it an id", systemImage: "number") }
                            .softButton()
                            .accessibilityIdentifier("task-give-id")
                    }
                }
                head(t, editable: editable)
                if let r = ExamRoom.row(for: t, in: DayLibrary.shared.finals) { ExamWhere(r: r, editable: editable) }
                VStack(spacing: 0) {
                    row("Deadline", icon: "calendar") { deadline(t) }
                    row("Planned", icon: "calendar.day.timeline.left") { planned(t) }
                    row("Sometime", icon: "calendar") { sometime(t) }
                    row("Event", icon: "calendar.badge.clock") { TaskEventRow(task: t) }
                    row("Estimate", icon: "clock") { estimate(t) }
                    row("Repeats", icon: "arrow.clockwise") { repeats(t) }
                    row("Waiting on", icon: "questionmark.circle") { waiting(t) }
                    row("Tags", icon: "tag") { tagsField(t) }
                    row("Someday", icon: "archivebox") { someday(t) }
                }
                .disabled(!editable)
                if let u = t.sourceURL, !u.isEmpty {
                    row("From", icon: "link") { source(t, url: u) }
                }
                decisionStep(t)
                let files = store.files(of: t)
                if !files.isEmpty {
                    row("Files", icon: "paperclip") {
                        HStack(spacing: 8) {
                            TaskFileChips(files: files)
                            if let pdf = files.first(where: { $0.kind == "pdf" }) {
                                Button { commitTitle(t); commitFields(t); store.writeOn(pdf: pdf.path) } label: {
                                    Label("Write on it", systemImage: "pencil.and.scribble")
                                }
                                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                                .accessibilityIdentifier("panel-write-on")
                            }
                        }
                    }
                }
                subtasks(t)
                VStack(alignment: .leading, spacing: 4) { TaskTimeSection(task: t, editable: editable) }
                    .font(.nx(.callout))
                VStack(alignment: .leading, spacing: 0) {
                    notes(t, editable: editable)
                    // what else in Nexus it is linked to (Ideas/BrainLinked.swift); its subject is on top already
                    LinkedRows(task: t.id, skipTypes: ["part of"])
                }
                TaskActivitySection(task: t) // what happened to it (TaskActivitySection.swift)
                if let e = t.email {
                    Label(e.hasPrefix("gmail/") ? "From a Gmail message" : e.hasPrefix("outlook/") ? "From an Outlook message" : e, systemImage: "envelope")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                foot(t, editable: editable)
            }
            .padding(.horizontal, place == .inline ? 16 : 20)
    }

    /// One task, several places (Dec 2026, the laptop's panel Also in): the other places it shows in, each with × to take it off,
    /// and + to add one. It still lives in its own place.
    private func alsoRow(_ t: NexusTask, editable: Bool) -> some View {
        let places = t.also.compactMap { store.workstream($0) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(places, id: \.id) { w in
                    let c = store.color(workstream: w.id)
                    HStack(spacing: 5) {
                        SubjectDot(color: c, size: 6)
                        Text(w.name).font(.nx(.footnote)).foregroundStyle(c).lineLimit(1)
                        if editable {
                            Button { store.setAlso(t, t.also.filter { $0 != w.id }) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
                                .buttonStyle(.plain).foregroundStyle(Kit.muted).accessibilityLabel("Not in \(w.name)")
                        }
                    }
                    .padding(.horizontal, 9).frame(height: 26)
                    .overlay(Capsule().stroke(c.opacity(0.35)))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("panel-also-place")
                }
                if editable {
                    Menu {
                        Section("Also show in") {
                            ForEach(store.snapshot.groups) { g in
                                ForEach(store.snapshot.workstreams(in: g).filter { !$0.parked && !$0.finished && $0.id != t.workstream && !t.also.contains($0.id) }) { w in
                                    Button(w.name) { store.setAlso(t, t.also + [w.id]) }.accessibilityIdentifier("also-\(w.id)")
                                }
                            }
                        }
                    } label: {
                        Label(places.isEmpty ? "Also in" : "", systemImage: "plus").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                            .padding(.horizontal, 8).frame(height: 26)
                    }
                    .accessibilityIdentifier("panel-also-add")
                }
            }
        }
    }

    /// The subject (a menu that moves the task), the parents, the title with its tick and ★.
    private func head(_ t: NexusTask, editable: Bool) -> some View {
        let color = store.color(t)
        let parents = store.snapshot.ancestors(of: t)
        return VStack(alignment: .leading, spacing: 10) {
            Menu {
                Section("Move to") {
                    Button { store.moveTask(t, to: nil) } label: { Label("Inbox", systemImage: t.workstream == nil && t.parent == nil ? "checkmark" : "tray") }
                    ForEach(store.snapshot.groups) { g in
                        ForEach(store.snapshot.workstreams(in: g).filter { !$0.parked && !$0.finished }) { w in
                            Button { store.moveTask(t, to: w.id) } label: {
                                if w.id == t.workstream && t.parent == nil { Label(w.name, systemImage: "checkmark") } else { Text(w.name) }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    SubjectDot(color: color)
                    Text(store.workstreamName(t)).font(.nx(.subheadline, .medium)).foregroundStyle(color)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
                }
                .padding(.horizontal, 12).frame(height: 30)
                .background(color.opacity(0.13), in: Capsule())
            }
            .disabled(!editable)
            .accessibilityIdentifier("panel-ws")
            if t.workstream != nil && t.parent == nil { alsoRow(t, editable: editable) }
            if !parents.isEmpty {
                HStack(spacing: 4) {
                    ForEach(parents) { p in
                        Button(p.text + " ›") { store.open(p) }.font(.nx(.footnote)).foregroundStyle(Kit.muted).buttonStyle(.plain).lineLimit(1)
                    }
                }
            }
            HStack(alignment: .top, spacing: 12) {
                TickRing(task: t).padding(.top, 5)
                TextField("Title", text: $title, axis: .vertical)
                    .font(.nx(size: 24, .semibold, display: true))
                    .foregroundStyle(Kit.ink)
                    .focused($titleFocused)
                    .submitLabel(.done)
                    .onSubmit { commitTitle(t) }
                    .disabled(!editable)
                    .accessibilityIdentifier("panel-title")
                Button { store.setKey(t, !t.key) } label: {
                    Image(systemName: t.key ? "star.fill" : "star").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(t.key ? Theme.key : Kit.faint)
                        .frame(width: 38, height: 38)
                        .background(t.key ? Theme.key.opacity(0.14) : Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!editable)
                .accessibilityLabel(t.key ? "Not a key date" : "Key date")
                .accessibilityIdentifier("panel-star")
            }
            if let by = t.by {
                Label(ClaudeAsks.addedByLong(by), systemImage: "sparkles")
                    .font(.nx(.footnote)).foregroundStyle(Theme.claude)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(ClaudeAsks.addedByLong(by))
                    .accessibilityIdentifier("panel-by")
            }
            if t.done, let d = t.doneOn {
                Text("Done " + TimeWords.dayName(String(d.prefix(10)), today: store.today)).font(.nx(.callout, .medium)).foregroundStyle(Theme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 6).background(Kit.accentWash, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    // MARK: the rows

    private func row<V: View>(_ label: String, icon: String, @ViewBuilder _ value: () -> V) -> some View {
        let narrow = Device.isPhone
        let l = Label(label, systemImage: icon).font(.nx(.subheadline)).foregroundStyle(Kit.muted).labelStyle(PanelLabel())
        return Group {
            if narrow {
                VStack(alignment: .leading, spacing: 8) { l; value() }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) { l.frame(width: 120, alignment: .leading); value().frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .padding(.vertical, 10)
    }

    private struct PanelLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 8) { configuration.icon.font(.system(size: 13)).frame(width: 18); configuration.title }
        }
    }

    /// "Fri 27 Nov · in 6 days"
    private func inDays(_ iso: String) -> String {
        let n = Days.between(store.today, iso)
        let rel = n == 0 ? "today" : n == 1 ? "tomorrow" : n > 1 ? "in \(n) days" : "\(-n) day\(n == -1 ? "" : "s") late"
        return Days.label(iso) + " · " + rel
    }

    private func input(_ text: Binding<String>, _ placeholder: String, id: String, onSubmit: @escaping () -> Void) -> some View {
        TextField(placeholder, text: text)
            .font(.nx(.subheadline)).autocorrectionDisabled().textInputAutocapitalization(.never)
            .submitLabel(.done).onSubmit(onSubmit)
            .padding(.horizontal, 12).frame(height: 36)
            .background(badDate == id ? Theme.late.opacity(0.10) : Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityIdentifier(id)
    }

    /// What a typed date means, as capture reads it: "x by <text>" for a deadline, "x on <text>" for a planned day.
    private func readDate(_ text: String, due: Bool) -> String? {
        let p = CaptureParse.parseLine("x \(due ? "by" : "on") \(text)", in: nil, today: store.today, commands: false)
        guard p.kind == .task else { return nil }
        return due ? p.facts.due : p.facts.plan.first
    }

    @ViewBuilder
    private func deadline(_ t: NexusTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if let d = t.due {
                    Text(inDays(d)).font(.nx(.subheadline, .medium)).foregroundStyle(d < store.today ? Theme.late : Kit.ink)
                        .accessibilityIdentifier("panel-due")
                    Button { store.setDue(t, nil) } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Kit.faint) }
                        .buttonStyle(.plain).accessibilityLabel("No deadline")
                }
                if t.due != nil {
                    DatePicker("Deadline", selection: Binding(get: { t.due.flatMap(Days.date) ?? Date() }, set: { store.setDue(t, Days.iso($0)) }),
                               displayedComponents: .date)
                        .labelsHidden()
                } else {
                    // no deadline shows as none, not as today's date in a picker
                    Text("None").font(.nx(.subheadline)).foregroundStyle(Kit.faint)
                    Button { withAnimation(Kit.snap) { pickDue.toggle() } } label: {
                        Label("Pick a day", systemImage: "calendar").font(.nx(.subheadline))
                    }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("panel-due-pick")
                }
            }
            if t.due == nil && pickDue {
                DatePicker("Deadline", selection: Binding(get: { Date() }, set: { store.setDue(t, Days.iso($0)); pickDue = false }),
                           displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().frame(maxWidth: 340)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            input($dueText, t.due == nil ? "fri, 12 nov, next week…" : "Change: fri, 12 nov…", id: "panel-due-in") {
                guard !dueText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                if let d = readDate(dueText, due: true) { store.setDue(t, d); dueText = ""; badDate = nil } else { badDate = "panel-due-in" }
            }
        }
    }

    private func planLabel(_ e: PlanEntry) -> String {
        let day = TimeWords.dayName(e.day, today: store.today)
        let d = day.prefix(1).uppercased() + day.dropFirst()
        return d + (e.time.flatMap { TodayPlan.clock($0) }.map { " " + TimeWords.clockAp($0) } ?? "")
    }

    @ViewBuilder
    private func planned(_ t: NexusTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowRow(spacing: 6) {
                ForEach(t.plan.sorted { $0.raw < $1.raw }, id: \.raw) { e in
                    HStack(spacing: 6) {
                        Text(planLabel(e)).foregroundStyle(e.day < store.today ? Kit.faint : Kit.ink)
                        Button { store.unplan(t, from: e.day) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Kit.faint) }
                            .buttonStyle(.plain).accessibilityLabel("Take off this day")
                    }
                    .font(.nx(.subheadline)).padding(.horizontal, 10).frame(height: 30)
                    .background(Kit.rests, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                if !t.plannedDays.contains(store.today) {
                    Button("Today") { store.plan(t, on: store.today) }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                }
                if !t.plannedDays.contains(Days.add(store.today, 1)) {
                    Button("Tomorrow") { store.plan(t, on: Days.add(store.today, 1)) }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                }
            }
            input($planText, "Add a day: today, thu 4pm…", id: "panel-plan-in") {
                guard !planText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                if let raw = readDate(planText, due: false), let e = PlanEntry(raw) {
                    store.setPlan(t, t.plan.filter { $0.day != e.day } + [e])
                    planText = ""; badDate = nil
                } else { badDate = "panel-plan-in" }
            }
        }
    }

    private static func minutes(_ s: String?) -> Int {
        var t = NexusTask(id: "x", title: "x", file: "", workstream: nil)
        t.est = s
        return TodayPlan.minutes(t)
    }

    private func option(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.nx(.subheadline, on ? .medium : .regular)).foregroundStyle(on ? Theme.accent : Kit.ink)
                .padding(.horizontal, 11).frame(height: 32)
                .background(on ? Kit.accentWash : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// a week or a month instead of a day (Sometime.swift): it waits in Today's This week fold until it gets a day
    private func sometime(_ t: NexusTask) -> some View {
        let choices = Sometime.choices(today: store.today)
        return FlowRow(spacing: 4) {
            ForEach(choices, id: \.value) { c in
                option(c.label, on: t.sometime == c.value) { store.setSometime(t, t.sometime == c.value ? nil : c.value) }
            }
            if let v = t.sometime, !choices.contains(where: { $0.value == v }), let i = Sometime.info(v, today: store.today) {
                option(i.label, on: true) { store.setSometime(t, nil) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-sometime")
    }

    private func estimate(_ t: NexusTask) -> some View {
        let cur = Self.minutes(t.est)
        return FlowRow(spacing: 4) {
            ForEach(Self.estimates, id: \.self) { e in
                let m = Self.minutes(e)
                option(TimeWords.dur(m), on: cur == m) { store.setEstimate(t, cur == m ? nil : e) }
            }
            if cur > 0 && !Self.estimates.contains(where: { Self.minutes($0) == cur }) {
                option(TimeWords.dur(cur), on: true) { store.setEstimate(t, nil) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-est")
    }

    private static let week = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    /// "Monday", "thu" → the short names the chips use, in the order written.
    private static func weekDays(_ on: [String]) -> [String] {
        var out: [String] = []
        for d in on {
            let short: String = String(d.lowercased().prefix(3))
            if week.contains(short) && !out.contains(short) { out.append(short) }
        }
        return out
    }

    /// How often, then (weekly) the days it falls on and (any) the day it ends, as the laptop's RepeatField; each change has Undo on the bar.
    private func repeats(_ t: NexusTask) -> some View {
        let freq = t.every?.freq ?? "never"
        let on = Self.weekDays(t.every?.on ?? [])
        let until = t.every?.until
        let put = { (f: String, days: [String], end: String?) in
            store.setRepeat(t, f == "never" ? nil : NexusCore.Repeat(freq: f, on: f == "week" ? Self.week.filter { days.contains($0) } : [], until: end))
        }
        return VStack(alignment: .leading, spacing: 6) {
            FlowRow(spacing: 4) {
                ForEach([("never", "Never"), ("day", "Daily"), ("weekdays", "Weekdays"), ("week", "Weekly")], id: \.0) { k, l in
                    option(l, on: freq == k) { if k != freq { put(k, on, k == "never" ? nil : until) } }
                        .accessibilityIdentifier("repeat-\(k)")
                }
            }
            if freq == "week" {
                HStack(spacing: 4) {
                    ForEach(Self.week, id: \.self) { d in
                        option(String(d.prefix(2)).capitalized, on: on.contains(d)) {
                            put("week", on.contains(d) ? on.filter { $0 != d } : on + [d], until)
                        }
                        .accessibilityIdentifier("repeat-on-\(d)")
                        .accessibilityAddTraits(on.contains(d) ? .isSelected : [])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("repeat-days")
            }
            if freq != "never" {
                if let u = until {
                    HStack(spacing: 6) {
                        Text("until \(Days.label(u))").font(.nx(.footnote)).foregroundStyle(Kit.ink)
                        Button { put(freq, on, nil) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint) }
                            .buttonStyle(.plain).accessibilityLabel("Keep repeating").accessibilityIdentifier("repeat-until-clear")
                    }
                    .accessibilityElement(children: .contain).accessibilityIdentifier("repeat-until")
                } else {
                    input($untilText, "Ends: 19 dec, end of term…", id: "repeat-until-in") {
                        guard !untilText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        if let d = readDate(untilText, due: true) { put(freq, on, String(d.prefix(10))); untilText = ""; badDate = nil }
                        else { badDate = "repeat-until-in" }
                    }
                }
            }
            if let r = t.every { Text(r.text).font(.nx(.footnote)).foregroundStyle(Kit.faint) }
            else if let raw = t.everyRaw { Text("As written: \(raw)").font(.nx(.footnote)).foregroundStyle(Kit.faint) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-repeat")
    }

    private func waiting(_ t: NexusTask) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Nobody. Type a name", text: $waitingText)
                .font(.nx(.subheadline)).focused($focus, equals: .waiting).submitLabel(.done).onSubmit { commit(.waiting, t) }
                .padding(.horizontal, 12).frame(height: 36)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityIdentifier("panel-wait")
            if let s = t.waitingSince { Text("since \(Days.label(s))").font(.nx(.footnote)).foregroundStyle(Kit.faint) }
            if t.waitingOn != nil, let r = WaitReplies.shared.byTask[t.id] { replied(t, r) }
        }
        .task(id: t.id) { if t.waitingOn != nil { await WaitReplies.shared.look() } }
    }

    /// The answer came (WaitReplies, the laptop's waitReplies): who, their line, Open it (the mail) and Stop waiting.
    private func replied(_ t: NexusTask, _ r: WaitReplies.Reply) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                (Text("\(r.from) replied").fontWeight(.semibold) + Text(r.line.isEmpty ? "" : ": \(r.line)"))
                    .font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(2)
            } icon: {
                Image(systemName: r.kind == "mail" ? "envelope" : "bubble.left").foregroundStyle(Theme.accent)
            }
            HStack(spacing: 8) {
                if let thread = r.thread {
                    Button("Open it") {
                        MailLinks.open(id: thread)
                        store.openTaskId = nil
                    }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("panel-replied-open")
                }
                Button("Stop waiting") {
                    waitingText = ""
                    store.setWaiting(t, on: nil, since: nil)
                    WaitReplies.shared.forget(t.id)
                }
                .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                .accessibilityIdentifier("panel-replied-stop")
            }
        }
        .padding(10)
        .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-replied")
    }

    /// Where the task came from (`source:`): a place in Nexus opens here (a board at its spot, a school's essays, a recording, an
    /// idea, the Calendar on an event's day, a file; NexusCore NexusLinkTarget), a web page or a mail in the browser.
    private func source(_ t: NexusTask, url u: String) -> some View {
        let target = NexusLinkTarget.read(u)
        let own = t.sourceLabel?.trimmingCharacters(in: .whitespaces) ?? ""
        let words: String = own.isEmpty ? (target?.words ?? (URL(string: u)?.host ?? u)) : own
        return Button {
            commitTitle(t); commitFields(t)
            guard let url = URL(string: u) else { return }
            // what only the laptop opens (a WhatsApp chat, a school mail) is said here, the panel left open, since nothing opens on
            // this device (closing it first took the words away with the panel's own Undo bar: train 4 runs 9-11)
            if let words = TaskDetailView.laptopOnly(target) { store.toast = .init(message: words); return }
            // a nexus:// link that names nothing it may open (a file outside the data folder) opens nothing, as on the laptop
            if target != nil { WindowRouter.shared.link = url; store.openTaskId = nil }
            // an email: the conversation in Mail (Gmail on the web only when Mail isn't set up), the panel out of its way
            else if MailLinks.open(url) { store.openTaskId = nil }
            else if url.scheme != "nexus" { openURL(url) }
        } label: {
            Label(words, systemImage: GmailLink.thread(u) != nil ? "envelope" : TaskDetailView.sourceIcon(target)).lineLimit(1)
        }
        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
        .accessibilityIdentifier("panel-source")
        .accessibilityValue(GmailLink.thread(u) != nil ? "mail" : "")
    }

    /// A school's decision step, as the laptop's task panel has it: a word to the counsellor gets Draft it (Claude opens with the
    /// ask filled in, his to send and edit; Nexus sends nothing), the letter of continued interest gets Since you applied (the
    /// school's page at its facts, while it is deferred or waitlisted).
    @ViewBuilder
    private func decisionStep(_ t: NexusTask) -> some View {
        if !t.done, let ws = t.workstream {
            if AppsDraft.drafts(step: t.step) {
                HStack(spacing: 10) {
                    Button {
                        commitTitle(t); commitFields(t)
                        store.openTaskId = nil
                        // Claude comes once the panel has gone (two sheets at once on the iPhone: the second never shows)
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(450))
                            CounsellorDraft.open(t, store: store)
                        }
                    } label: { Label("Draft it", systemImage: "square.and.pencil") }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityIdentifier("panel-draft-voice")
                    Text("an email for you to edit and send").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            } else if t.step == "loci", AppsDraft.letter(step: t.step, result: schoolResult(ws)) {
                HStack(spacing: 10) {
                    Button {
                        commitTitle(t); commitFields(t)
                        AppsData.shared.sinceFor = ws
                        store.openTaskId = nil
                        WindowRouter.shared.link = URL(string: "nexus://school/\(ws)")
                    } label: { Label("Since you applied", systemImage: "graduationcap") }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityIdentifier("panel-since")
                    Text("what's new since you applied, for the letter you write").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            }
        }
    }

    private func schoolResult(_ ws: String) -> String? {
        guard let s = AppsData.shared.model(store).school(ws) else { return nil }
        return AppsResults.decision(s.raw)?.result
    }

    static func sourceIcon(_ target: NexusLinkTarget?) -> String {
        switch target {
        case .board?: return "rectangle.and.pencil.and.ellipsis"
        case .recording?: return "mic"
        case .idea?: return "lightbulb"
        case .school?: return "graduationcap"
        case .whatsapp?: return "bubble.left"
        case .schoolMail?: return "envelope"
        case .calendar?, .dayPage?: return "calendar"
        case .card?: return "note.text"
        case .file?: return "doc"
        case .design?: return "rectangle.on.rectangle.angled"
        case .task?, .subject?, .project?, .place?: return "arrow.up.right.square"
        case nil: return "globe"
        }
    }

    /// The words for a From that only the laptop opens (RootView.openLink says the same for such a link from outside the app).
    static func laptopOnly(_ target: NexusLinkTarget?) -> String? {
        switch target {
        case .whatsapp?: return "WhatsApp chats open in Nexus on the laptop."
        case .schoolMail?: return "School mail opens in Nexus on the laptop."
        default: return nil
        }
    }

    private func tagsField(_ t: NexusTask) -> some View {
        FlowRow(spacing: 6) {
            ForEach(t.tags, id: \.self) { g in
                HStack(spacing: 6) {
                    Text("#" + g)
                    Button { store.setTags(t, t.tags.filter { $0 != g }) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Kit.faint) }
                        .buttonStyle(.plain).accessibilityLabel("Remove \(g)")
                }
                .font(.nx(.subheadline)).padding(.horizontal, 10).frame(height: 30)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            TextField("+ tag", text: $tagText)
                .font(.nx(.subheadline)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.done)
                .onSubmit {
                    let g = tagText.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).split(separator: " ").joined(separator: "-")
                    tagText = ""
                    if !g.isEmpty && !t.tags.contains(g) { store.setTags(t, t.tags + [g]) }
                }
                .padding(.horizontal, 10).frame(width: 120, height: 30)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityIdentifier("panel-tag")
        }
    }

    private func someday(_ t: NexusTask) -> some View {
        HStack(spacing: 10) {
            Toggle("Someday", isOn: Binding(get: { t.ownSomeday }, set: { store.setSomeday(t, $0) }))
                .labelsHidden().tint(Theme.accent).fixedSize()
                .accessibilityIdentifier("panel-someday")
            Text(t.ownSomeday ? "Parked: off Today, the Planner and the other lenses" : "Park it out of the way")
                .font(.nx(.footnote)).foregroundStyle(Kit.faint)
        }
    }

    // MARK: subtasks, notes, the file

    private func subtasks(_ t: NexusTask) -> some View {
        let kids = store.snapshot.children(of: t)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Subtasks").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                if !kids.isEmpty { Text("\(kids.filter(\.done).count) of \(kids.count) done").font(.nx(.subheadline)).foregroundStyle(Kit.faint) }
            }
            Rectangle().fill(Kit.line).frame(height: 1)
            PanelChecklist(task: t)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-subtasks")
    }

    private func notes(_ t: NexusTask, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            // the task's notes board (TaskNotesBoard.swift), the same one the laptop's task panel shows; the text note beside it
            if editable || t.board != nil { TaskNotesBoardCard(task: t) }
            // the one text part (RichTextField), as the laptop's task panel: saved when typing ends, as the other fields are
            RichTextField(text: $noteText,
                          placeholder: t.board == nil ? "Anything worth remembering: links, what the teacher said, page numbers." : "A quick line: it goes onto the board when the laptop next opens this task.",
                          minHeight: 90, editable: editable, id: "panel-note") { on in
                noteTyping = on
                if !on, let now = store.task(taskId) { commit(.note, now) }
            }
            .padding(10)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func foot(_ t: NexusTask, editable: Bool) -> some View {
        HStack(spacing: 10) {
            Label(t.file + (t.added.map { " · added " + Days.label(String($0.prefix(10))) } ?? ""), systemImage: "doc")
                .font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if editable {
                if sure {
                    Button("Keep") { withAnimation(Kit.snap) { sure = false } }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    Button("Delete it") { store.delete(t); close() }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true)).foregroundStyle(Theme.late)
                        .accessibilityIdentifier("panel-delete-yes")
                } else {
                    Button("Delete") { withAnimation(Kit.snap) { sure = true } }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                        .accessibilityIdentifier("panel-delete")
                }
            }
        }
        .padding(.top, 10)
        .overlay(alignment: .top) { Rectangle().fill(Kit.line).frame(height: 1) }
    }

    // MARK: saving the typed fields

    /// The text fields from the file (when the task changed and nothing is being typed).
    private func fill(_ t: NexusTask) {
        waitingText = t.waitingOn ?? ""
        noteText = (t.note ?? "").trimmingCharacters(in: .newlines)
    }

    /// Saves one text field if it changed.
    private func commit(_ f: Field, _ t: NexusTask) {
        guard store.canEdit(t) else { return }
        switch f {
        case .waiting:
            let w = waitingText.trimmingCharacters(in: .whitespacesAndNewlines)
            if w != (t.waitingOn ?? "") { store.setWaiting(t, on: w.isEmpty ? nil : w, since: w.isEmpty ? nil : (t.waitingSince ?? store.today)) }
        case .note:
            let n = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
            if n != (t.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines) { store.setNote(t, n) }
        }
    }

    private func commitFields(_ t: NexusTask) {
        for f in [Field.waiting, .note] {
            if let now = store.task(taskId) { commit(f, now) } else { commit(f, t) }
        }
    }

    private func commitTitle(_ t: NexusTask) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty, clean != t.title, store.canEdit(t) { store.setTitle(t, clean) }
    }
}

/// An exam's room and when, at the top of its task (Dec 11 2026: his Econ room was only on the paper day card), and on his own
/// "<Subject> final exam" beside it; the room is typed here too and saved on the exam (the laptop's panel-exam, TaskPanel.tsx).
struct ExamWhere: View {
    @Environment(NexusStore.self) private var store
    let r: JSONValue
    let editable: Bool
    @State private var room = ""
    @FocusState private var typing: Bool

    var body: some View {
        let wsId = r["ws"]?["id"]?.string
        let color = store.color(workstream: wsId)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(color)
                Text("Room").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                TextField("Which room? Type it", text: $room)
                    .font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit { save() }
                    .disabled(!editable)
                    .accessibilityIdentifier("panel-exam-room")
            }
            if let time = r["time"]?.string {
                Text(when(time))
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("panel-exam-when")
            }
            if let bring = r["bringBy"]?.string {
                Text("Bring: \(bring)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-exam")
        .onAppear { room = r["room"]?.string ?? "" }
        .onChange(of: r["room"]?.string) { _, new in if !typing { room = new ?? "" } }
        .onChange(of: typing) { _, now in if !now { save() } }
    }

    /// "Fri 11 Dec, 11:30 · leave by 10:45"
    private func when(_ time: String) -> String {
        let day: String = TimeWords.dayName(r["date"]?.string ?? "", today: store.today)
        var line: String = "\(day), \(time)"
        if let leave = r["leaveBy"]?.string { line += " · leave by \(leave)" }
        return line
    }

    private func save() {
        let now = room.trimmingCharacters(in: .whitespaces)
        guard now != (r["room"]?.string ?? ""), let id = r["id"]?.string, let ws = r["ws"]?["id"]?.string, let date = r["date"]?.string else { return }
        let args: [(String, JSONValue)] = [("subject", .string(ws)), ("id", .string(id)), ("date", .string(date)),
                                           ("time", .string(r["time"]?.string ?? "")), ("paper", .string(r["paper"]?.string ?? "")), ("room", .string(now))]
        Task { _ = await DayLibrary.shared.write("examSet", args, store: store) }
    }
}
