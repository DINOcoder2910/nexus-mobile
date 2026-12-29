import SwiftUI
import PhotosUI
import NexusCore

/// The form's photos: a front and a back for a card and an ID, else as many as he likes; from the camera, Photos or Files.
struct WalletAddPhotos: View {
    @Bindable var draft: WalletDraft
    @State private var picking = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var snapping = false
    /// the side the next picture is for
    @State private var side: String?

    private var sides: [WalletForm.Choice] { WalletForm.sides(draft.kind) }
    private var watched: Bool { WalletCover.shared.watched }

    var body: some View {
        Section {
            if sides.isEmpty { ways } else { ForEach(sides) { sideRow($0) } }
            ForEach(draft.here.filter { s in !sides.contains { $0.id == s.field } }) { shotRow($0, others) }
            if draft.reading { LoadingNote(what: "Reading it") }
        } header: {
            Text(draft.kind == "pass" ? "Fill it in from a pass, a PDF or a screenshot" : "Photos of it")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let n = draft.note { Text(n).accessibilityIdentifier("wallet-add-note") }
                if draft.fromPhotos {
                    Text("The original is still in Photos. Delete it there if only the Wallet should have it.").accessibilityIdentifier("wallet-add-original")
                }
            }
        }
        .photosPicker(isPresented: $picking, selection: $picked, maxSelectionCount: sides.isEmpty ? 6 : 2, matching: .images)
        .onChange(of: picked) { _, now in
            guard !now.isEmpty else { return }
            picked = []
            let to = side
            Task {
                let shots = await WalletCamera.picked(now)
                await draft.take(shots, side: to, fromPhotos: true)
                if shots.count < now.count { draft.problem = "A picture couldn’t be read." }
            }
        }
        .fullScreenCover(isPresented: $snapping) {
            WalletPassCamera(looks: draft.kind == "pass") { shot, seen in
                snapping = false
                guard let shot else { return }
                let to = side
                Task { await draft.take([shot], side: to, seen: seen) }
            }
            // (this sheet counts as gone while the camera stands over it, and the app switcher's picture must stay covered)
            .onAppear { WalletCover.shared.appeared() }
            .onDisappear { WalletCover.shared.disappeared() }
        }
    }

    private var others: String { draft.kind == "pass" ? "The pass" : "Photo" }

    // MARK: where from

    private var ways: some View {
        HStack(spacing: 10) {
            if WalletCamera.canTake(draft.kind) { Button { camera(nil) } label: { TileLabel(title: "Camera", icon: "camera") }.accessibilityIdentifier("wallet-add-camera") }
            Button { photos(nil) } label: { TileLabel(title: "Photos", icon: "photo.on.rectangle") }.accessibilityIdentifier("wallet-add-photos")
            Button { files(nil) } label: { TileLabel(title: "Files", icon: "folder") }.accessibilityIdentifier("wallet-add-files")
        }
        .softButton()
        .disabled(draft.reading)
        .padding(.vertical, 4)
    }

    private func sideRow(_ s: WalletForm.Choice) -> some View {
        let shot = draft.shot(s.id)
        return HStack(spacing: 12) {
            if let shot { thumb(shot) }
            VStack(alignment: .leading, spacing: 2) {
                Text(s.label).foregroundStyle(Kit.ink)
                if shot == nil, draft.has(s.id) { Text("In the Wallet already").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 0)
            Menu(shot != nil || draft.has(s.id) ? "Replace" : "Add") {
                if WalletCamera.canTake(draft.kind) { Button { camera(s.id) } label: { Label("Camera", systemImage: "camera") }.accessibilityIdentifier("wallet-add-\(s.id)-camera") }
                Button { photos(s.id) } label: { Label("Photos", systemImage: "photo.on.rectangle") }.accessibilityIdentifier("wallet-add-\(s.id)-photos")
                Button { files(s.id) } label: { Label("Files", systemImage: "folder") }.accessibilityIdentifier("wallet-add-\(s.id)-files")
            }
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel(s.label)
            .accessibilityIdentifier("wallet-add-\(s.id)")
            if let shot { away(shot) }
        }
        .frame(minHeight: 48)
    }

    private func shotRow(_ s: WalletShot, _ name: String) -> some View {
        HStack(spacing: 12) {
            thumb(s)
            Text(s.type == WalletShot.pkpass ? "Its Apple Wallet file" : s.isFile ? "PDF" : name).foregroundStyle(Kit.ink)
            Spacer(minLength: 0)
            away(s)
        }
        .frame(minHeight: 48)
    }

    @ViewBuilder private func thumb(_ s: WalletShot) -> some View {
        Group {
            if watched { Image(systemName: "eye.slash").foregroundStyle(Kit.muted) }
            else if let i = s.small { Image(uiImage: i).resizable().scaledToFill() }
            else { Image(systemName: "doc.text").foregroundStyle(Kit.muted) }
        }
        .frame(width: 64, height: 44)
        .background(Kit.hover)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .privacySensitive()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A photo to add")
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("wallet-add-shot-\(s.field)")
    }
    private func away(_ s: WalletShot) -> some View {
        Button { draft.drop(s) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel("Leave this photo out")
            .accessibilityIdentifier("wallet-add-shot-\(s.field)-away")
    }

    private func camera(_ to: String?) {
        side = to
        #if targetEnvironment(simulator)
        if WalletCamera.stand { add([WalletTest.pass()]); return }
        #endif
        guard WalletCamera.scans(draft.kind) else { snapping = true; return }
        WalletCover.shared.appeared()
        WalletCamera.scan { pages in
            WalletCover.shared.disappeared()
            add(pages)
        }
    }
    private func photos(_ to: String?) { side = to; picking = true }
    private func files(_ to: String?) {
        WalletCamera.files(draft.kind) { shots, unread in
            Task {
                await draft.take(shots, side: to)
                if unread > 0 { draft.problem = "A file couldn’t be read as a picture, a PDF or a pass." }
            }
        }
    }
    private func add(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        let to = side
        Task { await draft.take(await WalletCamera.shots(images), side: to) }
    }
}
