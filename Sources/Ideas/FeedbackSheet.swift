import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import NexusCore

/// App feedback (Dec 5 2026; the laptop's dock button, nexus desktop/src/screens/Feedback.tsx): an issue or a wish about Nexus, typed
/// (or said with the keyboard's microphone), sent to Ideas under "App feedback" with the screen it was sent from and this device, so
/// Claude can work through them later (the connector's `ideas {feedback: true}`). The small speech-bubble button over every screen
/// opens it (FeedbackButton); Undo on the bar takes it back.
/// Pictures (Dec 10 2026, his "lemme put screenshots and stuff in"): the screen as it was when the button was pressed comes in by
/// itself (FeedbackStart.shot, x takes it off), and Photos, Camera and Paste add more; they are saved as one picture in Capture/
/// (stacked, FeedbackPictures.joined), which the idea points at, as the laptop's feedback box does with its screenshot.
struct FeedbackSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let start: NexusStore.FeedbackStart
    @State private var text = ""
    @State private var pictures: [UIImage] = []
    @State private var picked: [PhotosPickerItem] = []
    @State private var snapping = false
    @State private var took = false
    @State private var focused = false

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSend: Bool { !words.isEmpty || !pictures.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WrittenField(text: $text, placeholder: "An app issue or a wish", oneLine: false, minHeight: 72, id: "feedback-input", focus: $focused)
                } footer: {
                    Text("Goes to Roadmap › App feedback, from \(start.screen) on this \(Device.name)\(pictures.isEmpty ? "" : pictures.count == 1 ? ", with the picture" : ", with the \(pictures.count) pictures"). Claude works through them when you ask.")
                        .accessibilityIdentifier("feedback-where")
                }
                // one row: the add buttons and the pictures together, so neither is ever a row the lazy Form hasn't drawn yet
                // (train 12: the buttons' own row sat below the keyboard on the iPad and wasn't in the tree)
                Section("Screenshots and photos") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 18) {
                            PhotosPicker(selection: $picked, maxSelectionCount: 6, matching: .images) {
                                Label("Photos", systemImage: "photo.on.rectangle")
                            }
                            .accessibilityIdentifier("feedback-photos")
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                Button { snapping = true } label: { Label("Camera", systemImage: "camera") }
                                    .accessibilityIdentifier("feedback-camera")
                            }
                            PasteButton(supportedContentTypes: [.image]) { providers in paste(providers) }
                                .labelStyle(.titleAndIcon)
                                .accessibilityIdentifier("feedback-paste")
                            Spacer(minLength: 0)
                        }
                        .buttonStyle(.borderless)
                        if !pictures.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(Array(pictures.enumerated()), id: \.offset) { i, img in thumb(img, at: i) }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
            }
            .navigationTitle("App feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { send() }
                        .disabled(!canSend)
                        .accessibilityIdentifier("feedback-send")
                }
            }
            .onAppear {
                focused = true
                if !took, let shot = start.shot { took = true; pictures.insert(shot, at: 0) }
            }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) { pictures.append(img) }
                    }
                    picked = []
                }
            }
            .fullScreenCover(isPresented: $snapping) {
                SnapCamera { image in
                    snapping = false
                    if let image { pictures.append(image) }
                }
                .ignoresSafeArea()
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func thumb(_ img: UIImage, at i: Int) -> some View {
        ZStack(alignment: .topTrailing) {
            Image(uiImage: img).resizable().scaledToFill()
                .frame(width: 110, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Kit.faint.opacity(0.4)))
                .accessibilityLabel(isShot(i) ? "The screen when you pressed it" : "Picture \(i + 1)")
                .accessibilityIdentifier(isShot(i) ? "feedback-shot" : "feedback-picture")
            Button { pictures.remove(at: i) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 18)).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.55))
            }
            .buttonStyle(.plain).padding(4)
            .accessibilityLabel("Leave this picture out")
            .accessibilityIdentifier("feedback-shot-remove")
        }
    }

    /// the screen grabbed when the button was pressed (still first, not taken off)
    private func isShot(_ i: Int) -> Bool { i == 0 && start.shot != nil && pictures.first === start.shot }

    private func paste(_ providers: [NSItemProvider]) {
        for p in providers where p.canLoadObject(ofClass: UIImage.self) {
            _ = p.loadObject(ofClass: UIImage.self) { obj, _ in
                guard let img = obj as? UIImage else { return }
                Task { @MainActor in pictures.append(img) }
            }
        }
    }

    private func send() {
        var file: String?
        if let joined = FeedbackPictures.joined(pictures) {
            guard let data = joined.jpegData(compressionQuality: 0.85) else { store.problem = "Couldn't save the pictures."; return }
            var n = 1
            var rel = "Capture/\(store.today) feedback \(n).jpg"
            while FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(rel).path) { n += 1; rel = "Capture/\(store.today) feedback \(n).jpg" }
            do { try FolderAccess.writeData(store.folder.appendingPathComponent(rel), data) }
            catch { store.problem = "Couldn't save the pictures: \(error.localizedDescription)"; return }
            file = rel
        }
        if IdeasFile.add(words, store: store, file: file, screen: start.screen, undo: "Sent to Roadmap › " + Ideas.feedbackTopic) { dismiss() }
    }
}

