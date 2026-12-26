import SwiftUI
import NexusCore

// The card library's pages, each in its place already (Screen.cards, .dayPage; a card's is CardPage.swift): what they show comes with the next builds.

/// The library: all the cards, one tag's, or those without a tag.
struct CardLibraryPage: View {
    let place: CardsPlace
    let go: (Screen) -> Void
    var body: some View {
        EmptyNote(title: place.name, icon: "square.stack").frame(maxHeight: .infinity).accessibilityIdentifier("cards-page")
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
