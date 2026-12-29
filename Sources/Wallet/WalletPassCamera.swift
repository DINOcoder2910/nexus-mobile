import SwiftUI
import AVFoundation
import NexusCore

/// The camera on a paper pass or another phone's screen: it takes the photo by itself once it sees the barcode, and the button takes one
/// without. The photo is in memory only. (Apple's own camera page keeps no code and can't be told what to look for.)
struct WalletPassCamera: View {
    /// for a barcode; else it is a plain camera
    var looks = true
    /// nil: closed without one
    let done: (WalletShot?, WalletCodeSeen?) -> Void

    @State private var allowed: Bool?
    @State private var eye = WalletEye()
    @State private var busy = false
    @State private var lit = false
    @State private var problem: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if allowed == true { WalletEyeView(eye: eye).ignoresSafeArea() }
            if allowed == false {
                VStack(spacing: 12) {
                    Text("Nexus can’t use the camera").font(.nx(.headline, .semibold)).foregroundStyle(.white)
                    Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }.buttonStyle(.borderedProminent)
                }
            }
        }
        .overlay(alignment: .topTrailing) { WalletCloseButton { done(nil, nil) } }
        .overlay(alignment: .bottom) { if allowed == true { foot } }
        .task {
            allowed = await AVCaptureDevice.requestAccess(for: .video)
            guard allowed == true else { return }
            eye.start(looks: looks) { take($0) }
        }
        .onDisappear { eye.stop() }
        .preferredColorScheme(.dark)
    }

    private var foot: some View {
        VStack(spacing: 16) {
            Text(problem ?? (looks ? "Hold the barcode in view. No barcode? Take a photo." : "Take a photo of it."))
                .font(.nx(.body, .medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.black.opacity(0.6), in: Capsule())
                .accessibilityIdentifier("wallet-camera-words")
            HStack(spacing: 36) {
                Color.clear.frame(width: 48, height: 48)
                Button { take(nil) } label: {
                    Circle().fill(.white).frame(width: 64, height: 64).padding(5).overlay(Circle().stroke(.white, lineWidth: 3))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityLabel("Take a photo")
                .accessibilityIdentifier("wallet-camera-take")
                if eye.hasLight {
                    Button { lit.toggle(); eye.light(lit) } label: {
                        Image(systemName: lit ? "bolt.fill" : "bolt.slash").font(.title3).foregroundStyle(.white).frame(width: 48, height: 48)
                            .background(.black.opacity(0.6), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(lit ? "Turn the light off" : "Turn the light on")
                    .accessibilityIdentifier("wallet-camera-light")
                } else { Color.clear.frame(width: 48, height: 48) }
            }
        }
        .padding(.bottom, 24)
    }

    private func take(_ seen: WalletCodeSeen?) {
        guard !busy else { return }
        busy = true
        problem = nil
        Task {
            let shot = await eye.photo()
            guard let shot else {
                busy = false
                problem = "The photo didn’t come out. Try again."
                return
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            done(shot, seen)
        }
    }
}

/// The camera behind it. Its session runs on a queue of its own; everything else is the main thread's.
@MainActor
final class WalletEye: NSObject, AVCaptureMetadataOutputObjectsDelegate, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "nexus.wallet.camera")
    private let stills = AVCapturePhotoOutput()
    private var camera: AVCaptureDevice?
    private var found: ((WalletCodeSeen) -> Void)?
    private var waiting: CheckedContinuation<WalletShot?, Never>?
    var hasLight: Bool { camera?.hasTorch ?? false }

    func start(looks: Bool, found: @escaping (WalletCodeSeen) -> Void) {
        guard camera == nil, let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back), let input = try? AVCaptureDeviceInput(device: cam),
              session.canAddInput(input) else { return }
        camera = cam
        self.found = found
        session.beginConfiguration()
        session.sessionPreset = .photo
        session.addInput(input)
        if session.canAddOutput(stills) { session.addOutput(stills) }
        let codes = AVCaptureMetadataOutput()
        if looks, session.canAddOutput(codes) {
            session.addOutput(codes)
            codes.setMetadataObjectsDelegate(self, queue: .main)
            codes.metadataObjectTypes = [.aztec, .qr, .pdf417, .code128].filter { codes.availableMetadataObjectTypes.contains($0) }
        }
        session.commitConfiguration()
        let s = session
        queue.async { s.startRunning() }
    }
    func stop() {
        found = nil
        waiting?.resume(returning: nil)
        waiting = nil
        let s = session
        queue.async { s.stopRunning() }
    }
    func light(_ on: Bool) {
        guard let camera, camera.hasTorch, (try? camera.lockForConfiguration()) != nil else { return }
        camera.torchMode = on ? .on : .off
        camera.unlockForConfiguration()
    }
    /// The picture upright, however the device is held.
    func turn(_ angle: CGFloat) {
        guard let c = stills.connection(with: .video), c.isVideoRotationAngleSupported(angle) else { return }
        c.videoRotationAngle = angle
    }

    func photo() async -> WalletShot? {
        guard waiting == nil, session.isRunning, stills.connection(with: .video) != nil else { return nil }
        return await withCheckedContinuation { c in
            waiting = c
            stills.capturePhoto(with: AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg]), delegate: self)
        }
    }

    nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        let seen = objects.lazy.compactMap { $0 as? AVMetadataMachineReadableCodeObject }.compactMap { o -> WalletCodeSeen? in
            guard let t = o.stringValue, !t.isEmpty else { return nil }
            switch o.type {
            case .aztec: return WalletCodeSeen(text: t, format: "aztec")
            case .qr: return WalletCodeSeen(text: t, format: "qr")
            case .pdf417: return WalletCodeSeen(text: t, format: "pdf417")
            case .code128: return WalletCodeSeen(text: t, format: "code128")
            default: return nil
            }
        }.first
        guard let seen else { return }
        // (the delegate's queue is the main one)
        MainActor.assumeIsolated { found?(seen) }
    }
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let shot = photo.fileDataRepresentation().flatMap { WalletShot.of($0) }
        Task { @MainActor in
            waiting?.resume(returning: shot)
            waiting = nil
        }
    }
}

private struct WalletEyeView: UIViewRepresentable {
    let eye: WalletEye

    func makeUIView(context: Context) -> Pane {
        let v = Pane(frame: .zero)
        v.eye = eye
        v.preview.session = eye.session
        v.preview.videoGravity = .resizeAspectFill
        v.isAccessibilityElement = true
        v.accessibilityLabel = "Camera"
        return v
    }
    func updateUIView(_ v: Pane, context: Context) {}

    final class Pane: UIView {
        weak var eye: WalletEye?
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        // swiftlint:disable:next force_cast
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let way = window?.windowScene?.interfaceOrientation else { return }
            let angle: CGFloat
            switch way {
            case .landscapeRight: angle = 0
            case .landscapeLeft: angle = 180
            case .portraitUpsideDown: angle = 270
            default: angle = 90
            }
            if let c = preview.connection, c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
            eye?.turn(angle)
        }
    }
}
