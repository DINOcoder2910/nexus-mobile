// covers: Sources/Wallet/WalletModel+Claude.swift, Sources/Wallet/WalletLookedSheet.swift, Sources/Claude/ClaudeConversation+Wallet.swift, Sources/Claude/ClaudeChatSession.swift, Sources/Claude/ClaudeDemo.swift, Sources/Common/TestHooks+Wallet.swift, NC/WalletClaude.swift, UITests/WalletClaudeTests.swift
import XCTest

/// Claude in the Wallet on the iPhone: the same steps as WalletClaudeTests.
final class WalletClaudePhoneTests: WalletClaudeTests {
    override class var forPhone: Bool { true }
}
