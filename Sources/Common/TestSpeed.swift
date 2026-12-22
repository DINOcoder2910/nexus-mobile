import SwiftUI

/// The app holds still in the simulator, which only the UI tests use: they wait for every animation to end before each press, and those
/// waits were a quarter of their time (Dec 2026). `-NexusTestMotion` keeps the animations, for a test about one. Nothing here is
/// in a build for a device.
enum TestSpeed {
    #if targetEnvironment(simulator)
    static let still = !ProcessInfo.processInfo.arguments.contains("-NexusTestMotion")
    /// a board's toast stays longer in the simulator: on a busy Mac a test's first look came 3 s after the press, when it had gone
    static let toastHold = 4.0
    #else
    static let toastHold = 1.0
    #endif

    @MainActor static func start() {
        #if targetEnvironment(simulator)
        if still { UIView.setAnimationsEnabled(false) }
        // -NexusTestFresh: what earlier tests (or a first try) did to the data folder goes, so the sample is made anew
        if ProcessInfo.processInfo.arguments.contains("-NexusTestFresh") { try? FileManager.default.removeItem(at: FolderAccess.defaultFolder) }
        #endif
    }
}

extension View {
    @ViewBuilder func stillInTests() -> some View {
        #if targetEnvironment(simulator)
        transaction { if TestSpeed.still { $0.animation = nil } }
        #else
        self
        #endif
    }
}

/// "nexus-data-in", there once the window has read a data folder: a UI test then knows that "Try with sample data" won't come, and
/// doesn't wait for it (UITests/Support/SampleData.swift). Only in the simulator, a point wide and never touchable.
struct DataInSign: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        #if targetEnvironment(simulator)
        if store.snapshot.isDataFolder {
            Color.clear.frame(width: 1, height: 1).accessibilityElement().accessibilityIdentifier("nexus-data-in").allowsHitTesting(false)
        }
        #endif
    }
}
