import CryptoKit
import Foundation
import LocalAuthentication
import NexusCore
import Security

/// The key this device signs his presses with (NexusCore `ClientPress`). It is made in the Secure Enclave and never leaves it; every use
/// asks for Face ID, Touch ID or the passcode. What is kept of it here (`kept`) is only what this same Enclave can open again.
enum PressKey {
    /// He put the question away: nothing to tell him.
    struct Cancelled: Error {}

    static func make() throws -> (kept: Data, pub: Data) {
        #if targetEnvironment(simulator)
        return PressStandIn.makeKey()
        #else
        return try enclaveKey()
        #endif
    }

    /// The signature (r and s, 64 bytes) of `data`, once he has shown it is him. `reason`: what is being asked for, in the system's question.
    static func sign(_ data: Data, with kept: Data, reason: String) async throws -> Data {
        #if targetEnvironment(simulator)
        return try PressStandIn.sign(data, with: kept)
        #else
        return try await enclaveSign(data, with: kept, reason: reason)
        #endif
    }

    /// "Face ID", "Touch ID" or "your passcode"
    static let asks: String = {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch c.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "your passcode"
        }
    }()
    static var icon: String { asks == "Face ID" ? "faceid" : asks == "Touch ID" ? "touchid" : "lock" }

    // MARK: the Secure Enclave (compiled for the simulator too, so a mistake here fails every build)

    private static func enclaveKey() throws -> (kept: Data, pub: Data) {
        guard SecureEnclave.isAvailable else { throw ClientPress.Failure("This \(Device.name) has nowhere safe to keep a key.") }
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { throw ClientPress.Failure("Set a passcode on this \(Device.name) first. Nexus asks for it before every change.") }
        var problem: Unmanaged<CFError>?
        guard let rule = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, [.privateKeyUsage, .userPresence], &problem) else {
            throw ClientPress.Failure("This \(Device.name) couldn't make a key. \(problem?.takeRetainedValue().localizedDescription ?? "")")
        }
        let key = try SecureEnclave.P256.Signing.PrivateKey(compactRepresentable: false, accessControl: rule)
        return (key.dataRepresentation, key.publicKey.x963Representation)
    }

    private static func enclaveSign(_ data: Data, with kept: Data, reason: String) async throws -> Data {
        // (it waits for his face, so never on the main thread)
        try await Task.detached(priority: .userInitiated) {
            let c = LAContext()
            c.localizedReason = reason
            do {
                let key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: kept, authenticationContext: c)
                return try key.signature(for: data).rawRepresentation
            } catch {
                throw told(error)
            }
        }.value
    }

    private static func told(_ error: Error) -> Error {
        let e = error as NSError
        let put: [Int] = [LAError.userCancel.rawValue, LAError.systemCancel.rawValue, LAError.appCancel.rawValue]
        if e.domain == LAErrorDomain && put.contains(e.code) || e.domain == NSOSStatusErrorDomain && e.code == Int(errSecUserCanceled) { return Cancelled() }
        return ClientPress.Failure("That wasn't confirmed, so nothing was asked. (\(e.localizedDescription))")
    }
}

/// What of the pairing is secret, in the keychain and on this device alone: never in a backup, the data folder or iCloud.
enum PressVault {
    static let service = "app.nexus.mobile.press"
    enum Slot: String { case pairing, codes }

    private static func query(_ s: Slot) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: s.rawValue]
    }

    /// nil: nothing kept. Throws when it can't be read just now (before the first unlock), so that never passes for nothing.
    static func get<T: Decodable>(_ s: Slot, _ type: T.Type) throws -> T? {
        var q = query(s)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw ClientPress.Failure("This \(Device.name)'s keychain can't be read just now.") }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func set<T: Encodable>(_ s: Slot, _ value: T) throws {
        let data = try JSONEncoder().encode(value)
        let what: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query(s) as CFDictionary, what as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query(s).merging(what) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw ClientPress.Failure("This \(Device.name)'s keychain didn't take that (\(status)).") }
    }

    static func remove(_ s: Slot) { SecItemDelete(query(s) as CFDictionary) }
}
