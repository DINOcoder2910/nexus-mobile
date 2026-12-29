import AVFoundation
import Observation
import PhotosUI
import SwiftUI
import UIKit
import VisionKit
import NexusCore

/// What the live camera reads now, and the scanner itself for its photo.
@MainActor
@Observable
final class TravelSight {
    struct Seen: Equatable { var id: UUID; var text: String; var middle: CGPoint }

    @ObservationIgnored var seen: [Seen] = []
    @ObservationIgnored weak var scanner: DataScannerViewController?
    /// a block that was tapped stays, whatever comes to the middle
    var picked: String?
    var stopped = false

    /// The tapped words, or the ones nearest the middle of the picture.
    var words: String? {
        if let picked { return picked }
        guard let v = scanner?.view else { return nil }
        let c = CGPoint(x: v.bounds.midX, y: v.bounds.midY)
        var best: (far: CGFloat, text: String)?
        for s in seen where TravelWords.worth(s.text) {
            let far = hypot(s.middle.x - c.x, s.middle.y - c.y)
            if far < best?.far ?? .infinity { best = (far, s.text) }
        }
        return best?.text
    }
}

/// Travel's camera: held over a sign or a menu, the words in its middle (or the block tapped) are translated in a card at the foot. The
/// shutter, or a photo from the library, goes to the Translate sheet whole. Where Apple's scanner can't run there is only the photo way.
struct TravelCamera: View {
    let mine: String
    let theirs: String

    private struct Photo: Identifiable { let id = UUID(); let image: UIImage }
    private enum Way { case asking, live, photo, refused }

    @Environment(\.dismiss) private var dismiss
    @State private var way = Way.asking
    @State private var sight = TravelSight()
    @State private var translator = TravelTranslator()
    @State private var said: (words: String, text: String, engine: TravelWords.Turn.Engine)?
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
        .sheet(item: $photo) { TranslateSheet(source: .picture($0.image)) }
    }

    private func begin() async {
        if TestHooks.travelCheck { way = .photo; return }
        var allowed = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { allowed = await AVCaptureDevice.requestAccess(for: .video) }
        if !allowed { way = UIImagePickerController.isSourceTypeAvailable(.camera) ? .refused : .photo; return }
        way = DataScannerViewController.isSupported && DataScannerViewController.isAvailable ? .live : .photo
    }

    /// Looks a few times a second; words that hold still for two looks are translated, each once.
    private func read() async {
        var known: [String: (text: String, engine: TravelWords.Turn.Engine)] = [:]
        var before = ""
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            if sight.stopped { sight.stopped = false; way = .photo; return }
            guard photo == nil, let words = sight.words else { continue }
            if words != before { before = words; continue }
            if words == said?.words { continue }
            if let k = known[words] { said = (words, k.text, k.engine); problem = nil; continue }
            do {
                let r = try await translator.translate(words, from: theirs, to: mine, appleFirst: true)
                known[words] = r
                said = (words, r.text, r.engine)
                problem = nil
            } catch {
                if Task.isCancelled { return }
                problem = error.localizedDescription
                try? await Task.sleep(for: .seconds(2))
            }
        }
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
            } else if let s = said {
                HStack(alignment: .firstTextBaseline) {
                    Text(s.words).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2).travelTongue(theirs)
                    Spacer(minLength: 8)
                    Text(s.engine == .google ? "Google" : Device.isPhone ? "On this iPhone" : "On this iPad").font(.nx(.footnote)).foregroundStyle(Kit.faint)
                }
                ViewThatFits(in: .vertical) {
                    words(s.text)
                    ScrollView { words(s.text) }
                }
                .frame(maxHeight: 200)
                if sight.picked != nil {
                    TravelButton(title: "Read the middle again", icon: "viewfinder", id: "travel-camera-middle") { sight.picked = nil }
                }
            } else {
                Text("Hold it over the words, or tap them.").font(.nx(.body)).foregroundStyle(Kit.muted)
            }
            if let problem { Text(problem).font(.nx(.footnote)).foregroundStyle(Theme.soon) }
        }
        .padding(16)
        .frame(maxWidth: 640, alignment: .leading)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.nx(size: 24, .semibold)).foregroundStyle(Kit.ink).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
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

/// Apple's live text scanner. It is given the language to look for: by itself it reads only the device's own languages.
private struct TravelScanner: UIViewControllerRepresentable {
    let sight: TravelSight
    let lang: String
    let running: Bool

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let short = String(lang.prefix(2))
        let reads: [String] = DataScannerViewController.supportedTextRecognitionLanguages.filter { $0.hasPrefix(short) }
        let vc = DataScannerViewController(recognizedDataTypes: [.text(languages: reads)], qualityLevel: .balanced, recognizesMultipleItems: true,
                                           isHighFrameRateTrackingEnabled: false, isPinchToZoomEnabled: true, isGuidanceEnabled: false,
                                           isHighlightingEnabled: true)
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
                let middle = CGPoint(x: (b.topLeft.x + b.bottomRight.x) / 2, y: (b.topLeft.y + b.bottomRight.y) / 2)
                out.append(TravelSight.Seen(id: t.id, text: t.transcript, middle: middle))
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
