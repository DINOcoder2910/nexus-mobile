import AVFoundation
import NexusCore
import SwiftUI

/// What plays on a recording's page (Dec 23 2026): where it is, whether it plays and how fast. A view that shows the time reads
/// `now` itself, so only the playhead and the clock are drawn again as it plays, never the page.
@MainActor
@Observable
final class RecPlayer {
    private(set) var av: AVPlayer?
    private(set) var now: Double = 0
    /// `now` in whole seconds, for a clock (read a tenth as often)
    private(set) var second = 0
    private(set) var playing = false
    private(set) var rate: Float = 1
    private(set) var muted = false
    /// the paragraph being said, for the transcript's own line
    private(set) var para: Int?
    @ObservationIgnored private var starts: [Double] = []
    @ObservationIgnored private var dragging = false
    @ObservationIgnored nonisolated(unsafe) private var watched: (player: AVPlayer, token: Any)?

    static let speeds: [Float] = [0.75, 1, 1.25, 1.5, 1.75, 2]

    var has: Bool { av != nil }

    func open(_ url: URL) {
        close()
        let p = AVPlayer(url: url)
        av = p
        // the player also calls this when it starts, stops and jumps (a video's own buttons too)
        let every = CMTime(value: 1, timescale: 10)
        let token = p.addPeriodicTimeObserver(forInterval: every, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        watched = (p, token)
    }

    func close() {
        av?.pause()
        if let w = watched { w.player.removeTimeObserver(w.token) }
        watched = nil
        av = nil
        playing = false
        now = 0
        second = 0
        para = nil
    }

    deinit {
        guard let w = watched else { return }
        DispatchQueue.main.async { w.player.removeTimeObserver(w.token) }
    }

    /// where each paragraph of the transcript begins
    func follow(_ starts: [Double]) {
        self.starts = starts
        place()
    }

    private func tick() {
        guard let av else { return }
        let on = av.timeControlStatus != .paused
        if on != playing { playing = on }
        let t = av.currentTime().seconds
        if !dragging, t.isFinite, abs(t - now) > 0.04 { now = max(0, t); place() }
    }

    private func place() {
        if Int(now) != second { second = Int(now) }
        let p = now > 0 ? RecordingTrack.said(at: now, starts: starts) : nil
        if p != para { para = p }
    }

    private func play() {
        guard let av else { return }
        // while something records here the sound session is the recorder's: it plays in that one
        if RecordingService.shared.active == nil { try? AVAudioSession.sharedInstance().setCategory(.playback) }
        av.defaultRate = rate
        av.play()
        playing = true
    }

    func pause() {
        av?.pause()
        playing = false
    }

    func toggle() {
        guard let av else { return }
        if playing { pause(); return }
        if let d = av.currentItem?.duration.seconds, d.isFinite, now >= d - 0.3 { av.seek(to: .zero); now = 0; place() }
        play()
    }

    /// plays from a time
    func seek(_ at: Double) {
        guard let av else { return }
        dragging = false
        now = max(0, at)
        place()
        av.seek(to: CMTime(seconds: now, preferredTimescale: 600))
        play()
    }

    /// a finger moves along the line: the playhead and the clock follow it, the sound comes where it lets go
    func drag(_ at: Double) {
        guard av != nil else { return }
        dragging = true
        now = max(0, at)
        place()
    }

    func dragged(_ keep: Bool) {
        guard dragging else { return }
        if keep { seek(now) } else { dragging = false; tick() }
    }

    func setRate(_ r: Float) {
        rate = r
        av?.defaultRate = r
        if playing { av?.rate = r }
    }

    func setMuted(_ m: Bool) {
        muted = m
        av?.isMuted = m
    }
}

/// A recording's transcript read into what the line and the words need, once, off the main thread: a three-hour meeting has
/// thousands of paragraphs.
struct RecTrackData: Sendable {
    struct Line: Identifiable, Sendable { let id: String; let i: Int }
    var paras: [Recordings.Segment] = []
    var ps: [RecordingTrack.Para] = []
    var starts: [Double] = []
    /// the transcript's rows, with ids no other row of the page has
    var lines: [Line] = []
    var words = 0
    var total: Double = 1
    var voices: [RecordingTrack.Voice] = []
    /// the bars across a wide line and across a phone's
    var wide: [RecordingTrack.Bar] = []
    var narrow: [RecordingTrack.Bar] = []
    /// where a decision or an undated date was heard
    var heard: [String: Double] = [:]

    static func read(_ file: URL, duration: Double, proposal: Recordings.Proposal?, marks: [Double], subject: String?) -> RecTrackData {
        var d = RecTrackData()
        let v = (try? FolderAccess.read(file)).flatMap { try? JSONValue.parse($0) }
        if let t = v.flatMap({ Recordings.Transcript(json: $0) }) {
            d.paras = t.paragraphs()
            d.words = t.words
        }
        let names = proposal?.speakers ?? [:]
        d.ps = d.paras.map { p in .init(start: p.start, text: p.text, who: p.speaker.map { names[$0] ?? $0 } ?? "") }
        d.starts = d.ps.map(\.start)
        d.lines = d.ps.indices.map { Line(id: "para-\($0)", i: $0) }
        let index = RecordingTrack.Index(d.ps)
        for text in RecordingTrack.untimed(proposal) { if let at = index.heardAt(text) { d.heard[text] = at } }
        d.total = RecordingTrack.length(duration, d.ps, marks: marks)
        d.voices = RecordingTrack.voices(d.ps, subject: subject)
        d.wide = RecordingTrack.bars(d.ps, total: d.total)
        d.narrow = RecordingTrack.bars(d.ps, total: d.total, count: 84)
        return d
    }
}
