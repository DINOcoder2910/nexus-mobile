import SwiftUI
import NexusCore

/// A quiet button's or a choice's words, tall enough to press in either spacing (the system's own button adds 14).
extension View {
    func inboxTap(_ space: LayoutSpace) -> some View { frame(minHeight: max(space.tap - 14, 18)) }
}

/// A place as the Inbox names it: its dot and its name.
struct InboxPlace: View {
    @Environment(NexusStore.self) private var store
    let place: Workstream

    var body: some View {
        HStack(spacing: 6) {
            SubjectDot(color: store.color(workstream: place.id))
            Text(place.name).lineLimit(1)
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
    }
}

/// A heading over a kind of thing, with how many.
struct InboxHeading: View {
    let title: String
    let count: Int
    @Environment(\.space) private var space

    var body: some View {
        SectionTitle(title: title, count: count)
            .frame(maxWidth: .infinity, minHeight: space.row, alignment: .leading)
            .padding(.horizontal, space.colPad)
            .background(Kit.page)
            .listRowInsets(EdgeInsets())
    }
}

/// A task to place: the app's one task row with the Inbox's quiet line under the name, and at its right the best guess and one button.
struct InboxTaskLine: View {
    let t: InboxTask
    let today: String
    /// no room for the place beside the name: it goes under it
    let narrow: Bool
    /// skipped, or on today already: said in place of the quiet line
    let said: String?
    /// what a held row offers besides the task's own menu
    let more: AnyView
    let pick: () -> Void
    let file: () -> Void
    /// no guess: choose one at the side
    let place: () -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        TaskRow(task: t.task, showWorkstream: false, onTap: pick, tickId: "inbox-tick", after: AnyView(end), under: AnyView(quiet), menuMore: more,
                swipes: .none, testId: "inbox-row")
            .padding(.horizontal, space.colPad)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: pick)
    }

    private var quiet: some View {
        let words = said ?? InboxQueue.quietWords(t.row, today: today)
        return HStack(spacing: 10) {
            if narrow, let w = t.guess { InboxPlace(place: w).layoutPriority(1) }
            Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                .accessibilityIdentifier(InboxQueue.quietLine(t.row, today: today).old && said == nil ? "inbox-old" : "inbox-quiet")
        }
    }

    private var end: some View {
        HStack(spacing: 12) {
            if let w = t.guess {
                if !narrow { InboxPlace(place: w).frame(maxWidth: 200, alignment: .trailing) }
                Button(action: file) { Text("File").inboxTap(space) }
                    .softButton()
                    .accessibilityLabel("File in \(w.name)")
                    .accessibilityIdentifier("inbox-file")
            } else {
                Button(action: place) {
                    Text("Pick a place").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        .frame(minHeight: space.tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverEffect()
                .accessibilityIdentifier("inbox-place-it")
            }
        }
        .fixedSize(horizontal: narrow, vertical: false)
        .disabled(!store.canEdit(t.task))
    }
}

/// Pick several: the task with a mark that says whether it is taken.
struct InboxPickLine: View {
    let t: InboxTask
    let today: String
    let taken: Bool
    let toggle: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: FramedLine.gap) {
                Image(systemName: taken ? "checkmark.circle.fill" : "circle").font(.nx(.title3))
                    .foregroundStyle(taken ? Theme.accent : Kit.faint).frame(width: FramedLine.mark)
                InboxWords(name: t.task.text, quiet: InboxQueue.quietWords(t.row, today: today))
                if let w = t.guess { InboxPlace(place: w).frame(maxWidth: 150, alignment: .trailing) }
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(taken ? .isSelected : [])
        .accessibilityIdentifier("inbox-pick-\(t.id)")
    }
}

/// A name and, under it, the one quiet line.
struct InboxWords: View {
    let name: String
    let quiet: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.nx(size: 15.5, .regular)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
            if !quiet.isEmpty { Text(quiet).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A date, a recording or a file: the same row for each. `act` is its one button (Add, Review, File).
struct InboxThingLine<Act: View>: View {
    let icon: String
    let name: String
    let quiet: String
    var place: Workstream? = nil
    let narrow: Bool
    let picked: Bool
    let testId: String
    let pick: () -> Void
    @ViewBuilder let act: Act
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: 12) {
            Button(action: pick) {
                HStack(spacing: FramedLine.gap) {
                    Image(systemName: icon).font(.nx(.callout)).foregroundStyle(Kit.muted).frame(width: FramedLine.mark).accessibilityHidden(true)
                    InboxWords(name: name, quiet: narrow ? [place?.name, quiet].compactMap { $0 }.joined(separator: ", ") : quiet)
                    if !narrow, let place { InboxPlace(place: place).frame(maxWidth: 200, alignment: .trailing) }
                }
                .padding(.vertical, 6)
                .frame(minHeight: space.row2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(picked ? .isSelected : [])
            .accessibilityIdentifier(testId)
            act
        }
        .padding(.horizontal, space.colPad)
    }
}
