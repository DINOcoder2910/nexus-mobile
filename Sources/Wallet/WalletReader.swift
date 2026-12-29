import SwiftUI
import NexusCore

/// Something that may be a pass, from wherever it came: a picture, a PDF, a .pkpass.
struct WalletThing: Sendable {
    var name: String
    /// a UTI, where it is known
    var type: String?
    var data: Data
}

/// What was read in it: a form for each pass, for him to check and save.
struct WalletPasses: Sendable {
    var kind = "pass"
    var forms: [WalletForm]
    /// the originals; `WalletShot.form` says which form each goes with
    var shots: [WalletShot]
    /// what was read and what is missing, in words
    var note: String?
}

/// Reads travel passes on this device, while the Wallet is locked too. It writes nothing and logs nothing.
enum WalletReader {
    /// nil: it isn't a pass.
    static func read(_ things: [WalletThing]) async -> WalletPasses? { nil }
}
