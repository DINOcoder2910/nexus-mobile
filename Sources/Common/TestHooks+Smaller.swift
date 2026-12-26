import AVFoundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import NexusCore

/// `-NexusTestSmaller` (UITests/SmallerTests): at the top of Files, a picture of flat colours ("Lab shot.png"), a PDF whose page is words
/// and a photo ("Lab sheet.pdf"), a photo with an iPhone's HDR layer ("Lab photo.jpg") and, once it is made, four seconds of film ("Lab clip.mov"), each made here and made new at every
/// launch, with what an earlier test made of them gone.
extension TestHooks {
    nonisolated static var smaller: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestSmaller") }
    private static var smallerDone = false
    /// what the last picture was judged on, for the test to print when nothing is made (SmallerPicture writes it, the sheet hands it on)
    nonisolated(unsafe) static var smallerSaw = ""
    nonisolated static func smallerNote(_ line: @autoclosure () -> String) {
        if smaller { smallerSaw += line() + "; " }
    }

    static func smallerFiles(_ store: NexusStore) {
        guard !smallerDone, store.snapshot.isDataFolder else { return }
        smallerDone = true
        let fm = FileManager.default, dir = store.folder
        for n in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where n.hasPrefix("Lab ") { try? fm.removeItem(at: dir.appendingPathComponent(n)) }
        try? flat.pngData()?.write(to: dir.appendingPathComponent("Lab shot.png"))
        try? sheet.write(to: dir.appendingPathComponent("Lab sheet.pdf"))
        if let d = brightPhoto { try? d.write(to: dir.appendingPathComponent("Lab photo.jpg")) }
        Task.detached {
            let tmp = fm.temporaryDirectory.appendingPathComponent("smaller-clip-\(UUID().uuidString).mov")
            await film(to: tmp)
            await MainActor.run {
                try? fm.moveItem(at: tmp, to: dir.appendingPathComponent("Lab clip.mov"))
                store.didWrite(listChanged: true, touched: ["Lab clip.mov"])
                // (a store doesn't hear its own notice, and the fingerprint looks at yaml only: without this Files never lists it)
                store.notebooksVersion += 1
            }
        }
    }

    /// flat blocks of a few colours, solid but saved with a see-through layer: packs far tighter with every pixel kept
    private static var flat: UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800), format: f).image { c in
            for y in 0..<20 { for x in 0..<30 {
                UIColor(hue: CGFloat((x * 7 + y * 11) % 24) / 24, saturation: 0.5, brightness: 0.9, alpha: 1).setFill()
                c.fill(CGRect(x: x * 40, y: y * 40, width: 40, height: 40))
            } }
        }
    }

    /// something like a photo: soft light and a little grain
    private static func photo(_ w: Int, _ h: Int, grain most: UInt32 = 9) -> UIImage {
        var r: UInt32 = 7
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            r = r &* 1_664_525 &+ 1_013_904_223
            let grain = Int((r >> 24) % most), i = (y * w + x) * 4
            px[i] = UInt8(40 + x * 180 / w + grain); px[i + 1] = UInt8(200 - y * 120 / h + grain); px[i + 2] = UInt8(90 + (x + y) * 100 / (w + h) + grain)
        } }
        guard let p = CGDataProvider(data: Data(px) as CFData),
              let i = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return UIImage() }
        return UIImage(cgImage: i)
    }

    /// a photo written far heavier than it needs, with the layer an iPhone adds for HDR screens
    private static var brightPhoto: Data? {
        // (faint grain at the top quality: clearly heavier than it needs, whatever the encoder keeps of the grain)
        guard let img = photo(1600, 1200, grain: 4).cgImage else { return nil }
        let w = 400, h = 300, out = NSMutableData()
        let layer: [CFString: Any] = [
            kCGImageAuxiliaryDataInfoData: Data((0..<(w * h)).map { UInt8($0 % w * 255 / w) }) as CFData,
            kCGImageAuxiliaryDataInfoDataDescription: [kCGImagePropertyWidth: w, kCGImagePropertyHeight: h, kCGImagePropertyBytesPerRow: w, kCGImagePropertyPixelFormat: Int(kCVPixelFormatType_OneComponent8)] as [CFString: Any],
        ]
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
        CGImageDestinationAddAuxiliaryDataInfo(dest, kCGImageAuxiliaryDataTypeHDRGainMap, layer as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    private static var sheet: Data {
        let pic = photo(1200, 800)
        return UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
            c.beginPage()
            ("Lab sheet" as NSString).draw(at: CGPoint(x: 56, y: 50), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24)])
            ("Measure the time for ten swings." as NSString).draw(at: CGPoint(x: 56, y: 96), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
            pic.draw(in: CGRect(x: 56, y: 140, width: 480, height: 320))
        }
    }

    /// four seconds of moving grain at far more than it needs
    nonisolated private static func film(to: URL) async {
        let w = 1280, h = 720, frames = 120
        guard let writer = try? AVAssetWriter(outputURL: to, fileType: .mov) else { return }
        let eye = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
                                                                          AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 40_000_000]])
        let give = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: eye, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                                                                                             kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        guard writer.canAdd(eye) else { return }
        writer.add(eye)
        guard writer.startWriting() else { return }
        writer.startSession(atSourceTime: .zero)
        // (grain made once for each of the eight blocks' colours and copied in a run at a time: a pixel at a time, a Debug build took
        // minutes over the film and the test never saw it)
        var r: UInt32 = 7
        var grains: [[UInt32]] = []
        for part in 0..<8 {
            var run = [UInt32](repeating: 0, count: 4096)
            for i in run.indices {
                r = r &* 1_664_525 &+ 1_013_904_223
                let block: UInt32 = UInt32(part) * 22, grain: UInt32 = (r >> 24) % 40
                let v: UInt32 = 30 + block + grain
                let g: UInt32 = v / 2 + 40, blue: UInt32 = 200 - v / 2
                let rgb: UInt32 = (v << 16) | (g << 8) | blue
                run[i] = rgb | 0xFF00_0000
            }
            grains.append(run)
        }
        for n in 0..<frames {
            while !eye.isReadyForMoreMediaData, writer.status == .writing { try? await Task.sleep(nanoseconds: 5_000_000) }
            var made: CVPixelBuffer?
            guard writer.status == .writing, let pool = give.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let b = made else { return }
            CVPixelBufferLockBaseAddress(b, [])
            if let base = CVPixelBufferGetBaseAddress(b)?.assumingMemoryBound(to: UInt32.self) {
                let row = CVPixelBufferGetBytesPerRow(b) / 4
                for y in 0..<h {
                    for col in 0..<w / 80 {
                        let part = (col + y / 80 * 3 + n / 4) % 8
                        r = r &* 1_664_525 &+ 1_013_904_223
                        let from = Int(r >> 16) % (4096 - 80)
                        grains[part].withUnsafeBufferPointer { g in
                            if let start = g.baseAddress { (base + y * row + col * 80).update(from: start + from, count: 80) }
                        }
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(b, [])
            give.append(b, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: 30))
        }
        eye.markAsFinished()
        await writer.finishWriting()
    }
}
