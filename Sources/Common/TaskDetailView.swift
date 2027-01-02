import SwiftUI
import NexusCore

/// The opened task (the laptop's TaskPanel.tsx): its subject (a menu that moves it), Also in, ★, ⋯ and close on one line; the title;
/// Start, Done and Help me; its facts as quiet lines that open their editor in place (TaskFactLines.swift); then its steps, notes and
/// what goes with it. ⋯ holds Open as, Delete and the file it is kept in. Every change is saved at once (Undo on the bar for each).
/// Not the kit's `Detail`: the title is typed in here, and in the list the panel is as tall as it is, in the list's own scroll.
struct TaskDetailView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.space) private var space
    let taskId: String
    /// shown inside something else (the drawer, Dec 19 2026) rather than as a sheet: Close and Delete call this instead
    var onClose: (() -> Void)? = nil
    /// where it shows, his pick (Open as, TaskOpen.swift), which its ⋯ then offers to change; nil (the drawer, a place's own sheet)
    /// offers none
    var place: TaskOpenAs? = nil
    private func close() { if let onClose { onClose() } else { dismiss() } }

    @State private var title = ""
    @FocusState private var titleFocused: Bool
    @State private var waitingText = ""
    @State private var noteText = ""
    @State private var sure = false
    @FocusState private var focus: Field?
    /// typing in the note (the rich text box isn't a SwiftUI field, so it isn't in `focus`)
    @State private var noteTyping = false
    @Environment(\.scenePhase) private var phase

    enum Field { case waiting, note }
    static let estimates = ["15m", "30m", "45m", "1h", "1h30m", "2h", "3h"]

    var body: some View {
        if place == .inline { inList } else { standing }
    }

    /// Opened in the list (Open as), under its own row.
    private var inList: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let t = store.task(taskId) {
                watched(VStack(alignment: .leading, spacing: 0) {
                    bar(t)
                    parts(t).padding(.bottom, space.colPad)
                }, t)
            } else {
                HStack {
                    Text("This task is gone: it was removed or moved since.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    Spacer(minLength: 8)
                    closeButton
                }
                .padding(.horizontal, space.colPad).padding(.vertical, 8)
            }
        }
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(store.task(taskId).map { store.color($0) }?.opacity(0.45) ?? Kit.line, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task-inline")
    }

    /// Beside the screen, over it, full screen or in the drawer: its head stays, the rest is one scroll. No navigation bar of its own:
    /// beside the screen that bar was the screen's.
    private var standing: some View {
        VStack(spacing: 0) {
            if let t = store.task(taskId) {
                watched(VStack(spacing: 0) {
                    bar(t)
                    ScrollView { parts(t).padding(.top, 2).padding(.bottom, space.partGap + (Device.isPhone ? 0 : 56)) }
                        .scrollDismissesKeyboard(.interactively)
                }, t)
            } else {
                HStack { Spacer(); closeButton }.padding(.horizontal, space.colPad)
                EmptyNote(title: "This task is gone", detail: "It was removed or moved since.", icon: "questionmark.circle")
                Spacer(minLength: 0)
            }
        }
        .padding(.top, place == .side ? 0 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Kit.page.ignoresSafeArea())
        // its own Undo bar: the window's sits under this sheet, and a tap there closes the sheet instead (train 3, Dec 6 2026);
        // beside the screen the window's own bar is in view. While this one stands the window's stays away (SheetUndoBar): on the iPad
        // both showed, one under the other, and the lower one's × closed the task (Dec 28 2026)
        .modifier(SheetUndoBar(beside: place == .side))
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

    // MARK: the head

    /// Its subject, Also in, ★, ⋯ and close; under them, once Delete was pressed, whether he means it (up here, so it is in sight
    /// however far the panel is scrolled).
    private func bar(_ t: NexusTask) -> some View {
        let editable = store.canEdit(t)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                subject(t).disabled(!editable)
                if editable, t.also.isEmpty, t.workstream != nil, t.parent == nil { alsoAdd(t, words: "Also in") }
                Spacer(minLength: 4)
                Button { store.setKey(t, !t.key) } label: { icon(t.key ? "star.fill" : "star", t.key ? Theme.key : Kit.muted) }
                    .buttonStyle(.plain).hoverEffect()
                    .disabled(!editable)
                    .accessibilityLabel(t.key ? "Not a key date" : "Key date")
                    .accessibilityIdentifier("panel-star")
                moreMenu(t, editable: editable)
                closeButton.padding(.trailing, -9)
            }
            .frame(minHeight: space.row)
            if sure {
                HStack(spacing: 8) {
                    Text("Delete this task?").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 4)
                    Button { withAnimation(Kit.snap) { sure = false } } label: { Text("Keep").frame(minHeight: space.tap) }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                        .accessibilityIdentifier("panel-delete-no")
                    Button { store.delete(t); close() } label: { Text("Delete it").foregroundStyle(Theme.late).frame(minHeight: space.tap) }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityIdentifier("panel-delete-yes")
                }
                .padding(.bottom, 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("panel-sure")
            }
        }
        .padding(.horizontal, space.colPad)
    }

    private func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.nx(.callout, .medium)).foregroundStyle(color)
            .frame(width: space.tap, height: space.tap).contentShape(Rectangle())
    }

    @ViewBuilder private var closeButton: some View {
        let fold = place == .inline
        let button = Button { keepTyped(); close() } label: { icon(fold ? "chevron.up" : "xmark", Kit.muted) }
            .buttonStyle(.plain).hoverEffect()
            .accessibilityLabel(fold ? "Fold it" : "Close")
            .accessibilityIdentifier(fold ? "panel-fold" : "panel-close")
        if fold { button } else { button.keyboardShortcut(.cancelAction) }
    }

    /// Open as, Delete, and the file it is kept in. A menu's rows can lose their ids on iOS: UI tests go by the id, then the words
    /// (UITests/Support/TaskPanel.swift).
    private func moreMenu(_ t: NexusTask, editable: Bool) -> some View {
        Menu {
            if place != nil { OpenAsItems(taskId: taskId) }
            if editable {
                Section {
                    Button(role: .destructive) { withAnimation(Kit.snap) { sure = true } } label: { Label("Delete…", systemImage: "trash") }
                        .accessibilityIdentifier("panel-delete")
                }
            }
            Section { Text((t.added.map { "Added " + Days.label(String($0.prefix(10))) + " · " } ?? "") + t.file) }
        } label: { icon("ellipsis", Kit.muted) }
            .buttonStyle(.plain).hoverEffect()
            .accessibilityLabel("More")
            .accessibilityIdentifier("open-as")
    }

    private func subject(_ t: NexusTask) -> some View {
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
            HStack(spacing: 7) {
                SubjectDot(color: store.color(t))
                Text(store.workstreamName(t)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
            }
            .frame(minHeight: space.tap).contentShape(Rectangle())
        }
        .accessibilityIdentifier("panel-ws")
    }

    /// One task, several places (Dec 2026, the laptop's panel Also in): the other places it shows in, each with × to take it off,
    /// and + to add one. It still lives in its own place.
    private func alsoRow(_ t: NexusTask, editable: Bool) -> some View {
        FlowRow(spacing: 6) {
            ForEach(t.also.compactMap { store.workstream($0) }, id: \.id) { w in
                let c = store.color(workstream: w.id)
                HStack(spacing: 5) {
                    SubjectDot(color: c, size: 6)
                    Text(w.name).font(.nx(.footnote)).foregroundStyle(c).lineLimit(1)
                    if editable {
                        Button { store.setAlso(t, t.also.filter { $0 != w.id }) } label: {
                            Image(systemName: "xmark").font(.nx(.caption2, .semibold)).frame(width: space.tap, height: space.tap).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).foregroundStyle(Kit.muted).accessibilityLabel("Not in \(w.name)")
                    }
                }
                .padding(.leading, 10).padding(.trailing, editable ? 0 : 10)
                .frame(minHeight: space.tap)
                .overlay(Capsule().stroke(c.opacity(0.35)))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("panel-also-place")
            }
            if editable { alsoAdd(t, words: nil) }
        }
    }

    private func alsoAdd(_ t: NexusTask, words: String?) -> some View {
        Menu {
            Section("Also show in") {
                ForEach(store.snapshot.groups) { g in
                    ForEach(store.snapshot.workstreams(in: g).filter { !$0.parked && !$0.finished && $0.id != t.workstream && !t.also.contains($0.id) }) { w in
                        Button(w.name) { store.setAlso(t, t.also + [w.id]) }.accessibilityIdentifier("also-\(w.id)")
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus").font(.nx(.caption, .medium))
                if let words { Text(words).lineLimit(1).fixedSize() }
            }
            .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            .padding(.horizontal, 8).frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle())
        }
        .accessibilityLabel("Also in")
        .accessibilityIdentifier("panel-also-add")
    }

    // MARK: the parts

    private func parts(_ t: NexusTask) -> some View {
        let editable = store.canEdit(t)
        return VStack(alignment: .leading, spacing: space.partGap) {
            VStack(alignment: .leading, spacing: 12) {
                if !editable { locked(t) }
                titled(t, editable: editable)
                actions(t, editable: editable)
                said(t)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let r = ExamRoom.row(for: t, in: DayLibrary.shared.finals) { ExamWhere(r: r, editable: editable) }
                decisionStep(t)
                TaskFactLines(task: t, editable: editable, waiting: $waitingText, focus: $focus, save: keepTyped)
            }
            subtasks(t)
            notes(t, editable: editable)
            goesWith(t)
            // what else in Nexus it is linked to (Ideas/BrainLinked.swift); its subject is on top already
            LinkedRows(task: t.id, skipTypes: ["part of"])
            TaskActivitySection(task: t) // what happened to it (TaskActivitySection.swift)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, space.colPad)
    }

    @ViewBuilder private func locked(_ t: NexusTask) -> some View {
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

    /// The other places it shows in, its parents, and the title.
    private func titled(_ t: NexusTask, editable: Bool) -> some View {
        let parents = store.snapshot.ancestors(of: t)
        return VStack(alignment: .leading, spacing: 6) {
            if !t.also.isEmpty, t.workstream != nil, t.parent == nil { alsoRow(t, editable: editable) }
            if !parents.isEmpty {
                FlowRow(spacing: 4) {
                    ForEach(parents) { p in
                        Button { store.open(p) } label: { Text(p.text + " ›").lineLimit(1).frame(minHeight: space.tap).contentShape(Rectangle()) }
                            .font(.nx(.footnote)).foregroundStyle(Kit.muted).buttonStyle(.plain)
                    }
                }
            }
            TextField("Title", text: $title, axis: .vertical)
                .font(.nx(size: 22, .semibold, display: true))
                .foregroundStyle(Kit.ink)
                .focused($titleFocused)
                .submitLabel(.done)
                .onSubmit { commitTitle(t) }
                .disabled(!editable)
                .accessibilityIdentifier("panel-title")
        }
    }

    /// Start (or the running clock, which stops it), Done and Help me: one main button.
    private func actions(_ t: NexusTask, editable: Bool) -> some View {
        let tracker = TimeTracker.shared
        let mine = tracker.running.first { $0.task == t.id }
        let done = t.isDone(on: store.today)
        let canTime = t.hasId && store.snapshot.readOnlyReason == nil
        return VStack(alignment: .leading, spacing: 6) {
            FlowRow(spacing: 8) {
                if let mine {
                    Button { tracker.stop(store: store) } label: {
                        HStack(spacing: 6) { Image(systemName: "stop.fill").imageScale(.small); TimerClock(entry: mine) }
                            .lineLimit(1).fixedSize().frame(minHeight: space.tap)
                    }
                    .buttonStyle(KitButtonStyle(kind: .primary))
                    .accessibilityHint("Stops the timer")
                    .accessibilityIdentifier("task-timer")
                } else if !done {
                    Button { tracker.start(t, store: store) } label: { Label("Start", systemImage: "play").frame(minHeight: space.tap) }
                        .buttonStyle(KitButtonStyle(kind: .primary))
                        .disabled(!canTime).opacity(canTime ? 1 : 0.5)
                        .accessibilityHint("Starts its timer")
                        .accessibilityIdentifier("task-timer")
                }
                Button { withAnimation(.snappy) { store.toggleDone(t) } } label: {
                    Label("Done", systemImage: done ? "checkmark.circle.fill" : "checkmark")
                        .foregroundStyle(done ? Theme.accent : Kit.ink).frame(minHeight: space.tap)
                }
                .buttonStyle(KitButtonStyle(kind: .tone))
                .disabled(!editable).opacity(editable ? 1 : 0.5)
                .accessibilityAddTraits(done ? .isSelected : [])
                .accessibilityHint(done ? "Not done after all" : "Ticks it off")
                .accessibilityIdentifier("panel-tick")
                askClaude(t)
            }
            if mine == nil, !done, let other = tracker.current {
                Text("A timer runs on “\(tracker.title(other, in: store.snapshot))”: starting this one stops it.")
                    .font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
        }
    }

    /// the laptop's "drag a task onto Claude": the conversation, told which task this is
    private func askClaude(_ t: NexusTask) -> some View {
        Button {
            keepTyped()
            let looking = "the task “\(t.text)” (id \(t.id) in \(t.file))"
            close()
            DispatchQueue.main.asyncAfter(deadline: .now() + (Device.isPhone ? 0.45 : 0.1)) { ClaudeChatSession.open(looking: looking) }
        } label: {
            Label("Help me", systemImage: "sparkles").frame(minHeight: space.tap)
        }
        .buttonStyle(KitButtonStyle(kind: .plain))
        .accessibilityHint("Asks Claude about this task")
        .accessibilityIdentifier("task-ask-claude")
    }

    /// Who added it, when it isn't his own, and the day it was done.
    @ViewBuilder private func said(_ t: NexusTask) -> some View {
        if let by = t.by {
            Label(ClaudeAsks.addedByLong(by), systemImage: "sparkles")
                .font(.nx(.footnote)).foregroundStyle(Theme.claude)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ClaudeAsks.addedByLong(by))
                .accessibilityIdentifier("panel-by")
        }
        if t.done, let d = t.doneOn {
            Text("Done " + TimeWords.dayName(String(d.prefix(10)), today: store.today)).font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent)
        }
    }

    /// A school's decision step, as the laptop's task panel has it: a word to the counsellor gets Draft it (Claude opens with the
    /// ask filled in, his to send and edit; Nexus sends nothing), the letter of continued interest gets Since you applied (the
    /// school's page at its facts, while it is deferred or waitlisted).
    @ViewBuilder
    private func decisionStep(_ t: NexusTask) -> some View {
        if !t.done, let ws = t.workstream {
            if AppsDraft.drafts(step: t.step) {
                FactRow("Decision") { VStack(alignment: .leading, spacing: 4) {
                    Button {
                        keepTyped()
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
                } }
            } else if t.step == "loci", AppsDraft.letter(step: t.step, result: schoolResult(ws)) {
                FactRow("Decision") { VStack(alignment: .leading, spacing: 4) {
                    Button {
                        keepTyped()
                        AppsData.shared.sinceFor = ws
                        store.openTaskId = nil
                        WindowRouter.shared.link = URL(string: "nexus://school/\(ws)")
                    } label: { Label("Since you applied", systemImage: "graduationcap") }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityIdentifier("panel-since")
                    Text("what's new since you applied, for the letter you write").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                } }
            }
        }
    }

    private func schoolResult(_ ws: String) -> String? {
        guard let s = AppsData.shared.model(store).school(ws) else { return nil }
        return AppsResults.decision(s.raw)?.result
    }

    // MARK: steps, notes, files

    private func heading(_ name: String) -> some View {
        Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
    }

    private func subtasks(_ t: NexusTask) -> some View {
        let kids = store.snapshot.children(of: t)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                heading("Steps")
                if !kids.isEmpty { Text("\(kids.filter(\.done).count) of \(kids.count) done").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            }
            PanelChecklist(task: t)
            // a trip's packing list: back to the trip's page
            if let trip = TripsModel.shared.trip(packedBy: t.id) { TripWayBack(trip: trip) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel-subtasks")
    }

    private func notes(_ t: NexusTask, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Notes")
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

    @ViewBuilder private func goesWith(_ t: NexusTask) -> some View {
        let files = store.files(of: t)
        if !files.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                heading("Goes with")
                FlowRow(spacing: 8) {
                    TaskFileChips(files: files)
                    if let pdf = files.first(where: { $0.kind == "pdf" }) {
                        Button { keepTyped(); store.writeOn(pdf: pdf.path) } label: {
                            Label("Write on it", systemImage: "pencil.and.scribble").frame(minHeight: space.tap)
                        }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityIdentifier("panel-write-on")
                    }
                }
            }
        }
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
    @Environment(\.space) private var space
    @State private var room = ""
    @FocusState private var typing: Bool

    var body: some View {
        FactRow("Room") {
            VStack(alignment: .leading, spacing: 3) {
                TextField("Which room? Type it", text: $room)
                    .font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit { save() }
                    .disabled(!editable)
                    .frame(minHeight: space.tap)
                    .accessibilityIdentifier("panel-exam-room")
                if let time = r["time"]?.string {
                    Text(when(time)).accessibilityIdentifier("panel-exam-when")
                }
                if let bring = r["bringBy"]?.string {
                    Text("Bring: \(bring)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            }
            .padding(.bottom, 6)
        }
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
