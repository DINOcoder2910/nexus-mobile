import UIKit
import NexusCore

/// `-NexusTestCards -NexusTestArrows` (UITests/BoardArrowsPadTests, BoardArrowsPhoneTests): the cards' first board with arrows between
/// its cards: Redox to Oxidation states with words on it and, on the iPad, one with corners and two heads, and a straight one to the
/// last card (which `-NexusTestSections` folds away in a section).
extension TestHooks {
    static func seedArrows(_ c: inout BoardContent) {
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestArrows") else { return }
        for k in ["board.arrow.color", "board.arrow.line"] { UserDefaults.standard.removeObject(forKey: k) }
        func arrow(_ id: String, _ a: String, _ b: String, _ more: [(String, JSONValue)]) {
            let ends: [(String, JSONValue)] = [("show", .string("arrow")), ("a", .object([("on", .string(a))])), ("b", .object([("on", .string(b))]))]
            c.items.append(BoardItem(id: id, type: "link", x: 0, y: 0, fields: ends + more))
        }
        arrow("ar-goes", "c0", "c1", [("label", .string("goes with")), ("color", .string(CardColor.blue.hex))])
        guard !Device.isPhone else { return }
        arrow("ar-asks", "c0", "c2", [("line", .string("elbow")), ("heads", .string("both")), ("color", .string(CardColor.green.hex))])
        arrow("ar-last", "c3", "c4", [("line", .string("straight"))])
    }
}
