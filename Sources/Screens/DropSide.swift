import SwiftUI
import ImageIO
import QuickLookThumbnailing
import NexusCore

/// The file he picked in Drop, beside the list or as the iPhone's page (the laptop's DropDetail.tsx): what it looks like, where it could
/// go (the class its name says first), and Copy and Delete. The moves are DropActs', each with Undo.
struct DropSide: View {
    let acts: DropActs
    let row: DropRow

    @Environment(\.space) private var space
    @Environment(\.detailPushed) private var pushed
    @State private var look: UIImage?
    /// "640 by 480"
    @State private var dims: String?

    private var tap: CGFloat { max(44, space.tap) }
    private var opens: Bool { !row.isFolder || row.isBoard }

    var body: some View {
        Detail(row.name, id: row.rel, onClose: { acts.desk.close() }) {
            VStack(alignment: .leading, spacing: 14) {
                Text(facts).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("drop-facts")
                picture
            }
            DetailPart("Where it could go") { places }
        } head: {
            if opens {
                Button { acts.open(row) } label: { Label("Open", systemImage: "arrow.up.forward.square").frame(minHeight: 30) }
                    .softButton()
                    .accessibilityIdentifier("drop-open")
            }
            Spacer(minLength: 8)
            Menu { DropMenu(acts: acts, row: row) } label: {
                Image(systemName: "ellipsis").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
                    .frame(width: tap, height: tap).contentShape(Rectangle())
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("drop-side-more")
        } foot: {
            if row.isImage {
                Button { Task { await copy() } } label: { Label("Copy", systemImage: "doc.on.doc").frame(minHeight: 30) }
                    .softButton()
                    .accessibilityLabel("Copy the picture")
                    .accessibilityIdentifier("drop-copy")
            }
            Button { acts.remove([row]) } label: { Label("Delete", systemImage: "trash").frame(minHeight: 30) }
                .softButton()
                .accessibilityHint("Off Drop on every device, with Undo")
                .accessibilityIdentifier("drop-delete")
        }
        .task(id: row.url) { await load() }
        .modifier(DropQuestions(acts: acts, on: pushed))
    }

    /// "640 by 480, 24 KB, from Duo 2 min ago"
    private var facts: String {
        var parts: [String] = []
        if let dims { parts.append(dims) }
        if let s = row.entry.size { parts.append(ByteCountFormatter.string(fromByteCount: s, countStyle: .file)) }
        let who = row.who
        parts.append("\(parts.isEmpty ? who : who.prefix(1).lowercased() + who.dropFirst()) \(DropRowView.ago(row.at))")
        return parts.joined(separator: ", ")
    }

    // MARK: what it looks like

    private var picture: some View {
        Button { acts.open(row) } label: {
            ZStack {
                RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).fill(Kit.rests)
                if let look {
                    Image(uiImage: look).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                        .padding(10)
                } else {
                    Image(systemName: row.entry.symbol).font(.system(size: 54)).foregroundStyle(row.entry.tint)
                }
            }
            .frame(height: 230)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!opens)
        .accessibilityLabel("Open \(row.name)")
        .accessibilityIdentifier("drop-look")
    }

    private func load() async {
        guard !row.isFolder else { return }
        let u = row.url
        if row.isImage {
            dims = await Task.detached { Self.size(u) }.value
            look = await Task.detached(priority: .userInitiated) { DropRowView.thumbnail(u, side: 1000) }.value
        } else if u.pathExtension.lowercased() == "pdf" {
            look = await Task.detached(priority: .userInitiated) { DropPic.firstPage(u, side: 1000) }.value
        } else {
            // (words, a sheet, a film: iOS's own small picture of it, or none and the symbol stays)
            let ask = QLThumbnailGenerator.Request(fileAt: u, size: CGSize(width: 320, height: 210), scale: 2, representationTypes: .thumbnail)
            look = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: ask).uiImage
        }
    }

    /// a picture's width and height as it is seen (a photo taken upright is stored on its side)
    nonisolated private static func size(_ u: URL) -> String? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let turned: Bool = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return turned ? "\(h) by \(w)" : "\(w) by \(h)"
    }

    // MARK: where it could go

    private var places: some View {
        let guess = acts.guess(row)
        return VStack(spacing: 4) {
            if let guess {
                DropPlaceLine(name: guess.name, dot: acts.store.color(workstream: guess.id)) {
                    Button { acts.keep(row, in: guess.folder, called: guess.name) } label: { word("Put it there") }
                        .mainButton()
                        .accessibilityIdentifier("drop-guess")
                }
            }
            if acts.canSort(row) {
                DropPlaceLine(name: "Where Claude thinks", icon: "sparkles") {
                    Button { acts.sortIt(row) } label: { word("Sort it") }.softButton().tint(Theme.claude)
                        .accessibilityIdentifier("drop-sort-side")
                }
            }
            DropPlaceLine(name: guess == nil ? "A class's folder" : "Another folder", icon: "folder") {
                Menu { DropHomes(acts: acts, row: row) } label: { word("Choose") }.softButton()
                    .accessibilityIdentifier("drop-side-keep")
            }
            if !row.isFolder {
                if acts.desk.canBrain {
                    DropPlaceLine(name: "Brain", icon: "bookmark") {
                        Button { acts.keepInBrain(row) } label: { word("Keep it") }.softButton()
                            .accessibilityIdentifier("drop-brain-btn")
                    }
                }
                DropPlaceLine(name: "A new task", icon: "checklist") {
                    Button { acts.askTask(row) } label: { word("Make it") }.softButton()
                        .accessibilityIdentifier("drop-task-btn")
                }
                if acts.desk.canBank && row.isPaperPhoto {
                    DropPlaceLine(name: "Question bank", icon: "graduationcap") {
                        Button { acts.askBank(row) } label: { word("Add it") }.softButton()
                            .accessibilityIdentifier("drop-bank-btn")
                    }
                }
            }
        }
        .disabled(!acts.canEdit)
    }

    /// (with the button's own padding, 44 points high)
    private func word(_ s: String) -> some View { Text(s).lineLimit(1).frame(minHeight: 30) }

    private func copy() async {
        let u = row.url
        guard let img = await Task.detached(priority: .userInitiated, operation: { UIImage(contentsOfFile: u.path) }).value else {
            acts.store.problem = "That picture could not be copied."
            return
        }
        UIPasteboard.general.image = img
        acts.store.toast = .init(message: "Picture copied")
    }
}

/// One place it could go: its mark, its name, and the button that puts it there.
private struct DropPlaceLine<Press: View>: View {
    let name: String
    var icon: String?
    var dot: Color?
    let press: Press
    @Environment(\.space) private var space

    init(name: String, icon: String? = nil, dot: Color? = nil, @ViewBuilder press: () -> Press) {
        self.name = name
        self.icon = icon
        self.dot = dot
        self.press = press()
    }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon { Image(systemName: icon).foregroundStyle(Kit.muted) } else { Circle().fill(dot ?? Kit.muted).frame(width: 9, height: 9) }
            }
            .frame(width: 22)
            .accessibilityHidden(true)
            Text(name).font(.nx(.subheadline)).foregroundStyle(Kit.ink)
            Spacer(minLength: 8)
            press
        }
        .frame(minHeight: max(48, space.row))
    }
}
