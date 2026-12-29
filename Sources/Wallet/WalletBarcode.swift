import SwiftUI
import CoreImage
import Vision
import NexusCore

/// A pass's code as it is shown at a gate: drawn from its text, black on white with white round it on a dark screen too, and in whole
/// pixels at any size. VoiceOver says that it is a barcode and never what is in it.
struct WalletBarcodeView: View {
    let text: String
    let format: String
    @Environment(\.displayScale) private var scale
    @State private var code: WalletCode?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let code {
                Canvas { c, size in draw(code, c, size) }
            } else if failed {
                Text("This code can’t be drawn here. Use its photo.")
                    .font(.nx(.subheadline))
                    .foregroundStyle(Color.black)
                    .multilineTextAlignment(.center)
                    .padding(12)
            }
        }
        .aspectRatio(code?.aspect ?? (format == "pdf417" || format == "code128" ? 3 : 1), contentMode: .fit)
        .background(Color.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(failed ? "A barcode that can’t be drawn here. Use its photo." : "Barcode, to be scanned")
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("wallet-barcode")
        .task(id: [text, format]) {
            code = WalletCode(text, format: format)
            failed = code == nil
        }
    }

    private func draw(_ code: WalletCode, _ c: GraphicsContext, _ size: CGSize) {
        let wide = CGFloat(code.columns + 2 * WalletCode.quiet), high = CGFloat(code.rows + 2 * WalletCode.quiet)
        // (a square of a whole number of pixels: one that is half grey is what a scanner stumbles over)
        let each = max(1, (min(size.width / wide, size.height / high) * scale).rounded(.down)) / scale
        let left = ((size.width - CGFloat(code.columns) * each) / 2 * scale).rounded(.down) / scale
        let top = ((size.height - CGFloat(code.rows) * each) / 2 * scale).rounded(.down) / scale
        var p = Path()
        for r in code.runs { p.addRect(CGRect(x: left + CGFloat(r.x) * each, y: top + CGFloat(r.y) * each, width: CGFloat(r.width) * each, height: CGFloat(r.height) * each)) }
        c.fill(p, with: .color(.black), style: FillStyle(eoFill: false, antialiased: false))
    }
}

/// A code's dark squares.
struct WalletCode {
    /// the white round it, in squares
    static let quiet = 4
    struct Run { var x: Int, y: Int, width: Int, height: Int }
    private(set) var columns: Int
    private(set) var rows: Int
    private(set) var runs: [Run] = []
    var aspect: CGFloat { CGFloat(columns + 2 * Self.quiet) / CGFloat(rows + 2 * Self.quiet) }

    init?(_ text: String, format: String) {
        let names = ["aztec": "CIAztecCodeGenerator", "qr": "CIQRCodeGenerator", "pdf417": "CIPDF417BarcodeGenerator", "code128": "CICode128BarcodeGenerator"]
        guard !text.isEmpty, let name = names[format], let bytes = WalletBarcode.bytes(text, format: format), let f = CIFilter(name: name) else { return nil }
        f.setValue(bytes, forKey: "inputMessage")
        if format == "qr" { f.setValue("M", forKey: "inputCorrectionLevel") }
        if format == "code128" { f.setValue(0, forKey: "inputQuietSpace") }
        guard let small = f.outputImage, let cg = CIContext().createCGImage(small, from: small.extent), cg.width > 0, cg.height > 0 else { return nil }
        let w = cg.width, h = cg.height
        var grey = [UInt8](repeating: 255, count: w * h)
        let drawn = grey.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .none
            c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        let bars = format == "code128"
        columns = w
        // (bars are the same all the way down: a third as high as they are wide)
        rows = bars ? max(20, w * 3 / 10) : h
        for y in 0..<(bars ? 1 : h) {
            let line = bars ? h / 2 : y
            var from: Int?
            for x in 0...w {
                let dark = x < w && grey[line * w + x] < 128
                if dark, from == nil { from = x }
                if !dark, let f = from {
                    runs.append(Run(x: f, y: y, width: x - f, height: bars ? rows : 1))
                    from = nil
                }
            }
        }
        if runs.isEmpty { return nil }
    }
}

extension WalletBarcode {
    struct Read: Equatable, Sendable {
        var text: String
        /// one of `WalletBarcode.formats`
        var format: String
    }

    /// The barcode in a picture, found on this device; an airline's before any other on the same paper. Takes a moment: not on the main thread.
    nonisolated static func read(_ image: UIImage) -> Read? {
        guard let cg = image.cgImage else { return nil }
        let all = observations(cg, orientation(image.imageOrientation)).compactMap { o -> (Read, CGFloat)? in
            guard let format = named(o.symbology), let t = o.payloadStringValue, !t.isEmpty else { return nil }
            return (Read(text: WalletBarcode.text(read: t, raw: o.payloadData), format: format), o.boundingBox.width * o.boundingBox.height)
        }
        if let pass = all.first(where: { !flights($0.0.text, format: $0.0.format).isEmpty }) { return pass.0 }
        return all.max { $0.1 < $1.1 }?.0
    }

    private nonisolated static func observations(_ cg: CGImage, _ way: CGImagePropertyOrientation) -> [VNBarcodeObservation] {
        func ask(_ revision: Int?) -> [VNBarcodeObservation] {
            let r = VNDetectBarcodesRequest()
            if let revision { r.revision = revision }
            r.symbologies = [.aztec, .qr, .pdf417, .code128]
            try? VNImageRequestHandler(cgImage: cg, orientation: way).perform([r])
            return r.results ?? []
        }
        let found = ask(nil)
        #if targetEnvironment(simulator)
        // (the newer readers need hardware the simulator hasn't got, and find nothing there)
        if found.isEmpty { return ask(VNDetectBarcodesRequestRevision1) }
        #endif
        return found
    }
    private nonisolated static func named(_ s: VNBarcodeSymbology) -> String? {
        switch s {
        case .aztec: return "aztec"
        case .qr: return "qr"
        case .pdf417: return "pdf417"
        case .code128: return "code128"
        default: return nil
        }
    }
    private nonisolated static func orientation(_ o: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch o {
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        default: return .up
        }
    }
}
