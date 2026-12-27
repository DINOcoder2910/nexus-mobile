import UIKit
import NexusCore

/// `-NexusTestCards -NexusTestSections` (UITests/BoardSectionsPadTests, BoardSectionsPhoneTests): the cards' first board with two
/// sections on it. "Redox basics" (blue) is round the first card, with a line of ink in it; "Later" (pink) is folded over the last card
/// and a line of ink.
extension TestHooks {
    static var isSectionsRun: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestSections") }

    /// `-NexusTestWay` (UITests/BoardWayPadTests, BoardWayPhoneTests): Options as they come, and the titles of a zoomed-out board can be
    /// asked for. Not given as launch arguments: a value given there can't be changed by its switch.
    static let isWayRun: Bool = ProcessInfo.processInfo.arguments.contains("-NexusTestWay")

    static func seedSections(_ c: inout BoardContent) {
        guard isSectionsRun else { return }
        let phone: Bool = Device.isPhone
        func section(_ id: String, _ title: String, _ b: BoardSections.Box, _ color: CardColor) -> BoardItem {
            BoardSections.item(id: id, box: b, color: color).with("title", .string(title))
        }
        let first: BoardSections.Box = phone ? .init(-16, -30, 336, 262) : .init(-30, -40, 360, 318)
        let last: BoardSections.Box = phone ? .init(-16, 985, 336, 1130) : .init(740, 290, 1120, 470)
        c.items.append(section("sec-redox", "Redox basics", first, .blue))
        c.items.append(section("sec-later", "Later", last, .pink).with("fold", .bool(true)))
        for (i, at) in [(first.x0 + 40, first.y1 - 24), (last.x0 + 40, last.y1 - 24)].enumerated() {
            let pts: [[Double]] = (0..<60).map { k in
                let t = Double(k) / 59
                return [at.0 + t * 180, at.1 + sin(t * 20) * 5, 0.6, 1.2, 1.1, t * 0.4, 2.4, 2.4, 1]
            }
            c.strokes.append(BoardStroke(id: "ink\(i)", ink: "com.apple.ink.pen", color: "#1F3A93FF", points: pts))
        }
    }
}
