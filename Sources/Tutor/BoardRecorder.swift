import AVFoundation
import UIKit
import SwiftUI
import PencilKit
import NexusCore

/// Recording a class while writing on a board (nexus docs/data-format.md "Boards", NexusCore Recording.swift). The board's Record
/// starts a class recording of Recordings (RecordingService: app-wide, so it keeps going when the board closes, a scan or another
/// screen opens, or the iPad locks; the words, Claude's summary, moments and notes follow as for any recording). Every board written
/// on while one runs is timed: `recordings/<id>.json` in the board says when each stroke and each typed word was made, its sound the
/// recording's own. Playing one back, a tap on a stroke or a block plays from the moment it was written, the notes appear in step
/// with the sound, and the words said show under the bar. (Before Dec 5 2026 a board recorded its own sound into
/// `files/recording-<id>.m4a` only while it was open; those still play.)
@MainActor
@Observable
final class BoardRecorder {
    enum Mode { case idle, playing, paused }
    var mode: Mode = .idle
    var elapsed: Double = 0
    var duration: Double = 0
    var problem: String?
    var current: BoardRecording?
    var recordings: [BoardRecording] = []
    /// Notes appear in step while playing (strokes written later are hidden).
    var inStep = true
    /// The words of the recording being played (a recording of Recordings has them once it is turned into words).
    var words: [Recordings.Segment] = []

    unowned let board: BoardController
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var timer: Timer?
    /// Strokes seen while recording (by their fingerprint), until a save gives them ids.
    @ObservationIgnored private var pending: [String: Double] = [:]
    @ObservationIgnored private var seenCount: Int?
    @ObservationIgnored private var hidden: Set<String>?
    @ObservationIgnored private var watchers: [NSObjectProtocol] = []

    private var svc: RecordingService { RecordingService.shared }

