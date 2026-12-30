import SwiftUI
import PhotosUI
import QuickLook
import NexusCore

/// The photos of a project's log (a build's Log in the Workshop, the project's own page; the laptop's LogPhotos and Thumbs in
/// desktop/src/screens/Project.tsx): small on their entry, all of them over time on one strip, whole when pressed.

/// One small photo, or its sign while the file is still on its way here.
private struct LogPhoto: View {
    let url: URL
    let side: CGFloat
    var body: some View {
        StudioStill(url: url, fill: true, most: 360, coming: nil)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// An entry's photos, under its words. A press opens one full size, with the entry's others a swipe away.
struct LogThumbs: View {
    @Environment(NexusStore.self) private var store
    let photos: [String]
    let of: String
    @State private var shown: URL?

    var body: some View {
        let urls = photos.map { store.folder.appendingPathComponent($0) }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(urls.enumerated()), id: \.offset) { i, u in
                    Button { shown = u } label: { LogPhoto(url: u, side: 64) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(urls.count > 1 ? "Photo \(i + 1) of \(of)" : "Photo of \(of)")
                        .accessibilityIdentifier("log-photo")
                }
            }
        }
        .quickLookPreview($shown, in: urls)
    }
}

/// The thing over time: every photo of the log on one strip, the oldest first and the newest in sight. Nothing until two entries have one.
struct LogPhotoStrip: View {
    @Environment(NexusStore.self) private var store
    let log: [Projects.LogEntry]
    @State private var shown: URL?

    var body: some View {
        let strip = Projects.photoStrip(log)
        if !strip.isEmpty {
            let urls = strip.map { store.folder.appendingPathComponent($0.path) }
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "Photos", count: strip.count)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(strip.enumerated()), id: \.offset) { i, p in
                            Button { shown = urls[i] } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    LogPhoto(url: urls[i], side: 104)
                                    Text(TimeWords.dayName(p.entry.date, today: store.today)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .ignore)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityLabel("\(p.entry.title), \(Days.label(p.entry.date)): open the photo")
                            .accessibilityIdentifier("log-strip-photo")
                        }
                    }
                }
                .modifier(NewestInSight())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .quickLookPreview($shown, in: urls)
        }
    }
}

/// The strip opens at its newest photo; one that fits starts at the left, under its title.
private struct NewestInSight: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.defaultScrollAnchor(.trailing).defaultScrollAnchor(.leading, for: .alignment)
        } else {
            content.defaultScrollAnchor(.trailing)
        }
    }
}

/// Photos beside a line that isn't logged yet, each with a way to leave it out.
struct PhotosWaiting: View {
    @Binding var photos: [UIImage]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(photos.enumerated()), id: \.offset) { i, p in
                    Image(uiImage: p).resizable().scaledToFill().frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                        .accessibilityLabel("Photo \(i + 1), not logged yet")
                        .accessibilityIdentifier("log-photo-waiting")
                        .overlay(alignment: .topTrailing) {
                            Button { if photos.indices.contains(i) { photos.remove(at: i) } } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(Color.white, Color.black.opacity(0.6))
                                    .frame(width: 36, height: 36, alignment: .topTrailing).padding(2).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Leave photo \(i + 1) out")
                            .accessibilityIdentifier("log-photo-drop")
                        }
                }
            }
        }
    }
}

/// The camera or the library, for photos on a line of the log.
struct AddPhotos: View {
    @Binding var photos: [UIImage]
    @State private var camera = false
    @State private var library = false
    @State private var picks: [PhotosPickerItem] = []

    private var room: Int { max(0, ProjectNotebook.photosMax - photos.count) }

    var body: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { camera = true } label: { Label("Take a photo", systemImage: "camera") }
            }
            Button { library = true } label: { Label("Choose photos", systemImage: "photo.on.rectangle") }
        } label: {
            Image(systemName: "camera").font(.system(size: 16, weight: .medium)).foregroundStyle(Kit.ink).frame(width: 44, height: 36).contentShape(Rectangle())
        }
        .disabled(room == 0)
        .accessibilityLabel("Add photos")
        .accessibilityIdentifier("log-photo-add")
        .photosPicker(isPresented: $library, selection: $picks, maxSelectionCount: max(1, room), matching: .images)
        .onChange(of: picks) { _, items in
            guard !items.isEmpty else { return }
            picks = []
            Task {
                for it in items {
                    if let d = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: d) { photos.append(img) }
                }
            }
        }
        .fullScreenCover(isPresented: $camera) {
            SnapCamera { img in
                camera = false
                if let img { photos.append(img) }
            }
            .ignoresSafeArea()
        }
    }
}
