import NexusCore
import SwiftUI

/// The week's own note, reviews/<Monday>.md: one file a week, saved a moment after typing stops, and before the week or the sheet is
/// left. Kept apart from the page, so a key pressed here doesn't work the whole page out again.
@MainActor @Observable
final class ReviewNoteKeeper {
    private(set) var note = WeekNote()
    private(set) var trouble: String?
    @ObservationIgnored private var saving: Task<Void, Never>?

    var words: String { trouble ?? (note.unsaved ? "Saving…" : "Kept in \(note.path)") }

    func type(_ words: String, in path: String, _ store: NexusStore) {
        guard store.snapshot.readOnlyReason == nil else { return }
        note.type(words, in: path)
        guard note.unsaved else { return }
        saving?.cancel()
        saving = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { save(store) } }
    }

    /// What is typed, to the file of the week it was typed in. False: it couldn't be written (and he is told), so stay with it.
    @discardableResult
    func save(_ store: NexusStore) -> Bool {
        saving?.cancel()
        guard note.unsaved, store.snapshot.readOnlyReason == nil else { return true }
        let words: String = note.text
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(note.path), words)
            note.saved(words)
            trouble = nil
            store.didWrite(touched: [note.path])
            return true
        } catch {
            trouble = "Couldn't keep it: \(error.localizedDescription)"
            store.toast = .init(message: "Couldn't keep your note: \(error.localizedDescription)")
            return false
        }
    }

    /// The note a review came with. Another week's waits until what is typed here is saved; false when it can't be.
    func take(_ review: JSONValue, asOf saves: Int, _ store: NexusStore) -> Bool {
        let path: String = review["note"]?["path"]?.string ?? ""
        if path != note.path {
            guard save(store) else { return false }
            trouble = nil
        }
        return note.take(path: path, text: review["note"]?["text"]?.string ?? "", asOf: saves)
    }
}

struct ReviewNoteBox: View {
    let note: ReviewNoteKeeper
    @Environment(NexusStore.self) private var store

    var body: some View {
        let path: String = note.note.path
        ReviewPart("Your note", id: "review-note-part") {
            // the one text part (RichTextField); a box of its own for each week, so words still on their way never land in another's
            RichTextField(text: Binding(get: { note.note.text }, set: { note.type($0, in: path, store) }),
                          placeholder: "Went well… · To change… · Next week I'll focus on…", minHeight: 110, editable: store.snapshot.readOnlyReason == nil, id: "review-note")
                .id(path)
                .padding(12)
                .kitSurface(Kit.rests)
            Text(note.words).font(.nx(.caption)).foregroundStyle(Kit.faint).accessibilityIdentifier("review-note-state")
        }
    }
}
