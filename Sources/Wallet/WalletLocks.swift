import NexusCore
import SwiftUI

/// Change the locks, from the Wallet's ⋯: when, a new key written down, everything sealed again, and what to do after. The sheet can go
/// while it seals; WalletModel+Locks goes on, and the top of the Wallet leads back here where it stopped.
struct WalletLocksSheet: View {
    /// another device has made new locks meanwhile: its key is asked for
    let others: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var written = false
    @State private var typed = ""
    private var model: WalletModel { .shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                page.padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Kit.page)
            .navigationTitle("Change the locks")
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("wallet-locks-page")
            .toolbar {
                ToolbarItem(placement: model.locks == .done ? .confirmationAction : .cancellationAction) {
                    Button(model.locks == .done ? "Done" : "Close") { dismiss() }.accessibilityIdentifier("wallet-locks-close")
                }
            }
        }
        // (a swipe by accident would throw away a key he is writing down)
        .interactiveDismissDisabled(showing)
        .walletOnScreen()
    }
    private var showing: Bool {
        if case .show = model.locks { return true }
        return false
    }

    @ViewBuilder private var page: some View {
        switch model.locks {
        case nil: first
        case .checking: LoadingNote(what: "Getting the newest from your other devices", page: true).padding(.vertical, 60)
        case .show(let key, let group):
            if written {
                WalletGroupCheck(group: group, action: "Change the locks", again: { model.problem = nil; written = false }) { await model.confirmLocks($0) }
            } else { show(key) }
        case .sealing(let p): sealing(p)
        case .waiting(let asks): waiting(asks)
        case .done: WalletLocksDone()
        }
    }

    // MARK: when, and what first

    private var first: some View {
        VStack(alignment: .leading, spacing: 18) {
            title("Someone may be able to open your Wallet")
            Text("A device is lost or stolen, or someone may have seen your paper. A new recovery key locks everything again, and the old key stops working.")
                .font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 14) {
                Text("If a device is gone, do this first").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                step(1, "Erase it in Find My.")
                step(2, "Give the hub a new token, so the lost device can't sync. All your devices share one, so this is done on the hub's own computer: delete the file named token in the hub folder's state folder and start the hub again. Then put the new token in Settings › Sync here, and on your other devices.")
            }
            Text("Nothing can take back files someone copied while they had a key that opens them.")
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            if let p = model.problem { ProblemNote(what: p, id: "wallet-problem") }
            Button("Make a new key") {
                written = false
                Task { await model.startLocks() }
            }
            .mainButton().controlSize(.large).accessibilityIdentifier("wallet-locks-start")
        }
    }
    private func title(_ t: String) -> some View {
        Text(t).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
    private func step(_ n: Int, _ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").font(.nx(.body, .semibold)).foregroundStyle(Theme.accent).frame(width: 20)
            Text(words).font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func show(_ key: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            title("Your new recovery key")
            Text("Write it on paper. Keep the old paper until this is done.").font(.nx(.body)).foregroundStyle(Kit.ink)
            WalletKeyGroups(key: key)
            Button("I've written it down") { model.problem = nil; written = true }.mainButton().controlSize(.large).accessibilityIdentifier("wallet-written")
        }
    }

    // MARK: sealing

    private func sealing(_ now: WalletLocks.Phase) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            title("Changing the locks")
            VStack(alignment: .leading, spacing: 14) {
                part(.sealing, "Locking everything again with the new key", now)
                part(.keeping, "Keeping the new key on this \(Device.name)", now)
                part(.dropping, "Taking away the old files", now)
            }
            Text("Keep Nexus on the screen. If it stops, nothing is lost: it goes on when you open the Wallet again.")
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("wallet-locks-sealing")
    }
    private func part(_ p: WalletLocks.Phase, _ words: String, _ now: WalletLocks.Phase) -> some View {
        HStack(spacing: 12) {
            Group {
                if p == now { ProgressView() } else {
                    Image(systemName: p.rawValue < now.rawValue ? "checkmark.circle.fill" : "circle").foregroundStyle(p.rawValue < now.rawValue ? Theme.accent : Kit.faint)
                }
            }
            .frame(width: 24)
            Text(words).font(.nx(.body)).foregroundStyle(p.rawValue > now.rawValue ? Kit.muted : Kit.ink)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func waiting(_ asks: Bool) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            title("The new locks aren't finished")
            Text("Nothing is lost. The old key still opens the Wallet until this is done.")
                .font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            if asks {
                Text("This \(Device.name) no longer has the new key. Type it from your new paper, to go on or to take it back.")
                    .font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                WalletKeyBox(typed: $typed, id: "wallet-locks-key")
            }
            if let p = model.problem { ProblemNote(what: p, id: "wallet-problem") }
            HStack(spacing: 10) {
                Button("Go on") { Task { await model.goOnWithLocks(typed) } }.mainButton().accessibilityIdentifier("wallet-locks-on")
                Button("Take it back") { Task { await model.takeLocksBack(typed); if model.locks == nil { dismiss() } } }.softButton().accessibilityIdentifier("wallet-locks-back")
            }
            .controlSize(.large)
            .disabled(model.opening || asks && !WalletKeyBox.isGood(typed))
            if model.problem != nil {
                Button("I changed them on another device", action: others).softButton().accessibilityIdentifier("wallet-locks-others")
            }
        }
    }
}

