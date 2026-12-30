import SwiftUI
import UIKit
import NexusCore

/// A photo with its words in his language, each over the words it is for (Dec 30 2026): pinch or tap twice to look closer, tap a block for
/// the original. Read on this device; translated by TravelTranslator, so without internet too once the languages are downloaded.
struct TravelPhoto: View {
    let image: UIImage
    let mine: String
    let theirs: String

    private enum Stage: Equatable { case reading, translating, ready, none(String), failed(String) }

    @Environment(\.dismiss) private var dismiss
    @State private var stage = Stage.reading
    @State private var translator = TravelTranslator()
    @State private var page: TravelReader.Page?
    @State private var blocks: [TravelOverlay.Block] = []
    @State private var said: [String: TravelOverlay.Answer] = [:]
    @State private var original = false
    @State private var picked: Int?
    /// raised by Try again
    @State private var tries = 0

    var body: some View {
        VStack(spacing: 0) {
            top
            TravelPicture(image: image, size: page?.size ?? .zero, blocks: blocks, prices: prices, said: said, original: original) { picked = $0 }
                .overlay(alignment: .bottom) { card }
            foot
        }
        .background { Color.black.ignoresSafeArea() }
        .background { TravelApple(translator: translator, mine: mine, theirs: theirs) }
        .task(id: tries) { await run() }
        .onDisappear { TravelSpeaker.shared.stop() }
    }

    /// what is read and stays as it is: a translation doesn't grow over it
    private var prices: [CGRect] {
        guard let page else { return [] }
        return page.lines.map(\.box).filter { b in !blocks.contains { $0.box.contains(CGPoint(x: b.midX, y: b.midY)) } }
    }

    private func run() async {
        do {
            if page == nil {
                stage = .reading
                let p = try await TravelReader.read(image, theirs)
                if Task.isCancelled { return }
                let home = mine
                page = p
                blocks = TravelOverlay.blocks(p.lines, mine: mine, theirs: theirs) { TravelReader.isIn(home, $0) }
            }
            guard !blocks.isEmpty else {
                stage = .none("No \(PhraseTranslation.name(theirs)) words were found. Try a closer or sharper photo.")
                return
            }
            stage = .translating
            // (whether the languages are on this device has to be known first)
            await translator.look(mine, theirs)
            said = try await translator.translate(all: blocks.map(\.text), from: theirs, to: mine)
            if Task.isCancelled { return }
            stage = .ready
        } catch TravelReader.Trouble.language {
            stage = .none("\(PhraseTranslation.name(theirs)) can't be read off a picture on this \(Device.isPhone ? "iPhone" : "iPad").")
        } catch {
            if Task.isCancelled { return }
            stage = .failed(page == nil ? "The words couldn't be read." : error.localizedDescription)
        }
    }

    // MARK: round the picture

    private var top: some View {
        HStack {
            Text("\(PhraseTranslation.name(theirs)) to \(PhraseTranslation.name(mine))").font(.nx(.callout, .semibold)).foregroundStyle(.white)
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.nx(size: 18, .semibold)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).background(.white.opacity(0.18), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("travel-photo-close")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var card: some View {
        if let b = blocks.first(where: { $0.id == picked }) {
            TravelBlockCard(original: b.text, text: said[b.text]?.text, engine: said[b.text]?.engine, mine: mine, theirs: theirs) { picked = nil }
                .modifier(TravelCard())
                .padding(.bottom, 8)
        }
    }

    private var foot: some View {
        ZStack {
            switch stage {
            case .reading: LoadingNote(what: "Reading the words", now: true).modifier(TravelCard())
            case .translating: LoadingNote(what: "Translating", now: true).modifier(TravelCard())
            case .none(let why): Text(why).font(.nx(.body)).foregroundStyle(Kit.ink).accessibilityIdentifier("travel-photo-none").modifier(TravelCard())
            case .failed(let why): ProblemNote(what: why, id: "travel-photo-problem") { tries += 1 }.modifier(TravelCard())
            case .ready: TravelPhotoSwitch(original: $original)
            }
        }
        .frame(minHeight: 60)
        .padding(.vertical, 8)
    }
}

private struct TravelPhotoSwitch: View {
    @Binding var original: Bool

    var body: some View {
        KitSwitch(items: [(false, "Translation"), (true, "Original")], selection: $original, tall: true,
                  ids: ["travel-photo-translation", "travel-photo-original"])
            .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }
}

/// A card over the camera's or a photo's picture.
struct TravelCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: 640, alignment: .leading)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .padding(.horizontal, 16)
    }
}

/// The picture, fitted, with the translations on it.
private struct TravelPicture: UIViewRepresentable {
    let image: UIImage
    /// the size the boxes were measured in
    let size: CGSize
    let blocks: [TravelOverlay.Block]
    let prices: [CGRect]
    let said: [String: TravelOverlay.Answer]
    let original: Bool
    let onPick: (Int?) -> Void

    func makeUIView(context: Context) -> TravelCanvas { TravelCanvas(image: image) }

