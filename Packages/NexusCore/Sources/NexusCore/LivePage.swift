import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The live lane's pages (nexus docs/live-lane.md, Dec 8 2026). The laptop builds the Learn page as its screens are now (nexus
/// desktop/tools/learnpage.mjs), signs it with its live key (ed25519) and puts both into the data folder's .nexus-tools/
/// (learn.html and learn.html.sig). The app uses that page instead of the one it carries only when the signature is the laptop's
/// and the page is at least as new as its own (`data-built`, the commit's time), so a change to Learn reaches the iPad without a
/// new build of the app, and nothing else that can write to the folder can change what the page runs.
public enum LivePage {
    /// the laptop's live public keys (raw ed25519, base64); the private one stays beside the laptop's Nexus (nexus-live-key.pem)
    public static let keys: [String] = ["8nuEb6Ec/p1Pg9ixj0yRfrbhj7eVqG1HKOyRfRBkHcE="]

    /// whether `signature` (base64, as the .sig file holds it) is one of `keys` signing `page`
    public static func verify(_ page: Data, signature: String, keys: [String] = LivePage.keys) -> Bool {
        #if canImport(CryptoKit)
        guard let sig = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)), sig.count == 64 else { return false }
        for k in keys {
            guard let raw = Data(base64Encoded: k), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { continue }
            if key.isValidSignature(sig, for: page) { return true }
        }
        return false
        #else
        return false
        #endif
    }

    /// a page's `data-built` (seconds), 0 when it has none (an older page)
    public static func built(_ page: Data) -> Int {
        let head = String(decoding: page.prefix(600), as: UTF8.self)
        guard let r = head.range(of: "data-built=\"") else { return 0 }
        return Int(head[r.upperBound...].prefix { $0.isNumber }) ?? 0
    }

    /// The page to show: `file` (the data folder's copy) when its signature (`file`.sig) holds and it is at least as new as `own`
    /// (the app's copy), else `own`.
    public static func pick(file: URL?, own: Data?, keys: [String] = LivePage.keys) -> Data? {
        guard let file, let page = try? Data(contentsOf: file),
              let sig = try? String(contentsOf: file.appendingPathExtension("sig"), encoding: .utf8),
              verify(page, signature: sig, keys: keys) else { return own }
        if let own, built(page) < built(own) { return own }
        return page
    }
}
