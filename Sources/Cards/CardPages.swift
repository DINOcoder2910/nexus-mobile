import SwiftUI
import NexusCore

// The card library's pages, each in its place already (Screen.cards; a card's is CardPage.swift, a day's DayPage.swift): what they show comes with the next builds.

/// The library: all the cards, one tag's, or those without a tag.
struct CardLibraryPage: View {
    let place: CardsPlace
    let go: (Screen) -> Void
    var body: some View {
        EmptyNote(title: place.name, icon: "square.stack").frame(maxHeight: .infinity).accessibilityIdentifier("cards-page")
    }
}
