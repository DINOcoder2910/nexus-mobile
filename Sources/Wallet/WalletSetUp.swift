import NexusCore
import SwiftUI

/// The first Wallet, on an empty page: what it is, then the recovery key to write down, then one of its groups typed back.
struct WalletSetUp: View {
    @State private var written = false
    private var model: WalletModel { .shared }

    var body: some View {
        switch model.making {
        case nil: intro
        case .checking: LoadingNote(what: "Asking your hub if it is ready", page: true).padding(.vertical, 60)
        case .keeping: LoadingNote(what: "Making the Wallet", page: true).padding(.vertical, 60)
        case .show(let key, let group):
            if written { check(group) } else { show(key) }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "wallet.pass").font(.system(size: 40)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text("One place for passes, cards, IDs, passwords and keys").font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
            VStack(alignment: .leading, spacing: 10) {
                point("lock", "It opens with your face or your passcode, and closes again by itself.")
                point("airplane", "Travel passes stay in reach without it, and step aside once the trip is over.")
                point("wifi.slash", "Everything is on this \(Device.name), so it works and searches with no signal.")
                point("key", "A recovery key opens it on your other devices. You write it on paper.")
            }
            if let p = model.problem { ProblemNote(what: p, id: "wallet-problem") { begin() } }
            Button("Set up", action: begin).mainButton().controlSize(.large).accessibilityIdentifier("wallet-setup")
        }
    }
    private func begin() {
        written = false
        Task { await model.startMaking() }
    }
    private func point(_ icon: String, _ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(Kit.muted).frame(width: 24).accessibilityHidden(true)
            Text(words).font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func show(_ key: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Your recovery key").font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
            Text("Write it on paper. Nexus can't get it back.").font(.nx(.body)).foregroundStyle(Kit.ink)
            WalletKeyGroups(key: key)
            Text("It opens the Wallet on another device, and here if this \(Device.name) forgets. Keep the paper where you keep your passport, not in a photo.")
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            HStack(spacing: 10) {
                Button("I've written it down") { model.problem = nil; written = true }.mainButton().accessibilityIdentifier("wallet-written")
                Button("Not now") { model.cancelMaking() }.softButton().accessibilityIdentifier("wallet-setup-cancel")
            }
            .controlSize(.large)
        }
    }

    private func check(_ group: Int) -> some View {
        WalletGroupCheck(group: group, action: "Make the Wallet", again: { model.problem = nil; written = false }) { await model.confirmKey($0) }
    }
}

/// One group of the key, typed back from the paper.
struct WalletGroupCheck: View {
    let group: Int
    let action: String
    let again: () -> Void
    let confirm: (String) async -> Void
    @State private var typed = ""
    @FocusState private var typing: Bool
    private var model: WalletModel { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Type the \(["first", "second", "third", "fourth", "fifth"][min(max(group, 0), 4)]) group").font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
                .accessibilityIdentifier("wallet-group-name")
                .accessibilityValue("\(group + 1)")
            Text("From your paper, to be sure it is right.").font(.nx(.body)).foregroundStyle(Kit.muted)
            TextField("Five letters and numbers", text: $typed)
                .textFieldStyle(.kit).font(.title3.monospaced())
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .focused($typing)
                .submitLabel(.done).onSubmit(go)
                .frame(maxWidth: 320)
                .accessibilityIdentifier("wallet-group")
            if let p = model.problem { Text(p).font(.nx(.footnote)).foregroundStyle(Theme.late).accessibilityIdentifier("wallet-problem") }
            HStack(spacing: 10) {
                Button(action, action: go).mainButton().disabled(typed.trimmingCharacters(in: .whitespaces).count < 5)
                    .accessibilityIdentifier("wallet-make")
                Button("Show it again", action: again).softButton().accessibilityIdentifier("wallet-key-again")
            }
            .controlSize(.large)
        }
        .onAppear { typing = true }
    }
    private func go() { Task { await confirm(typed) } }
}

/// The recovery key in its five groups, big enough to copy by hand. Covered while someone may be watching, and never copied by a press.
struct WalletKeyGroups: View {
    let key: String

