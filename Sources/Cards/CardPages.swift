import SwiftUI
import NexusCore

/// A day's page (YYYY-MM-DD): what it shows comes with the next build.
struct DayPage: View {
    let day: String
    let go: (Screen) -> Void
    var body: some View {
        EmptyNote(title: TableDay.words(today: Days.today())(day), icon: "calendar").frame(maxHeight: .infinity).accessibilityIdentifier("day-page")
    }
}
