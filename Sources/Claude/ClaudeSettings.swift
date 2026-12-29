import SwiftUI
import NexusCore

/// Settings › Claude on the iPad: the one switch (plan or API key) for every Claude feature, the key, and what the key spent this month.
/// The Plan / API chip beside each feature flips the same setting. The section sits inside SettingsView's Form.
struct ClaudeSettings: View {
    /// in the Claude place's Setup: what Claude remembers and What runs where have their own places there
    var place = false
    private var account: ClaudeAccount { .shared }
    @State private var addingKey = false
    @State private var wantsAPI = false

    var body: some View {
        Section {
            Picker("Claude uses", selection: Binding(get: { account.mode }, set: { m in if !account.setMode(m) { wantsAPI = true; addingKey = true } })) {
                Text("Your plan").tag(ClaudeMode.plan)
                Text("API key").tag(ClaudeMode.api)
            }
            .pickerStyle(.segmented)

            if account.hasKey {
                LabeledContent("API key", value: "Ends in …\(account.last4)")
                Button("Replace the key…") { addingKey = true }
                Button("Remove the key", role: .destructive) { account.clearKey() }
            } else {
                Button("Add your API key…") { addingKey = true }
            }
            LabeledContent("Spent with the key", value: account.spendText)
            // what every Claude remembers about you (claude/memory/): see, change, forget, add (ClaudeMemoryView)
            if !place {
                NavigationLink { ClaudeMemoryView() } label: { Label("What Claude remembers", systemImage: "sparkles") }
                    .accessibilityIdentifier("set-claude-memory-row")
            }
            if let note = account.notice { Text(note).font(.nx(.callout)).foregroundStyle(.secondary) }
        } header: {
            SettingsHeading("Claude", key: "claude")
        } footer: {
            Text("One switch for every Claude feature on this \(Device.name); the Plan · API slider beside each one shows which is in use and switches it too (its gear opens this section). API uses your key from the Claude Console and answers fastest, anywhere. Your plan runs on your computer through the hub: the Duo when Nexus is open there, otherwise the G14. Spending counts only this iPad's API replies; the laptop has its own switch.")
        }
        .sheet(isPresented: $addingKey) {
            ClaudeKeyForm(switchAfter: wantsAPI) { addingKey = false; wantsAPI = false }
                .padding(24)
                .presentationDetents([.height(280)])
        }
        if !place { EnginesSection() }
    }
}

/// Settings › Claude chat: the conversation's model, the day brief, how full /plan makes a day. Placed after Usage in SettingsView's Form.
struct ClaudeChatSettings: View {
    @AppStorage("claude.model") private var chatModel = "sonnet"
    @AppStorage("claude.briefModel") private var briefModel = "haiku"
    @AppStorage("claude.dayHours") private var dayHours = 6.0
    @AppStorage("claude.parts") private var parts = true

    var body: some View {
        Section {
            Picker("Conversation model", selection: $chatModel) {
                Text("Sonnet").tag("sonnet"); Text("Haiku").tag("haiku"); Text("Opus").tag("opus")
            }
            Toggle("Day brief written by Claude", isOn: Binding(get: { DayBriefWriter.shared.on }, set: { DayBriefWriter.shared.on = $0 }))
            if DayBriefWriter.shared.on {
                Picker("Day brief model", selection: $briefModel) {
                    Text("Haiku").tag("haiku"); Text("Sonnet").tag("sonnet")
                }
            }
            Toggle(isOn: $parts) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Answers with Nexus parts")
                    Text("Tables, charts, your tasks and buttons to pick an answer; off: words only").font(.nx(.caption)).foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("pref-claudeParts")
            Stepper("Plan up to \(dayHours.formatted()) h a day", value: $dayHours, in: 1...14, step: 0.5)
        } header: {
            SettingsHeading("Claude chat", key: "chat")
        } footer: {
            Text("The conversation (the Claude row, the ✦ button) starts on this model; its header changes it for the next message. Claude reads your data folder and shows each change as a card to accept or reject. The day brief is written once a day from your plans (no files read), with a cheap model; off, the plain summary shows. /plan keeps a day to about this many hours.")
        }
    }
}
