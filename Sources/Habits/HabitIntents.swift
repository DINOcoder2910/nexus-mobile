import AppIntents
import SwiftUI
import NexusCore

/// Capture anything from the Action button or a Shortcut: Nexus opens the one Capture box on the camera, ready to say or type instead.
/// (Not in NexusShortcuts' list, which is at the ten an app may name; the Shortcuts app and the Action button still list it.)
struct CaptureAnythingIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture anything in Nexus"
    static let description = IntentDescription("Opens Nexus on the camera: take a photo, or say or type anything, and Nexus sorts it into a task, an idea, a course's files or your Brain.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        WindowRouter.shared.photo = true
        return .result()
    }
}

/// Last night's sleep into Habits without opening Nexus, for a Shortcuts automation (say, when the wake-up alarm stops) when Apple
/// Health can't be read: when you went to bed and woke up, as 23:30 and 07:15.
struct LogSleepIntent: AppIntent {
    static let title: LocalizedStringResource = "Log sleep in Nexus"
    static let description = IntentDescription("Saves last night's sleep in Nexus's Habits (when you went to bed and woke up), shown beside the hours you studied.")
    static let openAppWhenRun = false

    @Parameter(title: "Went to bed", description: "like 23:30", requestValueDialog: "When did you go to bed?")
    var bed: String

    @Parameter(title: "Woke up", description: "like 07:15", requestValueDialog: "When did you wake up?")
    var wake: String

    static var parameterSummary: some ParameterSummary { Summary("Log sleep from \(\.$bed) to \(\.$wake) in Nexus") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // (a bad time would clear the night, so the words are checked first)
        guard Self.isTime(bed), Self.isTime(wake) else {
            return .result(dialog: IntentDialog(stringLiteral: "Say the times like 23:30 and 07:15."))
        }
        AppServices.start()
        let store = AppServices.store
        let folder = store.folder
        let device = Device.isPhone ? "iphone" : "ipad"
        let args: [(String, JSONValue)] = [("bed", .string(bed)), ("wake", .string(wake)), ("device", .string(device))]
        do {
            let r = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("sleepLog", args, folder: folder) }.value
            store.reload()
            await AppServices.sync.backgroundCycle(store)
            guard let min = r["sleep"]?["min"]?.number else {
                return .result(dialog: IntentDialog(stringLiteral: "Couldn't read those times. Say them like 23:30 and 07:15."))
            }
            return .result(dialog: IntentDialog(stringLiteral: "Logged \(HabitsView.hm(min)) of sleep in Nexus."))
        } catch {
            return .result(dialog: IntentDialog(stringLiteral: "Couldn't log that: \(error.localizedDescription)"))
        }
    }

    static func isTime(_ t: String) -> Bool {
        let parts = t.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return false }
        return h >= 0 && h < 24 && m >= 0 && m < 60
    }
}
