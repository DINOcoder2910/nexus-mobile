import NaturalLanguage
import UIKit
import Vision
import NexusCore

/// The words of a photo and where they stand, read on this device by Vision (Dec 30 2026; TravelPhoto draws the translation over them).
enum TravelReader {
    enum Trouble: Error {
        /// Vision has no letters for this language
        case language
        case picture
    }

    struct Page: Sendable {
        var size: CGSize
        var lines: [TravelOverlay.Line]
    }

    /// Off the main thread: about a second for a menu. It is told the language, since by itself Vision may take Japanese for Chinese.
    static func read(_ picture: UIImage, _ theirs: String) async throws -> Page {
        try await Task.detached(priority: .userInitiated) {
            guard let cg = upright(picture) else { throw Trouble.picture }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            let langs = TravelOverlay.reading(theirs, supported: (try? req.supportedRecognitionLanguages()) ?? [])
            guard !langs.isEmpty else { throw Trouble.language }
            req.recognitionLanguages = langs
            try VNImageRequestHandler(cgImage: cg, orientation: .up).perform([req])
            let size = CGSize(width: cg.width, height: cg.height)
            // (Vision counts from the foot, 0...1)
            let lines = (req.results ?? []).compactMap { o -> TravelOverlay.Line? in
                guard let text = o.topCandidates(1).first?.string else { return nil }
                let b = o.boundingBox
                return TravelOverlay.Line(text: text, box: CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height,
                                                                  width: b.width * size.width, height: b.height * size.height))
            }
            return Page(size: size, lines: lines)
        }.value
    }

    /// Whether a line is plainly in his language already, for two languages with the same letters.
    static func isIn(_ code: String, _ text: String) -> Bool {
        guard text.count >= 8 else { return false }
        let r = NLLanguageRecognizer()
        r.processString(text)
        let sure = r.languageHypotheses(withMaximum: 1).first
        return sure?.key.rawValue == TravelWords.apple(code) && (sure?.value ?? 0) > 0.85
    }

    /// Drawn the right way up, its longer side at most 3000 pixels: a full page of small print still reads.
    private static func upright(_ img: UIImage) -> CGImage? {
        let px = CGSize(width: img.size.width * img.scale, height: img.size.height * img.scale)
        guard px.width > 0, px.height > 0 else { return nil }
        let k = min(1, 3000 / max(px.width, px.height))
        let size = CGSize(width: (px.width * k).rounded(), height: (px.height * k).rounded())
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}
