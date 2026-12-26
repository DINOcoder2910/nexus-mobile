import SwiftUI
import NexusCore

/// Which board: a new one here (its name typed), or one he has, this notebook's first (the laptop's board picker, links.tsx).
struct BoardPickSheet: View {
    let title: String
    /// the name of the one that went missing: those called that come first
    let find: String?
    /// this board's notebook
    let here: String
    /// every other board; asked for away from the screen
    let read: @Sendable () -> [Notebook.BoardRef]
    let onNew: ((String) -> Void)?
    let onPick: (String) -> Void
    let onCancel: () -> Void
    @State private var name = ""
    @State private var query = ""
    @State private var boards: [Notebook.BoardRef]?

    private var shown: [Notebook.BoardRef] {
        let q: String = query.trimmingCharacters(in: .whitespaces).lowercased()
        let all: [Notebook.BoardRef] = (boards ?? []).filter { q.isEmpty || $0.path.lowercased().contains(q) }
        func rank(_ b: Notebook.BoardRef) -> Int {
            if let find, b.name.lowercased() == find.lowercased() { return 0 }
            return (b.path as NSString).deletingLastPathComponent == here ? 1 : 2
        }
        return all.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
    private func place(_ b: Notebook.BoardRef) -> String {
        let dir: String = (b.path as NSString).deletingLastPathComponent
        return dir.hasPrefix(BoardFormat.notebooks + "/") ? String(dir.dropFirst(BoardFormat.notebooks.count + 1)) : dir
    }

    var body: some View {
        NavigationStack {
            List {
                if let onNew {
                    Section("A new board in this notebook") {
                        HStack {
                            TextField("Name this board", text: $name)
                                .submitLabel(.done)
                                .onSubmit { onNew(name) }
                                .accessibilityIdentifier("board-new-name")
                            Button("Make it") { onNew(name) }
                                .buttonStyle(.borderless)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("board-new-make")
                        }
                    }
                }
                Section(onNew == nil ? "Your boards" : "One you have") {
                    if boards == nil {
                        ProgressView()
                    } else if shown.isEmpty {
                        Text(query.isEmpty ? "No other boards yet." : "Nothing matches “\(query)”.").foregroundStyle(.secondary)
                    }
                    ForEach(shown.prefix(400)) { b in
                        Button { onPick(b.path) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.name).foregroundStyle(.primary).lineLimit(2)
                                Text(place(b)).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("board-pick-" + b.name)
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a board")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) } }
        }
        .task {
            let read = read
            boards = await Task.detached(priority: .userInitiated) { read() }.value
        }
    }
}
