import Foundation

/// Drop's band (nexus `desktop/src/screens/DropMap.tsx`): his other devices as places, each with the last file it sent on its way in,
/// and this device as the place to drop onto. A file sent goes to every other device, so no place is a target. With room the places
/// stand on one line as on the laptop; on the iPhone and in a narrow window they stand over this device and their files come down.
public enum DropMap {
    public enum Shape: String, Sendable { case phone, pad, pc }

    public struct Place: Equatable, Identifiable, Sendable {
        public var name: String
        public var shape: Shape
        /// where it stands (0 to 1 across) and the curve its files come in on: its start's height and its bend, in points down
        public var x: Double
        public var y: Double
        public var bendX: Double
        public var bendY: Double
        public var id: String { name }

        public init(name: String, shape: Shape, x: Double, y: Double, bendX: Double, bendY: Double) {
            self.name = name
            self.shape = shape
            self.x = x
            self.y = y
            self.bendX = bendX
            self.bendY = bendY
        }

        /// the middle of its curve, where its last file is drawn
        public func file(to hub: (x: Double, y: Double)) -> (x: Double, y: Double) {
            (x / 4 + bendX / 2 + hub.x / 4, y / 4 + bendY / 2 + hub.y / 4)
        }
    }

    /// where the curves end: behind this device
    public static func hub(stacked: Bool) -> (x: Double, y: Double) { stacked ? (0.5, 215) : (0.56, 96) }

    /// the other devices, seen from this iPhone or iPad
    public static func places(iPhone: Bool, stacked: Bool) -> [Place] {
        let other = iPhone ? ("iPad", Shape.pad) : ("iPhone", Shape.phone)
        if stacked {
            return [Place(name: other.0, shape: other.1, x: 0.17, y: 128, bendX: 0.14, bendY: 150),
                    Place(name: "Laptop", shape: .pc, x: 0.5, y: 128, bendX: 0.5, bendY: 150),
                    Place(name: "G14", shape: .pc, x: 0.83, y: 128, bendX: 0.86, bendY: 150)]
        }
        return [Place(name: other.0, shape: other.1, x: 0.11, y: 96, bendX: 0.29, bendY: 4),
                Place(name: "Laptop", shape: .pc, x: 0.28, y: 100, bendX: 0.37, bendY: 46),
                Place(name: "G14", shape: .pc, x: 0.86, y: 100, bendX: 0.73, bendY: 12)]
    }

    /// which place a sender's name is ("Duo", "Alex's iPad"); nil for one with no place here
    public static func place(of from: String) -> String? {
        let f = from.lowercased()
        if f.isEmpty { return nil }
        return [("iphone", "iPhone"), ("ipad", "iPad"), ("g14", "G14"), ("duo", "Laptop"), ("laptop", "Laptop")].first { f.contains($0.0) }?.1
    }

    /// a place with what came from it, newest first
    public struct Standing: Equatable, Identifiable, Sendable {
        public var place: Place
        public var mine: [DropItem]
        /// how many of them haven't been opened
        public var news: Int
        public var last: DropItem? { mine.first }
        public var id: String { place.name }

        public init(place: Place, mine: [DropItem], news: Int) {
            self.place = place
            self.mine = mine
            self.news = news
        }
    }

    /// `items`: the record of what is in Drop now, newest first
    public static func standing(_ items: [DropItem], unopened: Set<String>, iPhone: Bool, stacked: Bool) -> [Standing] {
        places(iPhone: iPhone, stacked: stacked).map { p in
            let mine = items.filter { !$0.here && place(of: $0.from) == p.name }
            return Standing(place: p, mine: mine, news: mine.filter { unopened.contains(key($0)) }.count)
        }
    }

    /// under this device's name
    public static func hubWords(sent: Int) -> String { sent > 0 ? "\(sent) sent from here" : "Sends to all of them" }

    // MARK: not opened yet

    /// one arrival: the same name sent again later is a new one
    public static func key(_ i: DropItem) -> String { i.path + "|" + i.at }

    /// what arrived and hasn't been opened, kept on this device: the new ones added, the oldest let go past 200
    public static func arrived(_ kept: [String], _ new: [DropItem]) -> [String] {
        let have = Set(kept)
        return Array((kept + new.map(key).filter { !have.contains($0) }).suffix(200))
    }
}
