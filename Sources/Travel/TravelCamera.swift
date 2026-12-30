import AVFoundation
import Observation
import PhotosUI
import SwiftUI
import UIKit
import VisionKit
import NexusCore

/// What the live camera reads now, and the labels that stand over it.
@MainActor
@Observable
final class TravelSight {
    struct Seen: Equatable { var id: UUID; var text: String; var box: CGRect }

    @ObservationIgnored var seen: [Seen] = [] { didSet { follow() } }
    @ObservationIgnored weak var scanner: DataScannerViewController?
    @ObservationIgnored private var labels: [UUID: Label] = [:]
    /// a block that was tapped, until it is closed
    var picked: String?
    var stopped = false

    /// at most this many translations at a time, the ones nearest the middle
    private static let most = 12

    private struct Label {
        let view: TravelLabel
        /// where its words stood when it was placed, and where it was put
        var words: CGRect
        var place: CGRect
    }

    /// The blocks to have in his language, nearest the middle first.
    func wanted(mine: String, theirs: String) -> [Seen] {
        guard let v = scanner?.view else { return [] }
        let all = seen.filter { TravelOverlay.wanted($0.text, mine: mine, theirs: theirs) }
        return TravelOverlay.nearest(all.map(\.box), to: CGPoint(x: v.bounds.midX, y: v.bounds.midY), most: Self.most).map { all[$0] }
    }

    /// Puts a label over each of these; one whose words read a little differently now keeps what it says until that is known.
    func label(_ these: [Seen], said: (String) -> String?) {
        guard let over = scanner?.overlayContainerView, let v = scanner?.view else { return }
        // (a tap is the scanner's: it says which block)
        over.isUserInteractionEnabled = false
        var texts: [(at: Seen, text: String)] = []
        for s in these { if let t = said(s.text) ?? labels[s.id]?.view.accessibilityLabel, !t.isEmpty { texts.append((s, t)) } }
        let others = seen.filter { s in !texts.contains { $0.at.id == s.id } }.map(\.box)
        let places = TravelOverlay.places(texts.map { $0.at.box.insetBy(dx: -3, dy: -2) }, keep: others, within: v.bounds, least: 13) { i, size in
            TravelLabel.fits(texts[i].text, size, top: 30)
        }
        for (t, p) in zip(texts, places) {
            let view = labels[t.at.id]?.view ?? TravelLabel(id: "travel-live-block")
            if view.superview !== over { over.addSubview(view) }
            view.say(t.text, font: max(p.font, 9))
            labels[t.at.id] = Label(view: view, words: t.at.box, place: p.frame)
        }
        let kept = Set(texts.map(\.at.id))
        for (id, l) in labels where !kept.contains(id) { l.view.removeFromSuperview(); labels[id] = nil }
        follow()
    }

    func clear() {
        for l in labels.values { l.view.removeFromSuperview() }
        labels = [:]
    }

    /// Every move of the camera: the labels go with their words, and go away with them.
    private func follow() {
        guard !labels.isEmpty, let v = scanner?.view, let over = scanner?.overlayContainerView else { return }
        let now = Dictionary(seen.map { ($0.id, $0.box) }, uniquingKeysWith: { a, _ in a })
        for (id, l) in labels {
            guard let box = now[id] else { l.view.removeFromSuperview(); labels[id] = nil; continue }
            let k = l.words.width > 0 ? min(2, max(0.5, box.width / l.words.width)) : 1
            l.view.transform = .identity
            l.view.bounds = CGRect(origin: .zero, size: l.place.size)
            let at = CGPoint(x: box.midX + (l.place.midX - l.words.midX) * k, y: box.midY + (l.place.midY - l.words.midY) * k)
            l.view.center = v.convert(at, to: over)
            l.view.transform = CGAffineTransform(scaleX: k, y: k)
        }
    }
}

/// Travel's camera: held over a sign or a menu, the translation stands over the words themselves; a tapped block's original is in a card at
/// the foot. The shutter, or a photo from the library, opens TravelPhoto. Where Apple's scanner can't run there is only the photo way.
struct TravelCamera: View {
    let mine: String
    let theirs: String

    private struct Photo: Identifiable { let id = UUID(); let image: UIImage }
    private enum Way { case asking, live, photo, refused }

