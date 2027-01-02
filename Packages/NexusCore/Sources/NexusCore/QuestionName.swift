import Foundation

/// A bank question's number as it is said: "3a" is "3(a)", "c1" a question marked on a board.
public enum QuestionName {
    /// Where it stands alone, as a title: "Question 3(a)".
    public static func title(_ q: String) -> String {
        let n = of(q)
        return n.first?.isNumber == true ? "Question " + n : n
    }

    public static func of(_ q: String) -> String {
        // in the second part of a PDF whose numbering starts over ("P2 3a"): "Part 2 · 3(a)" (the laptop's Bank.tsx)
        if let r = q.range(of: #"^P\d+ "#, options: .regularExpression) {
            return "Part \(q[r].dropFirst().dropLast()) · " + of(String(q[r.upperBound...]))
        }
        if q.range(of: #"^c\d+$"#, options: .regularExpression) != nil { return "Question " + q.dropFirst() }
        guard let r = q.range(of: #"^(\d+)([a-h])"#, options: .regularExpression) else { return q }
        let head = q[r]
        return "\(head.dropLast())(\(head.last!))" + q[r.upperBound...]
    }
}
