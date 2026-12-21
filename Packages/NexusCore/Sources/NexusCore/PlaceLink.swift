import Foundation

/// Places in a Where (Dec 21 2026, his "let the where … link to gmaps … do this for all the where fields"; the laptop's
/// kit/Place.tsx `placeKind` and `mapsUrl`, the same rules): a place opens in Google Maps, a web link opens itself, and a call
/// or a room at school ("Room 12", "Lab 2", "207") stays words.
public enum PlaceLink {
    public enum Kind: Equatable { case link, words, place }

    public static func kind(_ where_: String) -> Kind {
        let w = where_.trimmingCharacters(in: .whitespacesAndNewlines)
        if w.range(of: #"^https?://\S+$"#, options: [.regularExpression, .caseInsensitive]) != nil { return .link }
        if w.isEmpty { return .words }
        let online = #"\b(microsoft teams|teams meeting|zoom|google meet|meet\.google\.com|webex|skype|facetime|online|virtual|phone call)\b"#
        let room = #"^(room|rm|lab|classroom|class|hall|gym|library|auditorium|block|floor|cabin)\.?\s*[\w-]{0,6}$|^[a-z]?\d{1,4}[a-z]?$"#
        if w.range(of: online, options: [.regularExpression, .caseInsensitive]) != nil { return .words }
        if w.range(of: room, options: [.regularExpression, .caseInsensitive]) != nil { return .words }
        return .place
    }

    /// Google Maps' search for the place (it opens the Google Maps app when it is installed, else the page), the link itself
    /// for a web link, nil for words that are no place
    public static func url(_ where_: String) -> URL? {
        let w = where_.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind(w) {
        case .words: return nil
        case .link: return URL(string: w)
        case .place:
            var c = URLComponents(string: "https://www.google.com/maps/search/")!
            c.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: w)]
            return c.url
        }
    }
}
