import Foundation

/// Cmd+click opens what was clicked in a new tab (Dec 22 2026, his "make control clicking anything in nexus open it in a new tab
/// instead of the same one"; the laptop's desktop/src/shell/ctrlclick.ts). Screens open their rows in many ways and never see the
/// click's keys, so the press itself is noted and the next page opened soon after it goes into a new tab. Used once, forgotten after
/// a few seconds, and dropped by the next plain click, by typing and by a shortcut.
public struct CmdClick: Equatable {
    /// how long after a Cmd+click a page may still open from it (a board or a linked note looks its path up first)
    public static let seconds: TimeInterval = 3
    private var at: Date?

    public init() {}

    /// each press: one with Cmd held starts the wait, any other ends it
    public mutating func press(command: Bool, at now: Date = Date()) { at = command ? now : nil }

    /// typing or a shortcut: what opens next isn't the click's
    public mutating func clear() { at = nil }

    /// a Cmd+click just happened and nothing has opened from it yet: true once, then false
    public mutating func take(at now: Date = Date()) -> Bool {
        defer { at = nil }
        guard let at else { return false }
        let gone = now.timeIntervalSince(at)
        return gone >= 0 && gone <= Self.seconds
    }
}
