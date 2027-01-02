import AVFoundation
import NexusCore
import SwiftUI
import UIKit

/// One film open on this device: playing it with his cuts left out, cutting it, and what is said about it. Its frames come in two
/// kinds (NexusCore StudioTime): `sent`, of the film the laptop made, and `now`, of the film with the cuts out. The player always runs
/// in `now`; cuts and comments are kept in `sent`.
@MainActor
@Observable
final class StudioModel {
    /// Which end of a piece is being dragged.
    enum End { case start, end }

    let id: String
    private(set) var entry: StudioEntry?
    /// the folder was looked at (nil `entry` then means there is no such film)
    private(set) var looked = false
    private(set) var problem: String?
    private(set) var edit: StudioEdit?
    /// the cut under his finger, before it is let go
    private(set) var trying: StudioEdit?
    var picked: String?
    private(set) var playing = false
    /// the frame showing, in the film as it is now
    private(set) var now = 0
    /// over the player: the frame at the end he is dragging
    private(set) var peek: UIImage?
    /// behind the player: the frame it stands on, so nothing blinks while it changes to the film cut anew
    private(set) var still: UIImage?
    /// how far making the file to share is
    private(set) var making: Double?
    /// a newer version is named but its picture isn't here yet
    private(set) var newer = false
    /// changes when an end can't go further (a tap in the hand)
    private(set) var stops = 0
    /// changes with each cut, undone or not
    private(set) var cuts = 0
    /// the language that is heard now (StudioDub.swift)
    private(set) var hearing = StudioTongues.first
    /// for the UI check: the files the player's sound comes from
    private(set) var sounding = ""

    /// he is writing a new comment: a press on the picture points at something in it instead of playing
    var writing = false
    /// what the comment he is writing points at
    var pointed: StudioSpot?
    /// the comment he went to last
    private var chosen: String?

    let player = AVPlayer()
    /// The strip on screen: it moves with the film, between two frames too, without the screen being drawn again.
    @ObservationIgnored weak var strip: StudioStripView?
    /// where the film is, a part of a frame while it plays
    @ObservationIgnored private(set) var place: Double = 0

    @ObservationIgnored private var store: NexusStore?
    @ObservationIgnored private var reel: Reel?
    @ObservationIgnored private var token: Any?
    @ObservationIgnored private var playedTime: StudioTime?
    @ObservationIgnored private var changing = false
    @ObservationIgnored private var build = 0
    @ObservationIgnored private var writes = 0
    @ObservationIgnored private var wanted: Int?
    @ObservationIgnored private var seeking = false
    @ObservationIgnored private var peekWanted: Int?
    @ObservationIgnored private var peeking = false
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var tunes = 0

    /// The files of one version, opened once: a composition only points into them.
    private struct Reel {
        let picture: AVURLAsset
        let video: AVAssetTrack
        /// a dubbed language's own file; the film's own sound is in the picture's
        let soundFile: AVURLAsset?
        let sound: AVAssetTrack?
        let underFile: AVURLAsset?
        let under: AVAssetTrack?
        let heard: StudioHeard
    }

    init(id: String) { self.id = id }

    /// The page went: the film stops, and the player is no longer listened to (`load` starts that again).
    func close() {
        pause()
        if let token { player.removeTimeObserver(token) }
        token = nil
    }

    /// The film played to its end.
    func ended(_ item: Any?) {
        guard playing, (item as? AVPlayerItem) === player.currentItem else { return }
        playing = false
        let last: Int = max(0, time.total - 1)
        now = last
        move(Double(last))
    }

    /// The film as it shows: with the cut under his finger, when there is one.
    var live: StudioEdit? { trying ?? edit }
    var film: StudioFilm? { entry?.film }
    /// the piece he picked, as it is under his finger
    var pick: StudioPiece? {
        guard let picked, let p = live?.piece(picked), !p.out else { return nil }
        return p
    }
    var time: StudioTime { edit?.time ?? StudioTime(frames: 0, cuts: []) }
    /// the frame showing, in the film sent
    var sentNow: Int { time.sent(now) }
    var canWrite: Bool {
        guard let store else { return false }
        return store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil
    }

