import XCTest
@testable import NexusCore

/// Which writes make the other windows read the folder again (NexusStore's `wrote` notice).
final class DataFolderTouchTests: XCTestCase {
    func testTaskFilesAndSettingsCountBoardsAndStudyDoNot() {
        for p in ["inbox.yaml", "nexus-day-order.yaml", "classes/group.yaml", "classes/chem/tasks.yaml", "classes/chem/workstream.yaml",
                  "classes/chem", "shortcuts/iPad.yaml", "time/iPad/2026-12.yaml"] {
            XCTAssertTrue(DataFolder.touchesSnapshot([p]), p)
        }
        for p in ["notebooks/Chem/Redox.board/0_0.json", "classes/chem/study/review.yaml", "classes/chem/notes.md",
                  "recordings/2026-12-03 0900 Class/recording.json", ".nexus/drop.json", "classes/chem/files/a.pdf"] {
            XCTAssertFalse(DataFolder.touchesSnapshot([p]), p)
        }
        XCTAssertTrue(DataFolder.touchesSnapshot(["notebooks/Chem/Redox.board/0_0.json", "inbox.yaml"]), "any one is enough")
        XCTAssertFalse(DataFolder.touchesSnapshot([]))
    }

    /// Settings' day start (a separate little check here: it is read at launch, like the folder).
    func testDayStartFromSettings() {
        let was = Days.dayStartHour
        defer { Days.dayStartHour = was }
        let d = UserDefaults(suiteName: "nexus-test-daystart")!
        d.removePersistentDomain(forName: "nexus-test-daystart")
        Days.dayStartHour = 4
        Days.loadDayStart(d)
        XCTAssertEqual(Days.dayStartHour, 4, "nothing saved: 4 am")
        d.set(2, forKey: Days.dayStartKey)
        Days.loadDayStart(d)
        XCTAssertEqual(Days.dayStartHour, 2)
        d.set(13, forKey: Days.dayStartKey)
        Days.loadDayStart(d)
        XCTAssertEqual(Days.dayStartHour, 2, "an hour out of range is ignored")
        d.removePersistentDomain(forName: "nexus-test-daystart")
    }
}
