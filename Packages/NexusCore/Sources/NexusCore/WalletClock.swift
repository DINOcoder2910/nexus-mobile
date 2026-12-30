import Foundation
import NexusRust

/// When the Wallet closes by itself (nexus docs/wallet.md "Opening and closing"): 2 minutes without a touch, or 30 seconds after the
/// app left the screen. The app only says what happened and when, in seconds of a clock that never jumps and goes on while the device
/// sleeps; iOS stops timers, so the same rule is asked again when the app comes back.
public struct WalletClock: Equatable, Sendable {
    public static let idle: TimeInterval = 120
    public static let away: TimeInterval = 30
    /// a shown secret is dots again after this
    public static let shown: TimeInterval = 30
    /// a copied one is off the clipboard after this
    public static let copied: TimeInterval = 60

    private var touchedAt: TimeInterval
    private var leftAt: TimeInterval?

    public init(openedAt t: TimeInterval) { touchedAt = t }

    /// A touch that comes after the time was up doesn't make it open again.
    public mutating func touched(at t: TimeInterval) {
        if leftAt == nil && !isOver(at: t) { touchedAt = max(touchedAt, t) }
    }
    public mutating func left(at t: TimeInterval) { if leftAt == nil { leftAt = t } }
    /// false: it was away too long, so it closes
    public mutating func cameBack(at t: TimeInterval) -> Bool {
        if isOver(at: t) { return false }
        leftAt = nil
        return true
    }
    public var closesAt: TimeInterval { min(touchedAt + Self.idle, leftAt.map { $0 + Self.away } ?? .infinity) }
    public func isOver(at t: TimeInterval) -> Bool { t >= closesAt }
}

/// A recovery key while he types it (the letters and the check are the core's: core/src/vault/recovery.rs).
public enum WalletKeyTyping: Equatable, Sendable {
    case empty
    /// how many letters are left
    case more(Int)
    case good(String)
    case wrong(String)

    public static let letters = 25
    public static let groups = 5

    /// The box's text as it should stand: capitals in groups of five, O, I and L as the 0 and 1 they are.
    public static func shaped(_ typed: String) -> String {
        var out = ""
        for (i, c) in plain(typed).prefix(letters).enumerated() {
            if i > 0 && i % groups == 0 { out.append("-") }
            out.append(c)
        }
        return out
    }
    public static func state(_ typed: String) -> WalletKeyTyping {
        let p = plain(typed)
        if p.isEmpty { return .empty }
        if !p.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) && $0 != "U" }) { return .wrong("A recovery key has only letters and numbers, and never a U.") }
        if p.count < letters { return .more(letters - p.count) }
        do { return .good(try WalletKeyTyping.read(typed)) } catch { return .wrong(error.localizedDescription) }
    }
    /// The key in its written form, or a `WalletFailure` with what is wrong.
    public static func read(_ typed: String) throws -> String { try walletCall { try NexusRust.walletReadKey(typed: typed) } }

    /// One of its five groups (0 to 4), typed to show it was written down.
    public static func confirms(_ key: String, group: Int, typed: String) -> Bool {
        let g = key.split(separator: "-")
        return g.indices.contains(group) && plain(typed) == plain(String(g[group]))
    }

    private static func plain(_ t: String) -> String {
        var out = ""
        for c in t.uppercased() where !c.isWhitespace && !"-‐‑‒–—―−".contains(c) {
            out.append(c == "O" ? "0" : c == "I" || c == "L" ? "1" : c)
        }
        return out
    }
}