    /// What to mark in the picture: where the comment being written points, or the one he picked while its picture is the one showing.
    var pin: StudioSpot? {
        guard !playing, peek == nil else { return nil }
        if writing, let pointed { return pointed }
        guard let chosen, let n = entry?.notes.notes.first(where: { $0.id == chosen }), let spot = n.spot else { return nil }
        let at = whereIs(n)
        return !at.out && at.now == now ? spot : nil
    }

    // MARK: reading

    /// Reads the film and everyone's notes again: at first, and when sync or another window changed something of it.
    func load(_ store: NexusStore) async {
        self.store = store
        watch()
        let folder: URL = store.folder, id: String = self.id
        let before: Int = writes
        let fresh: StudioEntry? = await Task.detached(priority: .userInitiated) { StudioShelf.film(id, folder) }.value
        // (he cut or wrote while it was being read: what was read is older than what is here)
        if before != writes { await load(store); return }
        looked = true
        guard let fresh else {
            if edit == nil { entry = nil }
            return
        }
        await take(fresh)
    }

    private func take(_ fresh: StudioEntry) async {
        guard let old = entry, let had = edit, let reel else {
            // the first time, or its picture has come
            entry = fresh
            if fresh.picture == nil { return }
            let first = fresh.edit
            guard await open(fresh) else { return }
            edit = first
            await change(to: 0)
            return
        }
        if fresh.film.rev == old.film.rev {
            newer = false
            // (a sound that was on its way is here, or another language was picked on another device)
            let soundCame: Bool = fresh.plays(before: reel.heard.lang) != reel.heard
            entry = fresh
            if soundCame { _ = await open(fresh) }
            var next = edit ?? had
            let was: [StudioRange] = next.ranges
            let sent: Int = sentNow
            guard next.follow(entry?.notes ?? fresh.notes) || soundCame else { return }
            let same: Bool = next.ranges == was
            edit = next
            tidyPick()
            if !same || soundCame { await change(to: sent) }
            return
        }
        guard fresh.picture != nil else {
            // the version he is watching stays until the new one is whole
            newer = true
            entry?.notes = fresh.notes
            return
        }
        // a new version: on with it, at the same picture
        let sent: Int = sentNow
        let at = old.film.mainClip(at: sent)
        let place: Int = fresh.film.place(rev: old.film.rev, frame: sent, clip: at?.clip.id, off: at?.off)
        guard await open(fresh) else { return }
        newer = false
        entry = fresh
        trying = nil
        picked = nil
        edit = fresh.edit
        await change(to: place, sameFilm: false)
        let from: String = fresh.film.device
        store?.toast = .init(message: from.isEmpty ? "This is the new version" : "This is the new version from \(from)")
    }

    private func open(_ e: StudioEntry) async -> Bool {
        guard let url = e.picture else { return false }
        do {
            use(try await read(e, url, had: reel))
            problem = nil
            return true
        } catch {
            problem = "This film can’t be opened: \(error.localizedDescription)"
            return false
        }
    }

    private func use(_ r: Reel) {
        reel = r
        hearing = r.heard.lang
    }

    /// The files of a film in the language that is to be heard. The picture stays open when only the sound is another.
    private func read(_ e: StudioEntry, _ url: URL, had: Reel?) async throws -> Reel {
        let same: Reel? = had?.picture.url == url ? had : nil
        let picture: AVURLAsset = same?.picture ?? AVURLAsset(url: url)
        var video: AVAssetTrack? = same?.video
        if video == nil { video = try await picture.loadTracks(withMediaType: .video).first }
        guard let video else { throw CocoaError(.fileReadCorruptFile) }
        let heard: StudioHeard = e.plays(before: had?.heard.lang)
        var soundFile: AVURLAsset?
        var sound: AVAssetTrack?
        if heard.own {
            sound = try await picture.loadTracks(withMediaType: .audio).first
        } else if let cut = heard.cut {
            let file = AVURLAsset(url: cut)
            soundFile = file
            sound = (try? await file.loadTracks(withMediaType: .audio))?.first
        }
        var underFile: AVURLAsset?
        var under: AVAssetTrack?
        if let u = heard.under {
            let file = AVURLAsset(url: u)
            underFile = file
            under = (try? await file.loadTracks(withMediaType: .audio))?.first
        }
        return Reel(picture: picture, video: video, soundFile: soundFile, sound: sound, underFile: underFile, under: under, heard: heard)
    }

