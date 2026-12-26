import AVFoundation
import UIKit
import WebKit
import NexusCore

/// What a player says of itself.
struct SourceState: Equatable {
    var t: Double = 0
    var length: Double = 0
    var playing = false
    /// it came to its end
    var ended = false
    var bad = false
}

@MainActor
protocol SourceEngine: AnyObject {
    /// a video's picture; nil for sound
    var film: UIView? { get }
    var onChange: ((SourceState) -> Void)? { get set }
    func play()
    func pause()
    /// `t`: where it is from now on, playing or not
    func seek(_ t: Double)
    func speed(_ s: Double)
    func end()
}

/// An episode: an AVPlayer made at the first Play.
@MainActor
final class SoundEngine: SourceEngine {
    let film: UIView? = nil
    var onChange: ((SourceState) -> Void)?
    private let url: URL
    private var av: AVPlayer?
    private var timer: Timer?
    private var state: SourceState
    private var rate: Double
    private var seeking = 0

    init(_ url: URL, at t: Double, length: Double, speed: Double) {
        self.url = url
        state = SourceState(t: t, length: length)
        rate = speed
    }

    func play() {
        // (it failed before: tried afresh)
        if state.bad { av = nil; state.bad = false }
        // while something records here the sound session is the recorder's: it plays in that one
        if RecordingService.shared.active == nil { try? AVAudioSession.sharedInstance().setCategory(.playback) }
        if av == nil {
            let p = AVPlayer(url: url)
            av = p
            if state.t >= 1 { jump(p, state.t) }
        }
        av?.defaultRate = Float(rate)
        av?.play()
        state.playing = true
        state.ended = false
        watch()
        onChange?(state)
    }

    func pause() {
        av?.pause()
        state.playing = false
        timer?.invalidate()
        onChange?(state)
    }

    func seek(_ t: Double) {
        state.t = max(0, state.length > 0 ? min(t, state.length) : t)
        state.ended = false
        if let av { jump(av, state.t) }
        onChange?(state)
    }

    private func jump(_ p: AVPlayer, _ t: Double) {
        seeking += 1
        p.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 0.5, preferredTimescale: 600)) { [weak self] _ in
            Task { @MainActor in self?.seeking -= 1 }
        }
    }

    func speed(_ s: Double) {
        rate = s
        av?.defaultRate = Float(s)
        if state.playing { av?.rate = Float(s) }
    }

    func end() {
        timer?.invalidate()
        av?.pause()
        av = nil
        onChange = nil
    }

    private func watch() {
        timer?.invalidate()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(t, forMode: .common) // (goes on while the board scrolls)
        timer = t
    }

    private func look() {
        guard let av, let item = av.currentItem else { return }
        var s = state
        if item.status == .failed { s.bad = true; s.playing = false } else {
            let d: Double = item.duration.seconds, now: Double = av.currentTime().seconds
            if d.isFinite, d > 1 { s.length = d }
            if seeking == 0, now.isFinite { s.t = max(0, now) }
            s.playing = av.timeControlStatus != .paused
            if !s.playing, s.length > 1, s.t >= s.length - 0.5 {
                s.ended = true
                s.t = 0
                jump(av, 0)
            }
        }
        if !s.playing { timer?.invalidate() }
        guard s != state else { return }
        state = s
        onChange?(s)
    }
}

/// A YouTube video in YouTube's own player: a page of ours with only its frame in it (an app's web view needs a real address of its own,
/// or YouTube answers 152 or 153), told and heard the way the laptop's SourceCard.tsx does. Made when Play is pressed.
@MainActor
final class FilmEngine: NSObject, SourceEngine, WKNavigationDelegate, WKUIDelegate {
    var film: UIView? { web }
    var onChange: ((SourceState) -> Void)?
    private let web: WKWebView
    private var state: SourceState
    private var heard = false

