import SwiftUI
import NexusCore

/// What Claude read in one conversation (the laptop's MailClaude and SuggestionRows in Mail.tsx): its one line, the class the sender
/// is in, and its suggestions, each with a tick. Add puts the ticked ones in (on the G14, Claude Duet's change log); Dismiss lets them
/// all go. Nothing is added unless Add is pressed.
struct MailClaudeCard: View {
    let read: MailBox.Read
    let busy: Bool
    let add: ([String]) -> Void
    let dismiss: () -> Void
    /// the ones unticked (new suggestions arrive ticked)
    @State private var off: Set<String> = []

    var body: some View {
        let ids = read.suggestions.map(\.id)
        let picked = ids.filter { !off.contains($0) }
        VStack(alignment: .leading, spacing: 10) {
            if !read.summary.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "sparkles").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.claude)
                    Text(read.summary).font(.nx(.subheadline)).foregroundStyle(Kit.ink).frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("mail-summary")
                }
                if !read.subjectName.isEmpty {
                    // the sender is in this class's people (its ⋯ › People on the laptop)
                    Label(read.subjectName, systemImage: "person.2")
                        .font(.nx(.caption, .semibold)).foregroundStyle(Theme.claude)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Theme.claudeTint, in: Capsule())
                        .padding(.leading, 21)
                        .accessibilityIdentifier("mail-subject-chip")
                }
            }
            if read.reading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Claude is reading it…").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                .accessibilityIdentifier("mail-reading")
            }
            if !read.error.isEmpty && !read.reading {
                Text(read.error).font(.nx(.subheadline)).foregroundStyle(Theme.soon).accessibilityIdentifier("mail-suggest-error")
            }
            if !read.suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(read.suggestions) { x in
                        let on = !off.contains(x.id)
                        Button {
                            withAnimation(Kit.snap) { if on { off.insert(x.id) } else { off.remove(x.id) } }
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 18))
                                    .foregroundStyle(on ? Theme.claude : Kit.faint)
                                Image(systemName: x.icon).font(.system(size: 13, weight: .medium)).foregroundStyle(Kit.muted).frame(width: 16).padding(.top, 2)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(x.title).font(.nx(.subheadline, .medium)).foregroundStyle(on ? Kit.ink : Kit.muted)
                                    let more = [MailBox.suggestionWhen(x), x.why].filter { !$0.isEmpty }.joined(separator: " · ")
                                    if !more.isEmpty { Text(more).font(.nx(.caption)).foregroundStyle(Kit.faint) }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(on ? "ticked" : "not ticked")
                        .accessibilityIdentifier("mail-sug-\(x.id)")
                    }
                }
                HStack(spacing: 8) {
                    Button { add(picked) } label: { Text(MailBox.addWords(picked: picked.count, of: ids.count)).lineLimit(1).fixedSize() }
                        .buttonStyle(KitButtonStyle(kind: .primary, small: true))
                        .disabled(busy || picked.isEmpty)
                        .accessibilityIdentifier("mail-sug-add")
                    Button { dismiss() } label: { Text("Dismiss").lineLimit(1).fixedSize() }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                        .disabled(busy)
                        .accessibilityIdentifier("mail-sug-dismiss")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.claudeTint.opacity(0.55), in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// Home's one Needs reply list (the laptop's NeedsReply on its Home): mail Claude Duet labelled and the followed WhatsApp chats waiting
/// on you, newest first, each with a small Mail or WhatsApp chip. A mail opens in Mail; WhatsApp is the laptop's, so its line only says so.
/// Home shows it only while something waits (MailService.needsReply, looked at when Home shows).
struct MailNeedsReplyCard: View {
    var go: (Screen) -> Void
    @State private var mail = MailService.shared

    var body: some View {
        let items = mail.needsReply
        Group {
            if !items.isEmpty {
                let hasMail = items.contains { $0.isMail }
                let hasChat = items.contains { !$0.isMail }
                Card(title: "Needs reply", count: items.count, icon: "arrowshape.turn.up.left") {
                    Text(hasMail && hasChat ? "Mail Claude Duet flagged and chats waiting on you" : hasMail ? "Mail Claude Duet flagged" : "Chats waiting on you")
                        .font(.nx(.footnote)).foregroundStyle(.secondary)
                    ForEach(items.prefix(6)) { r in
                        if let t = r.thread {
                            Button { mail.openNext = t; go(.mail) } label: { line(r) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("home-reply-\(r.id)")
                        } else {
                            line(r)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("home-reply-\(r.id)")
                        }
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func line(_ r: MailBox.ReplyItem) -> some View {
        HStack(spacing: 10) {
            MailAvatar(name: r.from, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.from).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                Text(r.line).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(r.isMail ? "Mail" : "WhatsApp")
                    .font(.nx(.caption2, .semibold))
                    .foregroundStyle(r.isMail ? Theme.claude : Theme.accent)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background((r.isMail ? Theme.claude : Theme.accent).opacity(0.13), in: Capsule())
                Text(r.isMail ? MailBox.when(r.at, now: Date()) : "On the laptop").font(.nx(.caption2)).foregroundStyle(Kit.faint)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
