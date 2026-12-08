import AppIntents
import SwiftUI
import UIKit
import NexusCore

/// Focus on the iPhone and iPad (Time › Focus on this iPhone). A focus is the running timer with a length (`goal` on its line, as the
/// laptop writes it). Apple's Screen Time blocking (FamilyControls) needs a paid developer account, so the apps you allow come from
/// iOS's own Focus instead, joined to Nexus with Shortcuts:
/// - Nexus → your Focus: with "Turn on my Focus too", starting a focus runs the shortcut "Nexus Focus On" and ending it "Nexus Focus Off"
///   (two one-step shortcuts you make: Set Focus Study on / off). The Study Focus's allowed apps and Home Screen page are the list.
/// - Back to Nexus: an automation "When <the apps that distract you> is opened" asks "Is Nexus focusing?" (`IsNexusFocusingIntent`)
///   and, if so, opens Nexus again.
/// The running focus is mirrored here in the app's defaults, so the intent answers at once without reading the folder.
enum FocusMode {
    static let onKey = "focus.on", untilKey = "focus.until", titleKey = "focus.title", shortcutsKey = "focus.shortcuts"
    static let everyKey = "focus.everyTimer"
    static let onShortcut = "Nexus Focus On", offShortcut = "Nexus Focus Off"

    /// The timer's state written where the intent reads it (every time the time files are read or written).
    static func update(after tracker: TimeTracker) {
        let d = UserDefaults.standard
        // with "Every timer" on, any running timer counts (one started on the laptop too, as of the last read of the folder)
        if let f = tracker.focus ?? (everyTimer ? tracker.current : nil) {
            d.set(true, forKey: onKey)
            d.set(f.goalEnd?.timeIntervalSince1970 ?? 0, forKey: untilKey)
            d.set(f.title, forKey: titleKey)
        } else {
            d.set(false, forKey: onKey)
            d.removeObject(forKey: untilKey)
            d.removeObject(forKey: titleKey)
        }
    }

    static var focusing: Bool { UserDefaults.standard.bool(forKey: onKey) }

    /// "Every timer, not only a focus" (Dec 8 2026, his "too easy to forget I started the timer"): any timer is a focus for the
    /// shortcuts and for "Is Nexus focusing?", so the distracting apps send him back to Nexus while any timer runs.
    static var everyTimer: Bool {
        get { UserDefaults.standard.bool(forKey: everyKey) }
        set { UserDefaults.standard.set(newValue, forKey: everyKey) }
    }

    /// Whether a timer with this goal turns the Focus on.
    static func counts(goal: Int?) -> Bool { goal != nil || everyTimer }

    /// "Turn on my Focus too": a focus started or ended here runs your shortcut.
    static var runsShortcuts: Bool {
        get { UserDefaults.standard.bool(forKey: shortcutsKey) }
        set { UserDefaults.standard.set(newValue, forKey: shortcutsKey) }
    }

    /// Runs "Nexus Focus On" or "Off" in Shortcuts (only from a tap here, never when another device starts one), back to Nexus after (nexus://, the screen as it was).
    static func runShortcut(on: Bool) {
        guard runsShortcuts else { return }
        let enc = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s }
        if let url = URL(string: "shortcuts://x-callback-url/run-shortcut?name=\(enc(on ? onShortcut : offShortcut))&x-success=\(enc("nexus://"))") {
            UIApplication.shared.open(url)
        }
    }

    /// Words for a focus's clock: "32:10 left", then "5:02 over".
    static func left(_ e: TimeLog.Entry, now: Date) -> String {
        guard let end = e.goalEnd else { return TimeLog.clock(e.seconds(now: now)) }
        let s = end.timeIntervalSince(now)
        return s >= 0 ? "\(TimeLog.clock(s + 0.999)) left" : "\(TimeLog.clock(-s)) over"
    }
}

/// "Is Nexus focusing?" for Shortcuts: true while a focus timer runs (on any device, as of Nexus's last read of the folder).
/// The back-to-focus automation: When App is opened (the apps not allowed) → Is Nexus focusing? → If true → Open Nexus.
struct IsNexusFocusingIntent: AppIntent {
    static let title: LocalizedStringResource = "Is Nexus focusing?"
    static let description = IntentDescription("True while a Nexus focus session runs. Use it in an automation that brings you back to Nexus when you open an app you didn't allow.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: FocusMode.focusing)
    }
}

/// The steps to join a Nexus focus to the iPhone's Focus, with the one switch Nexus has.
struct FocusSetupView: View {
    @State private var runs = FocusMode.runsShortcuts
    @State private var every = FocusMode.everyTimer

    var body: some View {
        List {
            Section {
                Toggle("Turn on my Focus too", isOn: $runs)
                    .onChange(of: runs) { _, v in FocusMode.runsShortcuts = v }
                    .accessibilityIdentifier("focus-shortcuts")
                Toggle("Every timer, not only a focus", isOn: $every)
                    .onChange(of: every) { _, v in FocusMode.everyTimer = v; FocusMode.update(after: TimeTracker.shared) }
                    .accessibilityIdentifier("focus-every-timer")
            } footer: {
                Text("Starting a \(every ? "timer" : "focus") in Nexus runs your shortcut \"\(FocusMode.onShortcut)\"; stopping it runs \"\(FocusMode.offShortcut)\". Shortcuts opens for a moment and comes back here.\(every ? " A timer running on the laptop counts too for step 3." : "")")
            }
            Section("1 · Your allowed apps") {
                step("Settings › Focus › + › Study (or Custom).")
                step("Apps › Allow notifications from: the apps you allow while studying (Nexus, Calculator, a dictionary).")
                step("Customise screens › Home Screen: pick one page with only those apps on it.")
            }
            Section("2 · Nexus turns it on and off") {
                step("In Shortcuts, a new shortcut named \"\(FocusMode.onShortcut)\": the action Set Focus › Study › On.")
                step("Another named \"\(FocusMode.offShortcut)\": Set Focus › Study › Off.")
                step("Then switch on \"Turn on my Focus too\" above.")
            }
            Section {
                step("Shortcuts › Automation › + › App › Is Opened, and pick every app that distracts you. Run Immediately.")
                step("Add the action \"Is Nexus focusing?\" (from Nexus), then If › Shortcut Result is true › Open App › Nexus.")
                step("Opening one of those apps during a focus brings you straight back to Nexus; outside a focus nothing happens.")
            } header: { Text("3 · Back to Nexus from the rest") } footer: {
                Text("Apple's Screen Time blocking needs a paid developer account, so iOS's Focus and Shortcuts do the job instead.")
            }
            Section {
                Button("Open Shortcuts") { if let u = URL(string: "shortcuts://") { UIApplication.shared.open(u) } }
                Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Focus on this \(Device.isPhone ? "iPhone" : "iPad")")
    }

    private func step(_ s: String) -> some View { Text(s).font(.nx(.callout)) }
}
