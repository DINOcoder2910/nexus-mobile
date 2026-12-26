import SwiftUI
import NexusCore

// The card library's pages, each in its place already (Screen.cards, .card, .dayPage): what they show comes with the next builds.

/// The library: all the cards, one tag's, or those without a tag.
struct CardLibraryPage: View {
    let place: CardsPlace
    let go: (Screen) -> Void
    var body: some View {
        EmptyNote(title: place.name, icon: "square.stack").frame(maxHeight: .infinity).accessibilityIdentifier("cards-page")
    }
}

/// A card by its id (or its file's path).
struct CardPage: View {
    let id: String
    let go: (Screen) -> Void
    private var title: String {
        switch CardStore.shared.titleOf(id) {
        case .now(let t): return t.isEmpty ? "Untitled" : t
        case .gone: return "This card is gone"
        case .unread: return "Card"
        }
    }
    var body: some View {
        EmptyNote(title: title, icon: "note.text").frame(maxHeight: .infinity).accessibilityIdentifier("card-page")
    }
}

/// A day's page (YYYY-MM-DD).
struct DayPage: View {
    let day: String
    let go: (Screen) -> Void
    var body: some View {
        EmptyNote(title: TableDay.words(today: Days.today())(day), icon: "calendar").frame(maxHeight: .infinity).accessibilityIdentifier("day-page")
    }
}
