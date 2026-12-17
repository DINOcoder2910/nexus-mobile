import AVFoundation
import EventKit
import EventKitUI
import SwiftUI
import NexusCore

/// Accepting what Claude prepared (review first, Nov 21): the ticked tasks go into the subject (or the Inbox) with a note pointing back
/// to the moment, the summary is written beside the recording, a class adds to its subject's teaching.md, and filed.json says what
/// was added. One Undo on the bar takes all of it back while nothing else changed those files.
@MainActor
enum RecordingFiler {
    static func accept(path: String, proposal p: Recordings.Proposal, store: NexusStore) {
        guard store.snapshot.readOnlyReason == nil else { store.problem = store.snapshot.readOnlyReason; return }
        let root = store.folder
        let editor = store.editor
        var changes: [Change] = []
        var filedCards = 0
        var added: [(id: String, file: String)] = []
        var waits = 0
        var linked = 0, inside = 0
        let ws = store.workstream(p.subject)
        let file = ws?.tasksFile ?? "inbox.yaml"
        do {
            for t in p.tasks where t.take {
                // one thing, one task (TaskPlace, Dec 17 2026): a to-do he already has a task for is linked into it (what was said
                // kept in its note), a step of a task he has (an essay prompt) goes inside it with its own day, the rest is new
                if !changes.isEmpty { SharedBackend.shared.changed(changes.map(\.file)) }
                let place = TaskPlace.find(title: t.title, due: t.due, subject: ws?.id, folder: root)
                let s = DataFolder.load(root)
                let note = Recordings.taskNote(t, title: p.title, path: path)
                if case .same(let have, _) = place, let task = s.tasks[have] {
                    if let n = TaskPlace.linkedNote(task.note, from: "the recording “\(p.title)”", title: t.title, note: note) {
                        changes.append(try editor.setNote(task, n, in: s))
                    }
                    let fresh = DataFolder.load(root)
                    if let d = t.due, task.due == nil, let ft = fresh.tasks[have] { changes.append(try editor.setDue(ft, d, in: fresh)) }
                    linked += 1
                    continue
                }
                var parent: NexusTask?
                if case .under(let pid, _) = place { parent = s.tasks[pid] }
                let into = parent?.file ?? file
                let (c, id) = try editor.add(title: t.title, to: into, parent: parent, due: t.due, in: s, today: store.today)
                changes.append(c)
                added.append((id: id, file: into))
                if parent != nil { inside += 1 }
                let fresh = DataFolder.load(root)
                if let task = fresh.tasks[id] {
                    changes.append(try editor.setNote(task, note, in: fresh))
                }
            }
            guard var meta = RecordingService.shared.readMeta(path) else { throw RecError("its recording.json can't be read") }
            // what others promised, the ones ticked (the laptop's recording_accept, Dec 7): a task in the same list waiting on them
            // since the day it was said, due when they said, its From the moment in this recording
            let saidDay: String = meta.startedDate.map { Recordings.localDay($0) } ?? store.today
            for w in p.waiting where w.take {
                let s = DataFolder.load(root)
                let (c, id) = try editor.add(title: w.title, to: file, due: w.due, in: s, today: store.today)
                changes.append(c)
                added.append((id: id, file: file))
                waits += 1
                let note = Recordings.taskNote(Recordings.ProposedTask(title: w.title, due: w.due, at: w.at), title: p.title, path: path)
                var fresh = DataFolder.load(root)
                if let task = fresh.tasks[id] { changes.append(try editor.setNote(task, note, in: fresh)) }
                fresh = DataFolder.load(root)
                if let task = fresh.tasks[id] {
                    changes.append(try editor.setSource(task, url: Recordings.link(path: path, at: w.at), label: Recordings.linkLabel(at: w.at), in: fresh))
                }
                fresh = DataFolder.load(root)
                if let task = fresh.tasks[id] { changes.append(try editor.setWaiting(task, on: w.who, since: saidDay, in: fresh)) }
            }
            func put(_ rel: String, _ text: String, _ message: String) throws {
                let url = root.appendingPathComponent(rel)
                let before = (try? FolderAccess.read(url)) ?? ""
                try FolderAccess.write(url, text)
                var c = Change(file: rel, before: before, after: text, message: message)
                c.created = before.isEmpty
                changes.append(c)
            }
            var teaching: String?, teachingBefore: String?
            let day = meta.startedDate.map { Recordings.localDay($0) } ?? store.today
            if let c = p.classNotes, p.takeTeaching, let ws {
                let rel = ws.folder + "/" + Recordings.teachingFile
                teachingBefore = (try? FolderAccess.read(root.appendingPathComponent(rel))) ?? ""
                try put(rel, Recordings.addTeaching(teachingBefore, subjectName: ws.name, date: day, title: p.title, path: path, notes: c, moments: p.moments), "Teaching notes")
                teaching = rel
            }
            // a class: its page in the subject's notebook and its ticked flashcards in the "From classes" deck (as the laptop's)
            var page: String?, cardCount = 0, deck: String?
            if let c = p.classNotes, let ws, ws.kind != "inbox", let id = p.subject {
                if p.takeBoard, let at = ClassPage.board(subject: id, title: p.title, day: day, store.writeSubjects()) {
                    let fm = FileManager.default
                    if fm.fileExists(atPath: root.appendingPathComponent(at.board + "/board.json").path) {
                        page = at.board
                    } else {
                        let pics: [ClassPage.Picture] = meta.pictures.compactMap { pic in
                            let rel = path + "/" + pic.file
                            guard let img = UIImage(contentsOfFile: root.appendingPathComponent(rel).path) else { return nil }
                            return ClassPage.Picture(file: rel, width: img.size.width, height: img.size.height)
                        }
                        let tx = (try? FolderAccess.read(root.appendingPathComponent(path + "/" + Recordings.transcriptFile)))
                            .flatMap { try? JSONValue.parse($0) }.flatMap { Recordings.Transcript(json: $0) }
                        let notes = ClassPage.notes(p, day: day, subjectName: ws.name)
                        let words = ClassPage.words(tx, speakers: p.speakers)
                        for f in ClassPage.files(board: at.board, recording: path, notes: notes, words: words, pictures: pics) {
                            try put(at.board + "/" + f.file, f.text, "Class page")
                        }
                        let nbMeta = at.notebook + "/notebook.json"
                        if !fm.fileExists(atPath: root.appendingPathComponent(nbMeta).path) {
                            try put(nbMeta, WriteOnIt.notebookJSON(subject: id), "Notebook")
                        } else if let text = try? FolderAccess.read(root.appendingPathComponent(nbMeta)), let ordered = ClassPage.orderLast(text) {
                            try put(nbMeta, ordered, "Notebook")
                        }
                        page = at.board
                        store.boardsChanged(listChanged: true)
                    }
                }
                if c.cards.contains(where: \.take) {
                    let rel = ClassPage.deck(folder: ws.folder)
                    let before = (try? FolderAccess.read(root.appendingPathComponent(rel))) ?? ""
                    let r = try ClassPage.addCards(c.cards, to: before, unit: c.unit, subjectName: ws.name, from: page, day: store.today)
                    try put(rel, r.text, "Class flashcards")
                    cardCount = r.added
                    deck = rel
                }
            }
            try put(path + "/" + Recordings.summaryFile, Recordings.summaryMarkdown(meta: meta, proposal: p, subjectName: ws?.name), "Summary")
            // the proposal as accepted (what was unticked stays unticked when the page shows it again)
            try put(path + "/" + Recordings.proposalFile, p.json.pretty + "\n", "Proposal")
            meta.title = p.title
            meta.subject = p.subject
            try put(path + "/" + Recordings.metaFile, meta.json.pretty + "\n", "Recording")
            var filed = Recordings.Filed(accepted: Recordings.iso(Date()), device: Device.name, subject: p.subject, tasks: added,
                                         teaching: teaching, teachingBefore: teachingBefore)
            filed.board = page
            filed.cards = cardCount
            filedCards = cardCount
            filed.deck = deck
            try put(path + "/" + Recordings.filedFile, filed.json.pretty + "\n", "Filed")
        } catch {
            store.problem = "Couldn't file all of it: \(error)"
        }
        guard !changes.isEmpty else { return }
        // one Undo: each file once, from its first state to its last
        var order: [String] = [], first: [String: String] = [:], last: [String: Change] = [:]
        for c in changes {
            if first[c.file] == nil { first[c.file] = c.before; order.append(c.file) }
            last[c.file] = c
        }
        let merged: [Change] = order.map { f in
            var c = last[f]!
            c.before = first[f]!
            c.created = changes.first { $0.file == f }?.created ?? false
            return c
        }
        var head = merged[0]
        head.also = Array(merged.dropFirst())
        let mine: Int = added.count - waits - inside
        var said: [String] = []
        if mine > 0 { said.append("\(mine) task\(mine == 1 ? "" : "s") in \(ws?.name ?? "the Inbox")") }
        if inside > 0 { said.append("\(inside) inside tasks you have") }
        if linked > 0 { said.append("\(linked) already a task") }
        if let w = Recordings.waitingWords(p.waiting), waits > 0 { said.append(w) }
        if filedCards > 0 { said.append("\(filedCards) flashcard\(filedCards == 1 ? "" : "s")") }
        head.message = "Filed “\(p.title)”" + (said.isEmpty ? "" : ": " + said.joined(separator: ", "))
        store.reload()
        store.didWrite(touched: order)
        store.toast = NexusStore.Toast(message: head.message, change: head)
        RecordingService.shared.changed()
    }
}