    init(board: BoardController) {
        self.board = board
        reload()
        let path = board.path
        watchers.append(NotificationCenter.default.addObserver(forName: .nexusRecordingWillStop, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        })
        watchers.append(NotificationCenter.default.addObserver(forName: .nexusBoardTimingWritten, object: nil, queue: nil) { [weak self] n in
            guard (n.object as? String) == path else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reload()
                if !self.timing && self.mode == .idle { self.board.hideRecordingBar() } else { self.board.refreshExtraButtons() }
            }
        })
    }

    deinit { for w in watchers { NotificationCenter.default.removeObserver(w) } }

    func reload() { recordings = BoardRecording.list(board.boardURL) }

    /// A recording runs and this board is timed in it.
    var timing: Bool { svc.timing(board.path) }
    var now: Double { svc.currentTime }

    // MARK: recording

    /// Record: a class recording starts (or, with one running, this board is timed in it from now).
    func start() {
        guard !board.readOnly else { return }
        Task {
            if svc.active == nil {
                await svc.start(.lesson, board: board.path)
                if let p = svc.problem { problem = p; svc.problem = nil; return }
            }
            seenCount = board.canvas.drawing.strokes.count
            pending = [:]
            _ = svc.boardTiming(board.path, taken: board.allIds.union(recordings.map(\.id)))
            problem = nil
            board.showRecordingBar()
            board.refreshExtraButtons()
        }
    }

    /// The drawing changed: new strokes are timed now (their ids come with the next save). With a recording running, writing on
    /// a board times it in that recording.
    func drawingChanged() {
        guard svc.active != nil, mode == .idle else { seenCount = nil; return }
        let strokes = board.canvas.drawing.strokes
        // the first change seen: only the stroke just written is new
        let seen = seenCount ?? max(0, strokes.count - 1)
        if strokes.count > seen {
            if !timing {
                _ = svc.boardTiming(board.path, taken: board.allIds.union(recordings.map(\.id)))
                board.showRecordingBar()
                board.refreshExtraButtons()
            }
            for k in strokes[seen...] {
                pending[InkConvert.fingerprint(InkConvert.boardStroke(k, offset: board.offset, id: ""))] = now
            }
        }
        seenCount = strokes.count
    }

    /// The board saved: the strokes timed while recording now have ids.
    func saved() {
        guard !pending.isEmpty, svc.timing(board.path), var r = svc.boardTiming(board.path, taken: []) else { pending = [:]; return }
        // the newest strokes are last: found from the end, a long board isn't gone through for one new stroke
        for s in board.content.strokes.reversed() {
            if pending.isEmpty { break }
            if let at = pending.removeValue(forKey: InkConvert.fingerprint(s)) { r.markStroke(s.id, at: at) }
        }
        svc.setBoardTiming(board.path, r)
    }

    /// Words typed into a block while recording.
    func typed(_ id: String, old: String, new: String) {
        guard svc.active != nil, mode == .idle else { return }
        guard var r = svc.boardTiming(board.path, taken: board.allIds.union(recordings.map(\.id))) else { return }
        r.typing(item: id, old: old, new: new, at: now)
        svc.setBoardTiming(board.path, r)
        board.showRecordingBar()
    }

    /// Saves the board so what was written last is timed, then keeps the timing so far in the board (the recording goes on).
    func flush() {
        guard timing else { return }
        board.saveNow()
        saved()
        svc.writeBoardTimings(only: board.path)
    }

    /// Stop on the board's bar: the recording stops (and the words and Claude follow, on the Recordings screen).
    func stop() {
        flush()
        Task { await svc.stop() }
    }

    // MARK: playing back

    func open(_ r: BoardRecording) {
        stopPlaying()
        guard let url = BoardFiles.resolve(r.file, board: board.boardURL, root: board.root),
              FileManager.default.fileExists(atPath: url.path) else {
            problem = "This recording's sound isn't on this \(Device.name) yet."
            return
        }
        do {
            // a recording running keeps its session (playing and recording); otherwise the usual one for playing
            if svc.active == nil { Audio.configure() }
            let p = try AVAudioPlayer(contentsOf: url)
            p.prepareToPlay()
            player = p
            current = r
            duration = p.duration
            elapsed = 0
            words = []
            if let folder = r.recording,
               let t = try? FolderAccess.read(board.root.appendingPathComponent(folder + "/" + Recordings.transcriptFile)),
               let v = try? JSONValue.parse(t), let tr = Recordings.Transcript(json: v) { words = tr.segments }
            mode = .paused
            problem = nil
            board.saveNow()
            board.showRecordingBar()
        } catch {
            problem = "This recording couldn't be played: \(error.localizedDescription)"
        }
    }

    func play(from t: Double? = nil) {
        guard let p = player else { return }
        if let t { p.currentTime = max(0, min(p.duration - 0.05, t)) }
        p.play()
        mode = .playing
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
        tick()
    }

    func pause() {
        player?.pause()
        mode = .paused
        timer?.invalidate()
    }

    func seek(_ t: Double) {
        player?.currentTime = t
        elapsed = t
        showInStep()
    }

    private func tick() {
        guard let p = player else { return }
        elapsed = p.currentTime
        if !p.isPlaying, mode == .playing { mode = .paused; timer?.invalidate() }
        showInStep()
    }

    /// Hides what was written after this moment (only on screen: nothing is saved while playing).
    func showInStep() {
        guard let r = current, mode == .playing || mode == .paused else { return }
        let hide = inStep ? r.strokesNotYet(at: elapsed) : []
        let hideItems = inStep ? r.itemsNotYet(at: elapsed) : []
        for (id, v) in board.itemViews { v.isHidden = hideItems.contains(id) }
        if hide == hidden && board.canvas.drawing.strokes.count == expected { return }
        hidden = hide
        let strokes = board.content.strokes.filter { !hide.contains($0.id) }.flatMap { InkConvert.pkStrokes($0, offset: board.offset) }
        expected = strokes.count
        board.shifting = true
        board.canvas.drawing = PKDrawing(strokes: strokes)
        board.shifting = false
        board.canvas.drawingGestureRecognizer.isEnabled = false
    }
    @ObservationIgnored private var expected = -1

    func stopPlaying() {
        player?.stop()
        player = nil
        timer?.invalidate()
        guard mode == .playing || mode == .paused else { return }
        mode = .idle
        current = nil
        hidden = nil
        for v in board.itemViews.values { v.isHidden = false }
        board.drawSections() // (what a folded section hides stays away)
        board.shifting = true
        board.canvas.drawing = board.ledger.drawing(board.content.strokes, offset: board.offset)
        board.strokeCount = board.canvas.drawing.strokes.count
        board.shifting = false
        board.canvas.drawingGestureRecognizer.isEnabled = true
        board.hideRecordingBar()
    }

    /// A finger tap while a recording is open: the stroke or block under it plays from when it was written. True when it played.
    func tap(at p: CGPoint) -> Bool {
        guard let r = current, mode == .playing || mode == .paused else { return false }
        let z = board.canvas.zoomScale, reach = 22 / z
        var best: (d: CGFloat, at: Double)?
        for s in board.content.strokes {
            guard let at = r.time(ofStroke: s.id) else { continue }
            for q in s.points {
                let d = hypot(CGFloat(q[0]) - p.x, CGFloat(q[1]) - p.y)
                if d < reach, best == nil || d < best!.d { best = (d, at) }
            }
        }
        if let best { play(from: best.at - 1); return true }
        if let it = board.content.items.first(where: { $0.type == "text" && board.box(of: $0).contains(p) }) {
            let b = board.box(of: it)
            if let at = r.time(ofItem: it.id, markdown: board.content.texts[it.id] ?? "", fraction: Double((p.y - b.minY) / max(1, b.height))) {
                play(from: at - 1); return true
            }
        }
        return false
    }
}

