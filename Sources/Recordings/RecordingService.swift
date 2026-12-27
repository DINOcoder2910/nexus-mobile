import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import NexusCore

/// Which opened files are sounds for Recordings (project.yml's document types: audio, so Nexus is in Share Audio's list)
enum SharedSound {
    static func isSound(_ url: URL) -> Bool {
        if let t = UTType(filenameExtension: url.pathExtension.lowercased()) { return t.conforms(to: .audio) }
        return false
    }
}

/// Recording a meeting, a class or a filmed class, from any screen (the Recordings screen, the quick page, Siri, the Action button).
/// One recording at a time, app-wide. The sound (or the film) goes to a temporary file while recording and into the recording's folder
/// when it stops, so sync never sends half a file. Then the same device turns it into words (Transcriber) and asks Claude to prepare
/// it (RecordingPrep); the user reviews and accepts on the recording's page (RecordingPage). NexusCore Recordings.swift has the format.
@MainActor
@Observable
final class RecordingService: NSObject {
    static let shared = RecordingService()

    struct Active: Equatable {
        /// "recordings/2026-11-21 1430 Meeting"
        var path: String
        var meta: Recordings.Meta
        var began: Date
        var filming: Bool
        /// Snap pressed while filming: the moments to take a picture of from the film when it stops.
        var marks: [Double] = []
    }

    private(set) var active: Active?
    private(set) var elapsed: Double = 0
    /// The microphone's last few levels (0 to 1, newest last), drawn as the pill's live bars so you can see it's hearing
    private(set) var levels: [Double] = Array(repeating: 0, count: RecordingService.bars)
    /// Seconds the microphone has heard nothing at all: after a minute the pill goes grey and says so (RecordingChip.swift)
    private(set) var quiet: Double = 0
    static let bars = 7
    /// below this (dB) the microphone hears nothing at all: a quiet room is well above it
    static let silentDB: Float = -70
    /// What each recording being worked on is doing now ("Turning into words…"), by path.
    private(set) var working: [String: String] = [:]
    /// Why the last step failed, by path (shown on its page with Try again).
    private(set) var problems: [String: String] = [:]
    /// Goes up when a recording changed, so lists read the folder again.
    private(set) var version = 0
    /// Shown as an alert by the screen that asked.
    var problem: String?
    /// The camera sheet for a snap while recording sound.
    var snapping = false
    /// A pin just found by what was said, shown as a pop-up for a few seconds (LiveMoments.swift).
    var popup: MomentPopup?
    /// Listening along while a class records (iOS 26), or why it isn't (shown on the recording card).
    private(set) var listening = false
    /// The notes typed while this recording runs (RecordingNotes.swift), at their moments.
    private(set) var notes: [Recordings.Note] = []
    /// The notes sheet, from the pill, the recording card or a board's bar.
    var notesOpen = false
    /// The boards written on while this recording runs, each one's timing so far, by board path.
    @ObservationIgnored private var boardTimings: [String: BoardRecording] = [:]

    /// LiveEars while listening (typed loosely: it is iOS 26 only).
    @ObservationIgnored private var ears: AnyObject?
    /// The lines heard live, and up to when Haiku has read them.
    @ObservationIgnored private var heardLines: [Recordings.Segment] = []
    @ObservationIgnored private var askedUpTo = -1.0
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var demoLive: Task<Void, Never>?

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var tick: Timer?
    @ObservationIgnored private var tempURL: URL?
    let camera = FilmCamera()
    @ObservationIgnored private var interruption: NSObjectProtocol?

    private var store: NexusStore { AppServices.store }
    private var root: URL { store.folder }
    var isRecording: Bool { active != nil }

    // MARK: starting and stopping

