// covers: Sources/TestLog/*.swift, Sources/Screens/{ProjectPart,ProjectPage}.swift, NC/TestLog.swift
import XCTest

/// The test log on the iPhone: TestLogTests's steps (screenshots "phone-testlog-…").
final class TestLogPhoneTests: TestLogTests {
    override class var forPhone: Bool { true }
}