    func updateUIView(_ v: TravelCanvas, context: Context) {
        v.onPick = onPick
        v.show(size: size, blocks: blocks, prices: prices, said: said.mapValues(\.text), original: original)
    }
}

/// Apple's own zooming and panning over the picture; the labels lie on the picture, so they go with it.
final class TravelCanvas: UIScrollView, UIScrollViewDelegate {
    private let content = UIView()
    private let picture: UIImageView
    private var labels: [Int: TravelLabel] = [:]
    private var fitted = CGSize.zero
    private var measured = CGSize.zero
    private var blocks: [TravelOverlay.Block] = []
    private var prices: [CGRect] = []
    private var said: [String: String] = [:]
    private var original = false
    var onPick: ((Int?) -> Void)?

    init(image: UIImage) {
        picture = UIImageView(image: image)
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = 6
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        backgroundColor = .black
        clipsToBounds = true
        addSubview(content)
        content.addSubview(picture)
        accessibilityIdentifier = "travel-photo-picture"
        let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice(_:)))
        twice.numberOfTapsRequired = 2
        let once = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        once.require(toFail: twice)
        addGestureRecognizer(twice)
        addGestureRecognizer(once)
    }

    required init?(coder: NSCoder) { fatalError("made in code") }

    func show(size: CGSize, blocks: [TravelOverlay.Block], prices: [CGRect], said: [String: String], original: Bool) {
        if original != self.original {
            self.original = original
            for l in labels.values { l.isHidden = original }
        }
        guard size != measured || blocks != self.blocks || said != self.said else { return }
        (measured, self.blocks, self.prices, self.said) = (size, blocks, prices, said)
        place()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != fitted, bounds.width > 0, bounds.height > 0 { fit() }
        middle()
    }

    /// The whole picture in the room there is, from the start again after a turn of the device.
    private func fit() {
        fitted = bounds.size
        zoomScale = 1
        let s = picture.image?.size ?? .zero
        guard s.width > 0, s.height > 0 else { return }
        let k = min(bounds.width / s.width, bounds.height / s.height)
        content.frame = CGRect(x: 0, y: 0, width: s.width * k, height: s.height * k)
        picture.frame = content.bounds
        contentSize = content.frame.size
        place()
    }

    private func middle() {
        content.center = CGPoint(x: max(contentSize.width, bounds.width) / 2, y: max(contentSize.height, bounds.height) / 2)
    }

    /// A box of the reader's on the fitted picture.
    private func onPicture(_ b: CGRect) -> CGRect {
        let kx = content.bounds.width / measured.width, ky = content.bounds.height / measured.height
        return CGRect(x: b.minX * kx, y: b.minY * ky, width: b.width * kx, height: b.height * ky)
    }

    private func place() {
        for l in labels.values { l.removeFromSuperview() }
        labels = [:]
        guard measured.width > 0, measured.height > 0, content.bounds.width > 0 else { return }
        let these = blocks.filter { said[$0.text]?.isEmpty == false }
        let boxes = these.map { onPicture($0.box).insetBy(dx: -3, dy: -1) }
        let tall = content.bounds.height / measured.height
        let places = TravelOverlay.places(boxes, keep: prices.map(onPicture), within: content.bounds, least: TravelLabel.least) { i, size in
            let b = these[i]
            // words from top to bottom: the translation is laid on its side
            let room = b.upright ? CGSize(width: size.height, height: size.width) : size
            let top = max(TravelLabel.least, (b.upright ? b.box.width / max(1, CGFloat(b.lines)) : b.line) * tall * 0.85)
            return TravelLabel.fits(self.said[b.text] ?? "", room, top: top)
        }
        for (b, p) in zip(these, places) {
            let l = TravelLabel(id: "travel-photo-block")
            l.frame = p.frame
            l.say(said[b.text] ?? "", font: p.font, turned: b.upright)
            l.accessibilityValue = b.text
            l.onPress = { [weak self] in self?.onPick?(b.id) }
            l.isHidden = original
            // (the tap itself is the canvas's; a press by VoiceOver or a UI test needs a view that can be touched)
            l.isUserInteractionEnabled = true
            l.sharp(zoomScale)
            content.addSubview(l)
            labels[b.id] = l
        }
    }

    // MARK: fingers

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { middle() }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        for l in labels.values { l.sharp(scale) }
    }

    @objc private func tappedTwice(_ g: UITapGestureRecognizer) {
        if zoomScale > 1.05 { setZoomScale(1, animated: true); return }
        let p = g.location(in: content), side = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
        zoom(to: CGRect(x: p.x - side.width / 2, y: p.y - side.height / 2, width: side.width, height: side.height), animated: true)
    }

    /// The block under the finger, or the nearest within 22 points: a row of a menu is thinner than a finger.
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: content)
        guard measured.width > 0 else { return }
        var best: (id: Int, far: CGFloat)?
        for b in blocks {
            let r = original ? onPicture(b.box) : labels[b.id]?.frame ?? onPicture(b.box)
            let far = hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) * zoomScale
            if far <= 22, far < best?.far ?? .infinity { best = (b.id, far) }
        }
        onPick?(best?.id)
    }
}
