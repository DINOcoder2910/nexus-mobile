// covers: Sources/Wallet/WalletAdd*.swift, Sources/Wallet/WalletCamera.swift, Sources/Wallet/WalletBarcode.swift, NC/WalletForm.swift, UITests/WalletAddTests.swift
import XCTest

/// WalletAddTests on the iPhone.
final class WalletAddPhoneTests: WalletAddTests {
    override class var forPhone: Bool { true }
}
