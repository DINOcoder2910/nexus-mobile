import Foundation

/// Picture cards (image occlusion) made from a box of a board, as the laptop's `boardPictureCards` (nexus
/// desktop/backend/src/boardstudy.rs) writes them: one card per covered part, every card covering all the parts and asking one;
/// its front and back are words too ("<name> · part 2 of 5", the typed answer or "part 2 uncovered on the picture").
public enum PictureCards {
    public struct Part: Equatable, Sendable {
        /// x, y, w, h: fractions of the picture
        public var box: [Double]
        public var answer: String
        public init(box: [Double], answer: String = "") { self.box = box; self.answer = answer }
    }

    /// The deck file with the cards added at the end of its `cards:` (the rest kept as it was), and their ids.
    public static func add(_ text: String, title: String, picture: String, from: String, parts: [Part], day: String) throws -> (text: String, ids: [String]) {
        let clamp = { (x: Double) in min(1, max(0, (x * 10000).rounded() / 10000)) }
        let kept = parts.map { Part(box: $0.box.map(clamp), answer: $0.answer.trimmed) }.filter { $0.box.count == 4 && $0.box[2] > 0 && $0.box[3] > 0 }
        guard !kept.isEmpty else { throw PictureCardsError("Cover at least one part of the picture") }
        let name = title.trimmed.isEmpty ? "Picture" : String(title.trimmed.prefix(80))
        let masks = kept.map(\.box)
        var out = text, ids: [String] = []
        for (i, p) in kept.enumerated() {
            let back = p.answer.isEmpty ? "part \(i + 1) uncovered on the picture" : p.answer
            let r = try SpanishCards.addCardText(out, front: "\(name) · part \(i + 1) of \(kept.count)", back: back, day: day,
                                                 picture: .init(from: from, picture: picture, masks: masks, ask: i))
            out = r.text
            ids.append(r.id)
        }
        return (out, ids)
    }
}

public struct PictureCardsError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
