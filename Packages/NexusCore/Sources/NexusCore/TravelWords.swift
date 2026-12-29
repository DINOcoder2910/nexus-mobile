import Foundation

/// Travel's words (Dec 29 2026; Sources/Travel): the phrases that come with the app, a turn of the two-way translator, and what each
/// language is called by the microphone, the voices and Apple's own translation.
public enum TravelWords {
    public struct Phrase: Codable, Equatable, Sendable {
        public var en: String
        public var romaji: String
        public var ja: String
    }

    public struct Group: Codable, Equatable, Sendable {
        public var title: String
        public var phrases: [Phrase]
    }

    public struct Call: Codable, Equatable, Sendable {
        public var name: String
        public var note: String?
        public var number: String

        /// "tel:+81332622397"
        public var url: URL? { URL(string: "tel:" + number.filter { ("0"..."9").contains($0) || $0 == "+" }) }
    }

    public struct Book: Codable, Equatable, Sendable {
        public var groups: [Group]
        public var emergency: [Call]
    }

    /// Resources/Travel/phrases-ja.json
    public static func book(_ data: Data) -> Book? { try? JSONDecoder().decode(Book.self, from: data) }

    /// Something said or typed, and what it is in the other language.
    public struct Turn: Codable, Equatable, Identifiable, Sendable {
        public enum Engine: String, Codable, Sendable { case google, device }
        public var id: String
        public var from: String
        public var to: String
        public var said: String
        public var text: String
        public var engine: Engine
        public init(id: String, from: String, to: String, said: String, text: String, engine: Engine) {
            self.id = id; self.from = from; self.to = to; self.said = said; self.text = text; self.engine = engine
        }
    }

    /// The list with one more at its foot, the oldest let go of past 200.
    public static func adding(_ t: Turn, to all: [Turn]) -> [Turn] { Array((all + [t]).suffix(200)) }

    /// PhraseTranslation's code -> the microphone's and the voices' ("ja" -> "ja-JP").
    public static func spoken(_ code: String) -> String {
        let known = ["en": "en-US", "es": "es-ES", "fr": "fr-FR", "de": "de-DE", "hi": "hi-IN", "it": "it-IT", "pt": "pt-BR",
                     "ja": "ja-JP", "ko": "ko-KR", "ar": "ar-SA"]
        return known[code] ?? code
    }

    /// PhraseTranslation's code -> the one Apple's translation has.
    public static func apple(_ code: String) -> String { code == "zh-CN" ? "zh-Hans" : code }

    /// The two languages after one is picked: the other one's language makes them change places.
    public static func picked(_ code: String, mine: Bool, of pair: (mine: String, theirs: String)) -> (mine: String, theirs: String) {
        if mine { return code == pair.theirs ? (code, pair.mine) : (code, pair.theirs) }
        return code == pair.mine ? (pair.theirs, code) : (pair.mine, code)
    }

    /// Words the camera saw that are worth a translation: a price or a lone sign isn't.
    public static func worth(_ seen: String) -> Bool { seen.contains(where: \.isLetter) }
}