// MARK: - on the board

private var recorderKey: UInt8 = 0
private var recordingBarKey: UInt8 = 0
private var recordingBarTopKey: UInt8 = 0

extension BoardController {
    var recorder: BoardRecorder {
        if let r = objc_getAssociatedObject(self, &recorderKey) as? BoardRecorder { return r }
        let r = BoardRecorder(board: self)
        objc_setAssociatedObject(self, &recorderKey, r, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return r
    }

    private var existingRecorder: BoardRecorder? { objc_getAssociatedObject(self, &recorderKey) as? BoardRecorder }

    /// The record button: start or stop recording, or play one of the board's recordings.
    func recordButton() -> UIButton {
        let r = recorder
        // a board opened while a recording runs (its own, or one started elsewhere): the bar shows it, with Notes and Stop
        let shown = (objc_getAssociatedObject(self, &recordingBarKey) as? UIViewController)?.view.isHidden == false
        if RecordingService.shared.active.map({ !$0.filming }) == true && r.mode == .idle && !shown {
            DispatchQueue.main.async { [weak self] in self?.showRecordingBar() }
        }
        if r.timing {
            return extraButton("stop.circle.fill", "Stop recording", tinted: true) { [weak self] in self?.recorder.stop() }
        }
        let menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self?.recordMenu() ?? []) }])
        return extraButton(r.recordings.isEmpty ? "mic" : "waveform", "Record", menu: menu)
    }

    private func recordMenu() -> [UIMenuElement] {
        let r = recorder
        var children: [UIMenuElement] = []
        if !readOnly {
            // with a recording running (a class or a meeting started elsewhere), this board joins it
            let running = RecordingService.shared.active
            let title = running.map { "Time this board in the \($0.meta.kind.word.lowercased()) recording" } ?? "Record the class"
            children.append(UIAction(title: title, subtitle: running == nil ? "Keeps going when you leave the board" : nil,
                                     image: UIImage(systemName: "record.circle")) { [weak self] _ in
                self?.recorder.start()
            })
        }
        let f = DateFormatter()
        f.dateStyle = .medium; f.timeStyle = .short
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for rec in r.recordings.reversed() {
            let when = iso.date(from: rec.started).map { f.string(from: $0) } ?? rec.id
            let mins = Int(rec.duration / 60), secs = Int(rec.duration) % 60
            let sub = String(format: "%d:%02d", mins, secs) + (rec.recording != nil ? " · with its words" : "")
            children.append(UIAction(title: when, subtitle: sub, image: UIImage(systemName: "play.circle")) { [weak self] _ in
                self?.recorder.open(rec)
            })
        }
        if children.isEmpty { children.append(UIAction(title: "No recordings on this board", attributes: .disabled) { _ in }) }
        return children
    }

    func showRecordingBar() {
        if let v = objc_getAssociatedObject(self, &recordingBarKey) as? UIViewController { v.view.isHidden = false; view.bringSubviewToFront(v.view); placeRecordingBar(); refreshExtraButtons(); return }
        let host = UIHostingController(rootView: RecordingBar(rec: recorder))
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        let top = host.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: recordingBarGap())
        NSLayoutConstraint.activate([
            host.view.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            top,
        ])
        host.didMove(toParent: self)
        objc_setAssociatedObject(self, &recordingBarKey, host, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        objc_setAssociatedObject(self, &recordingBarTopKey, top, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        refreshExtraButtons()
    }

    /// How far below the safe area's top the recording bar sits: 8 pt under the board's bar (topInset + 8).
    private func recordingBarGap(barsHidden: Bool? = nil) -> CGFloat {
        (barsHidden ?? bar.isHidden) ? 8 : bar.height + 8
    }

    /// Puts the recording bar under the board's bar again (call when the bars are hidden or shown).
    func placeRecordingBar(barsHidden: Bool? = nil) {
        guard let top = objc_getAssociatedObject(self, &recordingBarTopKey) as? NSLayoutConstraint else { return }
        top.constant = recordingBarGap(barsHidden: barsHidden)
    }

    func hideRecordingBar() {
        (objc_getAssociatedObject(self, &recordingBarKey) as? UIViewController)?.view.isHidden = true
        refreshExtraButtons()
    }

    // hooks the board calls

    // with a recording running, the board's recorder is made (writing on the board times it in that recording)
    func recordingDrawingChanged() { (RecordingService.shared.active != nil ? recorder : existingRecorder)?.drawingChanged() }
    func recordingSaved() { (RecordingService.shared.active != nil ? recorder : existingRecorder)?.saved() }
    func recordingTyped(_ id: String, old: String, new: String) { (RecordingService.shared.active != nil ? recorder : existingRecorder)?.typed(id, old: old, new: new) }
    /// A finger tap: true when a recording took it (played from there).
    func recordingTap(_ p: CGPoint) -> Bool { existingRecorder?.tap(at: p) ?? false }
    func recordingBoardClosing() {
        guard let r = existingRecorder else { return }
        // the recording goes on (the pill, the Live Activity); what was timed so far is kept in the board
        r.flush()
        r.stopPlaying()
    }
}

