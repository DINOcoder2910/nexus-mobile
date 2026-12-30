import SwiftUI
import UIKit
import NexusCore

/// The video, episode, web page or book at the top of a card's page: the board's own drawing (SourceFace) and player (SourceLive).
struct CardSourceTop: UIViewRepresentable {
    let note: CardNote
    let canWrite: Bool
    /// a moment pressed in the words: played, then forgotten
    @Binding var playAt: Double?
    /// opens the source, a video at the second it was at
    let open: (CardNote) -> Void
    let pickEpisode: () -> Void
    let noteAt: (Double) -> Void
    let length: (Double) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    func makeUIView(context: Context) -> CardSourceView { CardSourceView() }
    func updateUIView(_ v: CardSourceView, context: Context) {
        v.open = open; v.pickEpisode = pickEpisode; v.noteAt = noteAt; v.length = length
        v.canWrite = canWrite
        v.show(note, folder: store.folder, dark: scheme == .dark)
        if let t = playAt {
            DispatchQueue.main.async { playAt = nil; v.play(at: t) }
        }
    }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CardSourceView, context: Context) -> CGSize? {
        let w: CGFloat = min(p.width ?? 560, 560)
        return CGSize(width: w, height: SourceFace.height(note, width: w) ?? 0)
    }
    static func dismantleUIView(_ v: CardSourceView, coordinator: ()) { v.stop() }
}

final class CardSourceView: UIView {
    var open: ((CardNote) -> Void)?
    var pickEpisode: (() -> Void)?
    var noteAt: ((Double) -> Void)?
    var length: ((Double) -> Void)?
    var canWrite = true
    private var note: CardNote?
    private var dark = false
    private var picture: UIImage?
    private var pictureURL: URL?
    private var live: SourceLive?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityIdentifier = "card-source-top"
        accessibilityTraits = .button
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ n: CardNote, folder: URL, dark: Bool) {
        // (his words don't change what is drawn)
        let same: Bool = note?.url == n.url && note?.source == n.source && note?.sound == n.sound
        let drawn: Bool = same && note?.pic == n.pic && note?.by == n.by && note?.length == n.length && self.dark == dark
        note = n
        if !same || self.dark != dark { stop() }
        self.dark = dark
        accessibilityLabel = [SourceCard.what(n) == .video || SourceCard.what(n) == .sound ? "Play" : "Open", SourceCard.by(n)].joined(separator: " ")
        if !drawn { setNeedsDisplay(); invalidateIntrinsicContentSize() }
        let u: URL? = SourcePictures.url(n, folder)
        guard u != pictureURL else { return }
        pictureURL = u
        picture = u.flatMap { CardLook.keptPicture($0) }
        guard picture == nil, let u else { return }
        Task { [weak self] in
            guard await SourcePictures.there(u) else { return }
            let i: UIImage? = await Task.detached(priority: .userInitiated) { CardLook.readPicture(u) }.value
            guard let i else { return }
            CardLook.keep(i, u)
            guard let self, self.pictureURL == u else { return }
            self.picture = i
            self.setNeedsDisplay()
        }
    }

    override func draw(_ rect: CGRect) {
        guard let note, let ctx = UIGraphicsGetCurrentContext() else { return }
        SourceFace.draw(note, in: bounds, dark: dark, image: picture, ctx)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        live?.place(bounds, zoom: 1)
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let note, let l = SourceLayout(note, width: bounds.width) else { return }
        let p: CGPoint = g.location(in: self)
        guard let s = l.hit(p) else { return }
        switch s {
        case .read, .outside, .open: open?(note)
        case .episodes: pickEpisode?()
        case .play: play()
        case .scrub: if let len = note.length, l.line.width > 0 { player()?.seek(len * Double(max(0, min(1, (p.x - l.line.minX) / l.line.width)))) }
        case .back: if let l = player() { l.seek(l.state.t - 15) }
        case .on: if let l = player() { l.seek(l.state.t + 30) }
        case .speed: player()?.nextSpeed()
        }
    }
    override func accessibilityActivate() -> Bool {
        guard let note else { return false }
        if SourceCard.what(note) == .video || SourceCard.what(note) == .sound { play() } else { open?(note) }
        return true
    }

    func play(at t: Double? = nil) {
        let fresh: Bool = live == nil
        guard let l = player(at: t) else { return }
        // (a video starts by itself where it is made)
        if fresh, SourceCard.what(l.note) == .video { return }
        l.play(at: t)
    }
    func stop() { live?.end() }

    private func player(at t: Double? = nil) -> SourceLive? {
        if let live { return live }
        guard let note, let l = SourceLive(item: note.id, note: note, dark: dark, paper: Kit.ui.page, picture: picture, canWrite: canWrite, at: t) else { return nil }
        l.onNote = { [weak self] t in self?.noteAt?(t) }
        l.onOutside = { [weak self] t in
            guard let self, var n = self.note else { return }
            if SourceCard.what(n) == .video { n.at = t }
            self.open?(n)
        }
        l.onLength = { [weak self] s in self?.length?(s) }
        l.onGone = { [weak self, weak l] in
            guard let self else { return }
            l?.removeFromSuperview()
            if self.live === l { self.live = nil }
            self.isAccessibilityElement = true
            self.setNeedsDisplay()
        }
        live = l
        isAccessibilityElement = false
        addSubview(l)
        l.place(bounds, zoom: 1)
        return l
    }
}
