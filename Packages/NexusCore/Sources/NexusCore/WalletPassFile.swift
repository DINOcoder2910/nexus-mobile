import Foundation

/// A .pkpass (Apple Wallet's file: a zip with pass.json in it), or a .pkpasses with several. Read in memory only.
public enum WalletPassFile {
    public static func isPass(_ d: Data) -> Bool { false }
    /// The passes in it, filled in; empty when it can't be read.
    public static func forms(_ d: Data, today: String = Days.today()) -> [WalletForm] { [] }
}
