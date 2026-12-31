import NexusCore
import SwiftUI

/// What the box under the comments is for: a new one at the moment showing, an answer, or other words for one of them.
enum StudioTyping: Equatable {
    case new
    case answer(StudioNote)
    case edit(StudioNote)
}

/// What is said about the film: each comment at its moment, with its answers; the ticked ones last.
struct StudioComments: View {
    let model: StudioModel
    @Binding var typing: StudioTyping
    let focus: FocusState<Bool>.Binding

    var body: some View {
        let list: [StudioNote] = sorted
        VStack(alignment: .leading, spacing: 4) {
            Text(list.isEmpty ? "Comments" : "Comments, \(open) open").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 4)
            if list.isEmpty {
                Text("Stop the film where something should change and say what. The comment stays with that picture, and Studio on your laptop shows it there too.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(list) { n in
                StudioCommentRow(model: model, note: n, typing: $typing, focus: focus)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var open: Int { model.entry?.notes.open ?? 0 }

    private var sorted: [StudioNote] {
        let all: [StudioNote] = model.entry?.notes.notes ?? []
        var at: [String: Int] = [:]
        for n in all { at[n.id] = model.whereIs(n).sent }
        return all.sorted { a, b in
            if a.done != b.done { return !a.done }
            let x: Int = at[a.id] ?? 0, y: Int = at[b.id] ?? 0
            return x != y ? x < y : a.at < b.at
        }
    }
}

private struct StudioCommentRow: View {
    let model: StudioModel
    let note: StudioNote
    @Binding var typing: StudioTyping
    let focus: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 4) {
                Button { model.tick(note, !note.done) } label: {
                    Image(systemName: note.done ? "checkmark.circle.fill" : "circle").font(.system(size: 20))
                        .foregroundStyle(note.done ? Theme.accent : Kit.faint)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!model.canWrite)
                .accessibilityLabel(note.done ? "Done" : "Not done")
                .accessibilityIdentifier("studio-tick-\(note.id)")
                Button { model.go(to: note) } label: { words(note, moment: true) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Goes to that moment")
                    .accessibilityIdentifier("studio-comment-\(note.id)")
                more(note, answerTo: nil)
            }
            ForEach(note.answers) { a in
                HStack(alignment: .top, spacing: 4) {
                    words(a, moment: false).padding(.leading, 48)
                    more(a, answerTo: note)
                }
            }
        }
        .opacity(note.done ? 0.6 : 1)
        .accessibilityElement(children: .contain)
    }

    private func words(_ n: StudioNote, moment: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if moment { Text(when(n)).font(.nx(.footnote, .semibold)).monospacedDigit().foregroundStyle(Theme.accent) }
                Text(who(n)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            Text(n.text).font(.nx(.callout)).foregroundStyle(Kit.ink).strikethrough(n.done && moment, color: Kit.faint)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func when(_ n: StudioNote) -> String {
        guard let film = model.film else { return "" }
        let p = model.whereIs(n)
        let at: String = Studio.moment(p.now, fps: film.fps)
        return p.out ? "\(at), cut out" : at
    }

    private func who(_ n: StudioNote) -> String {
        // (every device here is his own: which one it was says more than "me")
        var out: String = n.friend ? (n.by.isEmpty ? "A friend" : n.by) : n.by.isEmpty || n.by == "me" ? n.device : n.by
        if let d = n.date { out += " · \(MadeAgo.ago(d, now: Date()))" }
        if n.edited { out += " · edited" }
        return out
    }

    @ViewBuilder private func more(_ n: StudioNote, answerTo top: StudioNote?) -> some View {
        if model.canWrite {
            Menu {
                Button { start(.answer(top ?? n)) } label: { Label("Answer", systemImage: "arrowshape.turn.up.left") }
                // (a friend's words are theirs: he answers them or ticks them off)
                if !n.friend {
                    Button { start(.edit(n)) } label: { Label("Edit", systemImage: "pencil") }
                    Button(role: .destructive) {
                        if let top { model.deleteAnswer(n, of: top) } else { model.delete(n) }
                    } label: { Label("Delete", systemImage: "trash") }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More about this comment")
            .accessibilityIdentifier("studio-comment-more-\(n.id)")
        }
    }

    private func start(_ t: StudioTyping) {
        typing = t
        // (once the menu has gone, or the keyboard goes with it)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focus.wrappedValue = true }
    }
}

/// The box to say something in. A new comment is at the frame showing when he began to type.
struct StudioCommentBox: View {
    let model: StudioModel
    @Binding var typing: StudioTyping
    let focus: FocusState<Bool>.Binding
    @State private var text = ""
    @State private var at: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if typing != .new {
                HStack(spacing: 6) {
                    Text(about).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Cancel") { finish() }.font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                        .frame(minHeight: 32)
                        .accessibilityIdentifier("studio-say-cancel")
                }
            }
            if writing { pointing }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(prompt, text: $text, axis: .vertical)
                    .textFieldStyle(.kit)
                    .font(.nx(.body))
                    .lineLimit(1...5)
                    .focused(focus)
                    .accessibilityIdentifier("studio-say")
                Button { send() } label: {
                    Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(empty ? Kit.faint : Kit.onAccent)
                        .frame(width: 40, height: 40)
                        .background(empty ? Kit.hover : Theme.accent, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(empty)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel("Say it")
                .accessibilityIdentifier("studio-say-send")
            }
        }
        .onChange(of: focus.wrappedValue) { _, on in
            guard on else { return }
            model.pause()
            at = model.sentNow
        }
        .onChange(of: writing) { _, on in
            model.writing = on
            if !on { model.pointed = nil }
        }
        .onChange(of: typing) { _, t in
            if case .edit(let n) = t { text = n.text } else { text = "" }
        }
        // (moved on through the film with the words half typed: they are about where it is now)
        .onChange(of: model.now) { _, _ in if at != nil { at = model.sentNow } }
    }

    private var writing: Bool { typing == .new && (focus.wrappedValue || !empty) }

    /// That he can point, and the way to take it back.
    private var pointing: some View {
        HStack(spacing: 6) {
            Image(systemName: "scope").font(.system(size: 13, weight: .medium)).foregroundStyle(model.pointed == nil ? Kit.faint : Theme.accent)
                .accessibilityHidden(true)
            Text(model.pointed == nil ? "Press the picture to point at something in it." : "Points at the spot you pressed.")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("studio-point")
            Spacer(minLength: 8)
            if model.pointed != nil {
                Button("Don’t point") { model.pointed = nil }.font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                    .accessibilityIdentifier("studio-point-off")
            }
        }
        .frame(minHeight: 32)
    }

    private var empty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var about: String {
        switch typing {
        case .new: return ""
        case .answer(let n): return "Answering “\(n.text)”"
        case .edit: return "Changing a comment"
        }
    }

    private var prompt: String {
        switch typing {
        case .new:
            guard let film = model.film else { return "Comment" }
            return "Comment at \(Studio.moment(model.now, fps: film.fps))"
        case .answer: return "Your answer"
        case .edit: return "The comment"
        }
    }

    private func send() {
        let words: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        switch typing {
        case .new: model.say(words, at: at ?? model.sentNow, spot: model.pointed)
        case .answer(let n): model.say(words, at: model.whereIs(n).sent, to: n)
        case .edit(let n): model.change(n, text: words)
        }
        finish()
    }

    private func finish() {
        text = ""
        at = nil
        typing = .new
        focus.wrappedValue = false
    }
}
