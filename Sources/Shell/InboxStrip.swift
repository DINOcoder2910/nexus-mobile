import SwiftUI

/// The Inbox's sources, on top of the Inbox (the laptop's one Inbox, Dec 2026 navigation rework): Drop, Mail, Recordings and Ideas
/// with what is new in each, one tap away, so they needn't each hold a sidebar row (Edit sidebar can put them under More).
struct InboxSourcesStrip: View {
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync

    private struct Source { let id: String; let screen: Screen; let title: String; let icon: String; let count: Int? }

    private var sources: [Source] {
        let unread = MailService.shared.status.unread
        return [
            Source(id: "drop", screen: .drop, title: "Drop", icon: "paperplane", count: DropCount.new(store, version: sync.dropVersion)),
            Source(id: "mail", screen: .mail, title: "Mail", icon: "envelope", count: unread > 0 ? unread : nil),
            Source(id: "recordings", screen: .recordings, title: "Recordings", icon: "waveform", count: RecordingsCount.review(store)),
            Source(id: "ideas", screen: .ideas, title: "Ideas", icon: "lightbulb", count: nil),
        ]
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sources, id: \.id) { s in
                    Button { go(s.screen) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: s.icon).foregroundStyle(.secondary)
                            Text(s.title)
                            if let n = s.count, n > 0 {
                                Text("\(n)").font(.nx(.caption, .medium)).foregroundStyle(Theme.accent).monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.secondary.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("inbox-src-" + s.id)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-strip")
    }
}
