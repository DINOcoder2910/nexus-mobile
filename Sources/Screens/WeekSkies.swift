import NexusCore
import SwiftUI

/// The week as seven small skies, Home's own (Dec 23 2026, the laptop's `WeekSkies` in WeeklyReview.tsx): a day gone is a night with
/// what was done as its stars, today is still light with the sun on its path, a day to come is pale. The moon hangs over the day with
/// most done. Since Dec 28 2026 they are one strip across the whole page where seven fit; the iPhone keeps its rows of four and three.
/// Pressing a day lists it under them, each name opening its task; pressing it again puts the list away.
struct WeekSkies: View {
    let days: [DoneStars.Day]
    let best: String?
    /// minutes studied by day
    let studied: [String: Int]
    let now: Int
    let width: CGFloat
    let open: (String) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.space) private var space
    @State private var picked: String?

    /// seven across, or four and three where they would be too thin to read
    private var across: Int { type.isAccessibilitySize ? 2 : width < 560 && !Device.isPhone ? 4 : 7 }

    var body: some View {
        let rows: [[DoneStars.Day]] = stride(from: 0, to: days.count, by: across).map { Array(days[$0..<min($0 + across, days.count)]) }
        let strip: Bool = across == 7
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: strip ? 1 : 9) {
                    ForEach(row) { d in sky(d) }
                    ForEach(0..<(across - row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
                .padding(.horizontal, strip ? 0 : space.colPad)
            }
            if let d = days.first(where: { $0.date == picked }) { detail(d) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-skies")
    }

    private func sky(_ d: DoneStars.Day) -> some View {
        Button {
            withAnimation(still ? nil : Kit.spring) { picked = picked == d.date ? nil : d.date }
        } label: {
            WeekSky(day: d, best: best == d.date, minutes: studied[d.date] ?? 0, now: now, picked: picked == d.date, strip: across == 7, long: width >= 840, small: width < 560)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(d))
        .accessibilityHint(picked == d.date ? "Closes the day" : "Shows what was done")
        .accessibilityAddTraits(picked == d.date ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("review-sky-\(d.date)")
    }

    private func spoken(_ d: DoneStars.Day) -> String {
        let name: String = TodayView.weekday(d.date)
        if d.when == .ahead { return "\(name): still to come" }
        let time: String = TimeWords.dur(studied[d.date] ?? 0)
        return "\(name): \(d.stars.count) done" + (time.isEmpty ? "" : ", \(time) studied") + (best == d.date ? ", the most" : "")
    }

    private func detail(_ d: DoneStars.Day) -> some View {
        let time: String = TimeWords.dur(studied[d.date] ?? 0)
        let planned: [NexusTask] = d.when == .ahead ? store.planning.dayPlan(on: d.date) : []
        let note: String = d.when == .ahead ? "still to come" : "\(d.stars.count) done" + (time.isEmpty ? "" : ", \(time) studied")
        return VStack(alignment: .leading, spacing: 4) {
            SectionHead(title: d.when == .today ? "Today" : TodayView.weekday(d.date), note: note)
            if d.when == .ahead {
                Text(planned.isEmpty ? "Nothing planned yet." : DayWords.plural(planned.count, "task") + " planned: " + DayWords.names(planned.map(\.text), max: 5))
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            } else if d.stars.isEmpty {
                Text("Nothing ticked off.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            } else {
                FlowRow(spacing: 4) { ForEach(d.stars) { s in name(s) } }
            }
        }
        .padding(.horizontal, space.colPad).padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-sky-day")
    }

    private func name(_ s: DoneStars.Star) -> some View {
        Button { open(s.id) } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(store.color(workstream: s.workstream))
                Text(s.title).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
            }
            .padding(.trailing, 12)
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Done: \(s.title)")
        .accessibilityHint("Opens the task")
        .accessibilityIdentifier("done-name")
    }
}

/// One day of the week: its sky and, under it, its name, what was done and the time studied.
private struct WeekSky: View {
    let day: DoneStars.Day
    let best: Bool
    let minutes: Int
    let now: Int
    let picked: Bool
    /// one of seven side by side, edge to edge: no corners of its own
    let strip: Bool
    /// room for the day's whole name
    let long: Bool
    /// seven across an iPhone: lower, its words shorter
    var small = false
    @Environment(\.colorScheme) private var scheme

    private var ahead: Bool { day.when == .ahead }

    var body: some View {
        let hour = DoneStars.hour(day.when, now: now)
        let colours = SkyColours.at(hour, dark: scheme == .dark)
        let ink: Color = ahead ? Kit.muted : colours.words
        VStack(alignment: .leading, spacing: 0) {
            picture(colours, night: hour == .night)
            words(ink)
                .padding(.horizontal, small && strip ? 5 : strip ? 14 : 10).padding(.top, 7).padding(.bottom, strip && !small ? 12 : 9)
                .frame(maxWidth: .infinity, minHeight: small && strip ? 50 : 66, alignment: .topLeading)
                .background(ahead ? Color.clear : colours.ground.opacity(colours.groundShare))
        }
        .coordinateSpace(.named(SkyAir.card))
        .background { back(colours, night: hour == .night) }
        .clipShape(RoundedRectangle(cornerRadius: strip ? 0 : 16, style: .continuous))
        .overlay { if picked { RoundedRectangle(cornerRadius: strip ? 0 : 16, style: .continuous).strokeBorder(ink.opacity(0.8), lineWidth: strip ? 2 : 1.5) } }
        .padding(strip ? 0 : 3)
        // the day with most done wears a gold ring, with its word; in the strip a gold line along its top
        .overlay(alignment: .top) {
            if best && strip { Rectangle().fill(Theme.key).frame(height: 3) }
            if best && !strip { RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(Theme.key, lineWidth: 2) }
        }
        .contentShape(Rectangle())
        .environment(\.colorScheme, hour.dark ? .dark : scheme)
    }

    @ViewBuilder
    private func back(_ colours: SkyColours, night: Bool) -> some View {
        if ahead {
            // a day to come is pale: a breath of the morning over the page
            ZStack {
                Kit.rests
                LinearGradient(colors: [colours.air[0].opacity(0.3), colours.air[2].opacity(0.26)], startPoint: .top, endPoint: .bottom)
            }
        } else {
            SkyBack(colours: colours, stars: night)
        }
    }

    private func picture(_ colours: SkyColours, night: Bool) -> some View {
        let air = DoneStars.air(day.when, best: best, now: now)
        return ZStack {
            SkyAir(at: air.at, night: night, colours: colours, reach: 90, orb: air.orb ? 18 : nil, line: 1.5)
                .opacity(day.when == .gone && !best ? 0.5 : 1)
            SkyDoneStars(stars: day.stars, to: air.to, night: night, size: best ? 14 : 11, press: false)
        }
        .frame(height: small && strip ? 40 : strip ? 76 : 58)
        .padding(.horizontal, small && strip ? 6 : 10).padding(.top, small && strip ? 22 : 34).padding(.bottom, 10)
    }

    private func name(_ ink: Color) -> some View {
        Text(day.when == .today ? "Today" : TodayView.weekday(day.date, short: !long)).font(.nx(.subheadline, .semibold)).foregroundStyle(ink)
    }

    private func words(_ ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            // "most" stands beside the day only where both fit whole: its gold edge and the sentence over the week say it too
            ViewThatFits(in: .horizontal) {
                if best {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        name(ink)
                        Spacer(minLength: 0)
                        Text("most").font(.nx(.caption2, .medium)).foregroundStyle(Theme.key)
                    }
                }
                name(ink)
            }
            if !ahead {
                Text(small && strip ? (day.stars.isEmpty ? "–" : "\(day.stars.count) done") : day.stars.isEmpty ? "Nothing done" : "\(day.stars.count) done").font(.nx(.caption)).foregroundStyle(ink)
                if minutes > 0 { Text(TimeWords.dur(minutes)).font(.nx(.caption2)).foregroundStyle(ink.opacity(0.78)) }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.75)
    }
}
