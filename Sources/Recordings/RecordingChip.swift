import SwiftUI
import NexusCore

/// The recording chip's pieces on the iPad and iPhone (Dec 15 2026; the laptop's is a small window over every app, nexus
/// desktop/src/recchip): the recording pill (on every other screen) shows a live level, so you can see it's hearing, and a Mark
/// button (pins the moment as Important: it goes into the summary) beside Notes, Snap and Stop; the recording card shows the level
/// (its live buttons already pin). Both turn grey with "No sound" when the microphone has heard nothing for a minute. Marks and
/// notes are listed together in the Notes sheet.
enum RecordingChip {
    /// a minute of nothing from the microphone
    static let quietAfter: Double = 60
}

/// the microphone's last few levels as bars (green), or "No sound for N min" when it has heard nothing for a minute
struct RecLevel: View {
    @State private var rec = RecordingService.shared
    var compact = false

    var body: some View {
        if rec.quiet >= RecordingChip.quietAfter {
            Text("No sound for \(Int(rec.quiet / 60)) min")
                .font(.caption.weight(.semibold)).foregroundStyle(.orange).lineLimit(1).fixedSize()
                .accessibilityIdentifier("rec-silent")
        } else {
            HStack(alignment: .center, spacing: 2) {
                ForEach(Array(rec.levels.enumerated()), id: \.offset) { _, v in
                    Capsule().fill(Color.green).frame(width: 3, height: max(3, min(compact ? 14 : 16, v * (compact ? 16 : 18))))
                }
            }
            .frame(height: compact ? 14 : 16)
            .animation(.easeOut(duration: 0.2), value: rec.levels)
            .accessibilityElement().accessibilityLabel("Hearing")
            .accessibilityIdentifier("rec-level")
        }
    }
}

/// Mark: pins this moment (Important); says so for a moment ("Marked 31:40", or a tick on the pill)
struct RecMarkButton: View {
    @State private var rec = RecordingService.shared
    @State private var flash: String?
    /// the pill's round button, or a bordered one with its word
    var round = false
    var words = true

    var body: some View {
        if round {
            Button(action: mark) {
                // (the pill has no room for words: a tick for a moment says it marked, its time is in the pill's "N pinned")
                Image(systemName: flash == nil ? "flag.fill" : "checkmark").font(.subheadline)
                    .foregroundStyle(flash == nil ? Color.primary : Color.green)
                    .frame(width: 34, height: 34).background(.thinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mark this moment").accessibilityIdentifier("rec-pill-mark")
        } else {
            Button(action: mark) {
                if words { Label(flash ?? "Mark", systemImage: "flag").fixedSize() } else { Image(systemName: "flag") }
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Mark this moment").accessibilityIdentifier("rec-mark")
        }
    }

    private func mark() {
        rec.pin("important")
        let f = "Marked " + Recordings.clock(rec.elapsed)
        withAnimation(.snappy) { flash = f }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if flash == f { withAnimation(.snappy) { flash = nil } }
        }
    }
}
