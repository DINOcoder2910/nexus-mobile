import NexusCore
import SwiftUI

/// The parts a school's page is made of (SchoolPage.swift; the laptop's AppsSchool.tsx, AppsSchoolRounds.tsx): what is left in named
/// groups, the rounds as one small table, and the work he already sent folded under one line.

/// One group of What is left (Write, Do, Tick off): its name and how far it is beside its rows, or over them where there is less room.
struct SchoolGroup<Content: View>: View {
    let label: String
    var note = ""
    let beside: Bool
    /// The row at its foot that adds one.
    var add: (String, () -> Void)?
    @ViewBuilder var content: Content
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            if beside {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) { name; how }
                        .frame(width: 92 * unit, alignment: .leading)
                    rows
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) { name; how }
                rows
            }
        }
    }

    private var name: some View { Text(label).font(.nx(.subheadline, .semibold)) }
    @ViewBuilder private var how: some View {
        if !note.isEmpty { Text(note).font(.nx(.caption)).foregroundStyle(.secondary) }
    }
    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
            if let a = add {
                Button(action: a.1) {
                    Label(a.0, systemImage: "plus").font(.nx(.subheadline)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// The rounds: admit rate and deadline in one small table, the round he applies in marked. A tap opens a round to change; one nothing
/// is known about takes no row and waits under Add a round.
struct SchoolRounds: View {
    let school: School
    let uni: UniSchool?
    var edit: (String) -> Void

    var body: some View {
        let r = SchoolStretch.rounds(school, uni)
        AppsCard {
            HStack {
                SectionTitle(title: "Rounds", count: nil)
                Spacer()
                if !r.rest.isEmpty {
                    Menu {
                        ForEach(r.rest, id: \.self) { k in Button(name(k)) { edit(k) } }
                    } label: { Label("Add a round", systemImage: "plus").font(.nx(.subheadline)).frame(minHeight: 44).contentShape(Rectangle()) }
                    .accessibilityIdentifier("school-round-add")
                }
            }
            if r.shown.isEmpty {
                Text("No rounds known yet.").font(.nx(.subheadline)).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    cells(Text("Round"), Text("Admit rate"), Text("Deadline")).font(.nx(.caption)).foregroundStyle(.secondary).padding(.bottom, 4)
                        .accessibilityHidden(true)
                    ForEach(r.shown, id: \.self) { k in
                        Divider()
                        row(k)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("school-rounds")
    }

    private func name(_ k: String) -> String { SchoolStretch.roundLong[k] ?? school.roundLabel(k) }

    private func cells(_ a: some View, _ b: some View, _ c: some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            a.frame(maxWidth: .infinity, alignment: .leading)
            b.frame(width: 76, alignment: .leading)
            c.frame(width: 88, alignment: .leading)
        }
        .padding(.horizontal, 10)
    }

    private func row(_ k: String) -> some View {
        let info = Apps.roundInfo(school, uni, k)
        let mine = school.applying && school.round == k
        let rate = info?.rate.map(pct), day = info?.dl.map { Days.label($0) }
        let own = school.research.rounds[k]?.label
        return Button { edit(k) } label: {
            cells(
                VStack(alignment: .leading, spacing: 1) {
                    Text(name(k)).font(.nx(.subheadline, mine ? .semibold : .regular))
                    if mine || own != nil {
                        Text([own, mine ? "yours" : nil].compactMap { $0 }.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(mine ? Theme.accent : .secondary)
                    }
                },
                Text(rate ?? "add").font(.nx(.subheadline).monospacedDigit()).foregroundStyle(rate == nil ? .secondary : .primary),
                Text(day ?? "add").font(.nx(.subheadline)).foregroundStyle(day == nil ? .secondary : .primary)
            )
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .background {
                if mine {
                    Theme.accent.opacity(0.10).overlay(alignment: .leading) { Theme.accent.frame(width: 3) }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name(k))\(mine ? ", yours" : ""), admit rate \(rate ?? "not known"), deadline \(day ?? "not known")")
        .accessibilityHint("Opens the round to change it")
        .accessibilityIdentifier("school-round-\(k)")
    }
}

/// Once it is sent, what he wrote and ticked stands under one line that opens.
struct SchoolSent<Content: View>: View {
    let said: String
    @State private var open = false
    @ViewBuilder var content: Content

    var body: some View {
        AppsCard {
            Button { withAnimation(Kit.spring) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) { title; words.lineLimit(1) }
                        VStack(alignment: .leading, spacing: 2) { title; words }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down").font(.nx(.caption, .semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(open ? 180 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "open" : "closed")
            .accessibilityIdentifier("school-sent")
            if open { content }
        }
    }

    private var title: some View { Text("What you sent").font(.nx(.headline)) }
    private var words: some View { Text(said).font(.nx(.caption)).foregroundStyle(.secondary) }
}
