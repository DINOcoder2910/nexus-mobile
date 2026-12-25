import NexusCore
import SwiftUI

/// When someone uses the app and how much they do, as on the laptop's Health tab: all of Nexus (the Community's people) or one course,
/// a line in words, a few numbers and the last 14 days, each opening on what they did. NexusCore `ClientActivity` works it all out.
struct ClientActivityView: View {
    let page: ClientPersonPage

    @State private var chosen = ""
    @State private var use: ClientActivity?
    @State private var problem: String?
    @State private var again = false
    @State private var asking = true
    /// goes up with Try again
    @State private var tries = 0
    /// the day that is open
    @State private var open: String?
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
        VStack(alignment: .leading, spacing: 14) {
            Text("Activity").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("client-activity")
            if choices.count > 1 { choice }
            if let course {
                look(ClientActivityLook(ClientActivity(course: course, zone: use?.zone)))
                ClientCourseCard(course: course)
            } else {
                everything
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: "\(page.client.id)/\(page.person.id)/\(tries)") { await ask() }
    }

    /// Side by side where both names fit, else a menu.
    @ViewBuilder private var choice: some View {
        let picker = Picker("Activity in", selection: Binding(get: { on }, set: { chosen = $0; open = nil })) {
            ForEach(choices) { c in Text(c.name).tag(c.id) }
        }
        .accessibilityIdentifier("client-activity-choice")
        if choices.count > 2 || width < 330 || type.isAccessibilitySize {
            picker.pickerStyle(.menu).labelsHidden()
        } else {
            picker.pickerStyle(.segmented)
        }
    }

    @ViewBuilder private var everything: some View {
        if let use { look(ClientActivityLook(use)) }
        if let problem {
            HStack(spacing: 10) {
                Text(problem).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("client-activity-problem")
                if again {
                    Button("Try again") { tries += 1 }.buttonStyle(.kit).disabled(asking).accessibilityIdentifier("client-activity-again")
                }
            }
        } else if use == nil {
            if asking { LoadingNote(what: "Asking your G14", rows: 3) } else { nothing }
        }
    }

    private var nothing: some View {
        Text("Nothing yet. Once \(first)'s Nexus has been open for a while, when they use it shows here.")
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("client-activity-empty")
    }

    private func ask() async {
        guard page.sharesUse else { return }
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

    @ViewBuilder private func look(_ l: ClientActivityLook) -> some View {
        if l.empty {
            nothing
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(l.last).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("client-activity-last")
                if let z = l.zone { Text(z).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12, alignment: .topLeading)], alignment: .leading, spacing: 10) {
                ForEach(l.facts) { f in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.name).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        Text(f.value).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("When").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader).padding(.bottom, 4)
                if !l.hours.isEmpty { hours(l.hours) }
                ForEach(l.rows) { r in day(r) }
            }
        }
    }

    private static let nameWidth: CGFloat = 82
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

    @ViewBuilder private func day(_ r: ClientActivityLook.Row) -> some View {
        if r.used {
            let shown = open == r.id
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(Kit.spring) { open = shown ? nil : r.id } } label: { line(r).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(r.spoken)
                    .accessibilityValue(shown ? "Open" : "Closed")
                    .accessibilityIdentifier("client-activity-day")
                if shown { did(r) }
            }
        } else {
            line(r)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(r.spoken)
        }
    }

    private func line(_ r: ClientActivityLook.Row) -> some View {
        let name = Text(r.name).font(.nx(.footnote)).foregroundStyle(r.used ? Kit.ink : Kit.muted)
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
        VStack(alignment: .leading, spacing: 8) {
            if r.lines.isEmpty { Text("What they did isn't recorded.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            ForEach(r.lines) { l in
                VStack(alignment: .leading, spacing: 1) {
                    Text(l.name).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    Text(l.value).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("client-activity-did")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .padding(.bottom, 8)
    }
}