    /// WebKit holds on to its handler: this one doesn't hold on to the player.
    private final class Ear: NSObject, WKScriptMessageHandler {
        weak var to: FilmEngine?
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.hear(m.body) }
    }

    init(_ id: String, at t: Double, length: Double) {
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        let ear = Ear()
        c.userContentController.add(ear, name: "film")
        web = WKWebView(frame: .zero, configuration: c)
        state = SourceState(t: t, length: length, playing: true)
        super.init()
        ear.to = self
        web.navigationDelegate = self
        web.uiDelegate = self
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isOpaque = false
        web.backgroundColor = .black
        let home: String = "https://" + (Bundle.main.bundleIdentifier ?? "app.nexus.mobile").lowercased()
        if RecordingService.shared.active == nil { try? AVAudioSession.sharedInstance().setCategory(.playback) }
        web.loadHTMLString(Self.page(id, from: Int(t), home: home), baseURL: URL(string: home + "/"))
        // no word from it at all: YouTube is out of reach
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, !self.heard else { return }
            self.state.bad = true
            self.state.playing = false
            self.onChange?(self.state)
        }
    }

    private static func page(_ id: String, from: Int, home: String) -> String {
        """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{position:fixed;inset:0;width:100%;height:100%;border:0}</style></head><body>
        <iframe id="f" allowfullscreen allow="autoplay; encrypted-media; picture-in-picture; fullscreen" referrerpolicy="strict-origin-when-cross-origin"
         src="https://www.youtube-nocookie.com/embed/\(id)?autoplay=1&rel=0&playsinline=1&start=\(from)&enablejsapi=1&origin=\(home)"></iframe>
        <script>
        const f = document.getElementById('f'), YT = 'https://www.youtube-nocookie.com';
        let known = false, state = -1, hushed = false;
        const tell = (m) => f.contentWindow.postMessage(JSON.stringify({ ...m, id: 1, channel: 'widget' }), YT);
        const say = (func, ...args) => tell({ event: 'command', func, args });
        const out = (m) => webkit.messageHandlers.film.postMessage(m);
        const go = () => { hushed = false; say('playVideo'); };
        const hush = () => { hushed = true; say('pauseVideo'); };
        const ask = setInterval(() => { if (known) { clearInterval(ask); return; } tell({ event: 'listening' }); say('addEventListener', 'onError'); say('addEventListener', 'onStateChange'); }, 250);
        addEventListener('message', (e) => {
          if (e.source !== f.contentWindow || typeof e.data !== 'string') return;
          let m; try { m = JSON.parse(e.data); } catch { return; }
          known = true;
          if (m.event === 'onError') { out({ error: Number(m.info) }); return; }
          const i = m.info && typeof m.info === 'object' ? m.info : m.event === 'onStateChange' ? { playerState: Number(m.info) } : {};
          const s = {};
          if (typeof i.currentTime === 'number') s.t = i.currentTime;
          if (i.duration > 1) s.length = i.duration;
          if (i.playerState != null && i.playerState !== state) {
            state = i.playerState;
            if (state === 1 && hushed) { state = -1; say('pauseVideo'); }
            else { s.state = state; if (state === 0 || state === 2) hushed = false; }
          }
          out(s);
        });
        </script></body></html>
        """
    }

    private func hear(_ body: Any) {
        guard let m = body as? [String: Any] else { return }
        heard = true
        func n(_ k: String) -> Double? { (m[k] as? NSNumber)?.doubleValue }
        var s = state
        if let e = n("error") {
            guard [2, 5, 100, 101, 150, 152, 153].contains(Int(e)) else { return }
            s.bad = true
            s.playing = false
        }
        if let t = n("t") { s.t = t }
        if let l = n("length") { s.length = l }
        if let v = n("state").map({ Int($0) }) {
            if v == 1 { s.playing = true; s.ended = false }
            if v == 2 { s.playing = false }
            if v == 0 { s.playing = false; s.ended = true }
        }
        guard s != state else { return }
        state = s
        onChange?(s)
    }

    private func run(_ js: String) { web.evaluateJavaScript(js, completionHandler: nil) }
    func play() { run("go()") }
    func pause() { run("hush()") }
    func seek(_ t: Double) { state.t = t; run("say('seekTo', \(max(0, t)), true)") }
    func speed(_ s: Double) {}
    func end() {
        onChange = nil
        heard = true
        web.configuration.userContentController.removeScriptMessageHandler(forName: "film")
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil) // (a web view let go of can play on for a moment)
        web.removeFromSuperview()
    }

    /// The frame may go where it likes; the page itself stays (YouTube's name in the corner leads out of the card).
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.targetFrame?.isMainFrame == true && action.navigationType == .linkActivated ? .cancel : .allow)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.navigationType == .linkActivated, let u = action.request.url, SourceCard.isWeb(u.absoluteString) { UIApplication.shared.open(u) }
        return nil
    }
}

