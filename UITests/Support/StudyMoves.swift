import XCTest

/// Moving about a class's Study page (Dec 28 2026): a scroll view that builds everything on it at once (the units have one of their own
/// beside it on a wide iPad), so what is looked for exists before it is on screen, and only has to be scrolled to.
extension XCUIApplication {
    private static let studyParts = ["study-list", "study-unit-page", "study-units-column"]

    /// the part of the Study page that holds this, nil when none does (or Study isn't what shows)
    private func studyPart(_ id: String) -> XCUIElement? {
        guard !id.isEmpty else { return nil }
        for p in Self.studyParts {
            let part = scrollViews[p].firstMatch
            if part.exists && part.descendants(matching: .any)[id].firstMatch.exists { return part }
        }
        return nil
    }

    var studyShows: Bool { Self.studyParts.contains { scrollViews[$0].firstMatch.exists } }

    /// Waits for what has this id on the Study page and scrolls it onto the screen.
    func studyReach(_ id: String, timeout: TimeInterval = 10) -> Bool {
        // (on the iPhone a unit is under its theme, which folds)
        for kind in ["study-unit-", "study-theme-"] where id.hasPrefix(kind) && studyShows {
            unfold("fold-theme-" + (id.dropFirst(kind.count).split(separator: ".").first ?? ""), timeout: timeout)
        }
        let end = Date().addingTimeInterval(timeout)
        var part = studyPart(id)
        while part == nil && Date() < end { usleep(500_000); part = studyPart(id) }
        guard let part else { return false }
        let row = part.descendants(matching: .any)[id].firstMatch
        for _ in 0..<16 {
            let f = row.frame, p = part.frame
            // (clear of the page's edges: a row half under the bar takes no tap)
            if row.isHittable && f.midY > p.minY + 50 && f.midY < p.maxY - 60 { return true }
            let up = f.midY > p.midY
            let gap = min(0.55, max(0.12, abs(f.midY - p.midY) / max(1, p.height)))
            // at the page's own margin, where nothing takes the press; the units' column goes on under the sidebar, which takes a
            // drag at its left and in its middle, so there it is at the right
            let across = part.identifier == "study-units-column" ? 0.85 : 0.01
            let from = part.coordinate(withNormalizedOffset: CGVector(dx: across, dy: up ? 0.8 : 0.22))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: (up ? -1 : 1) * gap * p.height)), withVelocity: .default, thenHoldForDuration: 0.15)
            if row.frame == f { break }
        }
        return row.exists && row.isHittable
    }

    /// Scrolls to it and taps it; false when the Study page isn't what shows, or doesn't hold it.
    func studyTap(_ id: String) -> Bool {
        guard studyShows, studyReach(id, timeout: 6) else { return false }
        scrollViews.descendants(matching: .any)[id].firstMatch.tap()
        return true
    }

    func studyShow(_ e: XCUIElement) -> Bool { studyShows && e.exists && studyReach(e.identifier, timeout: 0) }
}