    /// Starts recording. `film` records video too (a class), with the camera's preview on the recording sheet.
    func start(_ kind: Recordings.Kind, film: Bool = false, board: String? = nil) async {
        guard active == nil else { return }
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else {
            problem = store.snapshot.readOnlyReason ?? "Set up the Nexus folder first (Settings › Data folder)."
            return
        }
        // the demo records nothing, so it never asks (a system alert the UI tests can't see coming)
        var heard = true
        if !RecordingDemo.on { heard = await RecordingService.askMicrophone() }
        guard heard else {
            problem = "Nexus needs the microphone to record. Allow it in Settings › Nexus."
            return
        }
        if RecordingDemo.on { startDemo(kind, film: film, board: board); return }
        let now = Date()
        let id = Recordings.newId()
        let name = Recordings.folderName(started: now, kind: kind, taken: { FileManager.default.fileExists(atPath: self.root.appendingPathComponent(Recordings.dir + "/" + $0).path) })
        let path = Recordings.dir + "/" + name
        var meta = Recordings.Meta(id: id, kind: kind, started: now, device: Device.name)
        if film { meta.video = Recordings.videoFile }
        if let board { meta.boards = [board] }
        do {
            try ensureGitignore()
            try writeMeta(path, meta)
        } catch {
            problem = "The recording couldn't start: \(error.localizedDescription)"
            return
        }
        if film {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("film-\(id).mov")
            tempURL = url
            do { try await camera.start(to: url) } catch {
                problem = "The camera couldn't start: \(error.localizedDescription)"
                try? FileManager.default.removeItem(at: root.appendingPathComponent(path))
                return
            }
            UIApplication.shared.isIdleTimerDisabled = true
        } else {
            // plain WAV in Application Support, not an M4A in tmp: if iPadOS ends the app, `resume` repairs it and keeps the sound
            let url = RecordingService.inProgress(id)
            tempURL = url
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try RecordingService.configureSession()
                let r = try AVAudioRecorder(url: url, settings: [
                    AVFormatIDKey: Int(kAudioFormatLinearPCM), AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                ])
                // the pill's live level and its "no sound" warning (the recording chip, Dec 15)
                r.isMeteringEnabled = true
                guard r.record() else { throw RecError("the microphone didn't start") }
                recorder = r
                watchInterruptions()
            } catch {
                problem = "The recording couldn't start: \(error.localizedDescription)"
                try? FileManager.default.removeItem(at: root.appendingPathComponent(path))
                return
            }
        }
        active = Active(path: path, meta: meta, began: now, filming: film)
        notes = []
        boardTimings = [:]
        elapsed = 0
        startTicking()
        store.didWrite(touched: [path])
        version += 1
        LiveActivities.refresh()
        if !film && (kind == .lesson || kind == .meeting) { await startListening() }
    }

    /// A sound file shared into Nexus: the iPhone Phone app's call recording (Notes › Call Recordings › ⋯ › Share Audio › Nexus),
    /// a voice memo, any audio. It becomes a recording like one made here ("Call with …" from its name, `Recordings.shared`), then
    /// is turned into words and Claude prepares its summary and tasks. Returns its path, or nil (`problem` says why).
    @discardableResult
    func importShared(_ url: URL) async -> String? {
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else {
            problem = store.snapshot.readOnlyReason ?? "Set up the Nexus folder first (Settings › Data folder)."
            return nil
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let named = Recordings.shared(fileName: url.lastPathComponent)
        // when it was recorded: the sound's own date (Voice Memos and the Phone app write it in), else the file's. A file shared
        // through the Share Sheet is a fresh copy, so its date is now: the sound's date is what lines it up with the same meeting
        // recorded on the laptop (Recordings' join, nexus joined.rs)
        let said = try? await AVURLAsset(url: url).load(.creationDate)?.load(.dateValue)
        let started = said ?? (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
        let id = Recordings.newId()
        let name = Recordings.folderName(started: started, kind: named.kind, taken: { FileManager.default.fileExists(atPath: self.root.appendingPathComponent(Recordings.dir + "/" + $0).path) })
        let path = Recordings.dir + "/" + name
        var meta = Recordings.Meta(id: id, kind: named.kind, started: started, device: Device.name)
        meta.title = named.title
        var extra = meta.json.setting("from", .string("shared"))
        if let who = named.with { extra = extra.setting("with", .string(who)).setting("event", .string("Phone call with \(who)")) }
        meta.raw = extra
        do {
            try ensureGitignore()
            let folder = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await Self.exportAudio(from: url, to: folder.appendingPathComponent(Recordings.audioFile))
            meta.duration = (try? await AVURLAsset(url: folder.appendingPathComponent(Recordings.audioFile)).load(.duration).seconds) ?? 0
            meta.state = "transcribing"
            try writeMeta(path, meta)
        } catch {
            problem = "That sound couldn't be added: \(error.localizedDescription)"
            try? FileManager.default.removeItem(at: root.appendingPathComponent(path))
            return nil
        }
        store.didWrite(touched: [path])
        version += 1
        Task { await self.process(path) }
        return path
    }

    /// Stops, moves the sound (and film) into the folder, then turns it into words and asks Claude. `waitForWords` false (the Live
    /// Activity's Stop, run in the background): returns once the files are saved, and the words come after.
    func stop(waitForWords: Bool = true) async {
        guard var a = active else { return }
        // an open board saves first, so the strokes written last are timed too (BoardRecorder.swift)
        NotificationCenter.default.post(name: .nexusRecordingWillStop, object: nil)
        tick?.invalidate(); tick = nil
        await stopListening()
        popup = nil
        // the pins made while recording (written as they came, but `a` is what is written last)
        if let now = active { a.meta.pins = now.meta.pins; a.meta.pictures = now.meta.pictures; a.meta.boards = now.meta.boards }
        saveNotes(notes, a.path, kind: a.meta.kind)
        writeBoardTimings(duration: elapsed)
        if RecordingDemo.on { await stopDemo(a); return }
        a.meta.duration = elapsed
        a.meta.state = "transcribing"
        let folder = root.appendingPathComponent(a.path)
        var failed: String?
        if a.filming {
            UIApplication.shared.isIdleTimerDisabled = false
            await camera.stop()
            if let t = tempURL {
                do {
                    try move(t, to: folder.appendingPathComponent(Recordings.videoFile))
                    try await Self.exportAudio(from: folder.appendingPathComponent(Recordings.videoFile), to: folder.appendingPathComponent(Recordings.audioFile))
                    a.meta.pictures += await Self.pictures(fromFilm: folder.appendingPathComponent(Recordings.videoFile), marks: a.marks, into: folder, existing: a.meta.pictures)
                } catch { failed = "The film couldn't be saved: \(error.localizedDescription)" }
            }
        } else {
            recorder?.stop()
            recorder = nil
            if let o = interruption { NotificationCenter.default.removeObserver(o); interruption = nil }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            if let t = tempURL {
                do {
                    try await Self.exportAudio(from: t, to: folder.appendingPathComponent(Recordings.audioFile))
                    try? FileManager.default.removeItem(at: t)
                } catch { failed = "The sound couldn't be saved: \(error.localizedDescription)" }
            }
        }
        tempURL = nil
        if let failed { a.meta.state = "failed"; a.meta.problem = failed }
        try? writeMeta(a.path, a.meta)
        active = nil
        store.didWrite(touched: [a.path])
        version += 1
        LiveActivities.refresh()
        guard failed == nil else { return }
        if waitForWords { await process(a.path) } else { let path = a.path; Task { await self.process(path) } }
    }

    /// Snap: a photo pinned to now (sound), or a moment to take from the film (filming).
    func snap() {
        guard let a = active else { return }
        if a.filming { active?.marks.append(elapsed); return }
        snapping = true
    }

    /// The photo the camera sheet took while recording sound.
    func addPicture(_ image: UIImage, at: Double? = nil) {
        guard var a = active else { return }
        let when = at ?? elapsed
        let file = Recordings.pictureFile(at: when, taken: Set(a.meta.pictures.map(\.file)))
        guard let data = Self.jpeg(image) else { return }
        do {
            try FolderAccess.writeData(root.appendingPathComponent(a.path + "/" + file), data)
            a.meta.pictures.append(.init(file: file, at: when))
            // a snap soon after a pin (the pop-up's Snap) is that moment's picture
            if let i = a.meta.pins.lastIndex(where: { $0.picture == nil && $0.at <= when && when - $0.at < 60 }) { a.meta.pins[i].picture = file }
            try writeMeta(a.path, a.meta)
            active = a
            store.didWrite(touched: [a.path])
            LiveActivities.refresh()
        } catch { problem = "The picture couldn't be saved: \(error.localizedDescription)" }
    }

    // MARK: moments (LiveMoments.swift)

    /// Pins this moment: a live button (`by` "you"), or something said (`by` "auto": skipped when the same kind is pinned within 30 s;
    /// then a pop-up, when they are on).
    func pin(_ kind: String, by: String = "you", said: String? = nil, at: Double? = nil) {
        guard var a = active else { return }
        let when = ((at ?? elapsed) * 10).rounded() / 10
        let near = by == "auto" ? 30.0 : 3.0
        if a.meta.pins.contains(where: { $0.kind == kind && abs($0.at - when) <= near }) { return }
        let p = Recordings.Pin(at: when, kind: kind, by: by, said: said)
        a.meta.pins.append(p)
        a.meta.pins.sort { $0.at < $1.at }
        active = a
        try? writeMeta(a.path, a.meta)
        store.didWrite(touched: [a.path])
        LiveActivities.refresh()
        if by == "auto" && MomentSettings.popups {
            let pop = MomentPopup(pin: p)
            withAnimation(.snappy) { popup = pop }
            Task {
                try? await Task.sleep(for: .seconds(7))
                if self.popup?.id == pop.id { withAnimation(.snappy) { self.popup = nil } }
            }
        } else if by == "you" {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// The pop-up's Undo.
    func unpin(_ p: Recordings.Pin) {
        withAnimation(.snappy) { popup = nil }
        guard var a = active, let i = a.meta.pins.firstIndex(of: p) else { return }
        a.meta.pins.remove(at: i)
        active = a
        try? writeMeta(a.path, a.meta)
        store.didWrite(touched: [a.path])
        LiveActivities.refresh()
    }

    /// A line heard live: the phrases now, Haiku with the next minute's lines.
    func heard(_ at: Double, _ text: String) {
        guard active != nil else { return }
        heardLines.append(.init(start: at, end: at, text: text))
        LiveHelp.shared.heard(at, text)
        guard active?.meta.kind == .lesson else { return }
        if let kind = Recordings.pinKind(of: text) { pin(kind, by: "auto", said: Recordings.pinSaid(text), at: at) }
    }

    /// Listening along while a class's sound records (when pins by what's said are on): iOS 26's on-device speech, and every
    /// minute Haiku over the new lines (when that is on). Nothing here stops the recording if it fails.
    private func startListening() async {
        heardLines = []; askedUpTo = -1
        let lesson = active?.meta.kind == .lesson
        let help = active?.meta.kind == .meeting && LiveHelpSettings.on
        guard (lesson && MomentSettings.auto) || help else { return }
        // a meeting's live help (LiveHelp.swift): a laptop answers what is heard through the hub
        if help { LiveHelp.shared.begin { [weak self] in self?.elapsed ?? 0 } }
        if RecordingDemo.on {
            listening = true
            demoLive = Task {
                try? await Task.sleep(for: .seconds(2))
                if help && LiveCoach.demoActive {
                    self.heard(self.elapsed, LiveCoach.demoLines[0])
                } else if help {
                    self.heard(self.elapsed, "Ayaan, Virginia Tech ka acceptance rate kya hai?")
                    self.heard(self.elapsed, "Send me your activities list by Friday.")
                } else {
                    self.heard(self.elapsed, "Don't forget, this comes up every year in Paper 2.")
                }
            }
            return
        }
        guard #available(iOS 26.0, *) else { return }
        let e = LiveEars()
        do {
            try await e.start(offset: elapsed) { [weak self] at, text in self?.heard(at, text) }
            ears = e
            listening = true
        } catch {
            await e.stop()
            return
        }
        guard lesson, MomentSettings.claude else { return }
        asking = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled, self.active != nil else { return }
                let new = self.heardLines.filter { $0.start > self.askedUpTo }
                guard new.reduce(0, { $0 + $1.text.split(separator: " ").count }) >= 25, let last = new.last else { continue }
                self.askedUpTo = last.start
                for p in await MomentClaude.ask(new) { self.pin(p.kind, by: "auto", said: p.said, at: p.at) }
            }
        }
    }

    private func stopListening() async {
        asking?.cancel(); asking = nil
        demoLive?.cancel(); demoLive = nil
        if LiveHelp.shared.running, let p = active?.path { await LiveHelp.shared.end(folder: root.appendingPathComponent(p)) }
        if #available(iOS 26.0, *), let e = ears as? LiveEars { await e.stop() }
        ears = nil
        listening = false
    }

    /// After the recording: pins found by what was said, over the whole transcript (a class or a screen; a filmed class wasn't
    /// listened to live), and for a film a picture from it at each pin that has none.
    private func pinFromTranscript(_ path: String, _ meta: inout Recordings.Meta, _ t: Recordings.Transcript) async {
        let folder = root.appendingPathComponent(path)
        if MomentSettings.auto, meta.kind == .lesson || meta.kind == .screen {
            meta.pins += Recordings.autoPins(t.segments, existing: meta.pins)
            meta.pins.sort { $0.at < $1.at }
        }
        if let v = meta.video, v == Recordings.videoFile, FileManager.default.fileExists(atPath: folder.appendingPathComponent(v).path) {
            let want = meta.pins.indices.filter { meta.pins[$0].picture == nil }
            if !want.isEmpty {
                let pics = await Self.frames(fromFilm: folder.appendingPathComponent(v), at: want.map { meta.pins[$0].at }, into: folder, existing: meta.pictures, note: "Pinned")
                for (i, p) in zip(want, pics) where p != nil { meta.pins[i].picture = p!.file; meta.pictures.append(p!) }
                meta.pictures.sort { $0.at < $1.at }
            }
        }
        try? writeMeta(path, meta)
    }

    // MARK: after recording

    /// Turns the sound into words (when there is no transcript yet), then asks Claude to prepare it (when there is no proposal yet).
    func process(_ path: String) async {
        guard working[path] == nil else { return }
        problems[path] = nil
        let folder = root.appendingPathComponent(path)
        guard var meta = readMeta(path) else { return }
        if !FileManager.default.fileExists(atPath: folder.appendingPathComponent(Recordings.transcriptFile).path) {
            working[path] = "Turning into words…"
            version += 1
            do {
                let t = try await Transcriber.transcribe(folder.appendingPathComponent(meta.audio))
                try FolderAccess.write(folder.appendingPathComponent(Recordings.transcriptFile), t.json.pretty + "\n")
                try FolderAccess.write(folder.appendingPathComponent(Recordings.transcriptText), t.markdown(title: meta.title))
                meta.state = "done"; meta.problem = nil; meta.language = t.language
                try writeMeta(path, meta)
            } catch {
                meta.state = "failed"; meta.problem = "It couldn't be turned into words: \(error.localizedDescription)"
                try? writeMeta(path, meta)
                working[path] = nil
                problems[path] = meta.problem
                store.didWrite(touched: [path]); version += 1
                return
            }
            store.didWrite(touched: [path])
        }
        if !FileManager.default.fileExists(atPath: folder.appendingPathComponent(Recordings.proposalFile).path) {
            if let text = try? FolderAccess.read(folder.appendingPathComponent(Recordings.transcriptFile)), let v = try? JSONValue.parse(text),
               let t = Recordings.Transcript(json: v) {
                working[path] = "Finding the moments…"
                version += 1
                await pinFromTranscript(path, &meta, t)
            }
            working[path] = "Claude is reading it…"
            version += 1
            do {
                let p = try await RecordingPrep.prepare(path: path, meta: meta, store: store)
                try FolderAccess.write(folder.appendingPathComponent(Recordings.proposalFile), p.json.pretty + "\n")
                store.didWrite(touched: [path])
            } catch {
                problems[path] = "Claude couldn't prepare it: \(error.localizedDescription)"
            }
        }
        working[path] = nil
        version += 1
    }

    /// Any recording this device made that stopped part way (the app was closed while it worked): carry on.
    func resume() {
        for e in Recordings.list(root) where e.meta.device == Device.name && working[e.path] == nil && active?.path != e.path {
            switch e.status {
            case .transcribing, .preparing: Task { await process(e.path) }
            case .recording:
                // the app ended while recording: the sound recorded so far is kept, unless there is none (a film, or before this fix)
                if FileManager.default.fileExists(atPath: Self.inProgress(e.meta.id).path) {
                    let path = e.path, meta = e.meta
                    working[path] = "Saving the sound"
                    Task { await self.recover(path, meta) }
                } else {
                    var m = e.meta
                    m.state = "failed"; m.problem = "Nexus closed while this was recording, so the sound was lost."
                    try? writeMeta(e.path, m)
                }
            default: break
            }
        }
    }

    /// Where a sound recording is written while it runs (Application Support, which iPadOS keeps when it ends the app).
    static func inProgress(_ id: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("recording-now", isDirectory: true).appendingPathComponent("rec-\(id).wav")
    }

    /// A recording the app was ended in the middle of: its WAV's sizes set from what is there (`WavRepair`), saved as the
    /// recording's audio.m4a, then turned into words as after a Stop.
    private func recover(_ path: String, _ meta: Recordings.Meta) async {
        let wav = Self.inProgress(meta.id)
        var m = meta
        do {
            guard let data = try? Data(contentsOf: wav), let fixed = WavRepair.repaired(data) else { throw RecError("no sound was recorded") }
            try fixed.write(to: wav, options: .atomic)
            try await Self.exportAudio(from: wav, to: root.appendingPathComponent(path).appendingPathComponent(Recordings.audioFile))
            try? FileManager.default.removeItem(at: wav)
            let secs = WavRepair.seconds(fixed) ?? 0
            m.duration = secs
            m.state = "transcribing"
            m.problem = nil
        } catch {
            m.state = "failed"
            m.problem = "Nexus closed while this was recording, and the sound couldn't be saved: \(error.localizedDescription)"
        }
        // the notes typed until then are only in notes.md (Stop never came): into live.json, where the page and Claude read them
        let folder = root.appendingPathComponent(path)
        let live = (try? FolderAccess.read(folder.appendingPathComponent(Recordings.liveFile))).flatMap { try? JSONValue.parse($0) }
        if Recordings.notes(live: live).isEmpty, let text = try? FolderAccess.read(folder.appendingPathComponent(Recordings.notesFile)) {
            saveNotes(Recordings.notes(markdown: text), path, kind: m.kind)
        }
        try? writeMeta(path, m)
        working[path] = nil
        store.didWrite(touched: [path])
        version += 1
        if m.state == "transcribing" { await process(path) }
    }

    /// Something wrote a recording's files (accepting, a subject changed): the lists read the folder again.
    func changed() { version += 1 }

    // MARK: notes typed while recording

    /// Adds a note at this moment (`task`: something to do, which Claude makes a task). Kept in notes.md as it goes, and in
    /// live.json at Stop, where Claude reads it.
    func addNote(_ text: String, task: Bool = false) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let a = active, !t.isEmpty else { return }
        // stamped to the second it was typed (the recording chip, as the laptop's)
        notes.append(.init(at: elapsed.rounded(.down), text: t, task: task))
        try? FolderAccess.write(root.appendingPathComponent(a.path + "/" + Recordings.notesFile), Recordings.notesMarkdown(notes, kind: a.meta.kind))
        store.didWrite(touched: [a.path])
    }

    func toggleTask(_ n: Recordings.Note) {
        guard let a = active, let i = notes.firstIndex(of: n) else { return }
        notes[i].task.toggle()
        try? FolderAccess.write(root.appendingPathComponent(a.path + "/" + Recordings.notesFile), Recordings.notesMarkdown(notes, kind: a.meta.kind))
    }

    func removeNote(_ n: Recordings.Note) {
        guard let a = active, let i = notes.firstIndex(of: n) else { return }
        notes.remove(at: i)
        let url = root.appendingPathComponent(a.path + "/" + Recordings.notesFile)
        if notes.isEmpty { try? FileManager.default.removeItem(at: url) } else { try? FolderAccess.write(url, Recordings.notesMarkdown(notes, kind: a.meta.kind)) }
    }

    /// At Stop: the typed notes go into live.json beside what the live help kept (a meeting's lines and cards), as the laptop keeps them.
    private func saveNotes(_ notes: [Recordings.Note], _ path: String, kind: Recordings.Kind) {
        guard !notes.isEmpty else { return }
        let url = root.appendingPathComponent(path + "/" + Recordings.liveFile)
        var live: JSONValue = (try? FolderAccess.read(url)).flatMap { try? JSONValue.parse($0) }
            ?? .object([("format", .string("nexus-live/1")), ("lines", .array([])), ("cards", .array([]))])
        let kept = live["notes"]?.array ?? []
        let all = (kept + notes.map(\.json)).sorted { (a: JSONValue, b: JSONValue) -> Bool in
            let x: Double = a["at"]?.number ?? 0
            let y: Double = b["at"]?.number ?? 0
            return x < y
        }
        live = live.setting("notes", .array(all))
        try? FolderAccess.write(url, live.pretty + "\n")
        try? FolderAccess.write(root.appendingPathComponent(path + "/" + Recordings.notesFile), Recordings.notesMarkdown(notes, kind: kind))
    }

    // MARK: boards written on while recording (BoardRecorder.swift)

    /// The recording's moment now, finer than `elapsed` (which ticks twice a second).
    var currentTime: Double { recorder?.currentTime ?? elapsed }

    /// This board's timing in the recording running now, joining it the first time (the board goes in the recording's `boards`).
    func boardTiming(_ board: String, taken: Set<String>) -> BoardRecording? {
        guard var a = active else { return nil }
        if let r = boardTimings[board] { return r }
        let id = BoardFormat.newId(taken: taken)
        let r = BoardRecording.linked(id: id, board: board, recording: a.path, started: a.began)
        boardTimings[board] = r
        if !a.meta.boards.contains(board) {
            a.meta.boards.append(board)
            active = a
            try? writeMeta(a.path, a.meta)
        }
        return r
    }

    func setBoardTiming(_ board: String, _ r: BoardRecording) {
        guard active != nil, boardTimings[board] != nil else { return }
        boardTimings[board] = r
    }

    /// True when this board is being timed in the recording running now.
    func timing(_ board: String) -> Bool { active != nil && boardTimings[board] != nil }

    /// Each board's timing goes into the board (`recordings/<id>.json`, its sound the recording's). Also when a board closes.
    func writeBoardTimings(duration: Double? = nil, only: String? = nil) {
        let all = boardTimings
        // at Stop the boards are no longer timed before they hear of it (their Record button and bar go back)
        if duration != nil { boardTimings = [:] }
        for (board, var r) in all where only == nil || only == board {
            r.duration = duration ?? elapsed
            if duration == nil { boardTimings[board] = r }
            let url = root.appendingPathComponent(board + "/" + BoardRecording.jsonPath(r.id))
            do {
                try FolderAccess.write(url, r.text)
                store.didWrite(touched: [board])
                NotificationCenter.default.post(name: .nexusBoardTimingWritten, object: board)
            } catch { problem = "The board's timing couldn't be saved: \(error.localizedDescription)" }
        }
    }

    // MARK: files

    /// recording.json, with the snips in its folder now among its pictures (NexusCore RecordingSnips.swift).
    func readMeta(_ path: String) -> Recordings.Meta? {
        guard let text = try? FolderAccess.read(root.appendingPathComponent(path + "/" + Recordings.metaFile)), let v = try? JSONValue.parse(text) else { return nil }
        return Recordings.Meta(json: v)?.withSnips(in: root.appendingPathComponent(path))
    }

    func writeMeta(_ path: String, _ m: Recordings.Meta) throws {
        try FolderAccess.write(root.appendingPathComponent(path + "/" + Recordings.metaFile), m.json.pretty + "\n")
    }

    /// recordings/.gitignore, so videos stay out of the GitHub backup (written once; the user's own lines are kept).
    private func ensureGitignore() throws {
        let url = root.appendingPathComponent(Recordings.gitignorePath)
        let cur = (try? FolderAccess.read(url)) ?? ""
        if cur.contains("*.mov") { return }
        try FolderAccess.write(url, cur.isEmpty ? Recordings.gitignore : cur + (cur.hasSuffix("\n") ? "" : "\n") + Recordings.gitignore)
    }

    private func move(_ from: URL, to: URL) throws {
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }
        try FileManager.default.moveItem(at: from, to: to)
    }

    static func jpeg(_ image: UIImage, longest: CGFloat = 2048) -> Data? {
        let s = image.size
        let k = min(1, longest / max(s.width, s.height, 1))
        guard k < 1 else { return image.jpegData(compressionQuality: 0.8) }
        let size = CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
        let f = UIGraphicsImageRendererFormat.default(); f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.jpegData(compressionQuality: 0.8)
    }

    // MARK: sound plumbing

    static func askMicrophone() async -> Bool {
        // a UI check never brings up the system's microphone alert: it outlives the app and covers the next test's screen
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-NexusTest") }) { return false }
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }

    static func configureSession() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try s.setActive(true)
    }

    /// A phone call or Siri pauses the recorder; it carries on when the interruption ends.
    private func watchInterruptions() {
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            Task { @MainActor in
                try? AVAudioSession.sharedInstance().setActive(true)
                _ = self?.recorder?.record()
                if #available(iOS 26.0, *), let e = self?.ears as? LiveEars { e.resume() }
            }
        }
    }

    /// one look at the microphone (every half second): the level for the bars, and how long it has heard nothing.
    /// A film has no level here (the camera's own session records), nor does the demo's stand-in (a made-up level for its pictures).
    private func meter() {
        var db: Float
        if let r = recorder {
            r.updateMeters()
            db = r.averagePower(forChannel: 0)
        } else if RecordingDemo.on {
            db = RecordingDemo.silent ? -160 : Float(-30 + 18 * sin(elapsed * 2.3) * cos(elapsed * 0.9))
        } else { return }
        let v = Double(max(0, min(1, pow(10, db / 40))))
        levels = Array((levels + [v]).suffix(Self.bars))
        quiet = db < Self.silentDB ? quiet + 0.5 : 0
    }

    private func startTicking() {
        levels = Array(repeating: 0, count: Self.bars)
        quiet = RecordingDemo.on && RecordingDemo.silent ? 75 : 0
        tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let a = self.active else { return }
                self.elapsed = self.recorder?.currentTime ?? Date().timeIntervalSince(a.began)
                self.meter()
            }
        }
    }

    /// The film's sound as audio.m4a (what the transcriber reads, and what plays on the recording's page).
    static func exportAudio(from film: URL, to out: URL) async throws {
        let asset = AVURLAsset(url: film)
        guard let ex = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw RecError("the film's sound couldn't be read") }
        if FileManager.default.fileExists(atPath: out.path) { try FileManager.default.removeItem(at: out) }
        if #available(iOS 18.0, *) {
            try await ex.export(to: out, as: .m4a)
        } else {
            ex.outputURL = out
            ex.outputFileType = .m4a
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in ex.exportAsynchronously { c.resume() } }
            if ex.status != .completed { throw ex.error ?? RecError("the film's sound couldn't be saved") }
        }
    }

    /// Pictures from a film: the moments Snap marked, and the important moments, found where the picture changes and then holds still
    /// (a new slide, the board written on), at most one every 20 s and 40 in all.
    static func pictures(fromFilm film: URL, marks: [Double], into folder: URL, existing: [Recordings.Picture]) async -> [Recordings.Picture] {
        let asset = AVURLAsset(url: film)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        let length = (try? await asset.load(.duration).seconds) ?? 0
        var taken = Set(existing.map(\.file))
        var out: [Recordings.Picture] = []
        func save(_ at: Double, note: String?) async {
            guard let cg = try? await gen.image(at: CMTime(seconds: at, preferredTimescale: 600)).image, let data = jpeg(UIImage(cgImage: cg)) else { return }
            let file = Recordings.pictureFile(at: at, taken: taken)
            if (try? FolderAccess.writeData(folder.appendingPathComponent(file), data)) != nil {
                taken.insert(file)
                out.append(.init(file: file, at: at, note: note))
            }
        }
        for m in marks where m <= length { await save(m, note: "Snapped") }
        // the important moments: a small grey picture every 4 s
        gen.maximumSize = CGSize(width: 64, height: 48)
        var samples: [(at: Double, px: [UInt8])] = []
        var t = 2.0
        while t < length {
            if let cg = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)).image, let px = grey(cg) { samples.append((t, px)) }
            t += 4
        }
        gen.maximumSize = .zero
        var lastKept: [UInt8]?, lastAt = -100.0
        for i in samples.indices {
            let s = samples[i]
            let changed = lastKept.map { diff($0, s.px) > 0.10 } ?? true
            let steady = i + 1 < samples.count ? diff(s.px, samples[i + 1].px) < 0.04 : true
            if changed && steady && s.at - lastAt >= 20 && out.count < 40 && !marks.contains(where: { abs($0 - s.at) < 6 }) {
                await save(s.at, note: nil)
                lastKept = s.px; lastAt = s.at
            }
        }
        return out.sorted { $0.at < $1.at }
    }

    /// A picture from the film at each of `times` (nil where it couldn't be taken), in the same order.
    static func frames(fromFilm film: URL, at times: [Double], into folder: URL, existing: [Recordings.Picture], note: String?) async -> [Recordings.Picture?] {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: film))
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        var taken = Set(existing.map(\.file))
        var out: [Recordings.Picture?] = []
        for at in times {
            guard let cg = try? await gen.image(at: CMTime(seconds: at, preferredTimescale: 600)).image, let data = jpeg(UIImage(cgImage: cg)) else { out.append(nil); continue }
            let file = Recordings.pictureFile(at: at, taken: taken)
            if (try? FolderAccess.writeData(folder.appendingPathComponent(file), data)) != nil {
                taken.insert(file)
                out.append(.init(file: file, at: at, note: note))
            } else { out.append(nil) }
        }
        return out
    }

    private static func grey(_ cg: CGImage) -> [UInt8]? {
        let w = 32, h = 24
        var px = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return px
    }

    /// How different two small pictures are, 0 to 1.
    private static func diff(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        var sum = 0
        for i in a.indices { sum += abs(Int(a[i]) - Int(b[i])) }
        return Double(sum) / Double(a.count * 255)
    }

    // MARK: the demo (UI tests and screenshots: no microphone, no Claude)

    private func startDemo(_ kind: Recordings.Kind, film: Bool, board: String? = nil) {
        let now = Date()
        let name = Recordings.folderName(started: now, kind: kind, taken: { FileManager.default.fileExists(atPath: self.root.appendingPathComponent(Recordings.dir + "/" + $0).path) })
        var meta = Recordings.Meta(id: Recordings.newId(), kind: kind, started: now, device: Device.name)
        if film { meta.video = Recordings.videoFile }
        if let board { meta.boards = [board] }
        notes = []
        boardTimings = [:]
        let path = Recordings.dir + "/" + name
        try? ensureGitignore()
        try? writeMeta(path, meta)
        active = Active(path: path, meta: meta, began: now.addingTimeInterval(-RecordingDemo.already), filming: film)
        elapsed = RecordingDemo.already
        startTicking()
        store.didWrite(touched: [path])
        version += 1
        LiveActivities.refresh()
        if !film && (kind == .lesson || kind == .meeting) { Task { await startListening() } }
    }

    private func stopDemo(_ a: Active) async {
        var m = a.meta
        m.duration = elapsed
        m.state = "done"
        let folder = root.appendingPathComponent(a.path)
        let lesson = m.kind == .lesson
        let t = lesson ? RecordingDemo.lessonTranscript : RecordingDemo.transcript
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.transcriptFile), t.json.pretty + "\n")
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.transcriptText), t.markdown(title: m.title))
        try? writeMeta(a.path, m)
        active = nil
        LiveActivities.refresh()
        await pinFromTranscript(a.path, &m, t)
        working[a.path] = "Claude is reading it…"
        version += 1
        try? await Task.sleep(for: .seconds(2))
        var p = lesson ? RecordingDemo.classProposal : RecordingDemo.meetingProposal
        p.moments = RecordingDemo.moments(m.pins)
        // the UI check's board recording finds its own row beside the seeded class
        if !m.boards.isEmpty { p.title = "Hess's law on the board" }
        try? FolderAccess.write(folder.appendingPathComponent(Recordings.proposalFile), p.json.pretty + "\n")
        working[a.path] = nil
        store.didWrite(touched: [a.path])
        version += 1
    }
}