/// A date Claude heard, into the calendar: the system's new-event form, filled in, so nothing is added until Add is tapped there.
struct HeardDateSheet: UIViewControllerRepresentable {
    let store: EKEventStore
    let date: Recordings.ProposedDate
    /// where it goes (CalendarStore.newEventCalendar: the laptop's Google calendar); nil = the device's default
    let calendar: EKCalendar?
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let vc = EKEventEditViewController()
        vc.eventStore = store
        let e = EKEvent(eventStore: store)
        e.title = date.what
        var start = Days.date(date.date) ?? Date()
        if let t = date.time {
            let p = t.split(separator: ":").compactMap { Int($0) }
            if p.count == 2 { start = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: start) ?? start }
            e.startDate = start
            e.endDate = start.addingTimeInterval(3600)
        } else {
            e.isAllDay = true
            e.startDate = start
            e.endDate = start
        }
        if let c = calendar ?? store.defaultCalendarForNewEvents { e.calendar = c }
        vc.event = e
        vc.editViewDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { onDone() }
    }
}

/// The camera, for a photo while recording sound (Snap).
struct SnapCamera: UIViewControllerRepresentable {
    let onPhoto: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPhoto: onPhoto) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPhoto: (UIImage?) -> Void
        init(onPhoto: @escaping (UIImage?) -> Void) { self.onPhoto = onPhoto }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onPhoto(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onPhoto(nil) }
    }
}

/// The camera's live picture while filming a class.
struct FilmPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Layer: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Layer {
        let v = Layer()
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ v: Layer, context: Context) {}
}
