import SwiftUI
import PhotosUI
import NexusCore

/// A notebook entry from the iPad or iPhone (an FTC team's engineering notebook page), as the laptop's log box writes one
/// (backend notebook.rs `projLog` with kind `notebook`, through SharedBackend): the template's boxes, Team · Hours · Area, and
/// photos from the library or the camera, each sent as a JPEG that the backend files in the project's `files/`. Opened from
/// a project's Log (ProjectPart) on a core that has projLog, or from a stopped timer's Notebook entry (NotebookAsk) with the Goal,
/// Hours and Team filled.
struct NotebookEntrySheet: View {
    let workstream: Workstream
    /// what a stopped timer fills in (nil: an empty entry)
    var ask: NotebookAsk.Ask? = nil
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var fields: [String: String] = [:]
    @State private var team = ""
    @State private var hours = ""
    @State private var area = ""
    @State private var picks: [PhotosPickerItem] = []
    /// the library's photos (as picked) and the camera's
    @State private var picked: [UIImage] = []
    @State private var shot: [UIImage] = []
    @State private var camera = false
    @State private var saving = false
    @State private var problem: String?

    private var photos: [UIImage] { picked + shot }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(ProjectNotebook.sections, id: \.key) { s in
                    Section(s.label) {
                        TextField(s.label, text: binding(s.key), axis: .vertical)
                            .lineLimit(2...8)
                            .accessibilityIdentifier("notebook-\(s.key)")
                    }
                }
                Section("Team · Hours · Area") {
                    TextField("Team (who was there)", text: $team)
                    TextField("Hours", text: $hours).keyboardType(.decimalPad)
                    Picker("Area", selection: $area) {
                        Text("None").tag("")
                        ForEach(ProjectNotebook.areas, id: \.self) { a in Text(a).tag(a) }
                    }
                }
                Section {
                    if !photos.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(photos.enumerated()), id: \.offset) { _, p in
                                    Image(uiImage: p).resizable().scaledToFill().frame(width: 72, height: 72)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                    PhotosPicker(selection: $picks, maxSelectionCount: ProjectNotebook.photosMax, matching: .images) {
                        Label("Choose photos", systemImage: "photo.on.rectangle")
                    }
                    .accessibilityIdentifier("notebook-photos")
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { camera = true } label: { Label("Take a photo", systemImage: "camera") }
                    }
                } header: {
                    Text("Photos")
                } footer: {
                    Text("Kept in the project's files/ beside the entry, as the laptop's notebook keeps them.")
                }
                if let problem { Text(problem).foregroundStyle(Theme.late) }
            }
            .navigationTitle("Engineering notebook entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }.disabled(saving).accessibilityIdentifier("notebook-save")
                }
            }
            .onChange(of: picks) { _, items in load(items) }
            .onAppear { fill() }
            .fullScreenCover(isPresented: $camera) {
                SnapCamera { img in
                    camera = false
                    if let img { shot.append(img) }
                }
                .ignoresSafeArea()
            }
        }
    }

    /// a stopped timer's session: its words as the Goal, its hours, the project's team (only into empty boxes)
    private func fill() {
        guard let a = ask else { return }
        if (fields["goal"] ?? "").isEmpty { fields["goal"] = a.goal }
        if hours.isEmpty { hours = a.hours }
        if team.isEmpty { team = a.team }
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { fields[key] ?? "" }, set: { fields[key] = $0 })
    }

    private func load(_ items: [PhotosPickerItem]) {
        Task {
            var out: [UIImage] = []
            for it in items {
                if let d = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: d) { out.append(img) }
            }
            picked = out
        }
    }

    private func save() {
        var jpegs: [Data] = []
        for img in photos { if let d = Self.jpeg(img) { jpegs.append(d) } }
        guard let args = ProjectNotebook.args(project: workstream.id, fields: fields, team: team, hours: hours, area: area, photos: jpegs) else {
            problem = "Write something in the entry, or add a photo."
            return
        }
        saving = true
        let folder = store.folder
        let name = workstream.name
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    try SharedBackend.shared.call("projLog", args, folder: folder)
                }.value
                store.reload()
                store.didWrite(listChanged: true)
                store.toast = .init(message: "Added to \(name)'s engineering notebook")
                dismiss()
            } catch {
                problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
                saving = false
            }
        }
    }

    /// A photo as a JPEG well under the backend's 10 MB: upright, at most 2048 px on its long side.
    static func jpeg(_ img: UIImage) -> Data? {
        let side: CGFloat = Swift.max(img.size.width, img.size.height)
        guard side > 0 else { return nil }
        let scale: CGFloat = side > 2048 ? 2048 / side : 1
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let out = UIGraphicsImageRenderer(size: size, format: format).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return out.jpegData(compressionQuality: 0.8)
    }
}

/// A stopped timer's Notebook entry (TimeTracker.offerLogIt, the laptop's nbAsk.ts): the project's page opens and its Log offers
/// the entry with these filled in.
@Observable
final class NotebookAsk {
    static let shared = NotebookAsk()
    struct Ask: Equatable, Identifiable {
        var project: String
        var goal: String
        var hours: String
        var team: String
        var id: String { "\(project)|\(goal)|\(hours)" }
    }
    var pending: Ask?
}
