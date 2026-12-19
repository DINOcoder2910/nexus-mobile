import SwiftUI

/// A picture found by what is in it (Dec 17 2026, Roadmap i6517sg3), shown small where a ⌘K row shows its icon. Read shrunk
/// straight from the file off the main thread (DropRowView.thumbnail), so a big photo never costs the box any speed.
struct FoundPicture: View {
    let path: String
    let root: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Kit.paper)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
        }
        .frame(width: 26, height: 26)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .accessibilityIdentifier("found-pic")
        .task(id: path) {
            let u = root.appendingPathComponent(path)
            image = await Task.detached(priority: .userInitiated) { DropRowView.thumbnail(u) }.value
        }
    }
}
