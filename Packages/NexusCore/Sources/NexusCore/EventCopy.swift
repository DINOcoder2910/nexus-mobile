import Foundation

/// The call link in an event's words, as the laptop finds it (nexus cal/model.rs `find_video`): the first Google Meet, Zoom, Teams or
/// Webex link, http(s) only.
public enum CallLink {
    private static let hosts = ["meet.google.com/", "zoom.us/j/", "zoom.us/my/", "teams.microsoft.com/l/meetup-join", "teams.live.com/meet/", "webex.com/"]

    public static func find(_ text: String) -> URL? {
        var rest = text[...]
        while let r = rest.range(of: #"https?://[^\s"'<>)\]]+"#, options: .regularExpression) {
            let link = rest[r].replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
            if hosts.contains(where: { link.contains($0) }), let url = URL(string: link) { return url }
            rest = rest[r.upperBound...]
        }
        return nil
    }

    /// The first of an event's fields (its link, its place, its notes) that holds one.
    public static func find(in fields: [String?]) -> URL? {
        for case let f? in fields { if let url = find(f) { return url } }
        return nil
    }
}

/// An event's details as words to paste: its title, when, where and its link, a line each, the empty ones left out.
public enum EventCopy {
    public static func words(title: String, when: String, place: String?, link: String?) -> String {
        let at = (place ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // a place that is or holds the link says it already
        let url = link.flatMap { at.contains($0) ? nil : $0 } ?? ""
        return [title, when, at, url].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
