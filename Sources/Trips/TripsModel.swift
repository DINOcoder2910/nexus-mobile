import EventKit
import SwiftUI
import NexusCore

/// The trips as the app last read them (the shared backend's `spending`: a trip is a row of `trips.yaml`), for the page, Today's line, Go
/// anywhere, Travel and the packing task. Everything else on a trip's page is asked of its own place.
@MainActor
@Observable
final class TripsModel {
    static let shared = TripsModel()

    private(set) var page: Spending.Page?
    private(set) var problem: String?
    /// the trip Spending opens on (the page's "All spending"); SpendingView takes it
    var spendingOn: String?
    /// what each booking search last found, for coming back and for offline
    @ObservationIgnored var mails: [String: [MailBox.Row]] = [:]
    /// what `page` was read from
    @ObservationIgnored private var readAt: Date?

    var trips: [Spending.Trip] { page?.trips ?? [] }

    func load(_ store: NexusStore, again: Bool = false) async {
        guard store.snapshot.isDataFolder else { page = nil; return }
        let at = store.snapshot.loadedAt, folder = store.folder
        if !again, page != nil, readAt == at { return }
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("spending", [], folder: folder) }.value
            page = Spending.page(v)
            readAt = at
            problem = page == nil ? "The answer had no trips in it." : nil
        } catch {
            problem = NexusStore.words(error)
        }
    }

    /// the trip's own day: on its clock when it has one, else the app's
    static func day(_ t: Spending.Trip, _ store: NexusStore, at: Date = Date()) -> String {
        t.zone == nil ? store.today : TripRules.now(t.rules, at: at, here: SecondHours.here).day
    }

    /// the one he is on, else the next, else the last
    func current(_ store: NexusStore) -> Spending.Trip? { TripRules.current(trips, today: store.today) { $0.rules } }

    /// its packing list: the task, while it is still there
    static func packing(_ t: Spending.Trip, _ store: NexusStore) -> NexusTask? { t.packing.flatMap { store.task($0) } }

    func trip(packedBy task: String) -> Spending.Trip? { trips.first { $0.packing == task } }

    /// Opens a trip's page from anywhere ("" is the one he is on).
    static func open(_ id: String) { WindowRouter.shared.link = URL(string: "nexus://trips/\(id)") }

    /// "4:30pm"
    static func clock(_ time: String) -> String { AppsResults.clockAp(time) }
}

/// One quiet line on Today while a trip is on or starts within two weeks; it opens the trip's page.
struct TripTodayLine: View {
    @Environment(NexusStore.self) private var store
    let go: (Screen) -> Void

    var body: some View {
        // (the task goes on what is always there: the line itself comes with its answer)
        VStack(spacing: 0) {
            if let t = TripsModel.shared.current(store), let words = words(t) {
                Button { go(.trips(t.id)) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "globe").font(.system(size: 14)).foregroundStyle(Kit.muted).frame(width: 22).accessibilityHidden(true)
                        Text(words).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
                    }
                    .lineLimit(1)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words)
                .accessibilityHint("Opens the trip")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("today-trip")
            }
        }
        .task(id: store.snapshot.loadedAt) { await TripsModel.shared.load(store) }
    }

    private func words(_ t: Spending.Trip) -> String? {
        let kids: [NexusTask] = TripsModel.packing(t, store).map { store.snapshot.children(of: $0) } ?? []
        return TripRules.line(t.rules, today: TripsModel.day(t, store), packed: kids.filter(\.done).count, of: kids.count)
    }
}

/// The way to a trip's page from a place it is made of: Travel, its packing task.
struct TripWayBack: View {
    let trip: Spending.Trip
    var words: String?

    var body: some View {
        Button { TripsModel.open(trip.id) } label: {
            HStack(spacing: 6) {
                Image(systemName: "globe").font(.system(size: 13))
                Text(words ?? trip.name).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
            }
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words ?? "The trip, \(trip.name)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("trip-back")
    }
}
