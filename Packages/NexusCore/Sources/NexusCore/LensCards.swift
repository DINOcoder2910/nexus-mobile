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

/// A Learn lesson that says the words (Dec 24 2026; nexus lensstudy.rs, `lens {q}` -> `lessons`).
public struct LensLesson: Equatable, Sendable {
    public let subjectId: String
    public let subjectName: String
    public let lessonId: String
    public let title: String
    /// "Unit R3.2 Redox"
    public let unit: String
    /// the heading the words are under, when they are under one
    public let section: String?
    /// where Learn opens it: the lesson's id, and "~at:<heading>" for its section
    public let place: String
    public let done: Bool
    public let words: String

    public var line: String { [title, section ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
    public var sub: String { [done ? "Done" : "", words, "\(subjectName) › \(unit)"].filter { !$0.isEmpty }.joined(separator: " · ") }

    public static func read(_ v: JSONValue) -> [LensLesson] {
        (v["lessons"]?.array ?? []).compactMap { l in
            guard let id = l["id"]?.string, !id.isEmpty, let title = l["title"]?.string, !title.isEmpty,
                  let subject = l["subject"]?["id"]?.string, !subject.isEmpty else { return nil }
            let at = l["at"]?.string ?? ""
            let unit = [l["unit"]?.string ?? "", l["unitTitle"]?.string ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            return LensLesson(subjectId: subject, subjectName: l["subject"]?["name"]?.string ?? subject, lessonId: id, title: title,
                              unit: unit.isEmpty ? "Learn" : "Unit \(unit)", section: l["section"]?.string,
                              place: at.hasPrefix("learn:") ? String(at.dropFirst(6)) : id, done: l["done"]?.bool == true, words: LensAnswer.words(l))
        }
    }
}

/// A question of a subject's question bank that says the words (`questions`).
public struct LensQuestion: Equatable, Sendable {
    public let subjectId: String
    public let subjectName: String
    /// its paper's file and its key there, as the question bank opens it
    public let paper: String
    public let q: String
    public let label: String
    public let paperTitle: String
    public let marks: Int
    public let done: Bool
    public let words: String

    public var line: String { [label, marks > 0 ? (marks == 1 ? "1 mark" : "\(marks) marks") : "", paperTitle].filter { !$0.isEmpty }.joined(separator: " · ") }
    public var sub: String { [done ? "Done" : "", words, subjectName].filter { !$0.isEmpty }.joined(separator: " · ") }

    public static func read(_ v: JSONValue) -> [LensQuestion] {
        (v["questions"]?.array ?? []).compactMap { x in
            guard let paper = x["paper"]?.string, !paper.isEmpty, let q = x["q"]?.string, !q.isEmpty,
                  let subject = x["subject"]?["id"]?.string, !subject.isEmpty else { return nil }
            return LensQuestion(subjectId: subject, subjectName: x["subject"]?["name"]?.string ?? subject, paper: paper, q: q,
                                label: x["label"]?.string ?? "Question \(q)", paperTitle: x["title"]?.string ?? "",
                                marks: Int(x["marks"]?.number ?? 0), done: x["done"]?.bool == true, words: LensAnswer.words(x))
        }
    }
}

/// One answer of `lens`, read whole. A core from before a kind answers without it, and it is empty.
public struct LensAnswer: Equatable, Sendable {
    public var cards: [LensCard] = []
    public var lessons: [LensLesson] = []
    public var questions: [LensQuestion] = []

    public init() {}
    public init(_ v: JSONValue) {
        cards = LensCard.read(v)
        lessons = LensLesson.read(v)
        questions = LensQuestion.read(v)
    }

    /// `pieces` [{t, hit}] as one line.
    static func words(_ v: JSONValue) -> String {
        (v["pieces"]?.array ?? []).compactMap { $0["t"]?.string }.joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
