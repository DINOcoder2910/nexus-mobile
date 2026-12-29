import SwiftUI

/// Which part of each subject's page shows (Overview, Tasks, Notebooks, Study, Files), shared by the page and the sidebar's parts
/// inside the subject, so the two are one set of buttons (Dec 1 2026: the sidebar's Study replaced the page with another Study screen).
@Observable
final class SubjectNav {
    static let shared = SubjectNav()
    var tabs: [String: SubjectPage.Tab] = [:]
    func tab(_ id: String) -> SubjectPage.Tab { tabs[id] ?? .overview }

    /// the unit a subject's Study shows, by the unit's code: picked there, or by a tap on the course's line on Home (Dec 28 2026).
    /// nil: Study picks (the unit he is on)
    var units: [String: String] = [:]
    func unit(for id: String) -> String? { units[id] }
    /// Study, on that unit
    func open(unit code: String, in id: String) {
        units[id] = code
        tabs[id] = .study
    }
}
