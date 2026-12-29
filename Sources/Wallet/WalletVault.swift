import Foundation
import LocalAuthentication
import NexusCore
import Security

/// The Wallet's Keychain items (nexus docs/wallet.md "One key"), on this device alone and never in a backup:
/// - `recovery`: the recovery key. The system guards it: his face, or the passcode, and only then does it come out. Nexus never asks
///   "was it him?" and opens by itself. `new` and `old` are guarded the same way, and only there around a change of the locks
///   (NexusCore WalletLocks); `old2` stands in for `old` while that is written anew.
/// - `slot`: which wallet, the travel part's key and the key that only adds. Read with no question.
enum WalletVault {
    /// He put the question away: nothing to tell him.
    struct Cancelled: Error {}
    struct Failure: LocalizedError {
        var words: String
        var errorDescription: String? { words }
        init(_ words: String) { self.words = words }
    }
    /// The recovery key isn't kept here (any more: turning the passcode off empties it).
    struct Gone: LocalizedError {
        var errorDescription: String? { "This \(Device.name) no longer has the Wallet's key (turning its passcode off takes it away). Type the recovery key again." }
    }

    private static let service = "app.nexus.mobile.wallet"
    private enum Item: String { case recovery, new, old, old2, slot }
    private static func query(_ i: Item) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: i.rawValue]
    }

    /// Throws, in plain words, when this device can't keep the key: ask before a key is shown or typed.
    static func ready() throws {
        #if targetEnvironment(simulator)
        // (the simulator has no passcode)
        #else
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { throw noPasscode }
        #endif
    }
    private static var noPasscode: Failure { Failure("Set a passcode on this \(Device.name) first (Settings › Face ID & Passcode). The Wallet's key is kept behind it.") }

    // MARK: the recovery key

    /// Kept in the place of what was there. Only a key that has opened the Wallet, or is about to make the first one or its new locks,
    /// comes here.
    static func keep(_ recovery: String) throws { try keep(.recovery, recovery) }
    static func keep(_ which: WalletKept, _ value: String) throws {
        try ready()
        guard which == .old else { return try put(item(which), value) }
        // (writing takes the item away first; these keys are nowhere else, so there is a second one meanwhile)
        try put(.old2, value)
        try put(.old, value)
        SecItemDelete(query(.old2) as CFDictionary)
    }
    private static func item(_ k: WalletKept) -> Item { k == .recovery ? .recovery : k == .new ? .new : .old }
    private static func put(_ i: Item, _ value: String) throws {
        #if targetEnvironment(simulator)
        try WalletStandIn.keep(value, query(i))
        #else
        try guardedKeep(value, i)
        #endif
    }

    /// Asks for his face or the passcode. `reason`: what for, in the system's question.
    static func recovery(reason: String) async throws -> String {
        guard let k = try await read([.recovery], reason: reason)[.recovery] else { throw Gone() }
        return k
    }
    /// One question for all of them; one that isn't kept is left out.
    static func read(_ which: [WalletKept], reason: String) async throws -> [WalletKept: String] {
        let items = which.flatMap { k -> [(WalletKept, Item)] in k == .old ? [(k, .old), (k, .old2)] : [(k, item(k))] }
        #if targetEnvironment(simulator)
        var out: [WalletKept: String] = [:]
        for (k, i) in items where out[k] == nil { out[k] = try WalletStandIn.read(query(i)) }
        return out
        #else
        return try await guardedRead(items, reason)
        #endif
    }

    static func remove(_ which: WalletKept) {
        SecItemDelete(query(item(which)) as CFDictionary)
        if which == .old { SecItemDelete(query(.old2) as CFDictionary) }
    }
    static func removeRecovery() { WalletKept.allCases.forEach(remove) }

    // (both compiled for the simulator too, so a mistake here fails every build)
    private static func guardedKeep(_ value: String, _ i: Item) throws {
        var problem: Unmanaged<CFError>?
        guard let rule = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, &problem) else {
            problem?.release()
            throw Failure("This \(Device.name) couldn't keep the key.")
        }
        // taken away first: changing a guarded item would ask for his face to write
        SecItemDelete(query(i) as CFDictionary)
        var add = query(i)
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessControl as String] = rule
        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecNotAvailable || status == errSecAuthFailed { throw noPasscode }
        guard status == errSecSuccess else { throw Failure("This \(Device.name)'s keychain didn't take the key (\(status)).") }
    }

    private static func guardedRead(_ items: [(WalletKept, Item)], _ reason: String) async throws -> [WalletKept: String] {
        let asks = items.map { ($0.0, query($0.1)) }
        // (it waits for his face, so never on the main thread)
        return try await Task.detached(priority: .userInitiated) {
            // one context for all of them: the first that is there asks, the others come with the same answer
            let c = LAContext()
            c.localizedReason = reason
            // the next time asks again
            defer { c.invalidate() }
            var found: [WalletKept: String] = [:]
            for (k, ask) in asks where found[k] == nil {
                var q = ask
                q[kSecReturnData as String] = true
                q[kSecMatchLimit as String] = kSecMatchLimitOne
                q[kSecUseAuthenticationContext as String] = c
                var out: AnyObject?
                let status = SecItemCopyMatching(q as CFDictionary, &out)
                switch status {
                case errSecSuccess: if let d = out as? Data, let t = String(data: d, encoding: .utf8) { found[k] = t }
                case errSecItemNotFound: continue
                case errSecUserCanceled: throw Cancelled()
                case errSecAuthFailed, errSecInteractionNotAllowed: throw notConfirmed
                default: throw Failure("This \(Device.name)'s keychain can't be read just now (\(status)).")
                }
            }
            return found
        }.value
    }
    static var notConfirmed: Failure { Failure("That wasn't confirmed, so the Wallet stays locked.") }

    // MARK: what opens with the app

    /// nil: no Wallet has been opened on this device. Throws when it can't be read just now, so that never passes for nothing.
    static func slot() throws -> WalletSlotKeys? {
        var q = query(.slot)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let d = out as? Data else { throw Failure("This \(Device.name)'s keychain can't be read just now.") }
        return try? JSONDecoder().decode(WalletSlotKeys.self, from: d)
    }
    static func setSlot(_ s: WalletSlotKeys) throws {
        let what: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(s), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query(.slot) as CFDictionary, what as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query(.slot).merging(what) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Failure("This \(Device.name)'s keychain didn't take that (\(status)).") }
    }
    static func removeSlot() { SecItemDelete(query(.slot) as CFDictionary) }
}

