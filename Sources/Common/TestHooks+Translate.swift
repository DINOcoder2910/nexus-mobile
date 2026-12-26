import UIKit
import NexusCore

/// `-NexusTestTranslate` (UITests/TranslateTests): Google's answers made up here, so nothing reaches a network, and a Spanish notice
/// as the picture: shared into Nexus (with `-NexusTestShareIn`) or on the snip's board (with `-NexusTestSnip`).
/// `-NexusTestTranslateEmpty` shares a picture without a word in it.
extension TestHooks {
    nonisolated static var translateCheck: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestTranslate") }

    static func translateSample() {
        UserDefaults.standard.removeObject(forKey: "translate.lang")
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestShareIn") else { return }
        let empty = ProcessInfo.processInfo.arguments.contains("-NexusTestTranslateEmpty")
        WindowRouter.shared.shareIn = ShareIn.stash([("Screenshot.png", "public.png", noticePicture(empty ? [] : notice))])
    }

    nonisolated private static let notice = ["Aviso a los estudiantes", "La biblioteca cierra a las ocho.", "Se ruega silencio"]

    static func noticePicture() -> Data { noticePicture(notice) }
    private static func noticePicture(_ lines: [String]) -> Data {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2
        return UIGraphicsImageRenderer(size: CGSize(width: 600, height: 300), format: f).pngData { c in
            UIColor.white.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 600, height: 300))
            for (k, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 28, y: 40 + 76 * CGFloat(k)), withAttributes: [.font: UIFont.systemFont(ofSize: 32), .foregroundColor: UIColor.black])
            }
        }
    }

    /// Each line it knows in the other language; a line it doesn't, with the language's code after it.
    nonisolated static func translateAnswer(_ text: String, from: String, to: String) async throws -> (text: String, from: String) {
        try await Task.sleep(for: .milliseconds(400))
        let known: [String: [String: String]] = [
            "en": ["aviso a los estudiantes": "Notice to students", "la biblioteca cierra a las ocho.": "The library closes at eight.",
                   "se ruega silencio": "Silence, please", "aviso": "notice", "los estudiantes": "the students", "la biblioteca": "the library",
                   "cierra": "closes", "ruega": "begs", "silencio": "silence"],
            "fr": ["aviso a los estudiantes": "Avis aux étudiants", "la biblioteca cierra a las ocho.": "La bibliothèque ferme à huit heures.",
                   "se ruega silencio": "Silence, s'il vous plaît"],
            "es": ["thanks": "Gracias"],
        ]
        let lines = text.components(separatedBy: "\n")
        let spanish = text.lowercased().contains("aviso") || text.lowercased().contains("biblioteca") || text.lowercased().contains("silencio")
        let out = lines.map { known[to]?[$0.lowercased()] ?? "\($0) (\(to))" }
        return (out.joined(separator: "\n"), from == "auto" ? (spanish ? "es" : "en") : from)
    }
}
