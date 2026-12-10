import SwiftUI

/// When something Claude wrote on its own was made (Dec 10 2026, his ask: every AI-made thing says when it was last
/// generated), as the laptop's kit/Made.tsx: "2 h ago" that moves on by itself, the exact day and time on a long press or hover.
/// Used beside the day brief and a recording's summary.
struct MadeAgo: View {
    let at: Date
    var verb = "Made"

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            Text("\(verb) \(Self.ago(at, now: ctx.date))")
                .help("\(verb) \(at.formatted(date: .abbreviated, time: .shortened))")
                .accessibilityLabel("\(verb) \(at.formatted(date: .abbreviated, time: .shortened))")
                .accessibilityIdentifier("made")
        }
    }

    /// "just now", "5 min ago", "2 h ago", "yesterday", "3 days ago" (kit/Made.tsx's madeAgo)
    static func ago(_ t: Date, now: Date) -> String {
        let m = max(0, Int((now.timeIntervalSince(t) / 60).rounded()))
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) min ago" }
        if m < 24 * 60 { return "\(m / 60) h ago" }
        let d = Int((Double(m) / 1440).rounded())
        return d <= 1 ? "yesterday" : "\(d) days ago"
    }
}
