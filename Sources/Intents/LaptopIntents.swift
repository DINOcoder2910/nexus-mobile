import AppIntents

// Your laptop from the iPhone and iPad (Sources/Sync/DeviceLinkService.swift; the laptop's docs/sync.md "Between your devices").
// Built into the app and the Live Activity's extension (project.yml): the extension's Control Center buttons (Widgets/LaptopControls.swift)
// need the types, and each opens the app, where the app's copy does the work (NEXUS_WIDGET is set for the extension). iOS lets an
// app read the clipboard only on screen, so these open Nexus for a moment; RingLaptopIntent (NexusIntents.swift) rings without.

/// Send clipboard to laptop: what is copied here lands on the laptop's clipboard, with a notice there.
struct SendClipboardToLaptopIntent: AppIntent {
    static let title: LocalizedStringResource = "Send clipboard to laptop"
    static let description = IntentDescription("Puts what you copied on this device onto your laptop's clipboard, through Nexus sync.")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if !NEXUS_WIDGET
        let words = await DeviceLinkService.shared.sendClipboard()
        return .result(dialog: IntentDialog(stringLiteral: words))
        #else
        return .result(dialog: IntentDialog(stringLiteral: "Opening Nexus."))
        #endif
    }
}

/// Paste from laptop: what was last copied on the laptop, onto this device's clipboard.
struct PasteFromLaptopIntent: AppIntent {
    static let title: LocalizedStringResource = "Paste from laptop"
    static let description = IntentDescription("Puts what you last copied on your laptop onto this device's clipboard, ready to paste.")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if !NEXUS_WIDGET
        let words = await DeviceLinkService.shared.pasteFromLaptop()
        return .result(dialog: IntentDialog(stringLiteral: words))
        #else
        return .result(dialog: IntentDialog(stringLiteral: "Opening Nexus."))
        #endif
    }
}

/// Capture, from Control Center, the Lock Screen or the Action button: Nexus opens on the Capture sheet (a task or an idea, a photo).
/// Here with the laptop's buttons because the extension builds this file too (its ControlWidget needs the type).
struct OpenCaptureFromControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture in Nexus"
    static let description = IntentDescription("Opens Nexus on the Capture sheet: type a task or an idea, or add a photo.")
    static let openAppWhenRun = true
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !NEXUS_WIDGET
        WindowRouter.shared.addSheet = true
        #endif
        return .result()
    }
}

/// Ring my laptop, from Control Center: Nexus opens for a moment to send it (the Shortcuts and Siri one rings in the background).
struct RingLaptopFromControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Ring my laptop (open Nexus)"
    static let description = IntentDescription("Rings your laptop until you press Stop there, opening Nexus to send it.")
    static let openAppWhenRun = true
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if !NEXUS_WIDGET
        let words = await DeviceLinkService.shared.ringLaptop()
        return .result(dialog: IntentDialog(stringLiteral: words))
        #else
        return .result(dialog: IntentDialog(stringLiteral: "Opening Nexus."))
        #endif
    }
}

/// Go, the launch grid: from Control Center, the Lock Screen, the Action button or the Shortcuts app (GoControl).
struct OpenGoIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Nexus Go"
    static let description = IntentDescription("Opens Nexus on Go: capture, a task, say it, find, and a tile for every place.")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !NEXUS_WIDGET
        WindowRouter.shared.go = true
        #endif
        return .result()
    }
}