/// The Keychain as a change of the locks sees it (NexusCore WalletLocks).
struct WalletKeychain: WalletKeeper {
    func read(_ which: [WalletKept], reason: String) async throws -> [WalletKept: String] { try await WalletVault.read(which, reason: reason) }
    func keep(_ which: WalletKept, _ value: String) throws { try WalletVault.keep(which, value) }
    func remove(_ which: WalletKept) throws { WalletVault.remove(which) }
    func slot() throws -> WalletSlotKeys? { try WalletVault.slot() }
    func setSlot(_ s: WalletSlotKeys) throws { try WalletVault.setSlot(s) }
}

#if targetEnvironment(simulator)
/// The guarded items in the simulator, which has no passcode and no face: kept without a guard, made-up keys only.
/// `-NexusTestWalletNo`: the face says no.
enum WalletStandIn {
    static let saysNo = ProcessInfo.processInfo.arguments.contains("-NexusTestWalletNo")

    static func keep(_ t: String, _ query: [String: Any]) throws {
        SecItemDelete(query as CFDictionary)
        let add = query.merging([kSecValueData as String: Data(t.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw WalletVault.Failure("The simulator's keychain didn't take the key (\(status)).") }
    }
    /// nil: it isn't kept
    static func read(_ query: [String: Any]) throws -> String? {
        if saysNo { throw WalletVault.notConfirmed }
        var out: AnyObject?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 } as CFDictionary, &out)
        guard status == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}
#endif
