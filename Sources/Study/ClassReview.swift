import SwiftUI
import NexusCore

/// Reviewing every card due in a class (Dec 31 2026, the laptop's Review with no deck): "N cards due" on its Home, Review on a
/// subject's page and in its menu, and Review under Study's Cards this week all start it here. The page is a deck's own ReviewView.
extension StudyLibrary {
    /// nil when nothing is due any more.
    func classSession(_ workstreamId: String, now: Int64 = StudyLibrary.now) -> StudySession? {
        guard let s = study(workstreamId) else { return nil }
        let decks = s.decks.compactMap(\.deck).map { d in
            let p = DeckPrefs.of(workstreamId, d.id)
            return StudySession.Asked(d, mode: p.sessionMode, show: p.showFirst)
        }
        return StudySession(dueIn: decks, book: s.book, now: now)
    }
}

extension View {
    /// The class's review, full screen, whenever `asked` is set. Put it on a part that stays when nothing is due any more, not on the
    /// button.
    func classReview(_ workstreamId: String, asked: Binding<Bool>) -> some View {
        modifier(ClassReview(workstreamId: workstreamId, asked: asked))
    }
}

private struct ClassReview: ViewModifier {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @Binding var asked: Bool
    @State private var session: SessionBox?

    private struct SessionBox: Identifiable { let id = UUID(); var session: StudySession }

    func body(content: Content) -> some View {
        content
            .onChange(of: asked) { _, on in
                guard on else { return }
                asked = false
                start()
            }
            .fullScreenCover(item: $session) { box in
                ReviewView(session: box.session, workstreamId: workstreamId) { more in
                    session = nil
                    if more { start() }
                }
            }
    }

    private func start() {
        if let s = StudyLibrary.shared.classSession(workstreamId) {
            session = SessionBox(session: s)
        } else {
            store.toast = .init(message: "Nothing to review in this class right now.")
        }
    }
}
