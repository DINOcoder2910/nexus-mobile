import SwiftUI
import NexusCore

// The small pieces of a class's Study page (Dec 28 2026, the laptop's studyhome.css): a part's heading, its rows, and the buttons in a line.

/// A part's heading: its name, a quiet word beside it, and what to do about it at the right.
struct StudyHead<Acts: View>: View {
    let title: String
    var note = ""
    @ViewBuilder let acts: Acts

    init(title: String, note: String = "", @ViewBuilder acts: () -> Acts) {
        self.title = title
        self.note = note
        self.acts = acts()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.nx(.headline)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            if !note.isEmpty { Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
            Spacer(minLength: 4)
            acts
        }
        .frame(minHeight: 32)
    }
}

extension StudyHead where Acts == EmptyView {
    init(title: String, note: String = "") { self.init(title: title, note: note) { EmptyView() } }
}

/// A row on the page: the whole width takes the press.
struct StudyRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: ButtonStyle.Configuration
        @Environment(\.space) private var space
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .labelStyle(StudyRowLabel())
                .font(.nx(.callout))
                .foregroundStyle(enabled ? Kit.ink : Kit.faint)
                .multilineTextAlignment(.leading)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: max(space.row, space.tap), alignment: .leading)
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}

private struct StudyRowLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.foregroundStyle(Theme.accent).frame(width: 24)
            configuration.title
        }
    }
}

/// A tool or a small thing to do, in a line of them; `plain` has no wash.
struct StudyChipStyle: ButtonStyle {
    var plain = false
    var claude = false
    func makeBody(configuration: Configuration) -> some View { Chip(configuration: configuration, plain: plain, claude: claude) }

    private struct Chip: View {
        let configuration: ButtonStyle.Configuration
        let plain: Bool
        let claude: Bool
        @Environment(\.space) private var space
        @Environment(\.isEnabled) private var enabled

        private var ink: Color { claude ? Theme.claude : enabled ? Kit.ink : Kit.faint }
        private var wash: Color { claude ? Theme.claudeTint : plain ? .clear : Kit.hover }

        var body: some View {
            configuration.label
                .labelStyle(StudyChipLabel(quiet: plain || claude))
                .font(.nx(.subheadline, .medium))
                .foregroundStyle(ink)
                .lineLimit(1)
                .padding(.horizontal, plain ? 8 : 12)
                .frame(minHeight: max(space.tap, 34))
                .background(wash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}

private struct StudyChipLabel: LabelStyle {
    let quiet: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            if quiet { configuration.icon.imageScale(.small) } else { configuration.icon.imageScale(.small).foregroundStyle(Theme.accent) }
            configuration.title
        }
    }
}

/// How far a unit is covered, as the units column marks it: full, half, or a ring.
struct StudyMark: View {
    let status: String

    var body: some View {
        ZStack {
            switch status {
            case "done":
                Circle().fill(Theme.accent)
            case "partial":
                Circle().strokeBorder(Theme.soon, lineWidth: 1.6)
                Circle().trim(from: 0.25, to: 0.75).fill(Theme.soon).padding(1)
            default:
                Circle().strokeBorder(Kit.faint, lineWidth: 1.6)
            }
        }
        .frame(width: 13, height: 13)
        .accessibilityHidden(true)
    }
}