    var body: some View {
        if WalletCover.shared.watched {
            ProblemNote(what: "The screen is being recorded or mirrored, so the key stays covered.", id: "wallet-key-covered")
        } else {
            let groups = key.split(separator: "-").map(String.init)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(Array(groups.enumerated()), id: \.offset) { i, g in
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(.nx(.footnote)).foregroundStyle(Kit.faint)
                        Text(g).font(.title.monospaced().weight(.semibold)).foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.6)
                            // (letter by letter, so VoiceOver can be written down too)
                            .accessibilityLabel(g.map(String.init).joined(separator: " "))
                            .accessibilityIdentifier("wallet-key-\(i + 1)")
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                    .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                }
            }
        }
    }
}

/// A whole recovery key, typed: shaped as it grows, with what is missing or wrong under it.
struct WalletKeyBox: View {
    @Binding var typed: String
    var id = "wallet-join-key"
    private var state: WalletKeyTyping { WalletKeyTyping.state(typed) }

    static func isGood(_ typed: String) -> Bool {
        if case .good = WalletKeyTyping.state(typed) { return true }
        return false
    }

    var body: some View {
        TextField("Five groups of five", text: $typed, axis: .vertical)
            .textFieldStyle(.kit).font(.title3.monospaced())
            .textInputAutocapitalization(.characters).autocorrectionDisabled()
            .frame(maxWidth: 440)
            .accessibilityIdentifier(id)
            .onChange(of: typed) { was, now in
                // (shaped as it grows; while he takes letters out it is left alone, or a dash could never go)
                let s = WalletKeyTyping.shaped(now)
                if now.count > was.count, s != now { typed = s }
            }
        Text(hint).font(.nx(.footnote)).foregroundStyle(isWrong ? Theme.late : Kit.muted).accessibilityIdentifier("wallet-join-hint")
    }
    private var isWrong: Bool {
        if case .wrong = state { return true }
        return false
    }
    private var hint: String {
        switch state {
        case .empty: return "O is read as 0, and I and L as 1."
        case .more(let n): return "\(n) more"
        case .wrong(let w): return w
        case .good: return "That is a recovery key."
        }
    }
}

/// This device takes in a Wallet that is there already: the recovery key is typed.
struct WalletJoin: View {
    /// its locks were changed on another device
    var changed = false
    var done: () -> Void = {}
    @State private var typed = ""
    private var model: WalletModel { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "key").font(.system(size: 34)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text(changed ? "Type the new recovery key" : "Open your Wallet here").font(.nx(.title2, .bold)).foregroundStyle(Kit.ink)
            Text(changed ? "Its locks were changed on another device. The new key is on the paper written then, or on that device: Wallet › ⋯ › Recovery key."
                 : "Type its recovery key once. It is on your paper, or on a device where the Wallet is open: Wallet › ⋯ › Recovery key.")
                .font(.nx(.body)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            WalletKeyBox(typed: $typed)
            if let p = model.problem { ProblemNote(what: p, id: "wallet-problem") }
            Button { Task { if await model.join(typed) { typed = ""; done() } } } label: { Text(model.opening ? "Opening" : "Open the Wallet") }
                .mainButton().controlSize(.large)
                .disabled(!WalletKeyBox.isGood(typed) || model.opening)
                .accessibilityIdentifier("wallet-join")
        }
    }
}

/// The recovery key again, after his face. It goes when the Wallet closes or the app leaves the screen.
struct WalletKeySheet: View {
    private var model: WalletModel { .shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Write it on paper. Whoever has it and your files can open the Wallet.").font(.nx(.body)).foregroundStyle(Kit.ink)
                    if let k = model.recoveryShown { WalletKeyGroups(key: k) }
                }
                .padding(20)
            }
            .background(Kit.page)
            .navigationTitle("Recovery key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { model.hideRecoveryKey() }.accessibilityIdentifier("wallet-key-done") }
            }
        }
        .walletOnScreen()
    }
}
