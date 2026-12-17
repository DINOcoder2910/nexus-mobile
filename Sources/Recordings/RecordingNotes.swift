import SwiftUI
import NexusCore

/// Notes while recording (RecordingService `notes`): a line typed at any moment of a class or a meeting, from the pill, the
/// recording card or a board's bar. A note can be a task (Claude makes it a task when it prepares the recording). They are kept
/// beside the recording as they are typed (notes.md) and in live.json at Stop, as the laptop keeps them, and Claude reads them
/// with the words. The moments marked with Mark are listed above them (the recording chip, Dec 15).
struct RecordingNotesSheet: View {
    @State private var rec = RecordingService.shared
    @State private var text = ""
    @State private var asTask = false
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if rec.notes.isEmpty && marks.isEmpty {
                    ContentUnavailableView("Nothing written yet", systemImage: "square.and.pencil",
                                           description: Text("Type what you want to remember, ask or do. Each note keeps its moment in the recording, and Claude reads them with the words."))
                        .frame(maxHeight: .infinity)
                } else {
                    List {
                        // the moments marked with Mark (the pill, the card), above the notes
                        ForEach(marks, id: \.at) { p in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(Recordings.clock(p.at)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                                Image(systemName: "flag.fill").foregroundStyle(.orange)
                                Text("Marked").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("rec-note-mark")
                        }
                        ForEach(rec.notes) { n in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(Recordings.clock(n.at)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                                Button { rec.toggleTask(n) } label: {
                                    Image(systemName: n.task ? "checkmark.circle.fill" : "circle").foregroundStyle(n.task ? Theme.accent : Color.secondary.opacity(0.5))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(n.task ? "A task: make it a note" : "A note: make it a task")
                                Text(n.text).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("rec-note")
                            .swipeActions { Button("Delete", role: .destructive) { rec.removeNote(n) } }
                        }
                    }
                    .listStyle(.plain)
                }
                Divider()
                HStack(spacing: 10) {
                    Button { asTask.toggle() } label: {
                        Label(asTask ? "Task" : "Note", systemImage: asTask ? "checkmark.circle.fill" : "note.text")
                    }
                    .buttonStyle(.bordered).tint(asTask ? Theme.accent : .secondary)
                    .accessibilityIdentifier("rec-note-kind")
                    TextField(asTask ? "Something to do…" : "Write a note…", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit(add)
                        .accessibilityIdentifier("rec-note-field")
                    Button(action: add) { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || rec.active == nil)
                        .accessibilityLabel("Add the note").accessibilityIdentifier("rec-note-add")
                }
                .padding(12)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { focused = true }
            // the recording stopped meanwhile (the Live Activity, another screen)
            .onChange(of: rec.active == nil) { _, ended in if ended { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }

    /// the moments you marked in this recording (Mark, the bar's Important)
    private var marks: [Recordings.Pin] { (rec.active?.meta.pins ?? []).filter { $0.by == "you" } }

    private var title: String {
        guard let a = rec.active else { return "Notes" }
        return "Notes · \(a.meta.kind.word) \(Recordings.clock(rec.elapsed))"
    }

    private func add() {
        rec.addNote(text, task: asTask)
        text = ""
        focused = true
    }
}
