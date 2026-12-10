import SwiftUI
import NexusCore

/// A school invite still waiting on his answer (the laptop's invites.rs, Dec 10 2026): the exam it updated carries an open subtask
/// tagged `rsvp` ("Answer Diana Soule's invite: …") whose link is that day in Outlook on the web. The paper-day card and the
/// finals cards say so, and Open in Outlook takes him there to press Accept himself (Nexus can't answer for him). The subtask
/// ticks itself on the laptop once the calendar shows it answered, and the line goes.
enum InviteWait {
    /// the exam's open "answer the invite" subtask, if one waits
    @MainActor static func of(_ store: NexusStore, exam id: String?) -> NexusTask? {
        guard let t = store.task(id) else { return nil }
        return store.snapshot.children(of: t).first { !$0.done && $0.tags.contains("rsvp") }
    }
}

struct InviteWaitLine: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let exam: String?
    var compact = false

    var body: some View {
        if let sub = InviteWait.of(store, exam: exam) {
            HStack(spacing: 6) {
                Image(systemName: "envelope.badge").font(.nx(.caption, .semibold)).foregroundStyle(Theme.soon)
                Text(compact ? "Invite to answer" : "School invite not answered yet")
                    .font(.nx(compact ? .caption : .subheadline, .semibold)).foregroundStyle(Theme.soon)
                if let s = sub.sourceURL, let u = URL(string: s) {
                    Button(compact ? "Outlook" : "Open in Outlook") { openURL(u) }
                        .font(.nx(compact ? .caption : .subheadline, .semibold))
                        .accessibilityIdentifier("invite-outlook")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(compact ? "finals-invite" : "paper-day-invite")
        }
    }
}
