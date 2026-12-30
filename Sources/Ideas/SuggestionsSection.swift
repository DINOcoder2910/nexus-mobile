import SwiftUI
import NexusCore

/// Suggested (Dec 10 2026, the laptop's Roadmap › Suggestions, RunSuggestions.tsx): what the daily self-improvement run suggests,
/// each with its reason and evidence (`why`). A change to how Claude works says where it goes (`rule`); the rest are changes to
/// Nexus. Accept makes it an ask (the next daily run makes an accepted rule change itself); Not now parks it, and the run won't
/// suggest it again without new evidence. A tab of its own on the Roadmap.
struct SuggestionsPage: View {
    let model: IdeasModel
    @Environment(\.horizontalSizeClass) private var across

    var body: some View {
        let open = model.items.filter(Roadmap.isSuggested)
        if open.isEmpty {
            ScrollView {
                EmptyNote(title: "No suggestions now", detail: "The daily run writes its ideas for Nexus here, each with why. You accept one or say not now.", icon: "lightbulb")
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("suggestions.none")
            }
            .background(Kit.page)
        } else if Device.isPhone && across == .compact {
            SwiftUI.List {
                Group {
                    PhoneFold("Suggested", page: "roadmap", id: "suggested", count: "\(open.count)", ink: Theme.claude, said: "Suggested · \(open.count)") {
                        ForEach(open) { x in row(x) }
                    }
                    Text("From the daily run, each with why. Accept makes it an ask; Not now sets it aside for good.")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .phoneRow()
            }
            .phoneList()
        } else {
            List {
                Section {
                    ForEach(open) { x in row(x) }
                } header: {
                    Text("Suggested · \(open.count)").foregroundStyle(Theme.claude).accessibilityIdentifier("suggestions.head")
                } footer: {
                    Text("From the daily run, each with why. Accept makes it an ask; Not now sets it aside for good.")
                }
            }
        }
    }

    private func row(_ x: Idea) -> some View {
        let rule = Roadmap.get(x, "rule")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Chip(text: rule.map(Roadmap.ruleWord) ?? "Nexus", color: rule == nil ? .secondary : Theme.claude)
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
