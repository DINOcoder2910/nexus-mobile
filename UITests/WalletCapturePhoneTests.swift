// covers: Sources/Wallet/WalletIn.swift, Sources/Common/CaptureSheet.swift, Sources/Intents/ShareInSheet.swift, UITests/WalletCaptureTests.swift
import XCTest

/// WalletCaptureTests on the iPhone.
final class WalletCapturePhoneTests: WalletCaptureTests {
    override class var forPhone: Bool { true }
}
