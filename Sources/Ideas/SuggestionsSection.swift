import SwiftUI
import NexusCore

/// Suggested (Dec 10 2026, the laptop's Roadmap › Suggestions, RunSuggestions.tsx): what the daily self-improvement run suggests,
/// each with its reason and evidence (`why`). A change to how Claude works says where it goes (`rule`); the rest are changes to
/// Nexus. Accept makes it an ask (the next daily run makes an accepted rule change itself); Not now parks it, and the run won't
/// suggest it again without new evidence. Shown at the top of Ideas only while one waits.
struct SuggestionsSection: View {
    let model: IdeasModel
    let items: [Idea]

    var body: some View {
        let open = items.filter(Roadmap.isSuggested)
        if !open.isEmpty {
            Section {
                ForEach(open) { x in row(x) }
            } header: {
                Text("Suggested · \(open.count)").foregroundStyle(Theme.claude).accessibilityIdentifier("suggestions.head")
            } footer: {
                Text("From the daily run, each with why. Accept makes it an ask; Not now sets it aside for good.")
            }
        }
    }

    private func row(_ x: Idea) -> some View {
        let rule = Roadmap.get(x, "rule")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(rule.map(Roadmap.ruleWord) ?? "Nexus")
                    .font(.nx(.caption)).padding(.horizontal, 7).padding(.vertical, 2)
                    .foregroundStyle(rule == nil ? Color.secondary : Theme.claude)
                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                Text(written: x.shownTitle, links: false).font(.nx(.body).weight(.medium))
            }
            if let t = x.title, t != x.text { Text(x.text).font(.nx(.callout)) }
            if let why = Roadmap.get(x, "why") {
                Text("Why: \(why)").font(.nx(.footnote)).foregroundStyle(.secondary).accessibilityIdentifier("suggestion.why")
            }
            HStack(spacing: 10) {
                Button { model.setAsk(x, ["status": "asked"], message: rule == nil ? "Accepted: on Roadmap as an ask" : "Accepted: the next daily run makes this change") } label: {
                    Label("Accept", systemImage: "checkmark")
                }.softButton().controlSize(.small).accessibilityIdentifier("suggestion.accept")
                Button("Not now") { model.setAsk(x, ["status": "parked"], message: "Not now: it won't be suggested again") }
                    .buttonStyle(.borderless).controlSize(.small).accessibilityIdentifier("suggestion.reject")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("suggestion.\(x.id)")
    }
}
