import SwiftUI
import NexusCore

/// Catch me up (the laptop's Mail.tsx `catchMeUp`): Claude reads a whole conversation and says in a few lines where it stands, then
/// one "You:" line on what it asks of you and by when. The words to Claude are the laptop's (CATCHUP_SYSTEM, catchupPrompt); it runs
/// on the iPad's own backend (`claudeOnce`, Haiku), not on the G14, so it needs no mail door. Under `-NexusTestMail` it answers a
/// fixed reading (tests never ask Claude) and shows from one message, so the pretend mailbox's short conversations have it.
enum MailCatchUp {
    static let system = "You catch the user up on an email conversation they are part of. Answer in plain text: at most five short lines starting with \"- \", newest decisions last, then one line starting with \"You: \" saying what is asked of them and by when (or \"You: nothing needed\"). Write dates as the mail does. No preamble."

    /// the pretend mailbox (MailService.test, read here off the main actor)
    static let test = ProcessInfo.processInfo.arguments.contains("-NexusTestMail")
    /// how many messages (drafts aside) a conversation needs before it is offered: the laptop's three
    static var least: Int { test ? 1 : 3 }

    static func when(_ ms: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM yyyy, HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }

    /// The laptop's catchupPrompt: each message's own words (the quoted mail under an answer is in the conversation already).
    static func prompt(_ c: MailBox.Conversation) -> String {
        let body = c.messages.filter { !$0.draft }.map { m -> String in
            var own = m.text.split(separator: "\n", omittingEmptySubsequences: false).filter { !$0.hasPrefix(">") }.joined(separator: "\n")
            if let r = own.range(of: #"\nOn [^\n]+wrote:\s*$"#, options: .regularExpression) { own.removeSubrange(r) }
            let who = m.from.isEmpty ? m.fromAddr : m.from
            return "From \(who), \(when(m.at)):\n" + String(own.trimmingCharacters(in: .whitespacesAndNewlines).prefix(3000))
        }.joined(separator: "\n\n---\n\n")
        return "(Nexus mail catch-up) Subject: \(c.subject)\n\n" + String(body.suffix(14000))
    }

    static func ask(_ c: MailBox.Conversation, folder: URL) async throws -> String {
        if test {
            try await Task.sleep(for: .milliseconds(600))
            return "- Mr Fenwick's office offered Wednesday 9 Dec at 4:00pm at the Elm Street office\n- Sam's reply accepting it is still a draft\nYou: confirm the meeting by tomorrow"
        }
        BackendClaude.install()
        let p = prompt(c)
        let v = try await Task.detached(priority: .userInitiated) {
            try await SharedBackend.shared.job("claudeOnce", [("prompt", .string(p)), ("system", .string(system)), ("model", .string("haiku"))], folder: folder)
        }.value
        let text = (v["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Claude had nothing to say on it." : text
    }
}

/// Where it stands: Claude's lines, the "You:" line set apart, and a close button (the laptop's `.mcatch`).
struct MailCatchUpCard: View {
    let text: String
    let close: () -> Void

    var body: some View {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Where it stands", systemImage: "sparkles").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.claude)
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.nx(.caption)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .accessibilityLabel("Close").accessibilityIdentifier("mail-catchup-close")
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                if l.hasPrefix("You:") {
                    Text(l).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).padding(.top, 2)
                        .accessibilityIdentifier("mail-catchup-you")
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(.secondary)
                        Text(l.replacingOccurrences(of: #"^[-•·]\s*"#, with: "", options: .regularExpression)).font(.nx(.callout)).foregroundStyle(Kit.ink)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-catchup")
    }
}
