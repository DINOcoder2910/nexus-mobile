import SwiftUI
import NexusCore

/// Sticky notes on the iPad and iPhone: the same notes as the laptop's desktop sticky notes (nexus `desktop/src/widget/Sticky.tsx`,
/// backend `stickies.rs`, Dec 21 2026), one `sticky/<id>.md` each, so a note written on the laptop's desktop is here and one
/// written here is there. A wall of coloured notes, newest first; a tap opens one to write in (it saves as you type), + makes a
/// new one, the dots change its colour, Delete goes at once with Undo.
struct StickyNotesView: View {
    @Environment(NexusStore.self) private var store
    @State private var notes: [StickyNotes.Note] = []
    @State private var open: StickyNotes.Note?
    @State private var deleted: (note: StickyNotes.Note, at: Date)?

    private var canWrite: Bool { store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil }

    var body: some View {
        ScrollView {
            if notes.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "note.text").font(.system(size: 34)).foregroundStyle(Kit.muted)
                    Text("No sticky notes yet").font(.nx(.headline))
                    Text("Make one here, or with New sticky note on your laptop: they're the same notes.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted).multilineTextAlignment(.center)
                    if canWrite {
                        Button("New sticky note") { add() }.buttonStyle(.kitPrimary).accessibilityIdentifier("sticky-empty-new")
                    }
                }
                .padding(40)
                .frame(maxWidth: .infinity)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 260), spacing: 14)], spacing: 14) {
                ForEach(notes) { n in
                    Button { open = n } label: { StickyCard(note: n) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("sticky-card")
                        .contextMenu {
                            ForEach(StickyNotes.colors, id: \.self) { c in
                                Button(c.capitalized) { save(n, color: c) }
                            }
                            Button("Delete", role: .destructive) { delete(n) }
                        }
                }
            }
            .padding(16)
        }
        .background(Kit.page)
        .navigationTitle("Sticky notes")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { add() } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New sticky note")
                    .accessibilityIdentifier("sticky-new")
                    .disabled(!canWrite)
            }
        }
        .overlay(alignment: .bottom) {
            if let d = deleted {
                HStack(spacing: 12) {
                    Text("Note deleted").font(.nx(.callout))
                    Button("Undo") { undo(d.note) }.font(.nx(.callout).weight(.semibold)).accessibilityIdentifier("sticky-undo")
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(item: $open, onDismiss: load) { n in
            StickyEditor(note: n, canWrite: canWrite, onDelete: { delete($0) }) { text, color in
                write(n.id, text: text, color: color)
            }
        }
        .task(id: store.snapshot.loadedAt) { load() }
    }

    private func load() {
        notes = StickyNotes.load(store.folder, read: FolderAccess.read)
    }

    private func url(_ id: String) -> URL { store.folder.appendingPathComponent(StickyNotes.path(id)) }

    private func write(_ id: String, text: String, color: String) {
        guard canWrite, StickyNotes.isSafeId(id) else { return }
        try? FolderAccess.write(url(id), StickyNotes.render(color: color, text: text))
        store.didWrite(touched: [StickyNotes.path(id)])
    }

    private func save(_ n: StickyNotes.Note, color: String) {
        write(n.id, text: n.text, color: color)
        load()
    }

    private func add() {
        guard canWrite else { return }
        let n = StickyNotes.Note(id: StickyNotes.newId(), text: "", color: "yellow", at: Date())
        write(n.id, text: "", color: n.color)
        load()
        open = n
    }

    private func delete(_ n: StickyNotes.Note) {
        guard canWrite else { return }
        try? FileManager.default.removeItem(at: url(n.id))
        store.didWrite(listChanged: true, touched: [StickyNotes.path(n.id)])
        open = nil
        withAnimation(Kit.snap) { deleted = (n, Date()) }
        load()
        let at = deleted?.at
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if deleted?.at == at { withAnimation(Kit.snap) { deleted = nil } } }
    }

    private func undo(_ n: StickyNotes.Note) {
        write(n.id, text: n.text, color: n.color)
        withAnimation(Kit.snap) { deleted = nil }
        load()
    }
}

