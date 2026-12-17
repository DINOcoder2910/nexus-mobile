import SwiftUI
import NexusCore

/// A task's notes are a board (his Dec 17 ask, "make the task notes in the format of a board": pictures, text, Markdown), as on the
/// laptop (nexus desktop/backend/src/tasks.rs `taskBoard`, screens/TaskNotes.tsx): the task's `board:` names it, made the first
/// time in the subject's notebook › Task notes and named after the task, so both devices open the same one. Here the task panel
/// shows the board as a card that opens it full screen with every board tool; the text note stays beside it and moves onto the
/// board the next time the laptop opens the task.
extension NexusStore {
    func setBoard(_ t: NexusTask, _ board: String?) { perform { try $0.setBoard(t, board, in: $1) } }

    /// The task's notes board while its folder is there.
    func notesBoard(_ t: NexusTask) -> String? {
        guard let b = t.board else { return nil }
        var dir: ObjCBool = false
        let at = folder.appendingPathComponent(b, isDirectory: true).appendingPathComponent("board.json")
        return FileManager.default.fileExists(atPath: at.path, isDirectory: &dir) && !dir.boolValue ? b : nil
    }

    /// Opens the task's notes board, making it the first time (or when its board is gone).
    func openNotesBoard(_ t: NexusTask) {
        if let b = notesBoard(t) { openWritten(b); return }
        let s = writeSubjects()
        let dir = WriteOnIt.notesBoardDir(workstream: t.workstream, s)
        let url = folder.appendingPathComponent(dir, isDirectory: true)
        do {
            // the subject's notebook is filed under it the first time (notebook.json), as the laptop's ensure_notebook
            if let id = t.workstream, s.workstreams[id] != nil {
                let nb = dir.split(separator: "/").prefix(2).joined(separator: "/")
                let meta = folder.appendingPathComponent(nb).appendingPathComponent("notebook.json")
                if !FileManager.default.fileExists(atPath: meta.path) { try FolderAccess.write(meta, WriteOnIt.notebookJSON(subject: id)) }
            }
            let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [])
            let name = BoardFormat.freeName(t.title, taken: taken, suffix: ".board")
            try FolderAccess.write(url.appendingPathComponent(name, isDirectory: true).appendingPathComponent("board.json"), BoardFormat.boardJSON())
            boardsChanged(listChanged: true)
            let rel = dir + "/" + name
            setBoard(t, rel)
            openWritten(rel)
        } catch {
            problem = "Couldn't make the notes board: \(error.localizedDescription)"
        }
    }
}

/// The task panel's notes board: its picture (thumb.png, written after each save) and when it was last changed; a tap opens it.
/// Without a board yet, one button makes it.
struct TaskNotesBoardCard: View {
    let task: NexusTask
    @Environment(NexusStore.self) private var store
    @State private var thumb: UIImage?
    @State private var edited: Date?

    var body: some View {
        if let b = store.notesBoard(task) {
            Button { store.openNotesBoard(task) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack {
                        Color.white
                        if let thumb { Image(uiImage: thumb).resizable().scaledToFill() }
                        else { Image(systemName: "rectangle.and.pencil.and.ellipsis").font(.nx(.title)).foregroundStyle(.quaternary) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(uiColor: .separator)))
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.and.pencil.and.ellipsis").foregroundStyle(Color.accentColor)
                        Text("Notes board").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                        Text(edited.map { "· edited " + $0.formatted(.relative(presentation: .named)) } ?? "")
                            .font(.nx(.caption)).foregroundStyle(Kit.muted)
                        Spacer()
                        Image(systemName: "arrow.up.right.square").foregroundStyle(Kit.muted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("panel-notes-board")
            .task(id: "\(b)|\(store.openBoard == nil)|\(store.notebooksVersion)") {
                let board = store.folder.appendingPathComponent(b, isDirectory: true)
                let (img, when) = await Task.detached(priority: .utility) { () -> (UIImage?, Date?) in
                    (UIImage(contentsOfFile: board.appendingPathComponent(BoardThumb.file).path), boardLastEdited(board))
                }.value
                thumb = img
                edited = when
            }
        } else {
            Button { store.openNotesBoard(task) } label: {
                Label("Make the notes a board: text, pictures, writing", systemImage: "rectangle.and.pencil.and.ellipsis")
                    .font(.nx(.subheadline, .medium))
            }
            .buttonStyle(KitButtonStyle(kind: .tone))
            .accessibilityIdentifier("panel-notes-start")
        }
    }
}
