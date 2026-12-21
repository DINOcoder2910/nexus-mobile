// covers: Sources/Workshop/*.swift, NC/Workshop.swift, Sources/Screens/PhoneLauncher.swift
import XCTest

/// The Workshop on the iPhone: the same steps as WorkshopTests, the picked part's card in the list's place.
final class WorkshopPhoneTests: WorkshopTests {
    override class var forPhone: Bool { true }
}
