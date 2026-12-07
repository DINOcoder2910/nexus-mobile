import Foundation

/// The Calendar's head on the iPad and iPhone, as the laptop's since round 5 (nexus desktop/src/screens/Calendar.tsx): a lede of
/// one line ("3 events today", "Nothing on today") and anything wrong as a card of its own under it, with the one button that
/// fixes it. The device's calendars come through iOS (EventKit), so what can be wrong is access, no calendar on the device, or
/// every calendar switched off here.
public enum CalendarWords {
    public enum Problem: String, Equatable, Sendable {
        /// Nexus hasn't asked to see the calendars yet
        case notAsked
        /// access was refused (or limited to adding events)
        case noAccess
        /// allowed, but this device has no calendar at all
        case noCalendars
        /// every calendar is switched off in Nexus
        case allHidden
    }

    /// The card's words and its button.
    public struct Card: Equatable, Sendable {
        public var title: String
        public var detail: String
        public var button: String
        public init(title: String, detail: String, button: String) { self.title = title; self.detail = detail; self.button = button }
    }

    /// What is wrong, worst first, or nil when the calendars show. `calendars`: on the device; `shown`: of those, switched on.
    public static func problem(canRead: Bool, notAsked: Bool, calendars: Int, shown: Int) -> Problem? {
        if !canRead { return notAsked ? .notAsked : .noAccess }
        if calendars == 0 { return .noCalendars }
        if shown == 0 { return .allHidden }
        return nil
    }

    /// The card for a problem, in plain words (`device`: "iPad" or "iPhone").
    public static func card(_ p: Problem, device: String) -> Card {
        let add = "Add your Google and school accounts in the Settings app (Calendar › Accounts) and their events appear here, beside your planned tasks."
        switch p {
        case .notAsked:
            return Card(title: "Show your calendars here", detail: "Nexus shows the calendars on this \(device). \(add)", button: "Allow access")
        case .noAccess:
            return Card(title: "Nexus can't see your calendars", detail: "Nexus shows the calendars on this \(device). Allow Full Access for Nexus in the Settings app.", button: "Open Settings")
        case .noCalendars:
            return Card(title: "No calendars on this \(device) yet", detail: add, button: "Open Settings")
        case .allHidden:
            return Card(title: "Every calendar is switched off", detail: "Their events are hidden here, on Today and in the Planner.", button: "Show them all")
        }
    }

    /// The lede: "3 events today", "1 event today", "Nothing on today", with how many calendars are switched off; nil while a
    /// problem card speaks instead. `todayEvents`: today's timed events (all-day ones and study blocks aside, as the laptop counts).
    public static func lede(todayEvents: Int, hidden: Int, problem: Problem?) -> String? {
        if problem != nil { return nil }
        let head: String = todayEvents == 0 ? "Nothing on today" : "\(todayEvents) event\(todayEvents == 1 ? "" : "s") today"
        if hidden > 0 { return "\(head) · \(hidden) calendar\(hidden == 1 ? "" : "s") switched off." }
        return head + "."
    }
}