/// After it: the other devices, the old paper, and what someone who had it open has seen.
private struct WalletLocksDone: View {
    @Environment(\.openURL) private var openURL
    private var model: WalletModel { .shared }

    var body: some View {
        let cards = WalletLocks.toBlock(model.rows), words = WalletLocks.toChange(model.rows)
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("The locks are changed").font(.nx(.title2, .bold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("wallet-locks-done")
                Text("Your other devices will ask for the new key. You can throw the old paper away.")
                    .font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            }
            if case .paused = AppServices.sync.status {
                ProblemNote(what: "Sync has stopped to ask about the old files, because so many went at once.",
                            safe: "Your other devices don't get the new locks until you choose Delete them everywhere in Settings › Sync.", id: "wallet-locks-held")
            }
            if !cards.isEmpty || !words.isEmpty {
                Text("If it was taken while the Wallet was open, someone may have read these.")
                    .font(.nx(.body)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            }
            if !cards.isEmpty {
                WalletPart(name: "Block these cards") {
                    ForEach(cards) { c in
                        line(c, c["lost"])
                        Rectangle().fill(Kit.line).frame(height: 0.5)
                    }
                }
            }
            if !words.isEmpty {
                WalletPart(name: "Change these passwords and keys") {
                    ForEach(words) { w in
                        line(w, "")
                        Rectangle().fill(Kit.line).frame(height: 0.5)
                    }
                }
            }
        }
    }

    private func line(_ r: WalletRow, _ lost: String) -> some View {
        HStack(spacing: 14) {
            WalletTile(r)
            VStack(alignment: .leading, spacing: 3) {
                Text(r.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                if !lost.isEmpty { Text(lost).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 8)
            if let u = WalletLook.phone(lost) {
                Button { openURL(u) } label: {
                    Image(systemName: "phone").font(.system(size: 16)).foregroundStyle(Theme.accent).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Call about \(r.title)")
                .accessibilityIdentifier("wallet-locks-call")
            }
        }
        .frame(minHeight: 52)
    }
}

/// At the top of the open Wallet: a change that isn't finished, and what changed here under older locks.
struct WalletLocksLines: View {
    @Binding var listing: WalletListing?
    let goOn: () -> Void
    private var model: WalletModel { .shared }

    var body: some View {
        if model.lockStep == .sealing, model.locks == nil {
            ProblemNote(what: "The new locks aren't finished.", safe: "Nothing is lost.", actionLabel: "Go on", id: "wallet-locks-half", action: goOn)
        }
        if !model.before.isEmpty {
            let n = model.beforeCount
            ProblemNote(what: n == 0 ? "Some files from before the new locks can't be read." : "\(n) \(n == 1 ? "thing" : "things") changed here before the new locks",
                        actionLabel: "Look", id: "wallet-before") { listing = .before }
        }
    }
}

/// What a device changed under older locks. It is never taken over by itself: whoever has the old key could have written it.
struct WalletBeforeRows: View {
    var picked: String?
    let open: (WalletRow) -> Void
    @State private var asks = false
    @State private var asksAgain = false
    private var model: WalletModel { .shared }

    var body: some View {
        let rows = model.before.flatMap(\.rows)
        Text(rows.isEmpty ? "These files are damaged, or something in them can't be shown. Nothing more can be read from them."
             : "Changed on this \(Device.name) after the locks were changed elsewhere. If you made these changes, enter what you need again by hand.")
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
        if !rows.isEmpty { WalletRows(rows: rows, picked: picked, open: open) }
        Button(rows.isEmpty ? "Remove them" : "I've entered what I need") { asks = true }
            .softButton().controlSize(.large).disabled(model.opening)
            .accessibilityIdentifier("wallet-before-done")
            .alert("Remove what was here before?", isPresented: $asks) {
                Button("Remove", role: .destructive) {
                    Task {
                        // (an alert that comes while the one before is going never shows)
                        try? await Task.sleep(for: .milliseconds(400))
                        asksAgain = true
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("What is in the Wallet now stays as it is.") }
            .alert("Are you sure? Nothing can bring it back.", isPresented: $asksAgain) {
                Button("Yes, for good", role: .destructive) { Task { await model.seenBefore() } }
                Button("Keep it", role: .cancel) {}
            }
    }
}
