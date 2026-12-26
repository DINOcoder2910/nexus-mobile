// covers: Sources/Screens/PartsGallery.swift, Sources/Common/{TestHooks+Parts,Theme,TaskRow,UndoBar,PanelChecklist}.swift, Sources/Kit/**
import XCTest

/// A picture of every shared part on the iPhone, as PartsGalleryTests takes them on the iPad: "<Part>-iphone-light" and
/// "<Part>-iphone-dark". Skips on the iPad.
final class PartsGalleryPhoneTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone only")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    func testPartsLight() { PartPictures.take(self, device: "iphone", dark: false) }
    func testPartsDark() { PartPictures.take(self, device: "iphone", dark: true) }
}
