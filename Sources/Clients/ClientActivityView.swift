import NexusCore
import SwiftUI

/// When someone uses the app and how much they do, as on the laptop's Health tab: all of Nexus (the Community's people) or one course,
/// a line in words, a few numbers, the last 14 days (and earlier ones), each opening on its sittings, then what they use and what they did. A
/// course has its card first. What isn't known yet is one quiet line. NexusCore `ClientActivity` works it all out.
struct ClientActivityView: View {
    let page: ClientPersonPage
    /// what the side it was opened from was just told, so the G14 isn't asked twice
    var known: ClientUse.Answer?

    @State private var chosen = ""
    @State private var use: JSONValue?
    @State private var problem: String?
    @State private var again = false
    @State private var asking = true
    /// goes up with Try again
    @State private var tries = 0
    /// the days he opened or closed; the newest used one starts open
    @State private var open: [String: Bool] = [:]
    /// how many days, 14 more a press
    @State private var shown = ClientActivityLook.days
    @State private var width: CGFloat = 360
    @Environment(\.dynamicTypeSize) private var type

    private struct Choice: Identifiable {
        var id: String
        var name: String
    }

    private var choices: [Choice] {
        var all: [Choice] = page.sharesUse ? [Choice(id: ClientActivity.everything, name: "All of Nexus")] : []
        for c in page.courses { all.append(Choice(id: c.id, name: c.name)) }
        return all
    }
    private var on: String { choices.contains { $0.id == chosen } ? chosen : choices.first?.id ?? "" }
    private var course: ClientCourse? { page.courses.first { $0.id == on } }
    private var first: String { page.person.name.split(separator: " ").first.map { String($0) } ?? page.person.name }
    /// the day's name and total over its track, not beside it
    private var stacked: Bool { width < 290 || type.isAccessibilitySize }

    var body: some View {
        // (their days are read once for all that is drawn from them)
        let all = ClientActivity(hub: use, courses: page.courses)
        let them = ClientActivity.Them(page, zone: all.zone)
        VStack(alignment: .leading, spacing: 14) {
            Text("Activity").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("client-activity")
            if choices.count > 1 { choice }
            if let course {
                ClientCourseCard(course: course, look: ClientCourseLook(course, them)).id(course.id)
                let days = ClientActivityLook(ClientActivity(course: course, zone: all.zone), shown: shown)
                if !days.empty { look(days) }
            } else {
                everything(all, them)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: "\(page.client.id)/\(page.person.id)/\(tries)") { await ask() }
    }

    /// Side by side where both names fit, else a menu.
    @ViewBuilder private var choice: some View {
        let picker = Picker("Activity in", selection: Binding(get: { on }, set: { chosen = $0; open = [:]; shown = ClientActivityLook.days })) {
            ForEach(choices) { c in Text(c.name).tag(c.id) }
        }
        .accessibilityIdentifier("client-activity-choice")
        if choices.count > 2 || width < 330 || type.isAccessibilitySize {
            picker.pickerStyle(.menu).labelsHidden()
        } else {
            picker.pickerStyle(.segmented)
        }
    }

    @ViewBuilder private func everything(_ all: ClientActivity, _ them: ClientActivity.Them) -> some View {
        if let problem {
            HStack(spacing: 10) {
                Text(problem).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("client-activity-problem")
                if again {
                    Button("Try again") { tries += 1 }.buttonStyle(.kit).disabled(asking).accessibilityIdentifier("client-activity-again")
                }
            }
        }
        if use == nil, problem == nil, asking {
            LoadingNote(what: "Asking your G14", rows: 3)
        } else {
            let days = ClientActivityLook(all, shown: shown)
            // (the G14 away is said by itself: nothing is missing until it has been read)
            let away = problem != nil && use == nil
            let missing: String? = away ? "" : them.line(all, page.courses)
            if !days.empty {
                look(days, missing: missing)
            } else if let missing {
                if !missing.isEmpty { ClientKnownLine(text: missing) }
            } else {
                nothing
            }
        }
    }

    private var nothing: some View {
        Text("Nothing yet. Once \(first)'s Nexus has been open for a while, when they use it shows here.")
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("client-activity-empty")
    }

    private func ask() async {
        guard page.sharesUse else { return }
        if tries == 0, let known {
            (use, problem, again, asking) = (known.use, known.problem, known.again, false)
            return
        }
        asking = true
        if tries == 0 {
            use = ClientUse.kept(page.client.id, page.person.id)
            problem = nil
        }
        let got = await ClientUse.ask(page)
        guard !Task.isCancelled else { return }
        (use, problem, again, asking) = (got.use, got.problem, got.again, false)
    }

    // MARK: one of them

    @ViewBuilder private func look(_ l: ClientActivityLook, missing: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l.last).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("client-activity-last")
            if let z = l.zone { Text(z).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        ClientFacts(facts: l.facts)
        if let missing, !missing.isEmpty { ClientKnownLine(text: missing) }
        VStack(alignment: .leading, spacing: 0) {
            Text("When").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader).padding(.bottom, 4)
            if !l.hours.isEmpty { hours(l.hours) }
            ForEach(l.rows) { r in day(r, newest: r.id == l.newest) }
            if l.earlier {
                Button { withAnimation(Kit.spring) { shown += ClientActivityLook.days } } label: { Label("Earlier days", systemImage: "chevron.down") }
                    .buttonStyle(.kit).padding(.top, 8).accessibilityIdentifier("client-activity-earlier")
            }
        }
        if !l.places.isEmpty {
            ClientUseTable(title: "What they use", heads: ["Place", "Time", "Used on", "Last used"], more: "places", rows: l.places, wide: wide, id: "client-activity-place")
        }
        if !l.did.isEmpty {
            ClientUseTable(title: "What they did", heads: ["Action", "Times", "", "Last time"], more: "things", rows: l.did, wide: wide, id: "client-activity-action")
        }
    }

