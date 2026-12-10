import AppIntents
import SwiftUI
import WidgetKit

// Control Center buttons for your laptop (iOS 18; also for the Lock Screen and the Action button): Send clipboard to laptop,
// Paste from laptop and Ring my laptop. In the Live Activity's extension, so no app ID of their own; each opens Nexus for a
// moment, where the app does the work (Sources/Intents/LaptopIntents.swift, Sources/Sync/DeviceLinkService.swift).

/// Capture: Nexus opens on the Capture sheet (a task or an idea, a photo); what it adds syncs through the hub like any file.
@available(iOS 18.0, *)
struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.nexus.mobile.control.capture") {
            ControlWidgetButton(action: OpenCaptureFromControlIntent()) {
                Label("Capture", systemImage: "plus.bubble")
            }
        }
        .displayName("Capture in Nexus")
        .description("Opens Nexus ready to type a task or an idea, or add a photo.")
    }
}

@available(iOS 18.0, *)
struct SendClipboardControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.nexus.mobile.control.send-clipboard") {
            ControlWidgetButton(action: SendClipboardToLaptopIntent()) {
                Label("Send to laptop", systemImage: "doc.on.clipboard")
            }
        }
        .displayName("Send clipboard to laptop")
        .description("Puts what you copied here on your laptop's clipboard.")
    }
}

@available(iOS 18.0, *)
struct PasteFromLaptopControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.nexus.mobile.control.paste-from-laptop") {
            ControlWidgetButton(action: PasteFromLaptopIntent()) {
                Label("Paste from laptop", systemImage: "clipboard")
            }
        }
        .displayName("Paste from laptop")
        .description("Puts what you last copied on your laptop here, ready to paste.")
    }
}

@available(iOS 18.0, *)
struct RingLaptopControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.nexus.mobile.control.ring-laptop") {
            ControlWidgetButton(action: RingLaptopFromControlIntent()) {
                Label("Ring my laptop", systemImage: "laptopcomputer")
            }
        }
        .displayName("Ring my laptop")
        .description("Rings your laptop until you press Stop there.")
    }
}

/// Go: Nexus opens on its launch grid (Control Center, the Lock Screen, the Action button).
@available(iOS 18.0, *)
struct GoControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.nexus.mobile.control.go") {
            ControlWidgetButton(action: OpenGoIntent()) {
                Label("Nexus Go", systemImage: "square.grid.2x2")
            }
        }
        .displayName("Nexus Go")
        .description("Opens Nexus on Go: capture, a task, say it, find, and every place.")
    }
}
