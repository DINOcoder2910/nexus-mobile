import Foundation

/// The flashcards the laptop's Lens finds for some words (nexus `desktop/backend/src/lens.rs`, `lens {q}` -> `cards`): every Study
/// deck's cards whose front, back or note say them, best first. Go anywhere (⌘K) shows them as the laptop's Alt+Space does, and
/// "Look up in Nexus" on chosen words opens ⌘K on them (Dec 15 2026, his "this is no AI right? ... add this feature there aswl").
public struct LensCard: Equatable, Sendable {
    public let id: String
    public let front: String
    public let back: String
    public let subjectId: String
    public let subjectName: String
    public let deckTitle: String

    /// Its line under the front: the back, then where it lives.
    public var sub: String {
        [back, "\(subjectName) › \(deckTitle)"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The backend's answer, cards without a front or a subject left out.
    public static func read(_ v: JSONValue) -> [LensCard] {
        (v["cards"]?.array ?? []).compactMap { c in
            guard let id = c["id"]?.string, let front = c["front"]?.string, !front.isEmpty,
                  let subject = c["subject"]?["id"]?.string, !subject.isEmpty else { return nil }
            let deck = c["deck"]?.string ?? ""
            return LensCard(id: deck.isEmpty ? id : "\(deck):\(id)", front: front, back: c["back"]?.string ?? "", subjectId: subject,
                            subjectName: c["subject"]?["name"]?.string ?? subject, deckTitle: c["deckTitle"]?.string ?? deck)
        }
    }
}
