import NexusCore
import SwiftUI

/// A few numbers side by side, as many to a line as fit; a test's mark has its moment under it.
struct ClientFacts: View {
    let facts: [ClientCourse.Fact]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12, alignment: .topLeading)], alignment: .leading, spacing: 10) {
            ForEach(facts) { f in
                VStack(alignment: .leading, spacing: 1) {
                    Text(f.name).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    Text(f.value).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    if !f.more.isEmpty { Text(f.more).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("client-activity-fact")
            }
        }
    }
}

/// What isn't known yet and why, where it would be.
struct ClientKnownLine: View {
    let text: String

    var body: some View {
        Text(text).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("client-activity-known")
    }
}

/// One stretch of time they were there, and what was open and worked on in it.
struct ClientSittingView: View {
    let sitting: ClientActivity.Sitting
    /// the time over the place, not beside it
    let stacked: Bool

    private static let timeWidth: CGFloat = 66

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(sitting.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text(sitting.length).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("client-activity-sitting")
            ForEach(Array(sitting.lines.enumerated()), id: \.offset) { _, l in line(l) }
            if !sitting.passed.isEmpty {
                Text(sitting.passed).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.leading, stacked ? 0 : Self.timeWidth + 8)
            }
        }
    }

    private func line(_ l: ClientActivity.SitLine) -> some View {
        let at = Text(l.at).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        let what = VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(l.name).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                Spacer(minLength: 0)
                Text(l.length).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            if !l.note.isEmpty { Text(l.note).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .padding(.leading, l.sub ? 12 : 0)
        return Group {
            if stacked {
                VStack(alignment: .leading, spacing: 1) { at; what }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    at.lineLimit(1).minimumScaleFactor(0.8).frame(width: Self.timeWidth, alignment: .leading)
                    what
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(l.spoken)
        .accessibilityIdentifier("client-activity-line")
    }
}

/// What they use, or what they did, over the last 14 days: columns where there is room, else rows of two lines.
struct ClientUseTable: View {
    let title: String
    /// the four columns; one without a name isn't there
    let heads: [String]
    /// what more of them are called
    let more: String
    let rows: [ClientActivityLook.Use]
    let wide: Bool
    let id: String

    @State private var every = false
    /// rows shown before the rest is asked for
    private static let few = 8

    private var timed: Bool { !heads[2].isEmpty }

    var body: some View {
        let rest = rows.count - Self.few
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("Last \(ClientActivityLook.days) days").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .padding(.bottom, 4)
            if wide { columns(heads[0], heads[1], heads[2], heads[3]).accessibilityHidden(true) }
            ForEach(every || rest < 2 ? rows : Array(rows.prefix(Self.few))) { r in
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(Kit.line).frame(height: 1)
                    row(r).padding(.vertical, 8)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(r.spoken)
                .accessibilityIdentifier(id)
            }
            if rest >= 2 {
                Button { withAnimation(Kit.spring) { every.toggle() } } label: {
                    Label(every ? "Fewer" : "\(rest) more \(more)", systemImage: every ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.kit).padding(.top, 4).accessibilityIdentifier("\(id)-more")
            }
        }
        .padding(.top, 6)
    }

    @ViewBuilder private func row(_ r: ClientActivityLook.Use) -> some View {
        if wide {
            columns(r.name, r.amount, r.days, r.last, share: r.share)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(r.name).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 0)
                    Text(r.amount).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if timed { Text(r.days) }
                    Spacer(minLength: 0)
                    Text(r.last).multilineTextAlignment(.trailing)
                }
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func columns(_ name: String, _ amount: String, _ days: String, _ last: String, share: Double? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).font(.nx(share == nil ? .footnote : .subheadline)).foregroundStyle(share == nil ? Kit.muted : Kit.ink).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if timed, let share { bar(share) }
                Text(amount)
                Spacer(minLength: 0)
            }
            .frame(width: timed ? 140 : 60, alignment: .leading)
            if timed { Text(days).frame(width: 60, alignment: .leading) }
            Text(last).frame(width: 150, alignment: .leading)
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        .padding(.bottom, share == nil ? 6 : 0)
    }

    private func bar(_ share: Double) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Kit.line).frame(width: 60, height: 4)
            Capsule().fill(Theme.accent).frame(width: 60 * share, height: 4)
        }
    }
}
