import SwiftUI
import NexusCore

/// Spanish › Writing › With my tutor on the iPad and iPhone (the laptop's SpanishSession.tsx; the file is NexusCore SpanishSession).
/// 1 Write: the box checks nothing (no underlines, no spelling, no Claude) until Done. 2 Your tutor: her corrections and tips noted
/// beside the piece, typed or said (the words a note is on, typed in, are marked in the piece); Claude stays quiet. 3 Claude: once
/// she has gone, the piece in a checked box (live underlines to try fixes in) and Mark it, which marks the piece as written with her
/// notes given to Claude; the marked piece gets her notes and the session its path and total.
@MainActor
@Observable
final class SpanishSessionRun {
    var busy = false
    var error = ""
    var grade: SpanishGrade.Grade?
    var path = ""
}

/// A new session on a prompt, with the draft so far: written at once, then opened.
@MainActor
enum SpanishSessionStart {
    static func make(_ store: NexusStore, _ wsId: String, _ prompt: SpanishGrade.Prompt, text: String) -> String? {
        let lib = SpanishLibrary.shared
        let now = SpanishLibrary.stamp(store)
        let stem = lib.freeSessionStem(store, wsId, started: now, title: prompt.text)
        let s = SpanishSession.Session(stem: stem, prompt: prompt.id, started: now, text: text)
        return lib.saveSession(store, wsId, s) ? stem : nil
    }
}

