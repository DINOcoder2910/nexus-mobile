import SwiftUI
import NexusCore

/// A recording as a row of the table: its title as shown (Claude's while it waits for review) and what is being done to it now.
struct RecordingTableRow: Equatable, Identifiable {
    let e: Recordings.Entry
    let title: String
    let working: String?
    /// in the Recordings screen's three places: review, working, filed
    var at: String { e.status == .review ? "review" : e.status == .filed ? "filed" : "working" }
    var id: String { e.path }
}

/// One recording in the list: its name, and at the right what it needs over how long it is; its subject's dot and when, under the name.
/// A filed one asks for nothing and says nothing.
struct RecordingRow: View {
    let row: RecordingTableRow
    /// the day beside the time (under a day's heading the time is enough)
    let day: Bool
    let subject: String
    let dot: Color?
    @Environment(\.space) private var space

    private var need: RecordingLayout.Need? { RecordingLayout.need(row.e.status, working: row.working) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(row.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(Device.isPhone ? 2 : 1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let need, need.short { says(need) }
            }
            HStack(spacing: 7) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                Text(when).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                Spacer(minLength: 8)
                if let need, !need.short { says(need) } else {
                    Text(Recordings.length(row.e.meta.duration)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize()
                }
            }
        }
        .padding(.horizontal, space.colPad).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var when: String {
        guard let d = row.e.meta.startedDate else { return "" }
        return day ? RecordingWhen.nice(d) : d.formatted(date: .omitted, time: .shortened)
    }

    private func says(_ n: RecordingLayout.Need) -> some View {
        let ink: Color = n.tone == .review ? Theme.accent : n.tone == .wrong ? Theme.late : Theme.claude
        return Text(n.words).font(.nx(.footnote, .medium)).foregroundStyle(ink).lineLimit(1)
    }

    private var spoken: String {
        let parts: [String?] = [row.title, need?.words, subject, when, Recordings.length(row.e.meta.duration)]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Record, in the bar: a meeting, a class (sound) or a class on film.
struct RecordMenu: View {
    let words: Bool
    @State private var rec = RecordingService.shared

    var body: some View {
        Menu {
            Section("Tell the others before you record") {
                ForEach(RecordButtons.items) { it in
                    Button { Task { await rec.start(it.kind, film: it.film) } } label: { Label(it.label, systemImage: it.icon) }
                        .accessibilityIdentifier(it.id)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "mic.fill")
                if words { Text("Record").font(.nx(.subheadline, .semibold)) }
            }
            .foregroundStyle(Theme.late)
        }
        .tint(Theme.late)
        .accessibilityLabel("Record")
        .accessibilityIdentifier("rec-record")
    }
}

/// The two explanations behind the list's ⋯.
enum RecordingHow: String, Identifiable {
    case sound, calls
    var id: String { rawValue }
}

struct RecordingHowSheet: View {
    let what: RecordingHow
    @Environment(\.dismiss) private var dismiss

    private var title: String { what == .sound ? "What happens to the sound" : "Bring in a phone call" }
    private var words: String {
        switch what {
        case .sound:
            return "The sound is turned into words on this \(Device.name), then Claude prepares a summary, tasks and dates for you to review. Nothing is filed until you accept it."
        case .calls:
            return "Press record in the Phone app during the call (it tells the other person). Then in Notes › Call Recordings, open it and choose ⋯ › Share Audio › Nexus. WhatsApp calls can't be recorded on the iPhone: take them in Nexus on the laptop."
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(words).font(.nx(.body)).foregroundStyle(Kit.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .accessibilityIdentifier(what == .calls ? "rec-calls-hint" : "rec-how-hint")
            }
            .background(Kit.page)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
