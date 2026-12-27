import AppIntents
import Foundation

/// The places "Open a place in Nexus" offers: NexusCore HomeIcons.places, the raw value the place's id. Written out here because
/// App Intents reads the names while the app is built.
enum NexusPlace: String, AppEnum {
    case mail, calendar, tasks, study, recordings, claude, browser, time

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Place"
    static let caseDisplayRepresentations: [NexusPlace: DisplayRepresentation] = [
        .mail: "Mail",
        .calendar: "Calendar",
        .tasks: "Tasks",
        .study: "Study",
        .recordings: "Recordings",
        .claude: "Claude",
        .browser: "Browser",
        .time: "Time",
    ]
}

/// Opens Nexus on a place: an action for the Shortcuts app, where it goes on the Home Screen with any picture. Not one of the App
/// Shortcuts (NexusShortcuts): Apple allows ten and they are taken.
struct OpenPlaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Open a place in Nexus"
    static let description = IntentDescription("Opens Nexus on the place you pick: Mail, Calendar, Study and others.")
    static let openAppWhenRun = true

    @Parameter(title: "Place")
    var place: NexusPlace

    static var parameterSummary: some ParameterSummary { Summary("Open \(\.$place) in Nexus") }

    @MainActor
    func perform() async throws -> some IntentResult {
        WindowRouter.shared.link = URL(string: "nexus://" + place.rawValue)
        return .result()
    }
}