/// A note's paper and ink, as the laptop's widget.css (light and dark).
enum StickyPaper {
    static func paper(_ c: String) -> Color {
        switch c {
        case "blue": return Theme.dynamic(light: "#D3EBFF", dark: "#1F3A52")
        case "green": return Theme.dynamic(light: "#D8F5C9", dark: "#24402A")
        case "pink": return Theme.dynamic(light: "#FFD9E6", dark: "#4F2636")
        case "purple": return Theme.dynamic(light: "#E7DCFF", dark: "#372B57")
        case "grey": return Theme.dynamic(light: "#ECECE7", dark: "#2C2C2A")
        default: return Theme.dynamic(light: "#FFF4A8", dark: "#4A4422")
        }
    }
    static func strip(_ c: String) -> Color {
        switch c {
        case "blue": return Theme.dynamic(light: "#B7DCFB", dark: "#284865")
        case "green": return Theme.dynamic(light: "#BDE9A8", dark: "#2E4F35")
        case "pink": return Theme.dynamic(light: "#FCC1D5", dark: "#612F43")
        case "purple": return Theme.dynamic(light: "#D4C4FB", dark: "#43356A")
        case "grey": return Theme.dynamic(light: "#DCDCD5", dark: "#383835")
        default: return Theme.dynamic(light: "#F7E57A", dark: "#5A5229")
        }
    }
    static func ink(_ c: String) -> Color {
        switch c {
        case "blue": return Theme.dynamic(light: "#2B2A20", dark: "#DCEEFF")
        case "green": return Theme.dynamic(light: "#2B2A20", dark: "#DDF5D2")
        case "pink": return Theme.dynamic(light: "#2B2A20", dark: "#FFDDE8")
        case "purple": return Theme.dynamic(light: "#2B2A20", dark: "#E9E0FF")
        case "grey": return Theme.dynamic(light: "#2B2A20", dark: "#EDEDEA")
        default: return Theme.dynamic(light: "#2B2A20", dark: "#F5EDC6")
        }
    }
    /// the swatch, as the laptop's colour dots
    static func dot(_ c: String) -> Color {
        switch c {
        case "blue": return Color(uiColor: Theme.uiColor("#7DBEF5"))
        case "green": return Color(uiColor: Theme.uiColor("#8FD873"))
        case "pink": return Color(uiColor: Theme.uiColor("#F79AB9"))
        case "purple": return Color(uiColor: Theme.uiColor("#B39AF2"))
        case "grey": return Color(uiColor: Theme.uiColor("#BDBDB5"))
        default: return Color(uiColor: Theme.uiColor("#FFE45C"))
        }
    }
}

/// One note on the wall: its strip and its words.
private struct StickyCard: View {
    let note: StickyNotes.Note
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StickyPaper.strip(note.color).frame(height: 14)
            Group {
                if note.text.isEmpty {
                    Text("Empty note").font(.nx(.callout)).foregroundStyle(StickyPaper.ink(note.color).opacity(0.5))
                } else {
                    StickyWords(text: note.text, color: note.color, limit: 9)
                }
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(12)
        }
        .frame(height: 170)
        .background(StickyPaper.paper(note.color))
        .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .shadow(color: .black.opacity(0.10), radius: 6, y: 2)
    }
}

/// A note's words with their formatting, as the laptop's sticky note shows them (its rich text is markdown in the file): headings,
/// lists, bold and links. `onTick`: its tick boxes can be pressed. A line that is only a task's link is that task's own row, live
/// (Dec 23 2026); `onOpen` opens it (without it the row only shows, as on the wall, where a tap opens the note).
private struct StickyWords: View {
    @Environment(NexusStore.self) private var store
    let text: String
    let color: String
    var limit: Int?
    var onTick: ((Int) -> Void)?
    var onOpen: ((NexusTask) -> Void)?
    /// a tap on a line's words
    var onWrite: (() -> Void)?