    @Environment(\.dismiss) private var dismiss
    @State private var way = Way.asking
    @State private var sight = TravelSight()
    @State private var translator = TravelTranslator()
    @State private var looks = TravelOverlay.Looks()
    @State private var problem: String?
    @State private var photo: Photo?
    @State private var item: PhotosPickerItem?
    @State private var taking = false
    @State private var snapping = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if way == .live { TravelScanner(sight: sight, lang: theirs, running: photo == nil).ignoresSafeArea() }
            VStack(spacing: 0) {
                top
                Spacer(minLength: 0)
                card
                buttons
            }
        }
        .background { TravelApple(translator: translator, mine: mine, theirs: theirs) }
        .task { await begin() }
        .task(id: way == .live) { if way == .live { await read() } }
        .onChange(of: item) { _, now in if let now { Task { await load(now) } } }
        .fullScreenCover(isPresented: $taking) {
            PhotoTaker { image in
                taking = false
                // (the camera goes before the sheet comes: two at once and the second is dropped)
                if let image { Task { try? await Task.sleep(for: .milliseconds(600)); photo = Photo(image: image) } }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $photo) { TravelPhoto(image: $0.image, mine: mine, theirs: theirs) }
    }

    private func begin() async {
        if TestHooks.travelCheck { way = .photo; return }
        var allowed = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { allowed = await AVCaptureDevice.requestAccess(for: .video) }
        if !allowed { way = UIImagePickerController.isSourceTypeAvailable(.camera) ? .refused : .photo; return }
        way = DataScannerViewController.isSupported && DataScannerViewController.isAvailable ? .live : .photo
    }

    /// Looks a few times a second; words that hold still for two looks are asked for, all new ones together and at most once a second.
    private func read() async {
        var next = ContinuousClock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            if sight.stopped { sight.stopped = false; sight.clear(); way = .photo; return }
            guard photo == nil else { continue }
            let these = sight.wanted(mine: mine, theirs: theirs)
            label(these)
            // (a price or a word of his own among a block's lines stays as it is)
            let parts = these.flatMap { TravelOverlay.parts($0.text, theirs: theirs) }.filter { TravelOverlay.wanted($0, mine: mine, theirs: theirs) }
            guard ContinuousClock.now >= next else { continue }
            let new = looks.look(parts)
            guard !new.isEmpty else { continue }
            next = .now + .seconds(1)
            do {
                looks.learn(try await translator.translate(all: new, from: theirs, to: mine, appleFirst: true))
                if Task.isCancelled { return }
                problem = nil
                label(sight.wanted(mine: mine, theirs: theirs))
            } catch {
                if Task.isCancelled { return }
                problem = error.localizedDescription
                next = .now + .seconds(2)
            }
        }
    }

    private func label(_ these: [TravelSight.Seen]) { sight.label(these) { answer($0)?.text } }

    /// What a block says in his language, once all its lines are known.
    private func answer(_ text: String) -> TravelOverlay.Answer? {
        looks.said(TravelOverlay.parts(text, theirs: theirs)) { !TravelOverlay.wanted($0, mine: mine, theirs: theirs) }
    }

    private func load(_ now: PhotosPickerItem) async {
        let data = try? await now.loadTransferable(type: Data.self)
        item = nil
        if let data, let image = UIImage(data: data) { photo = Photo(image: image) } else { problem = "That photo couldn't be opened. Pick another." }
    }

    private func shutter() {
        guard way == .live, let s = sight.scanner else { taking = true; return }
        guard !snapping else { return }
        snapping = true
        Task {
            if let image = try? await s.capturePhoto() { photo = Photo(image: image) } else { problem = "The photo didn't come out. Press it again." }
            snapping = false
        }
    }

    // MARK: over the picture

    private var top: some View {
        HStack {
            Text("\(PhraseTranslation.name(theirs)) to \(PhraseTranslation.name(mine))")
                .font(.nx(.callout, .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 14).frame(height: 40).background(.black.opacity(0.55), in: Capsule())
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.nx(size: 18, .semibold)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).background(.black.opacity(0.55), in: Circle())
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("travel-camera-close")
        }
        .padding(16)
    }

    @ViewBuilder private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            if way == .refused {
                ProblemNote(what: "Nexus isn't allowed to use the camera. Turn it on in Settings, or pick a photo.", actionLabel: "Settings", id: "travel-camera-refused") {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
            } else if way == .photo {
                Text("Take a photo of the words, or pick one.").font(.nx(.body)).foregroundStyle(Kit.ink).accessibilityIdentifier("travel-camera-photo-only")
                if TestHooks.travelCheck {
                    TravelButton(title: "Sample menu", icon: "doc.text.image", id: "travel-camera-sample") { photo = Photo(image: TestHooks.travelMenu()) }
                }
            } else if let words = sight.picked {
                let a = answer(words)
                TravelBlockCard(original: words, text: a?.text, engine: a?.engine, mine: mine, theirs: theirs) { sight.picked = nil }
            } else if problem == nil {
                Text("Hold it over the words. Tap a translation for the original.").font(.nx(.body)).foregroundStyle(Kit.muted)
            }
            if let problem { Text(problem).font(.nx(.footnote)).foregroundStyle(Theme.soon) }
        }
        .modifier(TravelCard())
    }

    private var buttons: some View {
        HStack {
            PhotosPicker(selection: $item, matching: .images) {
                Image(systemName: "photo.on.rectangle").font(.nx(size: 22)).foregroundStyle(.white).frame(width: 56, height: 56)
                    .background(.white.opacity(0.18), in: Circle())
            }
            .accessibilityLabel("Pick a photo")
            .accessibilityIdentifier("travel-camera-pick")
            Spacer()
            Button { shutter() } label: {
                Circle().fill(.white).frame(width: 68, height: 68).padding(5).overlay { Circle().stroke(.white, lineWidth: 3) }
            }
            .disabled(way == .refused || way == .asking || snapping)
            .opacity(way == .refused || snapping ? 0.4 : 1)
            .accessibilityLabel("Take a photo")
            .accessibilityIdentifier("travel-camera-shutter")
            Spacer()
            Color.clear.frame(width: 56, height: 56)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .frame(maxWidth: 520)
    }
}

