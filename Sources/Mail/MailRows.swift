import NexusCore
import SwiftUI

/// One conversation in Mail's list (Dec 28 2026, the laptop's row): who and when, then the subject and at most one label (NexusCore
/// `MailBox.mark`). With no label Claude's line on it, or its first words, stands after the subject, but not in Compact. Unread is a dot
/// and heavier words.
struct MailRowView: View {
    let row: MailBox.Row
    let read: MailBox.Read?
    let mark: MailBox.Mark?
    let on: Bool

    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(row.unread ? Theme.accent : Color.clear).frame(width: 8, height: 8)
                    .accessibilityLabel("Unread").accessibilityHidden(!row.unread)
                MailAvatar(name: row.from, size: space.compact ? 28 : 32)
            }
            VStack(alignment: .leading, spacing: 2) {
                who
                about
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
        .background(on ? Kit.selected : Color.clear, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    private var who: some View {
        HStack(spacing: 6) {
            Text(row.from).font(.nx(.subheadline, row.unread ? .semibold : .medium)).foregroundStyle(Kit.ink).lineLimit(1)
            Spacer(minLength: 4)
            if row.count > 1 {
                Text("\(row.count)").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
                    .padding(.horizontal, 6).padding(.vertical, 1).background(Kit.hover, in: Capsule())
            }
            if row.starred { Image(systemName: "star.fill").font(.nx(.caption2)).foregroundStyle(Theme.key).accessibilityLabel("Starred") }
            when
        }
    }

    @ViewBuilder private var when: some View {
        if let until = row.until {
            Label((row.nudge ? "If no reply · " : "") + MailTimes.label(until, now: Date()), systemImage: row.nudge ? "bell" : "clock")
                .font(.nx(.caption, .medium)).foregroundStyle(Theme.accent)
                .labelStyle(.titleAndIcon).lineLimit(1).layoutPriority(1).accessibilityIdentifier("mail-row-until")
        } else {
            Text(MailBox.when(row.at, now: Date())).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1).layoutPriority(1)
        }
    }

    private var about: some View {
        // (at the largest text the label goes under the subject: beside it there would be room for a letter or two)
        let across = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return across {
            Text(row.subject.isEmpty ? "(no subject)" : row.subject).font(.nx(.subheadline))
                .foregroundStyle(row.unread ? Kit.ink : Kit.muted).lineLimit(1)
                .layoutPriority(mark == nil ? 1 : 0)
            if let mark {
                Spacer(minLength: 0)
                Text(mark.word).font(.nx(.footnote)).foregroundStyle(Self.tint(mark.kind)).lineLimit(1).layoutPriority(1)
                    .accessibilityIdentifier("mail-row-mark")
            } else if !space.compact {
                let summary = read?.summary ?? ""
                let line = summary.isEmpty ? row.snippet : MailNeeds.friendly(summary)
                if !line.isEmpty {
                    Text(line).font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1).accessibilityIdentifier("mail-row-summary")
                }
            }
        }
    }

    private static func tint(_ k: MailBox.Mark.Kind) -> Color {
        switch k {
        case .reply, .add: return Theme.claude
        case .due: return Theme.soon
        case .wait, .own: return Kit.muted
        }
    }
}

/// Mail's lists as the page's left column: the Inbox with Claude's lists, the places, People, the saved searches, his labels. Where the
/// column has no room the same lists are the menu over the mail (MailListsMenu).
struct MailLists: View {
    let views: [MailBox.ViewItem]
    /// the list that shows ("" in a search)
    let view: String
    let saved: [MailSearches.Saved]
    let searched: String
    let go: (String) -> Void
    let run: (String) -> Void

    @Environment(\.space) private var space

    var body: some View {
        let groups = MailBox.groups(views)
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                ForEach(groups.indices.dropLast(), id: \.self) { i in group(groups[i]) }
                if !saved.isEmpty { searches }
                if let labels = groups.last, !labels.isEmpty {
                    VStack(alignment: .leading, spacing: 1) {
                        name("Labels")
                        group(labels)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-lists")
    }

    private func name(_ words: String) -> some View {
        Text(words).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
            .padding(.horizontal, 10).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func group(_ items: [MailBox.ViewItem]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(items) { v in
                Button { go(v.id) } label: { face(v.label, v.icon, count: v.count, on: v.id == view, claude: v.duet) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(v.id == view ? .isSelected : [])
                    .accessibilityIdentifier("mail-view-\(v.id.replacingOccurrences(of: ":", with: "-"))")
            }
        }
    }

    private var searches: some View {
        VStack(alignment: .leading, spacing: 1) {
            name("Saved searches")
            ForEach(saved) { s in
                Button { run(s.q) } label: { face(s.name, "bookmark", count: 0, on: searched == s.q, claude: false) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(searched == s.q ? .isSelected : [])
                    .accessibilityIdentifier("mail-saved")
            }
        }
    }

    private func face(_ label: String, _ icon: String, count: Int, on: Bool, claude: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.nx(.footnote, .medium)).foregroundStyle(claude ? Theme.claude : on ? Kit.ink : Kit.muted)
                .frame(minWidth: 18)
            Text(label).font(.nx(.subheadline, on ? .medium : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if count > 0 {
                Text("\(count)").font(.nx(.caption, .medium)).foregroundStyle(claude ? Theme.claude : Kit.muted).monospacedDigit()
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: max(space.tap, space.row - 6), alignment: .leading)
        .background(on ? Kit.selected : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
        .hoverEffect()
    }
}