/// A session in Writing's list: when, the prompt, where it got to, her notes, Claude's total.
struct SpanishSessionRow: View {
    let session: SpanishSession.Session
    let prompt: String
    var body: some View {
        let s = session
        let stage = s.phase == 1 ? "writing" : (s.phase == 2 ? "with your tutor" : (s.piece.isEmpty ? "Claude's turn" : "marked"))
        let line: String = Self.line(s, stage)
        VStack(alignment: .leading, spacing: 3) {
            Label("With my tutor: " + prompt, systemImage: "person.2").lineLimit(2).font(.nx(.callout))
            Text(line)
                .font(.nx(.caption)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
    static func line(_ s: SpanishSession.Session, _ stage: String) -> String {
        let day: String = String(s.started.prefix(10))
        let notes: String = "\(s.notes.count) " + (s.notes.count == 1 ? "note" : "notes")
        var out: String = day + " · " + stage + " · " + notes
        if let t = s.total { out += " · \(t)/15" }
        return out
    }
}

struct SpanishSessionView: View {
    let workstreamId: String
    let stem: String
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var draft = ""
    @State private var checked = ""
    @State private var noteText = ""
    @State private var noteOn = ""
    @State private var spoken = false
    @State private var listening = false
    @State private var listener = Listener()
    @State private var problem = ""
    @State private var run = SpanishSessionRun()
    @State private var saving: Task<Void, Never>?
    var lib: SpanishLibrary { .shared }

    private var session: SpanishSession.Session? { lib.data(workstreamId).sessions.first { $0.stem == stem } }

    var body: some View {
        SpanishHost(workstreamId: workstreamId) {
            if let s = session {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        steps(s.phase)
                        promptCard(s)
                        if !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle").font(.nx(.callout)).foregroundStyle(Theme.late) }
                        if s.phase == 1 { writePhase(s) } else if s.phase == 2 { tutorPhase(s) } else { claudePhase(s) }
                    }
                    .padding(size == .regular ? 24 : 16)
                    .frame(maxWidth: 1000, alignment: .leading)
                }
                .navigationTitle("With my tutor")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .primaryAction) { SpanishModelMenu() } }
                .spanishKeyboardDone()
                .onAppear { draft = s.text; checked = s.text }
                .onDisappear { flush(); if listening { listener.cancel(); listening = false } }
            } else {
                EmptyNote(title: "This tutor session is no longer there.", icon: "questionmark.folder")
            }
        }
    }

    // MARK: parts

    private func steps(_ phase: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(["Write", "Your tutor", "Claude"].enumerated()), id: \.offset) { i, label in
                let n = i + 1
                HStack(spacing: 5) {
                    Image(systemName: phase > n ? "checkmark.circle.fill" : "\(n).circle.fill")
                    Text(label)
                }
                .font(.nx(.subheadline, phase == n ? .semibold : .regular))
                .foregroundStyle(phase == n ? Theme.accent : Color.secondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(phase == n ? Theme.accent.opacity(0.12) : Color.secondary.opacity(0.08), in: Capsule())
                .accessibilityIdentifier("spanish-s-step-\(n)")
            }
        }
    }

    private func promptCard(_ s: SpanishSession.Session) -> some View {
        let p = lib.data(workstreamId).prompts.first { $0.id == s.prompt }
        return Text(p?.text ?? "(prompt \(s.prompt), no longer in prompts.yaml)")
            .font(.nx(.callout))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .leading) { Rectangle().fill(Theme.accent).frame(width: 3) }
    }

    // MARK: 1, write with nothing checked

    private func writePhase(_ s: SpanishSession.Session) -> some View {
        let c = SpanishGrade.wordCount(draft)
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            Text("Nothing is checked while you write: no underlines, no spelling, no Claude. Tap Done when you're ready to go through it with your tutor.")
                .font(.nx(.caption)).foregroundStyle(.secondary)
            SpanishTextBox(text: $draft, placeholder: "Write your answer here", wsId: workstreamId, identifier: "spanish-s-in", onSubmit: {},
                           maxLines: size == .regular ? 15 : 10, returnSends: false, fixed: true, checks: false)
                .onChange(of: draft) { _, _ in later() }
            HStack(spacing: 10) {
                Text("\(c.counted) words counted").font(.nx(.callout)).foregroundStyle(c.band == "ok" ? Color.primary : Theme.soon)
                Spacer()
                Button { done(s) } label: { Label("Done", systemImage: "checkmark") }
                    .buttonStyle(.borderedProminent)
                    .disabled(empty)
                    .accessibilityIdentifier("spanish-s-done")
            }
        }
    }

    private func later() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            if Task.isCancelled { return }
            flush()
        }
    }

    /// the draft into the file (phase 1 only: after Done the piece is kept as written)
    private func flush() {
        guard var s = session, s.phase == 1, s.text != draft else { return }
        s.text = draft
        lib.saveSession(store, workstreamId, s)
    }

    private func done(_ s: SpanishSession.Session) {
        SpanishKeyboard.hide()
        saving?.cancel()
        var x = s
        x.text = draft
        x.done = SpanishLibrary.stamp(store)
        checked = draft
        lib.saveSession(store, workstreamId, x)
    }

    // MARK: 2, her notes; Claude quiet

    private func noted(_ s: SpanishSession.Session) -> AttributedString {
        var a = AttributedString(s.text)
        for n in s.notes where !n.on.isEmpty {
            if let r = a.range(of: n.on) { a[r].swiftUI.backgroundColor = Theme.accent.opacity(0.2) }
        }
        return a
    }

    private func notesList(_ s: SpanishSession.Session, removable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if s.notes.isEmpty {
                Text(removable ? "None yet. Claude stays quiet until your tutor has gone." : "No notes from your tutor.").font(.nx(.callout)).foregroundStyle(.secondary)
            }
            ForEach(Array(s.notes.enumerated()), id: \.offset) { i, n in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(i + 1).").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        if !n.on.isEmpty { Text("“" + n.on + "”").font(.nx(.caption, .medium)).foregroundStyle(Theme.accent) }
                        Text(n.text)
                    }
                    Spacer(minLength: 0)
                    if n.spoken { Image(systemName: "mic").font(.caption).foregroundStyle(.secondary) }
                    if removable {
                        Button { remove(s, i) } label: { Image(systemName: "xmark.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Take this note out")
                    }
                }
                .font(.nx(.callout))
                .accessibilityIdentifier("spanish-s-note")
            }
        }
    }

    private func tutorPhase(_ s: SpanishSession.Session) -> some View {
        let piece = VStack(alignment: .leading, spacing: 8) {
            Text("Your piece, as you wrote it").font(.nx(.headline))
            Text(noted(s)).font(.nx(.body)).textSelection(.enabled)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("spanish-s-text")
            Button { step(s, back: 1) } label: { Label("Back to writing", systemImage: "arrow.uturn.backward") }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("spanish-s-back1")
        }
        let notes = VStack(alignment: .leading, spacing: 10) {
            Text("Your tutor's corrections and tips").font(.nx(.headline))
            notesList(s, removable: true)
            TextField("On which words of your piece (optional)", text: $noteOn)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .accessibilityIdentifier("spanish-s-on-in")
            TextField("A correction or tip from your tutor", text: $noteText, axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("spanish-s-note-in")
            HStack(spacing: 10) {
                Button { say() } label: { Label(listening ? "Stop" : "Say it", systemImage: listening ? "stop.circle" : "mic") }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("spanish-s-say")
                Spacer()
                Button { add(s) } label: { Text("Add note") }
                    .buttonStyle(.borderedProminent)
                    .disabled(noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("spanish-s-add")
            }
            Divider()
            Button { step(s, back: 0) } label: { Label("Tutor's gone: Claude's turn", systemImage: "sparkles") }
                .buttonStyle(.borderedProminent)
                .tint(Theme.claude)
                .accessibilityIdentifier("spanish-s-tutordone")
        }
        return Group {
            if size == .regular {
                HStack(alignment: .top, spacing: 24) { piece.frame(maxWidth: .infinity); notes.frame(maxWidth: 380) }
            } else {
                VStack(alignment: .leading, spacing: 20) { piece; notes }
            }
        }
    }

    private func add(_ s: SpanishSession.Session) {
        let t = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var x = s
        x.notes.append(.init(at: SpanishLibrary.stamp(store), text: t, on: noteOn.trimmingCharacters(in: .whitespacesAndNewlines), spoken: spoken))
        if lib.saveSession(store, workstreamId, x) { noteText = ""; noteOn = ""; spoken = false }
    }

    private func remove(_ s: SpanishSession.Session, _ i: Int) {
        var x = s
        guard i < x.notes.count else { return }
        x.notes.remove(at: i)
        lib.saveSession(store, workstreamId, x)
    }

    /// back 1: to writing; back 2: to her notes; 0: she has gone (Claude's turn). No step back once Claude has marked it.
    private func step(_ s: SpanishSession.Session, back: Int) {
        var x = s
        if back == 0 {
            x.tutorDone = SpanishLibrary.stamp(store)
            checked = s.text
        } else {
            guard s.piece.isEmpty else { return }
            x.tutorDone = ""
            if back == 1 { x.done = ""; draft = s.text }
        }
        lib.saveSession(store, workstreamId, x)
    }

    private func say() {
        if listening {
            listening = false
            Task {
                let words = await listener.stop()
                if words.isEmpty { problem = "Nothing was heard. Tap Say it and talk." } else {
                    noteText = noteText.isEmpty ? words : noteText + " " + words
                    spoken = true
                    problem = ""
                }
            }
            return
        }
        Task {
            if let why = await Listener.ask() { problem = why; return }
            if let why = listener.start() { problem = why; return }
            problem = ""
            listening = true
        }
    }

    // MARK: 3, Claude, her notes beside it

    private func claudePhase(_ s: SpanishSession.Session) -> some View {
        let main = VStack(alignment: .leading, spacing: 10) {
            Text("Live check: try fixes here. Mark it marks your piece as you wrote it, with your tutor's notes beside it.")
                .font(.nx(.caption)).foregroundStyle(.secondary)
            SpanishTextBox(text: $checked, placeholder: "Your piece", wsId: workstreamId, identifier: "spanish-s-check", onSubmit: {},
                           maxLines: size == .regular ? 12 : 9, returnSends: false, fixed: true)
            if !s.piece.isEmpty {
                SpanishFileLink(title: markedTitle(s), path: s.piece)
                    .accessibilityIdentifier("spanish-s-marked")
            }
            HStack(spacing: 10) {
                Button { mark(s) } label: {
                    if run.busy { HStack { ProgressView(); Text("Marking…") } } else { Text(s.piece.isEmpty ? "Mark it (IB Paper 1)" : "Mark it again") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(run.busy)
                .accessibilityIdentifier("spanish-s-mark")
                ClaudeModeChip(small: true)
            }
            if !run.error.isEmpty { Label(run.error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.late).font(.nx(.callout)) }
            if let g = run.grade { SpanishGradeView(grade: g, path: run.path, text: s.text) }
        }
        let notes = VStack(alignment: .leading, spacing: 10) {
            Text("Your tutor's notes").font(.nx(.headline))
            notesList(s, removable: false)
            if s.piece.isEmpty {
                Button { step(s, back: 2) } label: { Label("Back to your tutor's notes", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("spanish-s-back2")
            }
        }
        return Group {
            if size == .regular {
                HStack(alignment: .top, spacing: 24) { main.frame(maxWidth: .infinity); notes.frame(maxWidth: 380) }
            } else {
                VStack(alignment: .leading, spacing: 20) { notes; main }
            }
        }
    }

    private func markedTitle(_ s: SpanishSession.Session) -> String {
        var out: String = "Claude marked it"
        if let t = s.total { out += " · \(t)/15" }
        return out + " · open the marked piece"
    }

    private func mark(_ s: SpanishSession.Session) {
        SpanishKeyboard.hide()
        guard let p = lib.data(workstreamId).prompts.first(where: { $0.id == s.prompt }) else { run.error = "This prompt is no longer in prompts.yaml."; return }
        let text = s.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let count = SpanishGrade.wordCount(text)
        let guide = lib.guide(workstreamId, prompt: p).map(SpanishTextTypes.conventions) ?? ""
        let base = SpanishGrade.gradePrompt(prompt: p, text: text, count: count, samples: lib.data(workstreamId).samples, guide: guide,
                                            course: SpanishPaper.courseLine(lib.data(workstreamId).status))
        let ask = base + "\n\n" + SpanishSession.notesForClaude(s)
        let r = run
        r.busy = true
        r.error = ""
        let wsId = workstreamId
        let st = store
        Task {
            do {
                let reply = try await SpanishClaude.once(model: SpanishModel.current, system: SpanishGrade.system, prompt: ask, maxTokens: 6000, demo: { SpanishDemo.grade() })
                guard let grade = SpanishGrade.readGrade(SpanishCheck.jsonFrom(reply), count: count) else { throw ClaudeError("the answer had no marks") }
                r.grade = grade
                let path = lib.savePiece(st, wsId, prompt: p, text: text, count: count, grade: grade) ?? ""
                r.path = path
                if !path.isEmpty, var x = lib.data(wsId).sessions.first(where: { $0.stem == s.stem }) {
                    lib.addNotesToPiece(st, path, x)
                    x.piece = path
                    x.total = grade.total
                    lib.saveSession(st, wsId, x)
                }
            } catch {
                r.error = "Could not mark it: " + error.localizedDescription
            }
            r.busy = false
        }
    }
}
