import SwiftUI
import UIKit
import NexusCore

// Picture cards (image occlusion), as on the laptop (nexus docs/board-writing.md "Picture cards"): a board's Insert › Picture cards
// takes a picture of the board as it shows, a drag crops it to what the cards are about, drags cover the parts to learn, and Add
// keeps the picture in the board's assets and writes one card per covered part in a subject's Study deck (NexusCore PictureCards).
// Review shows the picture with every part covered and the asked one marked "?", uncovered when the answer shows.

/// A picture card in review.
struct PictureCardImage: View {
    @Environment(NexusStore.self) private var store
    let card: StudyDeck.Card
    let shown: Bool
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .overlay {
                        GeometryReader { g in
                            ForEach(Array(card.masks.enumerated()), id: \.offset) { i, m in
                                let r = CGRect(x: m[0] * g.size.width, y: m[1] * g.size.height, width: m[2] * g.size.width, height: m[3] * g.size.height)
                                if i == card.ask {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(shown ? Color.clear : Theme.soon)
                                        .overlay { RoundedRectangle(cornerRadius: 3).stroke(Theme.soon, lineWidth: shown ? 3 : 0) }
                                        .overlay { if !shown { Text("?").font(.nx(.headline)).foregroundStyle(.white) } }
                                        .frame(width: r.width, height: r.height)
                                        .position(x: r.midX, y: r.midY)
                                        .accessibilityElement()
                                        .accessibilityIdentifier(shown ? "picture-part-open" : "picture-part-asked")
                                } else {
                                    RoundedRectangle(cornerRadius: 3).fill(Theme.accent.opacity(0.8))
                                        .frame(width: r.width, height: r.height)
                                        .position(x: r.midX, y: r.midY)
                                }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("review-picture")
            } else {
                RoundedRectangle(cornerRadius: 8).fill(Color(uiColor: .tertiarySystemFill)).frame(height: 160)
                    .overlay(Text("The picture isn't on this iPad yet").font(.nx(.callout)).foregroundStyle(.secondary))
            }
        }
        .frame(maxHeight: 460)
        .task(id: card.picture) { image = UIImage(contentsOfFile: store.folder.appendingPathComponent(card.picture).path) }
    }
}

