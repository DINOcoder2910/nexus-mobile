// covers: Sources/Screens/PartsGallery.swift, Sources/Common/{TestHooks+Parts,Theme,TaskRow,UndoBar,PanelChecklist}.swift, Sources/Kit/**
import XCTest

/// A picture of every shared part on the iPad (Dec 23 2026), in light and dark, for the laptop's Parts page: "<Part>-ipad-light" and
/// "<Part>-ipad-dark" with the laptop's part names, cropped to the part. Skips itself on the iPhone; PartsGalleryPhoneTests is its twin.
final class PartsGalleryTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "iPad only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    func testPartsLight() { PartPictures.take(self, device: "ipad", dark: false) }
    func testPartsDark() { PartPictures.take(self, device: "ipad", dark: true) }
}

/// Both classes' work: the app opens on the first part's page, Next goes through the rest.
enum PartPictures {
    /// the twins, in the order Part.all has them (Sources/Screens/PartsGallery.swift)
    static let names = ["Button", "Seg", "Switch", "DateField", "Icon", "Chip", "FromChip", "Section", "Card", "DataTable", "Made", "Empty", "Loading", "Problem",
                        "TaskLine", "Subtasks", "TaskTimer", "Toast", "Tile", "CaptureBox"]

    static func take(_ test: XCTestCase, device: String, dark: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-NexusTestParts", names[0], "-NexusTestLongToast"] + (dark ? ["-NexusTestDark"] : [])
        app.launch()
        for (i, name) in names.enumerated() {
            if i > 0 { app.buttons["parts-next"].firstMatch.tap() }
            let part = app.descendants(matching: .any).matching(identifier: "part-" + name).firstMatch
            guard part.waitForExistence(timeout: 20) else { XCTFail("no picture of \(name)"); continue }
            // the first keyboard's tip lies over it
            if name == "CaptureBox" {
                let tip = app.buttons["Continue"].firstMatch
                if tip.waitForExistence(timeout: 3) { tip.tap() }
            }
            let a = XCTAttachment(screenshot: part.screenshot())
            a.name = "\(name)-\(device)-\(dark ? "dark" : "light")"
            a.lifetime = .keepAlways
            test.add(a)
            print("UISTEP \(Date().timeIntervalSince1970) \(a.name ?? name)")
        }
    }
}