    // MARK: languages

    /// the language he wants to hear; `hearing` is another while its sound is still on its way
    var wish: String { entry?.wish ?? hearing }
    var soundComing: Bool {
        guard let entry else { return false }
        return entry.sound(entry.wish) == nil
    }

    /// Hears the film in a language from now on, here at once and on the laptop when the film is next open there.
    func hear(_ lang: String, faint: Bool? = nil) {
        guard let store, let entry else { return }
        let had: Bool = entry.notes.faint(entry.film)
        let soft: Bool = faint ?? had
        guard lang != entry.wish || soft != had else { return }
        add([StudioLine.speaks(lang, faint: lang == StudioTongues.first ? nil : soft, device: BoardLog.device)], store)
        Task { await tune() }
    }

    /// Whether he is still to be told of the voice that has to be fetched.
    func mustAskForVoice() async -> Bool {
        guard let store, let film else { return false }
        let root: URL = store.folder
        return await Task.detached(priority: .userInitiated) { !StudioShelf.voiceAgreed(film, root) }.value
    }

    func dub(_ lang: String) {
        guard let store, let film else { return }
        // (by now he has said yes to the voice, unless the laptop has it)
        add([StudioLine.dub(lang, voice: !film.voice, device: BoardLog.device)], store)
    }

    func reword(_ line: String, _ lang: String, _ text: String) {
        guard let store, let film else { return }
        add([StudioLine.words(text, line: line, lang: lang, film: film, device: BoardLog.device)], store)
    }

    func revoice(_ line: String, _ lang: String, _ voice: String) {
        guard let store, let film else { return }
        add([StudioLine.voice(voice, line: line, lang: lang, film: film, device: BoardLog.device)], store)
    }

    func takeBack(_ ask: StudioTongueAsk) {
        guard let store, let entry else { return }
        let all: [StudioTongueAsk] = entry.notes.waiting(like: ask, entry.film)
        TestTrace.note("STUDIO take back \(ask.id): \(all.count) waiting")
        guard !all.isEmpty else { return }
        add(all.map { StudioLine.gone($0.id, device: BoardLog.device) }, store)
        Task { await tune() }
    }

    /// Goes to a frame of the film sent; playing goes on from there.
    func go(sent: Int) { seek(time.now(sent)) }

    /// Changes the sound to the language he wants, when another is heard: the picture's file stays open, and playing goes on.
    private func tune() async {
        tunes += 1
        let mine: Int = tunes
        guard let e = entry, let url = e.picture, let had = reel, e.plays(before: had.heard.lang) != had.heard else { return }
        guard let r = try? await read(e, url, had: had), mine == tunes else { return }
        if entry?.film.rev != e.film.rev || reel?.picture !== had.picture {
            // a new version came meanwhile
            await tune()
            return
        }
        use(r)
        await change(to: sentNow)
    }

    // MARK: the film as it is now

    private func cm(_ frame: Int, _ film: StudioFilm) -> CMTime {
        let t = film.ticks(frame)
        return CMTime(value: t.value, timescale: t.scale)
    }

