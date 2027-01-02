import EventKit
import SwiftUI
import NexusCore

/// A page for each trip on the iPad and iPhone (nexus desktop/src/trips, docs/data-format.md "Spending and trips"): its days from the
/// calendar on the clock over there, and beside them what is its own elsewhere in Nexus: Wallet passes, the packing task, booking mails
/// and its spending. Nothing is stored twice: each part shows its own place's things and opens it. What is the trip's: NexusCore TripRules.
/// Wide, the days and the rest stand in two columns; narrow and on the iPhone they are one, with the days gone by folded.
struct TripsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.horizontalSizeClass) private var across
    let id: String
    let go: (Screen) -> Void

    /// another trip picked here
    @State private var picked: String?
    @State private var width: CGFloat = 0
    @State private var at = Date()
    @State private var box: Box?
    private struct Box: Identifiable { let id = UUID(); var trip: Spending.Trip? }

    private var model: TripsModel { .shared }
    private var phone: Bool { Device.isPhonePage(across) }
    private var wide: Bool { width >= 820 && !type.isAccessibilitySize }
    private var side: CGFloat { phone ? phoneEdge : space.colPad }
    private var writable: Bool { store.snapshot.readOnlyReason == nil }
    private var trip: Spending.Trip? {
        let want: String = picked ?? id
        return model.trips.first { $0.id == want } ?? model.current(store)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Kit.page)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle("Trips")
            .navigationBarTitleDisplayMode(.inline)
            .phoneName("Trips", taken: 112)
            .toolbar { bar }
            .sheet(item: $box) { b in
                TripSheet(trip: b.trip, currencies: Spending.currencies(b.trip?.currency ?? "", model.page)) { picked = $0 }
                    .environment(store)
            }
            .task(id: store.snapshot.loadedAt) { await model.load(store) }
            .task { await tick() }
            .onChange(of: id) { _, _ in picked = nil }
    }

    /// the clocks and "Day 4 of 8" go on while the page is open
    private func tick() async {
        while true {
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            at = Date()
        }
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if writable, let t = trip {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { box = Box(trip: t) } label: { Label("Change the trip", systemImage: "pencil") }.accessibilityIdentifier("trips-edit")
                    Button { box = Box() } label: { Label("Add a trip", systemImage: "plus") }.accessibilityIdentifier("trips-new")
                    Divider()
                    Button(role: .destructive) { remove(t) } label: { Label("Remove the trip", systemImage: "trash") }.accessibilityIdentifier("trips-remove")
                } label: { Label("More", systemImage: "ellipsis.circle") }
                    .accessibilityIdentifier("trips-more")
            }
        }
    }

    /// (with Undo on the bar; its task, mails and events stay)
    private func remove(_ t: Spending.Trip) {
        Task {
            if await SpendIn.run("spendTrip", [("id", .string(t.id)), ("gone", .bool(true))], store) != nil { picked = nil }
        }
    }

    @ViewBuilder private var content: some View {
        if let t = trip {
            if wide { columns(t) } else { column(t) }
        } else if let why = model.problem {
            ProblemNote(what: "Trips did not open.", safe: "Your files are unchanged.", details: why) { Task { await model.load(store, again: true) } }
                .padding(side)
        } else if model.page == nil {
            LoadingNote(what: "Reading your trips", rows: 4).padding(side)
        } else {
            none
        }
    }

    private var none: some View {
        VStack(spacing: 4) {
            EmptyNote(title: "A page for each trip",
                      detail: "Say where and when. Its days from your calendar, packing list, booking mails and spending come together here.", icon: "globe")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("trips-none")
            if writable {
                Button { box = Box() } label: { Text("Add a trip").frame(minHeight: 30) }
                    .mainButton()
                    .fixedSize()
                    .accessibilityIdentifier("trips-add")
            }
        }
        .padding(side)
        .frame(maxWidth: .infinity)
    }

    // MARK: its name and its parts

    private func head(_ t: Spending.Trip) -> some View {
        let day: String = TripsModel.day(t, store, at: at)
        let fact = "\(TripRules.standing(t.rules, today: day)) · \(Days.label(t.start)) to \(Days.label(t.end))"
        return VStack(alignment: .leading, spacing: 2) {
            if model.trips.count > 1 {
                Menu {
                    Picker("Trip", selection: Binding(get: { t.id }, set: { picked = $0 })) { ForEach(model.trips) { Text($0.name).tag($0.id) } }
                } label: {
                    HStack(spacing: 6) {
                        Text(t.name).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                        Image(systemName: "chevron.down").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityHint("Your other trips")
                .accessibilityIdentifier("trips-name")
            } else {
                Text(t.name).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("trips-name")
            }
            Text(fact).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
                .accessibilityIdentifier("trips-standing")
            if TripRules.away(t.rules, here: SecondHours.here) { clocks(t) }
        }
    }

    private func clocks(_ t: Spending.Trip) -> some View {
        let now = TripRules.now(t.rules, at: at, here: SecondHours.here)
        let place = Zones.placeName(t.zone ?? "")
        let there = Text(TripsModel.clock(now.time)).fontWeight(.semibold).foregroundStyle(Kit.ink)
        let here = Text(TripsModel.clock(now.here)).fontWeight(.semibold).foregroundStyle(Kit.ink)
        return Text("\(there) in \(place) · \(here) here")
            .font(.nx(.callout)).foregroundStyle(Kit.muted).monospacedDigit()
            .padding(.top, 6)
            .accessibilityIdentifier("trips-clocks")
    }

    private func columns(_ t: Spending.Trip) -> some View {
        let day: String = TripsModel.day(t, store, at: at)
        return HStack(spacing: 0) {
            ScrollViewReader { reader in
                VStack(alignment: .leading, spacing: 0) {
                    head(t).padding(.horizontal, side).padding(.top, 10).padding(.bottom, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ScrollView {
                        TripPlan(trip: t, day: day, folds: false, go: go)
                            .padding(.horizontal, side).padding(.bottom, 64)
                    }
                    .task(id: t.id) {
                        // (once the days are laid out)
                        try? await Task.sleep(for: .milliseconds(80))
                        if t.start < day && day <= t.end { reader.scrollTo("trip-day-\(day)", anchor: .top) }
                    }
                }
            }
            Rectangle().fill(Kit.line).frame(width: 1).accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: space.partGap) {
                    TripPasses(trip: t, day: day, ahead: false, go: go)
                    rest(t, day)
                }
                .padding(.horizontal, side).padding(.top, 14).padding(.bottom, 64)
            }
            .scrollDismissesKeyboard(.immediately)
            .frame(width: min(380, width * 0.36))
        }
        .id(t.id)
    }

    private func column(_ t: Spending.Trip) -> some View {
        let day: String = TripsModel.day(t, store, at: at)
        return ScrollView {
            VStack(alignment: .leading, spacing: phone ? 12 : space.partGap) {
                head(t)
                TripPasses(trip: t, day: day, ahead: day <= t.end, go: go)
                TripPlan(trip: t, day: day, folds: true, go: go)
                rest(t, day)
            }
            .padding(.horizontal, side).padding(.top, 8)
            .padding(.bottom, Device.isPhone ? 90 : 64)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .id(t.id)
    }

    @ViewBuilder private func rest(_ t: Spending.Trip, _ day: String) -> some View {
        TripPacking(trip: t, day: day)
        TripBookings(trip: t)
        TripSpent(trip: t, home: model.page?.home ?? "", writable: writable)
        Button { go(.travel) } label: {
            HStack(spacing: 10) {
                Image(systemName: "airplane").font(.system(size: 15)).foregroundStyle(Kit.muted).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Travel").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    Text("Turn money, translate, phrases to show").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Travel: turn money, translate, phrases to show")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("trips-travel")
    }
}

/// A part of the page: its name, one fact, and the way to the place its rows come from. On the iPhone it folds.
struct TripPart<Content: View>: View {
    let name: String
    let id: String
    var fact: String?
    var link: String?
    var open: (() -> Void)?
    @ViewBuilder let content: () -> Content
    @Environment(\.horizontalSizeClass) private var across

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if Device.isPhonePage(across) {
                PhoneFold(name, page: "trips", id: "trips-\(id)", count: fact, trail: { way }, content: content)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                    if let fact { Text(fact).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit().accessibilityIdentifier("trips-\(id)-fact") }
                    Spacer(minLength: 8)
                    way
                }
                .frame(minHeight: 44)
                Rectangle().fill(Kit.line).frame(height: 1).accessibilityHidden(true)
                content()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trips-\(id)")
    }

    @ViewBuilder private var way: some View {
        if let link, let open {
            Button(action: open) {
                HStack(spacing: 4) {
                    Text(link).lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                }
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("trips-\(id)-go")
        }
    }
}

/// The line between two rows.
struct TripLine: View {
    var body: some View { Rectangle().fill(Kit.line).frame(height: 1).accessibilityHidden(true) }
}
