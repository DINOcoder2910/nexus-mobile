import UIKit
import Vision
import NexusCore

/// Translate's two asks outside the app's own code (Dec 24 2026; the rules are NexusCore's PhraseTranslation): Google Translate's free
/// endpoint, only on a press, and the words Vision reads off a picture on this device. A UI check gets made-up answers
/// (`-NexusTestTranslate`, TestHooks+Translate.swift), never Google's.
enum GoogleTranslate {
    static let ask: PhraseTranslation.Ask = { text, from, to in
        if TestHooks.translateCheck { return try await TestHooks.translateAnswer(text, from: from, to: to) }
        let post = PhraseTranslation.request(text, from: from, to: to)
        var r = URLRequest(url: post.url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("application/x-www-form-urlencoded;charset=utf-8", forHTTPHeaderField: "Content-Type")
        r.httpBody = post.body
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: r)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw PhraseTranslation.unreachable
        }
        return try PhraseTranslation.answer(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: String(decoding: data, as: UTF8.self))
    }

    /// The words of a picture, a line each. Vision finds the language itself: the app's other readers know only English and Spanish.
    static func words(in picture: UIImage) async -> String {
        await Task.detached(priority: .userInitiated) {
            guard let cg = ScanPDF.upright(picture)?.cgImage else { return "" }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            req.automaticallyDetectsLanguage = true
            do { try VNImageRequestHandler(cgImage: cg, orientation: .up).perform([req]) } catch { return "" }
            return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }
}
