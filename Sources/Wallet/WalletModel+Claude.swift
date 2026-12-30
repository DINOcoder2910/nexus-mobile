import CryptoKit
import Foundation
import NexusCore

/// Claude in the open Wallet (nexus docs/wallet.md; the tools are NexusCore's WalletClaude). Nothing here opens it, and what a call brings
/// back after it closed is thrown away. Asking isn't a touch: Claude at work doesn't keep it open.
extension WalletModel {
    /// Nothing is given: he has to open it first.
    struct ClosedToClaude: Error {}

    /// There is a Wallet this device can open, so Claude is told about it.
    var forClaude: Bool { state == .locked || state == .locksChanged || state == .open }

    private func claude<T: Sendable>(_ f: @escaping @Sendable (WalletStore) throws -> T) async throws -> T {
        guard state == .open, let s = store else { throw ClosedToClaude() }
        let g = generation
        do {
            let r = try await Self.off { try f(s) }
            guard g == generation, state == .open else { throw ClosedToClaude() }
            return r
        } catch {
            if g != generation || error is ClosedToClaude { throw ClosedToClaude() }
            if error is ClaudeDo.Problem { throw error }
            throw ClaudeDo.Problem((error as? WalletFailure)?.words ?? "The Wallet couldn't do that.")
        }
    }

    func claudeFind(_ i: JSONValue, chat: String) async throws -> String {
        let t = try await claude { try WalletClaude.find($0, i) }
        try looked(at: "The list of items", nil, chat)
        return t
    }
    func claudeItem(_ i: JSONValue) async throws -> WalletRow { try await claude { try WalletClaude.item($0, i) } }
    /// One item without its secrets.
    func claudeRead(_ r: WalletRow, chat: String) throws -> String {
        guard state == .open else { throw ClosedToClaude() }
        try looked(at: r.title, nil, chat)
        return WalletClaude.read(r)
    }
    /// One secret. `hold` gets the value before anything else can happen to it, so that dots are ready for it.
    func claudeSecret(_ r: WalletRow, _ field: String, chat: String, hold: (String) -> Void) async throws -> String {
        let v = try await claude { try $0.secret(r.id, field) }
        try looked(at: r.title, field, chat)
        hold(v)
        return WalletClaude.answer(r, field, v)
    }
    func claudeChange(_ i: JSONValue) async throws -> ClaudeDo.Done {
        let c = try await claude { try WalletClaude.change($0, i) }
        let name = UUID().uuidString
        claudeBacks[name] = c.back
        if let was = i["id"]?.string, was != c.id { claudeMoved[was] = c.id }
        AppServices.sync.wake()
        await refresh()
        return ClaudeDo.Done(c.text, card: ClaudeDo.Card(area: "Wallet", words: c.words, undo: ClaudeDo.Undo(wallet: name)))
    }
    static let changeItThere = "You can change it in the Wallet."
    func claudeUndo(_ name: String) async throws -> String? {
        guard state == .open, var b = claudeBacks[name] else { throw ClaudeDo.Problem(Self.changeItThere) }
        // (another change may have given it a new id since)
        var seen: Set<String> = []
        while let n = claudeMoved[b.id], seen.insert(b.id).inserted { b.id = n }
        let back = b
        do {
            let r = try await claude { try WalletClaude.undo($0, back) }
            claudeBacks[name] = nil
            if r.id != back.id { claudeMoved[back.id] = r.id; claudeMoved[r.id] = nil }
            AppServices.sync.wake()
            await refresh()
            return r.kept
        } catch is ClosedToClaude { throw ClaudeDo.Problem(Self.changeItThere) }
    }

    // MARK: What Claude looked at

    /// Not beside the sealed files: this device's own, in no backup.
    nonisolated static let lookedFile: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var u = base.appendingPathComponent("wallet-looked", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return u.appendingPathComponent("list")
    }()

    /// The list under the key of the locks that opened. When they changed while it was open, it is sealed again under the new one.
    func openLooked(_ key: SymmetricKey) async {
        let before = claudeLooked?.lines, g = generation
        let l = try? await Self.off { WalletLooked(Self.lookedFile, key, before: before) }
        if g == generation, state == .open { claudeLooked = l }
    }
    /// It is written down first: what can't be listed isn't given.
    private func looked(at title: String, _ secret: String?, _ chat: String) throws {
        guard let l = claudeLooked else { throw ClaudeDo.Problem("The list of what you look at isn't ready, so nothing was read. Try once more.") }
        do { try l.add(WalletLooked.Line(title: title, secret: secret, chat: chat)) } catch {
            throw ClaudeDo.Problem("The list of what you look at couldn't be written, so nothing was read.")
        }
    }
}
