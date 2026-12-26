import UIKit
import PencilKit
import NexusCore

/// Saving ink away from the Pencil (Dec 24 2026). A save looks at every stroke on the board and writes its tiles; on the main thread,
/// 0.8 s after the Pencil lifted, it held up the next word, longer the fuller the board. So after writing, the save runs on a thread of
/// its own: it takes the ink and the content as they are at that moment, and its result is taken in when it is done.
///
/// Nothing can change in between: `content` (when changed), `ledger` and `log` first wait for the save under way (`settleSave`), and so
/// does `saveNow`, which leaving the board and everything that reads its files call. A save with more to it than ink (words, another
/// device's strokes) writes nothing there and is done by `saveNow`, as before.
final class InkSaveJob {
    enum End {
        case saved(BoardContent, stamps: [String: String])
        /// Nothing was written: `saveNow` has to do this one. The strokes have their ids already.
        case notInk(BoardContent)
        case failed(BoardContent, Error)
    }
    let group = DispatchGroup()
    /// Set on the save's thread before the group is left; read on the main thread after it.
    var end: End?
    let began = CACurrentMediaTime()
    /// The board has told the others of it (saveEnded), once.
    var told = false
}

extension BoardController {
    private static let saveQueue = DispatchQueue(label: "app.nexus.board-save", qos: .userInitiated)

    func saveInBackground() {
        guard dirty, !readOnly, saveJob == nil else { return }
        // words being typed are part of this save: all of it here
        guard writing == nil else { return saveNow() }
        saveWork?.cancel()
        dirty = false
        let job = InkSaveJob()
        saveJob = job
        let ledger = ledgerKept, log = logKept, before = contentKept, was = stamps
        let drawing = canvas.drawing, offset = offset, url = boardURL
        Self.saveQueue.async(group: job.group) {
            var c = before
            c.strokes = ledger.strokes(drawing, offset: offset, taken: Set(c.items.map(\.id)))
            var wrote: [String] = []
            do {
                let saved = try LiveBoard.saveInk(c, read: { rel in try? String(contentsOf: url.appendingPathComponent(rel), encoding: .utf8) },
                                                  write: { rel, text in try FolderAccess.write(url.appendingPathComponent(rel), text); wrote.append(rel) })
                if let saved {
                    // the files this save wrote take their new stamp, any other keeps the old one (as stampsAfterSave)
                    let now = BoardController.fileStamps(of: url)
                    var stamps = was
                    for rel in wrote { stamps[rel] = now[rel] }
                    log.saved(saved, board: url, born: ledger.takeBorn())
                    job.end = .saved(saved, stamps: stamps)
                } else { job.end = .notInk(c) }
            } catch { job.end = .failed(c, error) }
            DispatchQueue.main.async { [weak self] in self?.saveEnded(job) }
        }
    }

    /// Waits for the save under way, if any, and takes its result in.
    func settleSave() {
        guard let job = saveJob else { return }
        job.group.wait()
        takeIn(job)
    }

    private func takeIn(_ job: InkSaveJob) {
        guard saveJob === job, let end = job.end else { return }
        saveJob = nil
        switch end {
        case .saved(let c, let s):
            contentKept = c
            stamps = s
        case .notInk(let c), .failed(let c, _):
            contentKept = c
            dirty = true
        }
    }

    /// The save is done (its result may be in already: settleSave): the recording, sync, the other pane and the board's picture hear of it.
    /// `saveNow` calls it at once: a board that is closing may be gone by the main thread's next turn, and sync has to hear.
    func saveEnded(_ job: InkSaveJob) {
        takeIn(job)
        guard !job.told else { return }
        job.told = true
        let ms = Int((CACurrentMediaTime() - job.began) * 1000)
        if ms >= 1000 { HangWatch.note("board: a save in the background took \(ms) ms (\(contentKept.strokes.count) strokes)") }
        switch job.end {
        case .saved:
            recordingSaved()
            NotificationCenter.default.post(name: BoardController.savedNote, object: self, userInfo: ["path": path])
            thumbSoon()
            onSaved?(path)
        case .notInk:
            guard dirty else { return } // saved since
            if penDown { changed() } else { saveNow() }
        case .failed(_, let error):
            guard dirty else { return }
            tell("Couldn't save the board: \(error.localizedDescription)")
        case nil:
            break
        }
    }
}