struct RecError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

/// The camera for a filmed class: the back camera and the microphone into one .mov, with a preview layer for the recording sheet.
final class FilmCamera: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCaptureMovieFileOutput()
    private var finished: CheckedContinuation<Void, Never>?
    private var configured = false

    func start(to url: URL) async throws {
        let video = await AVCaptureDevice.requestAccess(for: .video)
        guard video else { throw RecError("Nexus needs the camera to film. Allow it in Settings › Nexus.") }
        if !configured {
            session.beginConfiguration()
            // 1080p, sharp enough for the board; .high is 4K on some iPads (an hour would be over the hub's 8 GB a file)
            session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
            guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let camIn = try? AVCaptureDeviceInput(device: cam), session.canAddInput(camIn) else {
                session.commitConfiguration(); throw RecError("there is no camera")
            }
            session.addInput(camIn)
            if let mic = AVCaptureDevice.default(for: .audio), let micIn = try? AVCaptureDeviceInput(device: mic), session.canAddInput(micIn) { session.addInput(micIn) }
            guard session.canAddOutput(output) else { session.commitConfiguration(); throw RecError("the camera can't record") }
            session.addOutput(output)
            // HEVC: about half the size of H.264 for the same picture (an hour's class is 2–3 GB)
            if let conn = output.connection(with: .video), output.availableVideoCodecTypes.contains(.hevc) {
                output.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: conn)
            }
            session.commitConfiguration()
            configured = true
        }
        let s = session
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async { s.startRunning(); c.resume() }
        }
        output.startRecording(to: url, recordingDelegate: self)
    }

    func stop() async {
        guard output.isRecording else { session.stopRunning(); return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            finished = c
            output.stopRecording()
        }
        session.stopRunning()
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        finished?.resume()
        finished = nil
    }
}

extension Notification.Name {
    /// A recording is about to stop: open boards save, so their last strokes are timed.
    static let nexusRecordingWillStop = Notification.Name("nexusRecordingWillStop")
    /// A board's timing was written (object: the board's path): it reads its recordings again.
    static let nexusBoardTimingWritten = Notification.Name("nexusBoardTimingWritten")
}
