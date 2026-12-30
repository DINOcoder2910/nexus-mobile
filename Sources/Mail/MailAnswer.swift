import NexusCore
import SwiftUI

/// The answer box at the foot of an open mail, always in view (Dec 28 2026, the laptop's): "Reply to …", Forward and Claude; or the draft
/// that waits in the conversation, with its first words and Finish and send. Each opens the composer: nothing is sent from here.
struct MailAnswer: View {
    let convo: MailBox.Conversation
    /// the draft that waits in it
    let draft: MailBox.Message?
    let reading: Bool
    let start: (MailBox.Draft.Kind) -> Void
    let finish: (MailBox.Message) -> Void
    let suggest: () -> Void
    /// Catch me up (nil: too few messages for one)
    let catchUp: (() -> Void)?

    @Environment(\.space) private var space

    private var last: MailBox.Message? {
        convo.messages.last { !$0.mine && !$0.draft } ?? convo.messages.last { !$0.draft }
    }
    private var toAll: Bool { last.map { MailBox.reachesMore($0, me: MailService.shared.status.email) } ?? false }

    var body: some View {
        Group {
            if let draft { waiting(draft) } else { quick }
        }
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-answer")
    }

    // MARK: no draft

    private var quick: some View {
        ViewThatFits(in: .horizontal) {
            quickRow(words: true)
            quickRow(words: false)
        }
    }

    private func quickRow(words: Bool) -> some View {
        HStack(spacing: 4) {
            Button { start(.reply) } label: {
                Label(replyWords, systemImage: "arrowshape.turn.up.left")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: space.row, alignment: .leading)
                    .padding(.leading, 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mail-reply-box")
            others(words: words).layoutPriority(1)
            claude
        }
        .padding(.trailing, 6)
    }

    private var replyWords: String {
        guard let m = last else { return "Reply" }
        return "Reply to " + (m.mine ? "all" : MailBox.name(m.from.isEmpty ? m.fromAddr : m.from))
    }

    private var claude: some View {
        Menu {
            Button(action: suggest) { Label("What it says and what to add", systemImage: "text.badge.plus") }
                .disabled(reading)
                .accessibilityIdentifier("mail-answer-suggest")
            if let catchUp {
                Button(action: catchUp) { Label("Catch me up", systemImage: "text.alignleft") }.accessibilityIdentifier("mail-answer-catchup")
            }
        } label: {
            Image(systemName: "sparkles").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.claude)
                .frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Claude")
        .accessibilityIdentifier("mail-answer-claude")
    }

    // MARK: a draft waits

    private func waiting(_ m: MailBox.Message) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { finish(m) } label: { words(m) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mail-draft-words")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) { reply(words: true); others(words: true); Spacer(minLength: 8); send(m) }
                HStack(spacing: 4) { reply(words: false); others(words: false); Spacer(minLength: 8); send(m) }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) { reply(words: false); others(words: false) }
                    send(m)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func words(_ m: MailBox.Message) -> some View {
        let to = MailBox.addresses(m.to).map(MailBox.name).joined(separator: ", ")
        let cc = MailBox.addresses(m.cc).map(MailBox.name).joined(separator: ", ")
        let first = MailBox.firstWords(m.text)
        return VStack(alignment: .leading, spacing: 4) {
            Label("Draft" + (to.isEmpty ? "" : " to " + to) + (cc.isEmpty ? "" : ", cc " + cc), systemImage: "pencil")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
            if !first.isEmpty {
                Text(first).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(space.compact ? 2 : 3)
                    .multilineTextAlignment(.leading)
            }
        }
        // (the iPad's feedback button floats at this height, over the box's right end)
        .padding(.trailing, Device.isPhone ? 0 : 52)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func send(_ m: MailBox.Message) -> some View {
        Button { finish(m) } label: { Label("Finish and send", systemImage: "square.and.pencil").lineLimit(1).fixedSize() }
            .buttonStyle(KitButtonStyle(kind: .primary, small: true))
            .accessibilityIdentifier("mail-finish-draft")
    }

    // MARK: its small buttons

    private func reply(words: Bool) -> some View {
        small("Reply", "arrowshape.turn.up.left", words) { start(.reply) }.accessibilityIdentifier("mail-reply")
    }

    private func others(words: Bool) -> some View {
        HStack(spacing: 4) {
            if toAll { small("Reply all", "arrowshape.turn.up.left.2", words) { start(.replyAll) }.accessibilityIdentifier("mail-reply-all") }
            small("Forward", "arrowshape.turn.up.right", words) { start(.forward) }.accessibilityIdentifier("mail-forward")
        }
    }

    private func small(_ label: String, _ icon: String, _ words: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.nx(.footnote, .medium))
                if words { Text(label).font(.nx(.subheadline)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(Kit.muted)
            .padding(.horizontal, words ? 6 : 0)
            .frame(minWidth: space.tap, minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(label)
    }
}