    var body: some View {
        let all = StickyNotes.lines(text)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(limit.map { Array(all.prefix($0)) } ?? all) { l in line(l) }
        }
        .foregroundStyle(StickyPaper.ink(color))
        .tint(StickyPaper.ink(color))
        .multilineTextAlignment(.leading)
    }

    /// A line of words takes its own taps: left to the note behind them, a tap on the words over a task went to the task's small ring
    /// and ticked it (Dec 25 2026, StickyNotesPadTests).
    @ViewBuilder private func line(_ l: StickyNotes.Line) -> some View {
        if let onWrite, !ticks(l) {
            row(l).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture(perform: onWrite)
        } else {
            row(l)
        }
    }

    /// a line with something of its own to press: a tap beside its small box still ticks it
    private func ticks(_ l: StickyNotes.Line) -> Bool {
        switch l.kind {
        case .task, .check: true
        default: false
        }
    }

    @ViewBuilder private func row(_ l: StickyNotes.Line) -> some View {
        let inset = CGFloat(l.level) * 16
        switch l.kind {
        case .rule:
            Rectangle().fill(StickyPaper.ink(color).opacity(0.25)).frame(height: 1).padding(.vertical, 4)
        case .heading(let n):
            words(l).font(.nx(n <= 1 ? .title3 : .headline))
        case .task(let id):
            if let t = store.task(id) {
                TaskRow(task: t, showCrumb: false, compact: true, onTap: { onOpen?(t) }, tickId: "sticky-task-tick", tickReach: 2, testId: "sticky-task")
                    .allowsHitTesting(onOpen != nil)
            } else {
                Text(l.words).font(.nx(.callout)).opacity(0.5).accessibilityIdentifier("sticky-task-gone")
            }
        case .quote:
            words(l).font(.nx(.callout)).opacity(0.8).padding(.leading, 10)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 7) { Text("•"); words(l) }.font(.nx(.callout)).padding(.leading, inset)
        case .number(let n):
            HStack(alignment: .firstTextBaseline, spacing: 5) { Text(n).monospacedDigit(); words(l) }.font(.nx(.callout)).padding(.leading, inset)
        case .check(let done):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if let onTick {
                    Button { onTick(l.id) } label: { box(done) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(l.words)
                        .accessibilityValue(done ? "Done" : "Not done")
                        .accessibilityIdentifier("sticky-box-\(l.id)")
                } else {
                    box(done)
                }
                words(l).strikethrough(done).opacity(done ? 0.6 : 1)
            }
            .font(.nx(.callout))
            .padding(.leading, inset)
        case .body:
            words(l).font(.nx(.callout))
        }
    }

    private func box(_ done: Bool) -> some View { Image(systemName: done ? "checkmark.square.fill" : "square") }

    private func words(_ l: StickyNotes.Line) -> Text {
        if l.words.isEmpty { return Text(" ") }
        return Text(written: l.words)
    }
}