/// The UI tests' player: it only counts.
@MainActor
final class CountingEngine: SourceEngine {
    let film: UIView?
    var onChange: ((SourceState) -> Void)?
    private var state: SourceState
    private var timer: Timer?

    init(film on: Bool, at t: Double, length: Double) {
        if on {
            let l = UILabel()
            l.text = "The video plays here"
            l.textAlignment = .center
            l.textColor = .white
            l.backgroundColor = .black
            l.accessibilityIdentifier = "src-film"
            film = l
        } else { film = nil }
        state = SourceState(t: t, length: length)
        if on { DispatchQueue.main.async { [weak self] in self?.play() } }
    }
    func play() {
        if SourceTest.bad { state.bad = true; onChange?(state); return }
        state.playing = true
        timer?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.count() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        onChange?(state)
    }
    private func count() { state.t += 0.5; onChange?(state) }
    func pause() { timer?.invalidate(); state.playing = false; onChange?(state) }
    func seek(_ t: Double) { state.t = max(0, state.length > 0 ? min(t, state.length) : t); onChange?(state) }
    func speed(_ s: Double) {}
    func end() { timer?.invalidate(); onChange = nil }
}

/// The player over a card that plays (or was just paused): real controls where the card drew them, and the only one in the app. It lies
/// over the board's ink, so it goes back to the drawn card as soon as he writes on while it is paused.
@MainActor
final class SourceLive: UIView {
    /// the one that plays
    private(set) static weak var current: SourceLive?

    /// the board's item, and its note
    let item: String
    let note: CardNote
    var onNote: ((Double) -> Void)?
    var onOutside: ((Double) -> Void)?
    var onLength: ((Double) -> Void)?
    var onGone: (() -> Void)?

    private(set) var state: SourceState
    private let engine: any SourceEngine
    private let video: Bool
    private let canWrite: Bool
    private let dark: Bool
    private var saved: Double
    private var ended = false

    private let frameBox = UIView()
    private let by = UILabel(), now = UILabel(), all = UILabel(), said = UILabel()
    private let noteButton = UIButton(type: .system), outButton = UIButton(type: .system), badButton = UIButton(type: .system)
    private let back = UIButton(type: .system), go = UIButton(type: .system), on = UIButton(type: .system), speed = UIButton(type: .system)
    private let art = UIImageView()
    private let line = UISlider()
    nonisolated(unsafe) private var observer: NSObjectProtocol?