/// Apple's live text scanner, without its own highlighting: the labels stand there. It is given the language to look for: by itself it reads only the device's own languages.
private struct TravelScanner: UIViewControllerRepresentable {
    let sight: TravelSight
    let lang: String
    let running: Bool

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let short = String(lang.prefix(2))
        let reads: [String] = DataScannerViewController.supportedTextRecognitionLanguages.filter { $0.hasPrefix(short) }
        let vc = DataScannerViewController(recognizedDataTypes: [.text(languages: reads)], qualityLevel: .balanced, recognizesMultipleItems: true,
                                           isHighFrameRateTrackingEnabled: true, isPinchToZoomEnabled: true, isGuidanceEnabled: false,
                                           isHighlightingEnabled: false)
        vc.delegate = context.coordinator
        sight.scanner = vc
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if running, !vc.isScanning {
            guard (try? vc.startScanning()) == nil else { return }
            // (the camera can be a moment late, just after it was allowed or another part of the phone let go of it: once more)
            let s = sight
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                if s.scanner === vc, !vc.isScanning, (try? vc.startScanning()) == nil { s.stopped = true }
            }
        } else if !running, vc.isScanning {
            vc.stopScanning()
        }
    }

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) { vc.stopScanning() }

    func makeCoordinator() -> Coordinator { Coordinator(sight: sight) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let sight: TravelSight
        init(sight: TravelSight) { self.sight = sight }

        private func take(_ all: [RecognizedItem]) {
            var out: [TravelSight.Seen] = []
            for i in all {
                guard case .text(let t) = i else { continue }
                let b = t.bounds
                let xs = [b.topLeft.x, b.topRight.x, b.bottomLeft.x, b.bottomRight.x], ys = [b.topLeft.y, b.topRight.y, b.bottomLeft.y, b.bottomRight.y]
                guard let x = xs.min(), let y = ys.min(), let right = xs.max(), let under = ys.max() else { continue }
                out.append(TravelSight.Seen(id: t.id, text: t.transcript, box: CGRect(x: x, y: y, width: right - x, height: under - y)))
            }
            sight.seen = out
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) { take(allItems) }
        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) { take(allItems) }
        func dataScanner(_ dataScanner: DataScannerViewController, didRemove removedItems: [RecognizedItem], allItems: [RecognizedItem]) { take(allItems) }
        func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            if case .text(let t) = item, TravelWords.worth(t.transcript) { sight.picked = t.transcript }
        }
        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            sight.stopped = true
        }
    }
}
