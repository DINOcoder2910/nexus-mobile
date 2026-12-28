import Foundation

/// How Recordings stands on the page (Dec 28 2026, the laptop's Recordings.tsx and RecLayout.tsx): what a row of the list says, which one
/// is picked by itself, and an opened recording's tabs, with what to file beside them while there is something to review and room.
public enum RecordingLayout {
    // MARK: the list

    /// What a recording asks of him, or what is being done to it; nil once it is filed.
    public struct Need: Equatable, Sendable {
        public enum Tone: Sendable { case review, doing, wrong }
        public let words: String
        public let tone: Tone
        /// one word beside the title; the longer ones stand under it, in the length's place
        public var short: Bool { tone == .review }
    }

    /// `working`: what this device is doing with it now, in its own words.
    public static func need(_ status: Recordings.Status, working: String?) -> Need? {
        if let working, !working.isEmpty { return Need(words: working, tone: .doing) }
        switch status {
        case .review: return Need(words: "Review", tone: .review)
        case .failed: return Need(words: status.label, tone: .wrong)
        case .recording, .transcribing, .preparing: return Need(words: status.label, tone: .doing)
        case .filed: return nil
        }
    }

    /// The bar's All, Meetings, Classes and Calls. (A screen recording is only under All.)
    public enum Which: String, CaseIterable, Sendable {
        case all, meetings, classes, calls
        public var name: String {
            switch self {
            case .all: return "All"
            case .meetings: return "Meetings"
            case .classes: return "Classes"
            case .calls: return "Calls"
            }
        }
        public func holds(_ kind: Recordings.Kind) -> Bool {
            switch self {
            case .all: return true
            case .meetings: return kind == .meeting
            case .classes: return kind == .lesson
            case .calls: return kind == .call
            }
        }
    }

    /// The one that stands open with nothing picked: the newest to review, else the newest. `all` is newest first.
    public static func first(_ all: [(path: String, status: Recordings.Status)]) -> String? {
        (all.first { $0.status == .review } ?? all.first { $0.status != .recording })?.path
    }

    // MARK: an opened recording

    /// `file` is what to file, and once filed what it says in short.
    public enum Tab: String, CaseIterable, Sendable { case file, said, taught, notes, moments, linked }

    /// What it has; a tab with nothing in it isn't there.
    public struct Has: Equatable, Sendable {
        public var file = false, said = false, taught = false, notes = false, moments = false, linked = false
        public init(file: Bool = false, said: Bool = false, taught: Bool = false, notes: Bool = false, moments: Bool = false, linked: Bool = false) {
            self.file = file; self.said = said; self.taught = taught; self.notes = notes; self.moments = moments; self.linked = linked
        }
    }

    /// `beside`: what to file has a column of its own, so it is no tab.
    public static func tabs(_ has: Has, beside: Bool) -> [Tab] {
        let there: [(Tab, Bool)] = [(.file, has.file && !beside), (.said, has.said), (.taught, has.taught), (.notes, has.notes),
                                    (.moments, has.moments), (.linked, has.linked)]
        return there.filter { $0.1 }.map { $0.0 }
    }

    /// The tab that shows: the one he pressed while it is there, else the first.
    public static func open(_ tabs: [Tab], picked: Tab?) -> Tab? {
        if let picked, tabs.contains(picked) { return picked }
        return tabs.first
    }

    /// from this width of the page, what to file stands beside the words
    public static let two: Double = 760

    /// How wide that column is; nil where it is a tab.
    public static func side(_ width: Double, reviewing: Bool) -> Double? {
        guard reviewing, width >= two else { return nil }
        return min(380, max(300, (width * 0.36).rounded()))
    }

    /// Whether a paragraph says who speaks: only where that changes.
    public static func names(_ i: Int, _ ps: [RecordingTrack.Para]) -> Bool {
        guard ps.indices.contains(i), !ps[i].who.isEmpty else { return false }
        return i == 0 || ps[i - 1].who != ps[i].who
    }

    /// A moment pinned afterwards, where it is playing: `pins` in order with it, or nil when the same kind is pinned within 3 seconds.
    public static func pinned(_ pins: [Recordings.Pin], _ kind: String, at: Double) -> [Recordings.Pin]? {
        let when = (max(0, at) * 10).rounded() / 10
        if pins.contains(where: { $0.kind == kind && abs($0.at - when) <= 3 }) { return nil }
        return (pins + [Recordings.Pin(at: when, kind: kind)]).sorted { $0.at < $1.at }
    }
}