/// The feedback's pictures: the screen when the button was pressed, and all of them as one picture to keep.
enum FeedbackPictures {
    /// The key window as it looks now, taken before the sheet covers it.
    @MainActor
    static func screen() -> UIImage? {
        // (never the Wallet: this picture goes into the data folder)
        if WalletCover.shared.viewUp { return nil }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let w = windows.first(where: \.isKeyWindow) ?? windows.first, w.bounds.width > 0 else { return nil }
        let r = UIGraphicsImageRenderer(bounds: w.bounds)
        return r.image { _ in _ = w.drawHierarchy(in: w.bounds, afterScreenUpdates: false) }
    }

    /// One picture: each scaled to the same width (at most 1600 points across), stacked top to bottom with a gap.
    static func joined(_ images: [UIImage]) -> UIImage? {
        guard !images.isEmpty else { return nil }
        if images.count == 1, let one = images.first, max(one.size.width, one.size.height) <= 1600 { return one }
        let width = min(1600, images.map(\.size.width).max() ?? 1600)
        let gap: CGFloat = 16
        let heights = images.map { $0.size.height * width / max($0.size.width, 1) }
        let total = heights.reduce(0, +) + gap * CGFloat(images.count - 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let r = UIGraphicsImageRenderer(size: CGSize(width: width, height: total), format: format)
        return r.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: total))
            var y: CGFloat = 0
            for (img, h) in zip(images, heights) {
                img.draw(in: CGRect(x: 0, y: y, width: width, height: h))
                y += h + gap
            }
        }
    }
}

/// The small round button that opens the feedback sheet: over every screen on the iPad, above the + on the iPhone.
struct FeedbackButton: View {
    let size: CGFloat
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: "bubble.left")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(Kit.muted)
                .frame(width: size, height: size)
                .background(.regularMaterial, in: Circle())
                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("App feedback")
        .accessibilityIdentifier("feedback-button")
    }
}

extension Screen {
    /// The screen's name for app feedback ("Planner", "Chemistry HL › Study").
    @MainActor
    func feedbackName(_ store: NexusStore) -> String {
        func ws(_ id: String) -> String { store.workstream(id)?.name ?? id }
        switch self {
        case .today: return "Today"
        case .planner: return "Planner"
        case .calendar: return "Calendar"
        case .tasks: return "Tasks"
        case .someday: return "Someday"
        case .inbox: return "Inbox"
        case .workstream(let w), .subject(let w): return ws(w)
        case .boards, .boardSearch: return "Notebooks"
        case .settings: return "Settings"
        case .study: return "Study"
        case .ideas: return "Roadmap"
        case .time: return "Time"
        case .home: return "Home"
        case .guide: return "How Nexus works"
        case .files(let p): return p.isEmpty ? "Files" : "Files › " + p
        case .claude: return "Claude"
        case .notebook(let p): return "Notebook › " + (p as NSString).lastPathComponent
        case .applications: return "Applications"
        case .school(let w): return "Applications › " + ws(w)
        case .recordings: return "Recordings"
        case .drop: return "Drop"
        case .mail: return "Mail"
        case .youtube: return "YouTube"
        case .habits: return "Habits"
        case .studyWalk: return "Study walk"
        case .stickyNotes: return "Sticky notes"
        case .printer: return "3D printer"
        case .smartHome: return "Smart home"
        case .wallet: return "Wallet"
        case .travel: return "Travel"
        case .workshop(let w): return w.isEmpty ? "Workshop" : DryRun.build(w).map { "Workshop › " + ws($0) + " › Dry run" } ?? "Workshop › " + ws(w)
        case .notices: return "Notifications"
        case .history: return "History"
        case .money: return "Money"
        case .paying: return "Money › What I pay for"
        case .spending: return "Money › Spending"
        case .invoices: return "Money › Invoices"
        case .voice: return "My writing voice"
        case .reports: return "Reports"
        case .clients: return "Clients"
        case .client(let id): return "Clients › " + (ClientsLibrary.shared.list?[id]?.name ?? id)
        case .studio: return "Studio"
        case .library: return "Research library"
        case .mytools(let id): return MyTools.shared.list.first { $0.id == id }?.name ?? "Your tools"
        case .ias: return "IAs"
        case .latex: return "LaTeX"
        case .books: return "Books"
        case .book(let path, _, _): return ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        case .browser: return "Browser"
        case .studyFriends: return "Study with friends"
        case .studyPage(let w): return ws(w) + " › Study"
        case .oralPage(let w): return ws(w) + " › Oral"
        case .studyTheme(let w, _), .studyUnit(let w, _): return ws(w) + " › Study"
        case .bankQuestion(let w, _, _), .bank(let w, _), .bankSet(let w, _), .bankPaper(let w, _), .bankTest(let w, _): return ws(w) + " › Question bank"
        case .learn(IntroCourse.id, _): return IntroCourse.name
        case .learn(let w, _): return ws(w) + " › Learn"
        case .examPage(let w, let page): return page == "papers" ? "All papers" : ws(w) + " › " + page.capitalized
        case .launcher: return "Go"
        case .second: return "Second screen"
        case .brainHub, .brainTopic: return "Brain"
        case .brainMap: return "Brain › Map"
        case .brainList: return "Brain › People and topics"
        case .cards(let place): return place == .all ? "Cards" : "Cards › " + place.name
        case .card(let id): return CardStore.shared.cardOf(id)?.title ?? "Card"
        case .dayPage(let day): return "Page of " + TableDay.words(today: Days.today())(day)
        // (screens other branches add, until they name themselves here)
        default: return "Nexus"
        }
    }
}
