import SwiftUI
import NexusCore

/// The Plan · API slider that sits beside every Claude feature on the iPad (the laptop's has Local too): the one in use is lit, never the
/// one a tap would switch to. A tap on the other switches the one app-wide setting (ClaudeAccount); API without a key opens a small form for
/// the key right there. The gear opens Settings › Claude over the feature. The note a switch leaves ("Claude now uses your API key
/// everywhere. $0.21 this month") shows under the slider that was tapped for a few seconds.
struct ClaudeModeChip: View {
    var small = false
    /// The part of Nexus it stands beside (Engines.parts): with a pick of its own the switch wouldn't move it, so the pick shows instead.
    var part: String?
    private var account: ClaudeAccount { .shared }
    @State private var mine = false
    @State private var askKey = false
    @State private var settings = false

    var body: some View {
        HStack(spacing: 2) {
            if let part, let pick = EnginePicks.shared.picks[part] {
                Text(Engines.words(pick))
                    .font((small ? Font.caption2 : Font.caption).weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, small ? 7 : 9)
                    .frame(height: small ? 20 : 24)
                    .foregroundStyle(Theme.claude)
                    .background(Capsule().fill(Theme.claudeTint))
                    .accessibilityIdentifier("claude-mode-pick")
            } else {
                HStack(spacing: 0) {
                    choice(.plan, "Plan", "your Claude plan, included")
                    choice(.api, "API", "your API key, paid per use")
                }
                .padding(2)
                .background(Capsule().fill(Theme.claudeTint))
                .animation(.easeOut(duration: 0.14), value: account.mode)
            }
            Button { settings = true } label: {
                Image(systemName: "gearshape")
                    .font((small ? Font.caption2 : Font.caption).weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: small ? 20 : 24, height: small ? 20 : 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Claude settings")
            .accessibilityIdentifier("claude-mode-settings")
        }
        // never squeezed: beside a line of words the iPhone drew it as "…" and "…"
        .fixedSize()
        .overlay(alignment: .top) {
            if mine, let note = account.notice, !askKey {
                Text(note)
                    .font(.nx(.caption))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .fixedSize()
                    .offset(y: small ? 26 : 30)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: account.notice)
        .onChange(of: account.notice) { _, now in if now == nil { mine = false } }
        .popover(isPresented: $askKey) {
            ClaudeKeyForm(switchAfter: true) { askKey = false }
                .padding(20)
                .frame(width: Device.isPhone ? nil : 380)
        }
        .sheet(isPresented: $settings) {
            NavigationStack {
                Form { ClaudeSettings(); ClaudeChatSettings() }
                    .navigationTitle("Settings › Claude")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settings = false } } }
            }
        }
    }

    /// one side of the slider: lit when it is the one in use; a tap on the other switches every Claude feature
    private func choice(_ m: ClaudeMode, _ label: String, _ what: String) -> some View {
        let on = account.mode == m
        return Button {
            if on { return }
            mine = true
            if !account.setMode(m) { askKey = true }
        } label: {
            Text(label)
                .font((small ? Font.caption2 : Font.caption).weight(.semibold))
                .padding(.horizontal, small ? 7 : 9)
                .frame(height: small ? 16 : 20)
                .foregroundStyle(on ? (m == .api ? Theme.soon : Theme.claude) : Color.secondary)
                .background(Capsule().fill(on ? Kit.page : Color.clear).shadow(color: .black.opacity(on ? 0.12 : 0), radius: 1.5, y: 0.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(on ? "In use" : "")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Claude uses \(what) everywhere" : "Switch every Claude feature to \(what)")
        .accessibilityIdentifier("claude-mode-\(m.rawValue)")
        .help(on ? "In use: \(what) (\(account.spendText) with the key this month)" : "Switch every Claude feature to \(what)")
    }
}

/// Paste and save the API key. With `switchAfter`, a saved key also turns API mode on (the chip's "API without a key" path).
struct ClaudeKeyForm: View {
    var switchAfter = false
    var done: () -> Void = {}
    private var account: ClaudeAccount { .shared }
    @State private var key = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add your API key").font(.nx(.headline))
            Text("Claude then uses your key everywhere in Nexus on this \(Device.name). It stays in the \(Device.name)'s Keychain; only its last 4 characters are shown again.")
                .font(.nx(.callout)).foregroundStyle(.secondary)
            SecureField("sk-ant-…", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.kit)
                .onSubmit(save)
            if let problem { Text(problem).font(.nx(.caption)).foregroundStyle(Theme.late) }
            HStack {
                Spacer()
                Button("Cancel", action: done)
                Button("Save", action: save).mainButton().disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func save() {
        do {
            try account.setKey(key)
            key = ""
            problem = nil
            if switchAfter { account.setMode(.api) }
            done()
        } catch {
            problem = (error as? ClaudeError)?.message ?? error.localizedDescription
        }
    }
}
