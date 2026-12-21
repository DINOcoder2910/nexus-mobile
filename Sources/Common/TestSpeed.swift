import SwiftUI

/// The app holds still in the simulator, which only the UI tests use: they wait for every animation to end before each press, and those
/// waits were a quarter of their time (Dec 2026). `-NexusTestMotion` keeps the animations, for a test about one. Nothing here is
/// in a build for a device.
enum TestSpeed {
    #if targetEnvironment(simulator)
    static let still = !ProcessInfo.processInfo.arguments.contains("-NexusTestMotion")
    #endif

    @MainActor static func start() {
        #if targetEnvironment(simulator)
        if still { UIView.setAnimationsEnabled(false) }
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
