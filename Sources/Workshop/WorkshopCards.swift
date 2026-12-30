import SwiftUI
import NexusCore

/// A build on the Workshop's front. The large one is the build he touched last, its real model turning; the others show their picture.
struct WorkshopCard: View {
    let b: Workshop.Card
    var big = false
    /// the picture's shape, width to height; nil: `tall` points and as wide as the card
    var shape: CGFloat? = 1.6
    var tall: CGFloat = 200
    let open: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    private var looks: String { b.made == 0 ? "" : b.made == 1 ? "A changed part to look at" : "\(b.made) changed parts to look at" }

    private var line: String {
        let s = b.sum
        let stands = big || s.parts == 0 ? s.stand : "\(s.ready) of \(s.parts) ready"
        if b.next.isEmpty { return stands }
        return stands + (big ? ". Next: " : ", next: ") + WrittenWords.plain(b.next)
    }

    /// the large card's quiet line
    private var facts: String {
        let s = b.sum
        var out: [String] = []
        if s.left > 0 { out.append("\(Workshop.money(s.left, s.currency)) to buy") }
        if s.steps > 0 { out.append("\(s.stepsDone) of \(Workshop.plural(s.steps, "step")) done") }
        if !out.isEmpty { return out.joined(separator: ", ") }
        if let last = b.lastLog { return "Last logged \(Days.past(last, today: store.today))" }
        return b.goal.isEmpty ? "Nothing logged yet" : b.goal
    }

    private var spoken: String {
        var out = [b.name, b.sum.stand]
        if b.paused { out.append("Paused") }
        if !looks.isEmpty { out.append(looks) }
        if big { out.append(facts) }
        if !b.next.isEmpty { out.append("Next: \(WrittenWords.plain(b.next))") }
        return out.joined(separator: ", ")
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                picture
                words.padding(space.colPad)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .kitSurface()
            .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("workshop-card-\(b.id)")
    }

    @ViewBuilder private var picture: some View {
        let p = BuildPicture(cover: b.cover.map { store.folder.appendingPathComponent($0) }, coverAt: b.coverAt,
                             model: big ? b.model.map { store.folder.appendingPathComponent($0) } : nil, modelAt: b.modelAt)
        if let shape { p.aspectRatio(shape, contentMode: .fit) } else { p.frame(height: tall) }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: big ? 10 : 8) {
            HStack(spacing: 10) {
                Text(b.name).font(.nx(big ? .title : .headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(big ? 2 : 1)
                if b.paused { Chip(text: "Paused") }
                if big {
                    Spacer(minLength: 0)
                    // (the whole card opens it; this says so)
                    Text("Open").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.onAccent)
                        .padding(.horizontal, 16).frame(minHeight: 36)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                }
            }
            if b.sum.parts > 0 { BuildBar(share: b.sum.share) }
            Text(line).font(.nx(big ? .body : .subheadline)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(big ? 3 : 2)
            if !looks.isEmpty {
                Text(looks).font(.nx(.subheadline)).foregroundStyle(Theme.accent)
            } else if big {
                Text(facts).font(.nx(.subheadline)).foregroundStyle(Kit.faint).monospacedDigit().lineLimit(2)
            }
        }
        .multilineTextAlignment(.leading)
    }
}

/// A build's picture, and over it its real model once that is read (`model`: only the large card's). The model turns while it is in
/// sight and Nexus is in front, and stands still with Reduce Motion. One that doesn't open leaves the picture.
struct BuildPicture: View {
    let cover: URL?
    let coverAt: Double
    let model: URL?
    let modelAt: Double
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var image: UIImage?
    @State private var live: Model3D?
    /// the model that is up: the 3D view is made anew for another
    @State private var liveKey = ""
    @State private var shown = false
    @State private var scrolledTo = true

    private var modelKey: String { model.map { "\($0.path) \(modelAt)" } ?? "" }

    var body: some View {
        // the tone takes the size it is given; the picture fills it and never pushes it wider
        Color.clear
            .overlay {
                if let live, liveKey == modelKey {
                    ModelView(model: live, turning: shown && scrolledTo && phase == .active && !still)
                        .id(liveKey)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                } else if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "cube").font(.system(size: 34, weight: .light)).foregroundStyle(Kit.faint)
                }
            }
            .modelGround()
            .clipped()
            .accessibilityHidden(true)
            .onAppear { shown = true }
            .onDisappear { shown = false }
            // (scrolled away it stands still)
            .onGeometryChange(for: Bool.self) { g in
                g.bounds(of: .scrollView)?.intersects(CGRect(origin: .zero, size: g.size)) ?? true
            } action: { scrolledTo = $0 }
            .task(id: "\(cover?.path ?? "") \(coverAt)") {
                guard let cover else { image = nil; return }
                image = await Task.detached(priority: .utility) { (try? Data(contentsOf: cover)).flatMap { UIImage(data: $0) } }.value
            }
            .task(id: modelKey) { await readModel() }
    }

    private func readModel() async {
        let key = modelKey
        guard let model else { live = nil; return }
        guard live == nil || liveKey != key else { return }
        let m = await Task.detached(priority: .utility) { () -> Model3D? in
            guard let d = try? Data(contentsOf: model, options: .mappedIfSafe) else { return nil }
            return try? Model3D.read(d, name: model.lastPathComponent)
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(still ? nil : Kit.spring) {
            live = m
            liveKey = key
        }
    }
}
