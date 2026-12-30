// covers: Sources/Wallet/*.swift, Sources/Common/TestHooks+Wallet.swift, NC/WalletLocks.swift, NC/WalletCore.swift, NC/WalletSample.swift, UITests/WalletLocksTests.swift
import XCTest

/// Change the Wallet's locks on the iPhone: the same steps as WalletLocksTests.
final class WalletLocksPhoneTests: WalletLocksTests {
    override class var forPhone: Bool { true }
}