    /// What is left of the film, one piece after another, with the running sound under it.
    private func compose(_ e: StudioEdit) -> (film: AVMutableComposition, mix: AVMutableAudioMix?)? {
        guard let reel else { return nil }
        let film: StudioFilm = e.film
        let out = AVMutableComposition()
        guard let video = out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        let sound: AVMutableCompositionTrack? = reel.sound == nil ? nil : out.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        let t: StudioTime = e.time
        for (i, r) in t.kept.enumerated() {
            let range = CMTimeRange(start: cm(r.a, film), end: cm(r.b, film))
            let at: CMTime = cm(t.starts[i], film)
            do { try video.insertTimeRange(range, of: reel.video, at: at) } catch { return nil }
            if let sound, let from = reel.sound { try? sound.insertTimeRange(range, of: from, at: at) }
        }
        guard let from = reel.under, let under = out.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return (out, nil) }
        let level = AVMutableAudioMixInputParameters(track: under)
        for s in StudioSound.under(film, cuts: e.ranges) {
            let range = CMTimeRange(start: cm(s.from, film), end: cm(s.from + s.count, film))
            let at: CMTime = cm(s.at, film)
            try? under.insertTimeRange(range, of: from, at: at)
            level.setVolume(1, at: at)
            if s.short {
                // music that ends early goes down over its last half second instead of stopping dead
                let soft: Int = min(s.count, Int((film.fps / 2).rounded()))
                let down = CMTimeRange(start: cm(s.at + s.count - soft, film), end: cm(s.at + s.count, film))
                level.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: down)
            }
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = [level]
        return (out, mix)
    }

    /// Puts the film as it is cut now into the player, standing on (or playing on from) the same picture.
    private func change(to sent: Int, sameFilm: Bool = true) async {
        guard let edit, let entry, let url = entry.picture else { changing = false; return }
        build += 1
        let mine: Int = build
        changing = true
        var from: Int = sent
        let last: Int = max(0, edit.time.total - 1)
        now = min(edit.time.now(from), last)
        self.place = Double(now)
        let behind: UIImage? = await StudioPictures.shared.picture(url, film: edit.film, frame: edit.time.sent(now), whole: true)
        guard mine == build else { return }
        guard let made = compose(edit) else {
            changing = false
            problem = "This film can’t be played with these cuts"
            return
        }
        if let behind { still = behind }
        if playing && sameFilm, let was = playedTime {
            // it played on while this was made
            from = was.sent(edit.film.frame(atSeconds: player.currentTime().seconds))
        }
        let item = AVPlayerItem(asset: made.film)
        item.audioMix = made.mix
        wanted = nil
        seeking = false
        player.replaceCurrentItem(with: item)
        playedTime = edit.time
        if TestHooks.studio { sounding = Self.files(made.film) }
        changing = false
        peek = nil
        seek(min(edit.time.now(from), last))
        if playing { player.play() }
    }

    /// The files a composition's sound is read from, as the composition itself has them.
    private static func files(_ film: AVMutableComposition) -> String {
        var names: [String] = []
        for t in film.tracks where t.mediaType == .audio {
            let parts: [AVCompositionTrackSegment] = t.segments
            for p in parts {
                if let n = p.sourceURL?.lastPathComponent, !names.contains(n) { names.append(n) }
            }
        }
        return names.joined(separator: "+")
    }

    // MARK: playing

    private func move(_ p: Double) {
        place = p
        strip?.move(to: p)
    }

    private func watch() {
        guard token == nil else { return }
        player.actionAtItemEnd = .pause
        token = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            let seconds: Double = t.seconds
            MainActor.assumeIsolated { self?.tick(seconds) }
        }
    }

    private func tick(_ seconds: Double) {
        guard playing, !changing, !seeking, wanted == nil, let film else { return }
        let last: Int = max(0, time.total - 1)
        let frame: Int = min(film.frame(atSeconds: seconds), last)
        if frame != now { now = frame }
        move(min(seconds * film.fps, Double(last)))
        // the end, a call, headphones pulled out
        if player.rate == 0 { playing = false }
    }

    func toggle() { if playing { pause() } else { play() } }

    func play() {
        guard player.currentItem != nil, trying == nil else { return }
        // a recording going on keeps the sound as it has it
        if !RecordingService.shared.isRecording { try? AVAudioSession.sharedInstance().setCategory(.playback) }
        if now >= time.total - 1 { seek(0) }
        chosen = nil
        pointed = nil
        playing = true
        player.play()
    }

    func pause() {
        guard playing else { return }
        playing = false
        player.pause()
        if let film { seek(film.frame(atSeconds: player.currentTime().seconds)) }
    }

    func step(_ n: Int) {
        pause()
        seek(now + n)
    }

    /// Shows a frame of the film as it is now. Fast moves (a finger on the strip) show the latest one asked for, never a queue.
    func seek(_ frame: Int) {
        now = min(max(0, frame), max(0, time.total - 1))
        move(Double(now))
        wanted = now
        pump()
    }

    /// The strip moved under his finger.
    func scrub(_ frame: Int) {
        if playing { playing = false; player.pause() }
        let to: Int = min(max(0, frame), max(0, time.total - 1))
        guard to != now else { return }
        now = to
        place = Double(to)
        wanted = to
        pump()
    }

    private func pump() {
        guard !seeking, !changing, let to = wanted, let film, player.currentItem != nil else { return }
        wanted = nil
        seeking = true
        player.seek(to: StudioPictures.middle(to, film), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.seeking = false
                    self?.pump()
                }
            }
        }
    }

    // MARK: cutting

    func startTrim(_ id: String) {
        pause()
        picked = id
        stopped = false
        trying = edit
    }

    /// The end he drags, at a frame of the film sent.
    func trim(_ id: String, _ end: End, to frame: Int) {
        guard var next = edit, let p = next.piece(id), !p.out else { return }
        let can = next.limits(p)
        let range: ClosedRange<Int> = end == .start ? can.from : can.to
        let at: Int = min(max(frame, range.lowerBound), range.upperBound)
        let atStop: Bool = frame < range.lowerBound || frame > range.upperBound
        if atStop && !stopped { stops += 1 }
        stopped = atStop
        _ = end == .start ? next.trim(id, from: at) : next.trim(id, to: at)
        trying = next
        peekWanted = end == .start ? at : max(0, at - 1)
        look()
    }

    func endTrim(_ id: String, _ end: End) {
        guard let next = trying else { return }
        trying = nil
        peekWanted = nil
        guard let p = next.piece(id), next != edit else { peek = nil; return }
        commit(next, at: end == .start ? p.from : max(p.from, p.to - 1))
    }

    /// VoiceOver and the keyboard: an end moved by some frames.
    func nudge(_ id: String, _ end: End, by n: Int) {
        guard let p = edit?.piece(id), !p.out else { return }
        startTrim(id)
        trim(id, end, to: (end == .start ? p.from : p.to) + n)
        endTrim(id, end)
    }

    /// The frame at the end under his finger, over the player: the latest one asked for.
    private func look() {
        guard !peeking, let f = peekWanted, let film, let url = entry?.picture else { return }
        peekWanted = nil
        peeking = true
        Task {
            let got: UIImage? = await StudioPictures.shared.picture(url, film: film, frame: f, whole: true)
            peeking = false
            if trying != nil, let got { peek = got }
            look()
        }
    }

    func canSplit() -> Bool { edit?.canSplit(at: sentNow) ?? false }

    func split() {
        guard var next = edit else { return }
        let at: Int = sentNow
        guard next.split(at: at) else { return }
        commit(next, at: at)
        picked = next.piece(at: at)?.id
    }

    func remove(_ id: String) {
        guard var next = edit, let p = next.piece(id), next.remove(id) else { return }
        // the playhead stays with the picture it is on, or goes to where the film goes on
        let at: Int = sentNow
        commit(next, at: at >= p.from && at < p.to ? p.to : at)
        picked = nil
    }

    func putBack(_ id: String) {
        guard var next = edit else { return }
        let whole: Bool = next.piece(id)?.out ?? false
        guard next.putBack(id) else { return }
        commit(next, at: whole ? (next.piece(id)?.from ?? sentNow) : sentNow)
        picked = id
    }

    func undo() { turn { $0.undo() } }
    func redo() { turn { $0.redo() } }

    private func turn(_ go: (inout StudioEdit) -> Bool) {
        guard var next = edit, trying == nil, go(&next) else { return }
        commit(next, at: sentNow)
        tidyPick()
    }

    private func tidyPick() {
        if let picked, let p = edit?.piece(picked), !p.out { return }
        picked = nil
    }

    private func commit(_ next: StudioEdit, at sent: Int) {
        guard let had = edit else { return }
        let recut: Bool = next.ranges != had.ranges
        edit = next
        cuts += 1
        if let store { add([StudioLine.cuts(next, device: BoardLog.device)], store) }
        guard recut else { peek = nil; return }
        changing = true
        now = min(next.time.now(sent), max(0, next.time.total - 1))
        place = Double(now)
        Task { await change(to: sent) }
    }

    // MARK: what is said

    func say(_ text: String, at sent: Int, spot: StudioSpot? = nil, to: StudioNote? = nil) {
        guard let film, let store else { return }
        add([StudioLine.note(text, at: sent, film: film, spot: spot, to: to?.id, by: BoardLog.device, device: BoardLog.device)], store)
    }

    func change(_ n: StudioNote, text: String) {
        guard let store else { return }
        add([StudioLine.edit(n.id, text: text, device: BoardLog.device)], store)
    }

    func tick(_ n: StudioNote, _ on: Bool) {
        guard let store else { return }
        add([StudioLine.done(n.id, on, device: BoardLog.device)], store)
    }

    func delete(_ n: StudioNote) {
        guard let store else { return }
        add([StudioLine.gone(n.id, device: BoardLog.device)], store)
        var toast = NexusStore.Toast(message: "Comment deleted")
        toast.action = .init(label: "Undo", testId: "studio-comment-undo") { [weak self] in self?.sayAgain(n) }
        store.toast = toast
    }

    /// Undo of a delete: said again, with its answers.
    private func sayAgain(_ n: StudioNote) {
        guard let store else { return }
        let id: String = StudioLine.newId()
        let device: String = BoardLog.device
        var lines: [String] = [StudioLine.again(n, to: parent(of: n), device: device, id: id)]
        for a in n.answers { lines.append(StudioLine.again(a, to: id, device: device)) }
        if n.done { lines.append(StudioLine.done(id, true, device: device)) }
        add(lines, store)
    }

    @ObservationIgnored private var parents: [String: String] = [:]
    private func parent(of n: StudioNote) -> String? { parents[n.id] }

    func deleteAnswer(_ a: StudioNote, of n: StudioNote) {
        parents[a.id] = n.id
        delete(a)
    }

    /// Where a comment is in the film as it is now, and whether its picture has been cut out.
    func whereIs(_ n: StudioNote) -> (now: Int, sent: Int, out: Bool) {
        guard let film else { return (0, 0, false) }
        let sent: Int = film.place(rev: n.rev, frame: n.frame, clip: n.clip, off: n.off)
        let t: StudioTime = time
        return (min(t.now(sent), max(0, t.total - 1)), sent, t.isOut(sent))
    }

    func go(to n: StudioNote) {
        pause()
        seek(whereIs(n).now)
        chosen = n.id
    }

    /// Adds lines to this device's own notes, the one file here it writes.
    private func add(_ lines: [String], _ store: NexusStore) {
        guard canWrite else { return }
        let rel: String = Studio.notesPath(film: id, device: BoardLog.device)
        do {
            let file: URL = store.folder.appendingPathComponent(rel)
            try FolderAccess.append(file, (StudioShelf.endsOpen(file) ? "\n" : "") + lines.joined())
            writes += 1
            entry?.notes = StudioShelf.notes(id, store.folder)
            store.didWrite(touched: [rel])
        } catch {
            store.problem = "That couldn’t be kept: \(error.localizedDescription)"
        }
    }

    // MARK: sharing

    /// The film as he trimmed it, as a file for the share sheet.
    func share() async {
        guard making == nil, let edit, let entry, let url = entry.picture else { return }
        pause()
        making = 0
        defer { making = nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("studio-share", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = dir.appendingPathComponent(Self.fileName(entry.film.name) + ".mp4")
        do {
            if edit.ranges.isEmpty && reel?.under == nil && reel?.heard.own != false {
                try FileManager.default.copyItem(at: url, to: out)
            } else {
                guard let made = compose(edit), let ex = AVAssetExportSession(asset: made.film, presetName: AVAssetExportPresetHighestQuality) else { throw CocoaError(.fileWriteUnknown) }
                ex.audioMix = made.mix
                ex.outputURL = out
                ex.outputFileType = .mp4
                ex.shouldOptimizeForNetworkUse = true
                let follow = Task { @MainActor [weak self] in
                    while !Task.isCancelled {
                        self?.making = Double(ex.progress)
                        try? await Task.sleep(for: .milliseconds(200))
                    }
                }
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in ex.exportAsynchronously { c.resume() } }
                follow.cancel()
                if ex.status != .completed { throw ex.error ?? CocoaError(.fileWriteUnknown) }
            }
            PdfShare.present(out)
        } catch {
            store?.problem = "The film couldn’t be made: \(error.localizedDescription)"
        }
    }

    static func fileName(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines).union(.controlCharacters)
        let clean: String = name.components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? "Film" : String(clean.prefix(80))
    }
}
