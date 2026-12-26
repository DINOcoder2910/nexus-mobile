import Foundation

/// The colours someone tried on their own app and sent as a wish (`colours.txt`, nexus docs/clients.md; the laptop's TriedColours.tsx): each as
/// it was and as they want it. Lines with "+" went along by themselves and aren't shown.
public struct ClientTriedColours: Equatable, Sendable {
    public struct One: Equatable, Sendable, Identifiable {
        public var name: String
        /// six digits after a #
        public var was: String
        public var now: String
        public var id: String { name }
    }

    /// Tried on the dark look of their app, else the light one.
    public var dark: Bool
    public var list: [One]

    /// nil when it isn't one of ours: then it is a file like any other
    public init?(_ text: String) {
        var found: [One] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let p: [String] = line.components(separatedBy: "  ")
            guard p.count == 4, !p[0].isEmpty, p[0] != "+", p[0].count <= 60, p[1].hasPrefix("--") else { continue }
            guard Self.isColour(p[2]), Self.isColour(p[3]), !found.contains(where: { $0.name == p[0] }) else { continue }
            found.append(One(name: p[0], was: p[2], now: p[3]))
        }
        if found.isEmpty { return nil }
        dark = text.hasPrefix("Colours tried on the dark look")
        list = found
    }

    private static func isColour(_ t: String) -> Bool { t.count == 7 && t.hasPrefix("#") && t.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit } }
}

extension ClientFile {
    public var isColours: Bool { name == "colours.txt" }
}
