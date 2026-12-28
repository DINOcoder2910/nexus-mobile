// covers: Sources/Kit/LayoutMode.swift, Sources/Kit/Panes.swift, NC/PanesPlan.swift
import XCTest

/// LayoutModeTests on the iPhone, where Look is a page of its own.
final class LayoutModePhoneTests: LayoutModeTests {
    override class var forPhone: Bool { true }
}
