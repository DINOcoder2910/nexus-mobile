import SwiftUI
import UIKit
import NexusCore

/// A project page's link with its own Claude project, as on the laptop (nexus desktop/src/screens/ProjectLink.tsx): the words he
/// pastes into that Claude project's instructions (NexusCore `Projects.linkPrompt`, the laptop's dev/shared/project-link words)
/// with Copy, and where they go. Not linked yet: make a Claude Code project (Projects › New project), paste the words in Project
/// settings › General › Project instructions, start a chat; its Claude then keeps the page current, answers what Nexus and the
/// other projects ask it, and saves its own link (`claude_project:` in workstream.yaml). Linked: the words folded away, its
/// project one tap away.
struct ProjectLinkCard: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let name: String
    /// its Claude project's id (Projects.Standing.claudeProject), nil until linked
    let claudeProject: String?
    @State private var shown = false

    var body: some View {
        let linked = claudeProject != nil
        let words = Projects.linkPrompt(name)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(linked ? "Its Claude project" : "Link it with its own Claude").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("project-link")
                Spacer(minLength: 0)
            }
            Text(linked ? "It and Nexus talk through this page." : "Paste once; then its Claude keeps this page current.")
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            VStack(alignment: .leading, spacing: 12) {
                if let pid = claudeProject {
                    let url = Projects.claudeProjectURL(pid)
                    Button { if let u = URL(string: url) { openURL(u) } } label: {
                        Label(url.replacingOccurrences(of: "https://", with: ""), systemImage: "arrow.up.right.square").lineLimit(1).truncationMode(.middle)
                    }
                    .font(.nx(.callout, .medium))
                    .accessibilityIdentifier("project-link-open")
                    Text("To give it newer words, paste them in \(Projects.linkWhere).")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        step(1, Text("Make a Claude Code project for it: ") + Text("claude.ai/code › Projects › New project").bold() + Text(" (or open the one it has)."))
                        step(2, Text("Paste the words below in \(Projects.linkWhere)."))
                        step(3, Text("Start a chat there. Its Claude finds this page, keeps it current and saves its own link here."))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("project-link-where")
                    Button { if let u = URL(string: Projects.newProjectURL) { openURL(u) } } label: {
                        Label("Open Claude Code projects", systemImage: "arrow.up.right.square")
                    }
                    .font(.nx(.callout, .medium))
                    .accessibilityIdentifier("project-link-new")
                }
                if !linked || shown {
                    ScrollView {
                        Text(words).font(.nx(.footnote)).foregroundStyle(Kit.ink).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                            .accessibilityIdentifier("project-link-prompt")
                    }
                    .frame(maxHeight: 220)
                    .background(Kit.line.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                } else {
                    Button { withAnimation(Kit.spring) { shown = true } } label: { Label("Show the words to paste", systemImage: "chevron.down") }
                        .font(.nx(.subheadline, .medium))
                        .accessibilityIdentifier("project-link-show")
                }
                Button {
                    UIPasteboard.general.string = words
                    store.toast = .init(message: linked ? "Copied. Paste it in \(name)'s Project instructions" : "Copied. Paste it in the new project's Project instructions")
                } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("project-link-copy")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .kitSurface()
        }
    }

    private func step(_ n: Int, _ t: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(n).").font(.nx(.callout, .medium)).foregroundStyle(Kit.muted)
            t.font(.nx(.callout)).foregroundStyle(Kit.ink)
        }
    }
}