/// The pill at the top of the board while recording or playing. Recording: the kind and time, Notes (typed notes for the
/// recording, from anywhere) and Stop. Playing: play/pause, the time line, In step, and the words said at this moment.
struct RecordingBar: View {
    @Bindable var rec: BoardRecorder
    @State private var svc = RecordingService.shared
    @State private var notesShown = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                switch rec.mode {
                case .playing, .paused:
                    Button { rec.mode == .playing ? rec.pause() : rec.play() } label: {
                        Image(systemName: rec.mode == .playing ? "pause.fill" : "play.fill").frame(width: 22)
                    }
                    Text(clock(rec.elapsed)).monospacedDigit().font(.nx(.callout))
                    Slider(value: Binding(get: { rec.elapsed }, set: { rec.seek($0) }), in: 0...max(1, rec.duration)).frame(width: 240)
                    Text(clock(rec.duration)).monospacedDigit().font(.nx(.callout)).foregroundStyle(.secondary)
                    Toggle(isOn: Binding(get: { rec.inStep }, set: { rec.inStep = $0; rec.showInStep() })) { Text("In step").font(.nx(.callout)) }
                        .toggleStyle(.button)
                    Button { rec.stopPlaying() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close the recording")
                case .idle:
                    if let a = svc.active, !a.filming {
                        Circle().fill(.red).frame(width: 10, height: 10).symbolEffect(.pulse)
                        Text("Recording \(a.meta.kind.word.lowercased()) " + clock(svc.elapsed)).monospacedDigit()
                            .accessibilityIdentifier("board-rec-time")
                        Button { notesShown = true } label: {
                            Label(svc.notes.isEmpty ? "Notes" : "Notes \(svc.notes.count)", systemImage: "square.and.pencil")
                        }
                        .softButton()
                        .accessibilityIdentifier("board-rec-notes")
                        Button("Stop") { rec.stop() }.mainButton().tint(.red).accessibilityIdentifier("board-rec-stop")
                    }
                }
                if let p = rec.problem { Text(p).font(.nx(.footnote)).foregroundStyle(.red).frame(maxWidth: 260) }
            }
            if rec.mode != .idle, let line = saidNow {
                Text(line).font(.nx(.callout)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
                    .frame(maxWidth: 520).accessibilityIdentifier("board-rec-words")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
        .opacity(shows ? 1 : 0)
        .sheet(isPresented: $notesShown) { RecordingNotesSheet() }
    }

    private var shows: Bool {
        if rec.mode != .idle || rec.problem != nil { return true }
        guard let a = svc.active else { return false }
        return !a.filming
    }

    /// The words said at this moment of the recording being played.
    private var saidNow: String? {
        let t: Double = rec.elapsed
        var found: String?
        for w in rec.words {
            let start: Double = w.start
            let end: Double = max(w.end, start + 4)
            if start <= t + 0.3 && t < end { found = w.text }
        }
        return found
    }

    func clock(_ t: Double) -> String {
        let s = Int(max(0, t))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