/// Make picture cards from a picture of the board: crop, cover, pick the deck, Add.
struct PictureCardsSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// the board as it showed
    let full: UIImage
    /// the board's path in the data folder, and the subject to offer first
    let board: String
    let subject: String?
    /// the picture is already the box drawn on the board (no crop step first)
    var startCropped = false
    let done: (String) -> Void

    @State private var crop: CGRect?            // fractions of the full picture
    @State private var parts: [PictureCards.Part] = []
    @State private var dragging: CGRect?
    @State private var deckPath = ""
    @State private var title = ""
    @State private var problem: String?

    private var picture: UIImage {
        guard let c = crop, let cg = full.cgImage else { return full }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let px: CGRect = CGRect(x: c.minX * w, y: c.minY * h, width: c.width * w, height: c.height * h).integral
        guard let part = cg.cropping(to: px) else { return full }
        return UIImage(cgImage: part, scale: full.scale, orientation: full.imageOrientation)
    }
    struct Choice: Identifiable { var path: String; var label: String; var ws: String; var id: String { path } }
    private var decks: [Choice] {
        var out: [Choice] = []
        for s in StudyLibrary.shared.studies {
            for f in s.decks {
                guard let d = f.deck else { continue }
                let label: String = s.workstream.name + " · " + d.title
                out.append(Choice(path: f.path, label: label, ws: s.workstream.id))
            }
        }
        return out
    }
    /// The picker's tag for "a new deck named for the board's subject".
    static let newDeckTag = "+new-deck"
    /// The board's subject when it has no deck yet: the new deck the sheet offers (named for it), else nil.
    private var newDeckSubject: Workstream? {
        guard let id = subject, let w = store.snapshot.workstreams[id] else { return nil }
        for d in decks where d.ws == id { return nil }
        return w
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text(crop == nil ? "Drag a box round what the cards are about." : "Drag over each part to learn: one card per covered part.")
                    .font(.nx(.callout)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                canvas
                if crop != nil { form }
            }
            .padding(16)
            .navigationTitle("Picture cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if crop != nil {
                    ToolbarItem(placement: .topBarLeading) { Button("Crop again") { crop = nil; parts = [] } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(parts.count > 1 ? "Add \(parts.count) cards" : "Add the card", action: add)
                            .disabled(parts.isEmpty || deckPath.isEmpty)
                            .accessibilityIdentifier("pc-add")
                    }
                }
            }
            .alert("Couldn't add the cards", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(problem ?? "") }
            .onAppear {
                if StudyLibrary.shared.studies.isEmpty { StudyLibrary.shared.load(store) }
                if startCropped, crop == nil { crop = CGRect(x: 0, y: 0, width: 1, height: 1) }
                title = (board as NSString).lastPathComponent.replacingOccurrences(of: ".board", with: "")
                // the board's subject's deck, unless the last deck used is in that subject too; a subject with none offers a new one
                let last = UserDefaults.standard.string(forKey: "nexus.board.lastDeck") ?? ""
                var choices: [PictureCards.DeckChoice] = []
                for d in decks { choices.append(PictureCards.DeckChoice(path: d.path, subject: d.ws)) }
                if let pick = PictureCards.pickDeck(choices, subject: subject, last: last) { deckPath = pick }
                else if newDeckSubject != nil { deckPath = Self.newDeckTag }
                else { deckPath = decks.first { $0.path == last }?.path ?? decks.first?.path ?? "" }
            }
        }
    }

    /// the picture with the parts on it; a drag crops (first) or covers a part
    private var canvas: some View {
        let img = picture
        return Image(uiImage: img).resizable().scaledToFit()
            .overlay {
                GeometryReader { g in
                    let size = g.size
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle())
                        ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                            let r = CGRect(x: p.box[0] * size.width, y: p.box[1] * size.height, width: p.box[2] * size.width, height: p.box[3] * size.height)
                            RoundedRectangle(cornerRadius: 3).fill(Theme.accent.opacity(0.85))
                                .overlay(Text("\(i + 1)").font(.nx(.caption, .semibold)).foregroundStyle(.white))
                                .frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
                                .accessibilityElement()
                                .accessibilityIdentifier("pc-part")
                        }
                        if let d = dragging {
                            Rectangle().stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                                .background(Theme.accent.opacity(0.15))
                                .frame(width: d.width, height: d.height).position(x: d.midX, y: d.midY)
                        }
                    }
                    .gesture(DragGesture(minimumDistance: 4).onChanged { v in
                        dragging = CGRect(x: min(v.startLocation.x, v.location.x), y: min(v.startLocation.y, v.location.y),
                                          width: abs(v.location.x - v.startLocation.x), height: abs(v.location.y - v.startLocation.y))
                    }.onEnded { _ in
                        guard let d = dragging?.intersection(CGRect(origin: .zero, size: size)), size.width > 0, size.height > 0 else { dragging = nil; return }
                        dragging = nil
                        let f = CGRect(x: d.minX / size.width, y: d.minY / size.height, width: d.width / size.width, height: d.height / size.height)
                        guard f.width > 0.01, f.height > 0.01 else { return }
                        if crop != nil {
                            parts.append(.init(box: [f.minX, f.minY, f.width, f.height]))
                        } else {
                            crop = f
                        }
                    })
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("pc-picture")
    }

    private var form: some View {
        VStack(spacing: 8) {
            let fresh: Workstream? = newDeckSubject
            if decks.isEmpty && fresh == nil {
                Text("There is no Study deck yet: a subject's study/decks/ folder holds them.").font(.nx(.callout)).foregroundStyle(.secondary)
            } else {
                Picker("Deck", selection: $deckPath) {
                    if let fresh { Text("New deck: \(fresh.name)").tag(Self.newDeckTag) }
                    ForEach(decks) { Text($0.label).tag($0.path) }
                }
                .accessibilityIdentifier("pc-deck")
                if let fresh, deckPath == Self.newDeckTag {
                    Text("\(fresh.name) has no deck yet: Add makes one named for it in its Study folder.")
                        .font(.nx(.caption)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("pc-new-deck")
                }
            }
            TextField("Name", text: $title).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(parts.indices, id: \.self) { i in
                        HStack {
                            Text("\(i + 1)").font(.nx(.caption, .semibold)).foregroundStyle(.white)
                                .frame(width: 22, height: 22).background(Theme.accent, in: RoundedRectangle(cornerRadius: 6))
                            TextField("What's under it (optional)", text: $parts[i].answer).textFieldStyle(.roundedBorder)
                            Button { parts.remove(at: i) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
                                .accessibilityLabel("Uncover part \(i + 1)")
                        }
                    }
                }
            }
            .frame(maxHeight: 180)
        }
    }

    private func add() {
        guard let png = picture.pngData() else { problem = "The picture couldn't be made"; return }
        do {
            guard StudyLibrary.shared.canWrite(store) else { throw PictureCardsError(store.snapshot.readOnlyReason ?? "The data folder is read-only.") }
            let fm = FileManager.default
            let assets = store.folder.appendingPathComponent(board).appendingPathComponent("assets")
            try? fm.createDirectory(at: assets, withIntermediateDirectories: true)
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd HH.mm"
            var name = "Cards \(f.string(from: Date())).png", n = 2
            while fm.fileExists(atPath: assets.appendingPathComponent(name).path) { name = "Cards \(f.string(from: Date())) \(n).png"; n += 1 }
            try FolderAccess.writeData(assets.appendingPathComponent(name), png)
            let rel = board + "/assets/" + name
            // a new deck named for the board's subject, when that was the choice
            var path: String = deckPath
            var start: String?
            var made: String?
            if deckPath == Self.newDeckTag {
                guard let w = newDeckSubject else { throw PictureCardsError("Pick a deck") }
                let root: URL = store.folder
                path = PictureCards.newDeckPath(folder: w.folder, name: w.name) { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }
                start = PictureCards.newDeckText(title: w.name)
                made = w.name
            }
            let deckURL = store.folder.appendingPathComponent(path)
            let cur: String = start ?? ((try? String(contentsOf: deckURL, encoding: .utf8)) ?? "")
            let r = try PictureCards.add(cur, title: title, picture: rel, from: board, parts: parts, day: Days.today())
            try FolderAccess.write(deckURL, r.text)
            store.didWrite(touched: [path, rel])
            StudyLibrary.shared.load(store)
            UserDefaults.standard.set(path, forKey: "nexus.board.lastDeck")
            let deck: String = made.map { "a new \($0) deck" } ?? (decks.first { $0.path == path }?.label ?? "the deck")
            done("\(r.ids.count == 1 ? "One card" : "\(r.ids.count) cards") added to \(deck)")
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
