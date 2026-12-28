import SwiftUI
import NexusCore

/// A part to open a build at: the front's find writes it as it goes to the build, and the build's page takes it once it has read itself.
@MainActor enum WorkshopAsk {
    static var part: (build: String, part: String)?

    static func take(_ build: String) -> String? {
        guard let p = part, p.build == build else { return nil }
        part = nil
        return p.part
    }
}

extension View {
    /// What a 3D model and its picture stand on: dark on every theme, as on the laptop, with the words and tools on it to match.
    func modelGround() -> some View {
        background(Kit.rests).environment(\.colorScheme, .dark)
    }
}
