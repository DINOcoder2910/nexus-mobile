import SwiftUI
import NexusCore

// What the View map and the Flow map share: a picked row or suggestion, their rows and headings, and the one button for their filters.

/// What is picked on a map: one of its rows, or a suggestion under it.
enum MapPick: Hashable { case row(String), idea(String) }

enum GuideFile {
    /// a file of Resources/Tools/guide, "" when it isn't there
    static func text(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Tools/guide") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }
}

/// Reads Roadmap's rows as a map opens, so its suggestions say where they stand now (NexusCore MapStatus).
struct MapRoadmapRows: ViewModifier {
    @Binding var rows: [Idea]?
    @Environment(NexusStore.self) private var store

    func body(content: Content) -> some View {
        content.task {
            let file = store.folder.appendingPathComponent(Ideas.file)
            let parsed: Ideas.Parsed = await Task.detached(priority: .utility) { Ideas.parse(try? FolderAccess.read(file)) }.value
            rows = parsed.items
        }
    }
}

/// Scrolls a map's list to `goTo` once its rows are there, and says it did.
struct MapScroll: ViewModifier {
    @Binding var goTo: String?
    let anchor: UnitPoint
    let proxy: ScrollViewProxy

    func body(content: Content) -> some View {
        content.task(id: goTo) {
            guard let id = goTo else { return }
            // (after a new filter's own jump to the top; twice, as a lazy list only guesses how far a row it hasn't drawn is)
            for wait in [250, 150] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled else { return }
                proxy.scrollTo(id, anchor: anchor)
            }
            goTo = nil
        }
    }
}

/// A group's name over its rows, with how many there are.
struct MapHead: View {
    let name: String
    var count: Int?
    @Environment(\.space) private var space

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            if let count { Text("\(count)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, space.colPad)
        .padding(.top, space.partGap).padding(.bottom, 6)
    }
}

/// One line of a map: its name, the way in or where it lands beside it (under it on an iPhone and at the largest text), and a mark.
struct MapRow<Lead: View>: View {
    let title: String
    var words = ""
    /// a chevron before the words: that is where it goes
    var arrow = false
    var mark: String?
    /// the mark waits on him
    var waits = false
    let on: Bool
    let id: String
    let go: () -> Void
    @ViewBuilder let lead: Lead

    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.horizontalSizeClass) private var across

    private var stacked: Bool { Device.isPhone || across == .compact || type.isAccessibilitySize }

    var body: some View {
        Button(action: go) {
            HStack(spacing: 12) {
                lead
                if stacked {
                    VStack(alignment: .leading, spacing: 2) { name.lineLimit(2); beside; marked }
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    name.lineLimit(words.isEmpty ? 2 : 1).frame(maxWidth: .infinity, alignment: .leading)
                    beside
                    marked.multilineTextAlignment(.trailing)
                }
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: stacked && !(words.isEmpty && mark == nil) ? space.row2 : max(space.row, space.tap), alignment: .leading)
            .background(on ? Kit.selected : .clear)
            .overlay(alignment: .bottom) { Kit.line.frame(height: 1).padding(.leading, space.colPad) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var name: some View {
        Text(title).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
    }
    @ViewBuilder private var beside: some View {
        if !words.isEmpty {
            HStack(spacing: stacked ? 6 : 12) {
                if arrow { Image(systemName: "chevron.right").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted).accessibilityHidden(true) }
                Text(words).font(.nx(stacked ? .footnote : .subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    @ViewBuilder private var marked: some View {
        if let mark { Text(mark).font(.nx(.footnote)).foregroundStyle(waits ? Theme.soon : Kit.muted) }
    }
}

/// A map's one button in the bar: the device and which rows show, said beside it where there is room.
struct MapFilterMenu<Items: View>: View {
    let words: String
    /// something is narrowed: the icon fills
    let on: Bool
    let id: String
    @ViewBuilder let items: Items
    @Environment(\.horizontalSizeClass) private var across

    var body: some View {
        Menu { items } label: {
            if Device.isPhone || across == .compact {
                Image(systemName: on ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            } else {
                HStack(spacing: 5) {
                    Text(words).font(.nx(.subheadline))
                    Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
                }
            }
        }
        .accessibilityLabel("Show: \(words)")
        .accessibilityIdentifier(id)
    }
}

/// The quiet line that ends a map, or says it has nothing.
struct MapNote: View {
    let words: String
    let id: String
    @Environment(\.space) private var space

    var body: some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, space.colPad).padding(.vertical, space.partGap)
            .accessibilityIdentifier(id)
    }
}
