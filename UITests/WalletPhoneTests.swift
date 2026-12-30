// covers: Sources/Wallet/*.swift, Sources/Common/TestHooks+Wallet.swift, NC/WalletCore.swift, NC/WalletShelves.swift, NC/WalletClock.swift, NC/WalletPage.swift, NC/WalletSample.swift, UITests/WalletTests.swift
import XCTest

/// The Wallet on the iPhone: the same steps as WalletTests, on its overlapping cards and pushed pages.
final class WalletPhoneTests: WalletTests {
    override class var forPhone: Bool { true }
}