/// A note open: its words with their formatting and tick boxes to press; a tap on the words writes in them. Saves as you type (half a second after the last key) and when it closes.
private struct StickyEditor: View {
    let note: StickyNotes.Note
    let canWrite: Bool
    let onDelete: (StickyNotes.Note) -> Void
    let onSave: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var color = "yellow"
    @State private var pending: Task<Void, Never>?
    @State private var writing = false
    /// the line the caret is on while writing
    @State private var caretLine: Int?
    /// the capture box over the note, for the line it was opened from
    @State private var capturing: NexusStore.CaptureStart?
    @State private var captureLine: Int?
    /// tasks made here, with the words that were on their line: Undo gives them back
    @State private var made: [String: String] = [:]
    /// a task opened from its row, over the note
    @State private var opened: NexusTask?
    @Environment(NexusStore.self) private var store

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    ForEach(StickyNotes.colors, id: \.self) { c in
                        Button { color = c; onSave(text, c) } label: {
                            Circle().fill(StickyPaper.dot(c)).frame(width: 24, height: 24)
                                .overlay(Circle().stroke(StickyPaper.ink(color), lineWidth: c == color ? 2 : 0).padding(-3))
                        }
                        .accessibilityLabel(c.capitalized)
                        .accessibilityIdentifier("sticky-sw-\(c)")
                    }
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(StickyPaper.strip(color))
                if writing {
                    StickyTextBox(text: $text, line: $caretLine, focused: true, ink: UIColor(StickyPaper.ink(color)), identifier: "sticky-text", onTask: addTyped)
                        .onChange(of: text) { _, t in
                            pending?.cancel()
                            pending = Task { try? await Task.sleep(nanoseconds: 500_000_000); if !Task.isCancelled { onSave(t, color) } }
                        }
                } else {
                    ScrollView {
                        StickyWords(text: text, color: color, onTick: { line in
                            guard canWrite else { return }
                            text = StickyNotes.ticked(text, line: line)
                            onSave(text, color)
                        }, onOpen: { opened = $0 }, onWrite: { write() })
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { write() }
                }
            }
            .background(StickyPaper.paper(color))
            // what a row or an added task did, with its Undo (the app's own bar is behind this sheet)
            .safeAreaInset(edge: .bottom) { UndoBar().animation(.snappy, value: store.toast) }
            .navigationTitle("Sticky note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .destructive) { pending?.cancel(); onDelete(StickyNotes.Note(id: note.id, text: text, color: color, at: Date())) } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Delete")
                        .accessibilityIdentifier("sticky-delete")
                        .disabled(!canWrite)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Task") { capture() }
                        .accessibilityLabel("Add a task")
                        .accessibilityIdentifier("sticky-add-task")
                        .disabled(!canWrite)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { addTickLine() } label: { Image(systemName: "checklist") }
                        .accessibilityLabel("Add a tick box")
                        .accessibilityIdentifier("sticky-check")
                        .disabled(!canWrite)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { pending?.cancel(); onSave(text, color); dismiss() }.accessibilityIdentifier("sticky-done")
                }
            }
        }
        .sheet(item: $capturing) { start in
            CaptureSheet(start: start) { id, title in captured(id, title) }
        }
        .sheet(item: $opened) { t in TaskDetailView(taskId: t.id) }
        // Open in a row's menu or on the added bar: over the note, not behind it
        .onChange(of: store.openTaskId) { _, id in
            guard let id, let t = store.task(id) else { return }
            store.openTaskId = nil
            opened = t
        }
        .onChange(of: store.snapshot.loadedAt) { takenBack() }
        .onAppear {
            text = note.text
            color = note.color
            if note.text.isEmpty { write() }
        }
    }

    private func write() {
        guard canWrite else { return }
        writing = true
    }

    private func keep() {
        pending?.cancel()
        onSave(text, color)
    }

    /// Task: the app's capture box, with the words of the line the caret is on; the task it adds takes that line's place.
    private func capture() {
        captureLine = writing ? caretLine : nil
        let words = StickyNotes.taskWords(text, line: captureLine)
        capturing = .init(workstream: nil, parent: nil, plan: nil, text: words.isEmpty ? nil : words)
    }

    private func captured(_ id: String, _ title: String) {
        let words = StickyNotes.taskWords(text, line: captureLine)
        made[id] = words.isEmpty ? title : words
        text = StickyNotes.puttingTask(text, line: captureLine, id: id, title: title)
        writing = false
        keep()
    }

    /// "/task words" and Return: added as the capture box adds it. nil: not added, the words stay.
    private func addTyped(_ words: String) -> String? {
        let p = CaptureParse.parseLine(words, in: store.snapshot, today: store.today, commands: false)
        guard p.kind == .task, p.ok else { return nil }
        let ws = CaptureParse.land(p, in: store.snapshot, context: nil).workstream?.id
        guard let got = store.addParsed(p, workstream: ws, due: p.facts.due, plan: p.facts.planEntries, key: p.facts.key, est: p.facts.est) else { return nil }
        made[got.id] = words
        // (the box puts the link in and saves with the next pause, or when the note closes)
        return StickyNotes.taskLine(id: got.id, title: p.title)
    }

    /// A task made here whose add was undone: its words again. (Deleted, with its own Undo on the bar, its line stays.)
    private func takenBack() {
        guard store.toast?.change == nil else { return }
        var now = text
        for (id, words) in made where store.task(id) == nil {
            now = StickyNotes.withoutTask(now, id: id, words: words)
            made[id] = nil
        }
        if now != text { text = now; keep() }
    }

    /// A new tick box on a line of its own at the end, to write beside.
    private func addTickLine() {
        let gap = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
        text += gap + "- [ ] "
        write()
    }
}