    /// Nil when the note has nothing to play. A video starts as it is made; an episode waits for `play()`.
    init?(item: String, note: CardNote, dark: Bool, paper: UIColor, picture: UIImage?, canWrite: Bool, at: Double? = nil) {
        guard let what = SourceCard.what(note), what == .video || what == .sound else { return nil }
        let t: Double = at ?? (what == .video ? SourceCard.start(note, heard: SourceHeard.to(note.id)) : SourceHeard.to(note.id)), length: Double = note.length ?? 0
        if SourceTest.on { engine = CountingEngine(film: what == .video, at: t, length: length) }
        else if what == .video, let id = SourceCard.youtubeId(note.url) { engine = FilmEngine(id, at: t, length: length) }
        else if let u = note.sound.flatMap({ URL(string: $0) }) { engine = SoundEngine(u, at: t, length: length, speed: SourceHeard.speed) }
        else { return nil }
        self.item = item
        self.note = note
        self.dark = dark
        self.canWrite = canWrite
        video = what == .video
        state = SourceState(t: t, length: length, playing: what == .video)
        saved = t
        super.init(frame: .zero)
        Self.current?.end()
        Self.current = self
        overrideUserInterfaceStyle = dark ? .dark : .light
        backgroundColor = paper
        art.image = picture
        setUp()
        engine.onChange = { [weak self] s in self?.changed(s) }
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            // nothing outside the board says what plays, so it doesn't play on there
            MainActor.assumeIsolated { self?.pause() }
        }
        show()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func play(at t: Double? = nil) {
        if let t { engine.seek(t); keep(t) }
        engine.play()
    }
    func pause() { engine.pause() }
    func seek(_ t: Double) {
        let to: Double = max(0, state.length > 0 ? min(t, state.length) : t)
        engine.seek(to)
        keep(to)
    }

    /// Stops it and gives the card its drawn top back; where he was is kept.
    func end() {
        guard !ended else { return }
        ended = true
        keep(state.ended ? 0 : state.t)
        engine.end()
        if Self.current === self { Self.current = nil }
        removeFromSuperview()
        onGone?()
    }

    private func keep(_ t: Double) {
        saved = t
        SourceHeard.keep(note.id, t)
    }

    private func changed(_ s: SourceState) {
        guard !ended else { return }
        let was: SourceState = state
        state = s
        if s.length > 1, note.length == nil, was.length <= 1 { onLength?(s.length.rounded()) }
        if s.ended, !was.ended { keep(0) } else if was.playing && !s.playing || abs(s.t - saved) > 5, !s.ended { keep(s.t) }
        show()
    }

    // MARK: its controls

