import AppIntents
import Foundation

/// "Start a study walk" (the Shortcuts app, the Action button, and Siri by the shortcut's name): Nexus opens on Study walk and starts
/// it with every class. Not one of the App Shortcuts (NexusShortcuts): Apple allows ten and they are taken.
struct StartStudyWalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a study walk"
    static let description = IntentDescription("Opens Nexus and starts a study walk: it asks exam questions aloud and you answer out loud, with the phone in your pocket.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        WindowRouter.shared.link = URL(string: "nexus://studywalk/start")
        return .result()
    }
}
