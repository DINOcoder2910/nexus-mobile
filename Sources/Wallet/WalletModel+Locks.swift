import NexusCore
import SwiftUI

/// Change the locks: what its sheet shows, and the calls it makes. The order of the steps, and what a stop leaves, is NexusCore's
/// `WalletLocks`; here is when it may start, and what is said.
extension WalletModel {
    enum Locks: Equatable {
        /// the hub, and one sync
        case checking
        /// the new key to write down; then he types the `group`th (0 to 4) of its groups (`confirmLocks`)
        case show(key: String, group: Int)
        case sealing(WalletLocks.Phase)
        /// it stopped on the way: go on, or take it back. `typed`: the new key isn't kept here any more, so he types it
        case waiting(typed: Bool)
        case done
    }

    func locksmith() -> WalletLocks {
        let g = generation
        return WalletLocks(at, device: device, kept: WalletKeychain(), going: { await WalletModel.shared.goes(on: g) },
                           tell: { p in await WalletModel.shared.tell(p, g) })
    }
    private func goes(on g: Int) -> Bool { g == generation }
    private func tell(_ p: WalletLocks.Phase, _ g: Int) {
        guard g == generation, locks != nil else { return }
        locks = .sealing(p)
        #if targetEnvironment(simulator)
        if p == .keeping, WalletTest.stopsLocks() { lock() }
        #endif
    }

    /// The sheet comes up on what there is to do.
    func openLocks() {
        problem = nil
        if locks == nil, lockStep == .sealing { locks = .waiting(typed: false) }
    }
    /// The sheet went: a change that runs goes on, the rest is let go of.
    func closeLocks() {
        if case .sealing = locks { return }
        locks = nil
    }

    /// Nothing starts before the newest from every device is here.
    func startLocks() async {
        guard state == .open, locks == nil, let s = store else { return }
        guard (slot?.olds ?? []).isEmpty else { say(WalletLocks.waits); return }
        locks = .checking
        problem = nil
        let g = generation
        do {
            try WalletVault.ready()
            try await WalletHub.check(locks: true)
            let r = try await Self.off { try s.load() }
            guard g == generation, locks == .checking else { return }
            guard r.newerEpoch == nil else { throw WalletFailure("The locks were changed on another device already. Lock the Wallet, then type the new key.") }
            let key = try await Self.off { try WalletStore.newKey() }
            guard g == generation, locks == .checking else { return }
            newKeyShown = Self.clockNow
            locks = .show(key: key, group: Int.random(in: 1...3))
        } catch {
            guard g == generation, locks == .checking else { return }
            locks = nil
            say(error)
        }
    }

    /// `typed`: the group asked for. Then the new key is kept and read back (his face), and only then anything is sealed.
    func confirmLocks(_ typed: String) async {
        guard state == .open, let s = store, let back = locks, case .show(let key, let group) = back else { return }
        guard WalletKeyTyping.confirms(key, group: group, typed: typed) else { problem = "That isn't what stands there. Check it against what you wrote down."; return }
        await run(back) { try await $0.change(s, to: key, reason: "Change the Wallet's locks") }
    }
    func goOnWithLocks(_ typed: String) async {
        guard state == .open, let s = store, case .waiting(let asks) = locks else { return }
        await run(.waiting(typed: asks)) { try await $0.goOn(s, typed: asks ? typed : nil, reason: "Go on changing the locks") }
    }

    private func run(_ back: Locks, _ f: @escaping @Sendable (WalletLocks) async throws -> WalletLocks.Opened) async {
        problem = nil
        locks = .sealing(.sealing)
        let l = locksmith(), g = generation
        // (its own task: the sheet can go, and an opening waits for the call it is in)
        let t = Task {
            do {
                let o = try await Self.off { try await f(l) }
                guard g == generation else { Self.close(o.store); await afterStop(); return }
                locks = .sealing(.dropping)
                await take(o)
                await settle(o)
                guard g == generation else { return }
                AppServices.sync.wake()
                locks = .done
            } catch {
                await stopped(error, back, g)
            }
        }
        changing = t
        await t.value
        if changing == t { changing = nil }
    }
    private func stopped(_ e: Error, _ back: Locks, _ g: Int) async {
        await afterStop()
        guard g == generation else { return }
        switch slot?.step {
        case .sealing:
            locks = .waiting(typed: e is WalletLocks.NewKeyGone)
        case .swapping:
            // the new locks are in use: opening it finishes the rest
            lock()
            say(WalletFailure("The new locks are made. Open the Wallet once more to finish."))
            return
        case .none where slot?.place.epoch != (try? store?.place())?.epoch:
            lock()
            say(WalletFailure("The new locks are made. Open the Wallet to use them."))
            return
        case .none:
            locks = back
        }
        if e is WalletLocks.NewKeyGone { return }
        if e is WalletLocks.KeyGone { say(WalletVault.Gone()) } else if !(e is WalletVault.Cancelled) { say(e) }
    }
    /// Whatever it had come to is in the slot.
    private func afterStop() async {
        if let now = try? await Self.off({ try WalletVault.slot() }) { slot = now }
        await look()
    }

    /// Back to the old key, while nothing is under the new one alone.
    func takeLocksBack(_ typed: String) async {
        guard state == .open, let s = store, case .waiting(let asks) = locks, !opening else { return }
        opening = true
        defer { opening = false }
        problem = nil
        let l = locksmith(), g = generation
        do {
            let now = try await Self.off { try await l.takeBack(s, typed: asks ? typed : nil, reason: "Take the new locks back") }
            slot = now
            guard g == generation else { return }
            AppServices.sync.wake()
            locks = nil
        } catch is WalletVault.Cancelled {
        } catch is WalletLocks.Stopped {
        } catch is WalletLocks.NewKeyGone {
            if g == generation { locks = .waiting(typed: true) }
        } catch {
            if g == generation { say(error) }
        }
    }

    // MARK: what older locks still have

    var beforeCount: Int { before.reduce(0) { $0 + $1.rows.count } }

    func settle(_ o: WalletLocks.Opened) async {
        guard !o.olds.isEmpty else { return }
        let l = locksmith(), g = generation
        let found = try? await Self.off { try await l.settle(o.store, o.olds) }
        guard g == generation, store === o.store else {
            found?.forEach { b in if let s = b.store { Self.close(s) } }
            return
        }
        before = found ?? []
        if let now = try? await Self.off({ try WalletVault.slot() }), g == generation { slot = now }
        AppServices.sync.wake()
    }

    /// He has entered what he needs of all of it: the old files and their keys go. The screen asks twice before this.
    func seenBefore() async {
        guard state == .open, let s = store, !opening else { return }
        opening = true
        defer { opening = false }
        problem = nil
        let l = locksmith(), g = generation
        do {
            for b in before {
                try await Self.off { try await l.seen(s, b.epoch, reason: "Let go of what the old locks had") }
                guard g == generation else { return }
                if let o = b.store { Self.close(o) }
                before.removeAll { $0.epoch == b.epoch }
            }
            if let now = try? await Self.off({ try WalletVault.slot() }), g == generation { slot = now }
            AppServices.sync.wake()
        } catch is WalletVault.Cancelled {
        } catch is WalletLocks.Stopped {
        } catch {
            if g == generation { say(error) }
        }
    }
}