    private func setUp() {
        let ink = CardLook.ink(dark), muted = CardLook.muted(dark)
        accessibilityIdentifier = video ? "src-video" : "src-sound"
        by.font = SourceLayout.byFont
        by.textColor = muted
        by.text = SourceCard.by(note)
        by.accessibilityIdentifier = "src-by"
        addSubview(by)
        words(noteButton, ink, "src-note") { [weak self] in
            guard let self else { return }
            let t: Double = self.state.t
            self.pause()
            self.onNote?(t)
        }
        symbol(outButton, "arrow.up.right.square", 14, muted, video ? "Open in the browser" : "Open its page", "src-outside") { [weak self] in self?.outside() }
        said.font = SourceLayout.timeFont
        said.textColor = muted
        said.numberOfLines = 0
        said.accessibilityIdentifier = "src-said"
        if video {
            frameBox.backgroundColor = .black
            frameBox.layer.cornerRadius = 9
            frameBox.clipsToBounds = true
            addSubview(frameBox)
            if let f = engine.film { frameBox.addSubview(f) }
            said.textAlignment = .center
            said.font = SourceLayout.byFont
            words(badButton, ink, "src-bad-open") { [weak self] in self?.outside() }
            badButton.configuration?.title = "Open in the browser"
            badButton.configuration?.background.backgroundColor = CardLook.wash(dark)
            frameBox.addSubview(said)
            frameBox.addSubview(badButton)
            return
        }
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = 9
        art.backgroundColor = CardLook.wash(dark)
        if art.image == nil {
            art.image = UIImage(systemName: "mic", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24))
            art.tintColor = CardLook.faint(dark)
            art.contentMode = .center
        }
        addSubview(art)
        line.minimumTrackTintColor = SourceFace.accent(dark)
        line.accessibilityLabel = "Where it is"
        line.accessibilityIdentifier = "src-scrub"
        let small = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { c in
            SourceFace.accent(dark).setFill()
            c.cgContext.fillEllipse(in: CGRect(x: 1, y: 1, width: 14, height: 14))
        }
        line.setThumbImage(small, for: .normal)
        line.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.now.text = SourceCard.clock(Double(self.line.value))
            if !self.line.isTracking { self.seek(Double(self.line.value)) }
        }, for: .valueChanged)
        line.addAction(UIAction { [weak self] _ in self.map { $0.seek(Double($0.line.value)) } }, for: [.touchUpInside, .touchUpOutside])
        addSubview(line)
        for (l, id) in [(now, "src-now"), (all, "src-length")] {
            l.font = SourceLayout.timeFont
            l.textColor = CardLook.faint(dark)
            l.accessibilityIdentifier = id
            addSubview(l)
        }
        all.textAlignment = .right
        symbol(back, "gobackward.15", 21, ink, "Back 15 seconds", "src-back") { [weak self] in self.map { $0.seek($0.state.t - 15) } }
        symbol(on, "goforward.30", 21, ink, "On 30 seconds", "src-on") { [weak self] in self.map { $0.seek($0.state.t + 30) } }
        symbol(go, "play.fill", 15, CardLook.back(nil, dark: dark), "Play", "src-play") { [weak self] in self?.toggle() }
        go.configuration?.background.backgroundColor = ink
        go.configuration?.background.cornerRadius = 18
        go.configuration?.background.backgroundInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
        words(speed, ink, "src-speed") { [weak self] in self?.nextSpeed() }
        speed.accessibilityHint = "How fast it plays"
        addSubview(said)
    }

    func toggle() { if state.playing { pause() } else { engine.play() } }
    func nextSpeed() {
        SourceHeard.speed = SourceCard.nextSpeed(SourceHeard.speed)
        engine.speed(SourceHeard.speed)
        show()
    }
    private func outside() { pause(); onOutside?(state.t) }

    private func symbol(_ b: UIButton, _ name: String, _ size: CGFloat, _ color: UIColor, _ label: String, _ id: String, _ act: @escaping () -> Void) {
        var c = UIButton.Configuration.plain()
        c.image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size))
        c.baseForegroundColor = color
        c.contentInsets = .zero
        b.configuration = c
        b.accessibilityLabel = label
        b.accessibilityIdentifier = id
        b.addAction(UIAction { _ in act() }, for: .primaryActionTriggered)
        addSubview(b)
    }
    private func words(_ b: UIButton, _ color: UIColor, _ id: String, _ act: @escaping () -> Void) {
        var c = UIButton.Configuration.plain()
        c.baseForegroundColor = color
        c.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)
        c.titleLineBreakMode = .byTruncatingTail
        c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
            var a = a
            a.font = SourceLayout.actFont
            return a
        }
        b.configuration = c
        b.accessibilityIdentifier = id
        b.addAction(UIAction { _ in act() }, for: .primaryActionTriggered)
        addSubview(b)
    }

    private func show() {
        let t: String = SourceCard.clock(state.t)
        let line: String = "Note at " + t
        if noteButton.configuration?.title != line { noteButton.configuration?.title = line }
        noteButton.isHidden = !canWrite || state.bad || (!video && !state.playing && state.t < 1)
        if video {
            engine.film?.isHidden = state.bad
            frameBox.backgroundColor = state.bad ? CardLook.wash(dark) : .black
            said.isHidden = !state.bad
            badButton.isHidden = !state.bad
            outButton.isHidden = state.bad
            said.text = "This video plays only on YouTube."
            return
        }
        if !self.line.isTracking {
            self.line.maximumValue = Float(max(1, state.length))
            self.line.value = Float(state.t)
            now.text = t
        }
        self.line.isEnabled = state.length > 0
        self.line.accessibilityValue = t
        all.text = state.length > 0 ? SourceCard.clock(state.length) : ""
        for v in [self.line, now, all] as [UIView] { v.isHidden = state.bad }
        said.isHidden = !state.bad
        said.text = "It didn’t play. Its site may be out of reach just now."
        let name: String = state.playing ? "Pause" : "Play"
        if go.accessibilityLabel != name {
            go.accessibilityLabel = name
        }
        go.configuration?.image = UIImage(systemName: state.playing ? "pause.fill" : "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15))
        speed.configuration?.title = SourceCard.speedWords(SourceHeard.speed)
        speed.accessibilityLabel = "Speed " + SourceCard.speedWords(SourceHeard.speed)
    }

    // MARK: its place

    /// Over the card's top: `r` in the board view's points, drawn at the board's zoom.
    func place(_ r: CGRect, zoom: CGFloat) {
        let size = CGSize(width: r.width / zoom, height: r.height / zoom)
        if bounds.size != size { bounds = CGRect(origin: .zero, size: size); setNeedsLayout() }
        if transform.a != zoom { transform = CGAffineTransform(scaleX: zoom, y: zoom); sharpen(zoom) }
        center = CGPoint(x: r.midX, y: r.midY)
    }

    /// Words and symbols drawn for the zoom, so they aren't a small picture made larger.
    private func sharpen(_ zoom: CGFloat) {
        let k: CGFloat = max(1, min(4, zoom)) * max(1, traitCollection.displayScale)
        func walk(_ v: UIView) {
            if v is WKWebView { return }
            if v is UILabel || v is UIImageView, abs(v.contentScaleFactor - k) > 0.2 { v.contentScaleFactor = k }
            for s in v.subviews { walk(s) }
        }
        walk(self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let l = SourceLayout(note, width: bounds.width) else { return }
        noteButton.frame = l.note.insetBy(dx: 0, dy: -max(0, 44 - l.note.height) / 2)
        if video {
            let p: CGRect = l.picture ?? .zero
            frameBox.frame = p
            engine.film?.frame = frameBox.bounds
            said.frame = CGRect(x: 10, y: p.height / 2 - 34, width: p.width - 20, height: 24)
            badButton.frame = CGRect(x: max(0, p.width / 2 - 90), y: p.height / 2 - 6, width: min(180, p.width), height: 44)
            outButton.frame = CGRect(x: bounds.width - 40, y: l.by.midY - 22, width: 44, height: 44)
            by.frame = CGRect(x: 0, y: l.by.minY, width: max(0, l.note.minX - 4), height: l.by.height)
            // (the row under the picture is lower than a finger: its buttons reach over the picture's edge, but the picture is on top)
            bringSubviewToFront(frameBox)
            return
        }
        art.isHidden = l.picture == nil
        art.frame = l.picture ?? .zero
        by.frame = l.by
        if let b = l.box(.outside) { outButton.frame = CGRect(x: b.midX - 22, y: b.midY - 22, width: 44, height: 40) } else { outButton.isHidden = true }
        line.frame = l.line
        now.frame = l.times
        all.frame = l.times
        said.frame = CGRect(x: l.line.minX, y: l.line.minY, width: l.line.width, height: l.times.maxY - l.line.minY)
        for (b, s) in [(back, SourceLayout.Spot.back), (go, .play), (on, .on), (speed, .speed)] {
            b.frame = l.box(s) ?? .zero
            b.isHidden = l.box(s) == nil
        }
    }

    /// A finger a little outside still has the buttons at the edge, as large as they are laid out.
    override func point(inside p: CGPoint, with event: UIEvent?) -> Bool {
        bounds.contains(p) || subviews.contains { !$0.isHidden && $0 is UIControl && $0.frame.contains(p) }
    }
}
