import Foundation

/// A receipt's words put back in rows. Text recognition gives 合計 at the left and ¥1,200 at the right as two lines; the reader
/// (nexus core/src/receipt.rs) needs them on one. Pure: the places come from TravelReader, the joined text goes to `spendRead {receipt}`.
public enum ReceiptRows {
    /// One recognised line: the middle of it, its width and height along the writing (pixels, y down), and how far it leans
    /// (rise over run; 0 is level).
    public struct Piece: Equatable, Sendable {
        public var text: String
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public var lean: Double
        public init(text: String, x: Double, y: Double, width: Double, height: Double, lean: Double = 0) {
            self.text = text; self.x = x; self.y = y; self.width = width; self.height = height; self.lean = lean
        }
    }

    /// The text in reading order, a row of the receipt on each line.
    public static func text(_ pieces: [Piece]) -> String { rows(pieces).joined(separator: "\n") }

    public static func rows(_ pieces: [Piece]) -> [String] {
        let tilt: Double = lean(pieces)
        // as if the photo had been taken straight
        var level: [Piece] = []
        for p in pieces where !p.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var q = p
            q.y = p.y - tilt * p.x
            level.append(q)
        }
        level.sort { $0.y < $1.y }
        var rows: [[Piece]] = []
        for p in level {
            if let last = rows.indices.last, belongs(p, to: rows[last]) { rows[last].append(p) } else { rows.append([p]) }
        }
        return rows.map { row in
            row.sorted { $0.x < $1.x }.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
        }
    }

    /// On the same row: its middle is at the row's, and nothing of the row stands where it does (two lines set close together).
    private static func belongs(_ p: Piece, to row: [Piece]) -> Bool {
        var sum: Double = 0
        for q in row {
            sum += q.y
            let gap: Double = abs(p.x - q.x), half: Double = (p.width + q.width) / 2
            let over: Double = half - gap
            if over > 0.25 * min(p.width, q.width) { return false }
        }
        let middle: Double = sum / Double(row.count)
        let tall: Double = row.map(\.height).min() ?? p.height
        // (a total in large print beside small: the middles of both still meet)
        return abs(p.y - middle) < 0.6 * min(tall, p.height) || abs(p.y - middle) < 0.3 * max(tall, p.height)
    }

    /// How the whole photo leans: the middle one of its long lines, since a short one says little.
    private static func lean(_ pieces: [Piece]) -> Double {
        let long: [Double] = pieces.filter { $0.width > 2.5 * $0.height && abs($0.lean) < 0.6 }.map(\.lean).sorted()
        return long.isEmpty ? 0 : long[long.count / 2]
    }
}
