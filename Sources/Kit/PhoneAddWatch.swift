import SwiftUI
import Observation

/// The iPhone's floating + (App.swift, phoneStack) steps aside while a page has its own buttons at the foot of the screen, where the +
/// would lie on them (a practice set's letters and its green button, Dec 22 2026). A page asks with `.phoneAddAway()`.
@MainActor
@Observable
final class PhoneAddWatch {
    static let shared = PhoneAddWatch()
    private var pages: Set<UUID> = []

    var away: Bool { !pages.isEmpty }

    func ask(_ page: UUID, _ on: Bool) {
        if on { pages.insert(page) } else { pages.remove(page) }
    }
}

extension View {
    /// No floating + while this page is on screen (nothing on the iPad, which has none).
    func phoneAddAway() -> some View { modifier(PhoneAddAway()) }
}

private struct PhoneAddAway: ViewModifier {
    @State private var page = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { PhoneAddWatch.shared.ask(page, true) }
            .onDisappear { PhoneAddWatch.shared.ask(page, false) }
    }
}
