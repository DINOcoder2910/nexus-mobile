// covers: Sources/DryRun/*.swift, NC/DryRun.swift, Sources/Workshop/BuildPage.swift, Resources/Tools/dryrun.html
import XCTest

/// Dry run on the iPhone: the same steps, one column under the drawing.
final class DryRunPhoneTests: DryRunPadTests {
    override class var forPhone: Bool { true }
}
