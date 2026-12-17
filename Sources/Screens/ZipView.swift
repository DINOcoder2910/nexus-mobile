import SwiftUI
import NexusCore

/// A .zip opened from Files, like a folder (the laptop's Files ZipView.tsx): what it holds, folders first with what is inside
/// them indented, each file's size, without unpacking it (NexusCore `ZipFile`). **Unpack here** makes it a real folder beside the
/// zip (Undo in the bar puts that folder in the bin); tapping a file unpacks the zip and opens that file.
struct ZipView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let url: URL
    /// the zip's path in the data folder
    let rel: String
    /// after unpacking: the folder made and, when a file was tapped, that file (both relative to the data folder)
    var unpacked: (_ folder: String, _ open: String?) -> Void

    @State private var items: [ZipFile.Item] = []
    @State private var total: UInt64 = 0
    @State private var failure: String?
    @State private var shut: Set<String> = []

    private var files: Int { items.filter { !$0.isFolder }.count }
    private var locked: Bool { items.contains { $0.locked } }
    private var shown: [ZipFile.Item] {
        items.filter { item in
            var p = ZipFile.parent(item.path)
            while !p.isEmpty { if shut.contains(p) { return false }; p = ZipFile.parent(p) }
            return true
        }
    }
    private func size(_ n: UInt64) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }

    var body: some View {
        List {
            if let failure {
                Text("This zip can’t be read: \(failure).").foregroundStyle(.secondary).accessibilityIdentifier("zip-error")
            } else {
                Section {
                    ForEach(shown, id: \.path) { item in
                        Button { tap(item) } label: { row(item) }
                            .buttonStyle(.plain)
                            .disabled(item.locked)
                            .accessibilityIdentifier("zip-row-\(item.path)")
                    }
                } header: {
                    Text("\(files) file\(files == 1 ? "" : "s") inside, \(size(total)) unpacked")
                        .accessibilityIdentifier("zip-sum")
                } footer: {
                    Text(locked ? "Some files are locked with a password: share it to an app that can unpack it."
                                : "Tap a file to unpack the zip and open it.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle((rel as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
                Button("Unpack here") { unpack(open: nil) }
                    .disabled(failure != nil || locked || store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("zip-unpack")
            }
        }
        .task(id: url) { load() }
    }

    private func row(_ item: ZipFile.Item) -> some View {
        HStack(spacing: 10) {
            if item.isFolder {
                Image(systemName: "chevron.right").font(.nx(.caption)).foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(shut.contains(item.path) ? 0 : 90))
            }
            Image(systemName: item.isFolder ? "folder" : item.locked ? "lock" : symbol(item.name))
                .foregroundStyle(item.isFolder ? Color.secondary : Theme.accent)
                .frame(width: 22)
            Text(item.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if !item.isFolder { Text(size(item.size)).font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit() }
        }
        .padding(.leading, indent(item))
        .contentShape(Rectangle())
    }

    /// a level in per folder it is in; a file sits where a folder's name starts (past the chevron)
    private func indent(_ item: ZipFile.Item) -> CGFloat {
        let level: CGFloat = CGFloat(item.depth) * 18
        let chevron: CGFloat = item.isFolder ? 0 : 18
        return level + chevron
    }

    private func symbol(_ name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "pdf": return "doc.richtext"
        case "png", "jpg", "jpeg", "heic", "gif", "webp": return "photo"
        case "mp3", "m4a", "wav": return "waveform"
        case "mp4", "mov": return "film"
        case "zip": return "doc.zipper"
        default: return "doc.text"
        }
    }

    private func load() {
        do {
            let (list, sum) = try ZipFile.items(of: url)
            items = list; total = sum; failure = nil
            // a big zip starts with its folders folded, a small one open
            shut = list.count > 60 ? Set(list.filter(\.isFolder).map(\.path)) : []
        } catch { failure = "\(error)" }
    }

    private func tap(_ item: ZipFile.Item) {
        if item.isFolder {
            if shut.contains(item.path) { shut.remove(item.path) } else { shut.insert(item.path) }
        } else {
            unpack(open: item.path)
        }
    }

    private func unpack(open: String?) {
        do {
            let made = try ZipFile.unpack(url)
            let dir = (rel as NSString).deletingLastPathComponent
            let folder = dir.isEmpty ? made.lastPathComponent : dir + "/" + made.lastPathComponent
            dismiss()
            unpacked(folder, open.map { folder + "/" + $0 })
        } catch { store.problem = "It couldn’t be unpacked: \(error)" }
    }
}