    /// room for columns, not only for rows of two lines
    private var wide: Bool { width >= 520 && !type.isAccessibilitySize }

    private static let nameWidth: CGFloat = 96
    private static let totalWidth: CGFloat = 58

    private func hours(_ all: [ClientActivityLook.Hour]) -> some View {
        HStack(spacing: 8) {
            if !stacked { Color.clear.frame(width: Self.nameWidth, height: 1) }
            GeometryReader { g in
                // every other one where they would run into each other
                let every = g.size.width / CGFloat(all.count) < 38 ? 2 : 1
                ForEach(Array(all.enumerated()), id: \.element.id) { i, h in
                    if type.isAccessibilitySize ? i == 0 : i % every == 0 {
                        Text(h.name).font(.nx(.caption2)).foregroundStyle(Kit.muted).fixedSize()
                            .alignmentGuide(.leading) { d in h.at == 0 ? 0 : h.at == 1 ? d.width : d.width / 2 }
                            .frame(width: 0, alignment: .leading)
                            .offset(x: g.size.width * h.at)
                    }
                }
            }
            .frame(height: type.isAccessibilitySize ? 34 : 18)
            if !stacked { Color.clear.frame(width: Self.totalWidth, height: 1) }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func day(_ r: ClientActivityLook.Row, newest: Bool) -> some View {
        if r.used {
            let shown = open[r.id] ?? newest
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(Kit.spring) { open[r.id] = !shown } } label: { line(r, shown).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(r.spoken)
                    .accessibilityValue(shown ? "Open" : "Closed")
                    .accessibilityIdentifier("client-activity-day")
                if shown { did(r) }
            }
        } else {
            line(r, false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(r.spoken)
        }
    }

    private func line(_ r: ClientActivityLook.Row, _ open: Bool) -> some View {
        let name = HStack(spacing: 4) {
            Image(systemName: open ? "chevron.down" : "chevron.right").font(.nx(.caption2)).foregroundStyle(Kit.muted).opacity(r.used ? 1 : 0).frame(width: 10)
            Text(r.name).font(.nx(.footnote)).foregroundStyle(r.used ? Kit.ink : Kit.muted)
        }
        let total = Text(r.total).font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink)
        return Group {
            if stacked {
                VStack(alignment: .leading, spacing: 4) {
                    HStack { name; Spacer(minLength: 8); total }
                    track(r)
                }
            } else {
                HStack(spacing: 8) {
                    name.lineLimit(1).minimumScaleFactor(0.8).frame(width: Self.nameWidth, alignment: .leading)
                    track(r)
                    total.lineLimit(1).minimumScaleFactor(0.8).frame(width: Self.totalWidth, alignment: .trailing)
                }
            }
        }
        .padding(.vertical, stacked ? 6 : 4)
        .frame(minHeight: r.used ? 36 : 26)
    }

    @ViewBuilder private func track(_ r: ClientActivityLook.Row) -> some View {
        if r.noTimes {
            Text("time of day not recorded").font(.nx(.caption)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Kit.line).frame(height: r.used ? 10 : 2)
                    ForEach(Array(r.bars.enumerated()), id: \.offset) { _, b in
                        // a minute still shows, and stays on the track
                        let wide = max(4, g.size.width * b.width)
                        Capsule().fill(Theme.accent).frame(width: wide, height: 10)
                            .offset(x: min(g.size.width * b.start, max(0, g.size.width - wide)))
                    }
                }
                .frame(height: 10)
            }
            .frame(height: 10)
        }
    }

    private func did(_ r: ClientActivityLook.Row) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(r.sittings.enumerated()), id: \.offset) { _, s in ClientSittingView(sitting: s, stacked: stacked) }
            if r.sittings.isEmpty, !r.times.isEmpty { Text(r.times).font(.nx(.subheadline)).foregroundStyle(Kit.ink) }
            if r.sittings.isEmpty, r.groups.isEmpty { Text("What they did that day wasn't recorded.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            ForEach(Array(r.groups.enumerated()), id: \.offset) { _, g in totals(g) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .padding(.bottom, 8)
    }

    private func totals(_ g: ClientActivity.Group) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(g.title).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
            ForEach(g.lines) { l in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(l.name).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 0)
                    if !l.value.isEmpty { Text(l.value).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.trailing) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("client-activity-did")
            }
        }
    }
}
