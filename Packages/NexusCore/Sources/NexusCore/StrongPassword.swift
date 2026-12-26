import Foundation

/// A strong password, by the rules of the laptop's maker (nexus desktop/backend/src/webpassfix.rs `make`): `Kx7mPq-wT4vnR-b9HjZs`
/// when nothing says otherwise, three groups of six from letters and digits that don't look alike. Always a lower and an upper
/// case letter and a digit, and a symbol when symbols are asked for. A page's own limits win over the length asked for.
public enum StrongPassword {
    static let lower = Array("abcdefghijkmnpqrstuvwxyz")
    static let upper = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
    static let digits = Array("23456789")
    static let symbolSet = Array("-_!@#%+=")

    /// the length when nothing is said, and the shortest and longest he can ask for
    public static let usual = 20
    public static let shortest = 8
    public static let longest = 64

    public struct Options: Equatable, Sendable {
        /// how long he wants it (nil: `usual`)
        public var length: Int?
        /// true: symbols among the letters; false: letters and digits only; nil: three groups of six with dashes between
        public var symbols: Bool?
        /// the page's boxes' own minlength and maxlength
        public var min: Int?
        public var max: Int?

        public init(length: Int? = nil, symbols: Bool? = nil, min: Int? = nil, max: Int? = nil) {
            self.length = length
            self.symbols = symbols
            self.min = min
            self.max = max
        }
    }

    /// the fewest and most characters a page takes (0 and below: not said); a page that contradicts itself goes by its most
    static func limits(min: Int?, max: Int?) -> (lo: Int, hi: Int) {
        var hi = longest
        if let m = max, m > 0 { hi = Swift.min(m, longest) }
        var lo = 1
        if let m = min, m > 0 { lo = Swift.min(m, hi) }
        return (lo, hi)
    }

    /// the lengths he can pick on a page with these limits
    public static func lengths(min: Int?, max: Int?) -> ClosedRange<Int> {
        let page = limits(min: min, max: max)
        let lo = Swift.min(Swift.max(page.lo, shortest), page.hi)
        return lo...page.hi
    }

    /// how long a password with these options is
    public static func length(_ o: Options) -> Int {
        let page = limits(min: o.min, max: o.max)
        var n = usual
        if let asked = o.length { n = Swift.min(Swift.max(asked, shortest), longest) }
        return Swift.min(Swift.max(n, page.lo), page.hi)
    }

    /// a new password from the system's own random numbers
    public static func make(_ o: Options = Options()) -> String {
        var system = SystemRandomNumberGenerator()
        return make(o, using: &system)
    }

    /// (`randomElement(using:)` picks each character as likely as any other, never a remainder folded in)
    static func make<G: RandomNumberGenerator>(_ o: Options, using random: inout G) -> String {
        let count = length(o)
        let groups = o.symbols == nil && count == usual
        var kinds: [[Character]] = [lower, upper, digits]
        if o.symbols == true { kinds.append(symbolSet) }
        let from: [Character] = kinds.flatMap { $0 }
        var made: [Character] = []
        for _ in 0..<1000 {
            made = []
            for i in 0..<count {
                if groups && (i == 6 || i == 13) {
                    made.append("-")
                } else if let c = from.randomElement(using: &random) {
                    made.append(c)
                }
            }
            // (a box too short for one of each: the best that fits)
            let all = count < kinds.count || hasEach(kinds, made)
            if all && (count < shortest || !plain(made)) { break }
        }
        return String(made)
    }

    static func hasEach(_ kinds: [[Character]], _ made: [Character]) -> Bool {
        for kind in kinds {
            if !made.contains(where: { kind.contains($0) }) { return false }
        }
        return true
    }

    /// keys next to each other, the alphabet and the digits, read both ways (webpassfix.rs ROWS)
    static let rows: [String] = ["qwertyuiop", "asdfghjkl", "zxcvbnm", "azertyuiop", "abcdefghijklmnopqrstuvwxyz", "01234567890", "1qaz2wsx3edc4rfv5tgb"]

    /// four in a row that a guesser tries first (qwer, 6543, aaaa): made again. Stricter than the laptop's, which lets one through
    /// in a long password
    static func plain(_ made: [Character]) -> Bool {
        let low = Array(String(made).lowercased())
        if low.count < 4 { return false }
        for i in 0...(low.count - 4) {
            let four = String(low[i..<(i + 4)])
            if Set(four).count == 1 { return true }
            let back = String(four.reversed())
            for row in rows {
                if row.contains(four) || row.contains(back) { return true }
            }
        }
        return false
    }
}
