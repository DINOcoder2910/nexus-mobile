import SwiftUI
import NexusCore

/// One question to do again, from any subject's tests (the laptop's RedoPage, Tests.tsx): a clean picture of it from the paper, the markscheme when you want
/// it, then your marks. Full marks takes it off the list; anything less brings it back in three days. Saving goes on to the next
/// one that is ready.
struct MathsPrepRedoView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dismiss) private var dismiss
    let workstreamId: String
    @State var redoId: String

    @State private var home: MathsPrepHomeData?
    @State private var ms = false
    @State private var got: Int?
    @State private var picture: UIImage?
    @State private var looked = false
    @State private var saved: String?

    private var lib: MathsPrepLibrary { MathsPrepLibrary.shared }

    init(workstreamId: String, redoId: String) {
        self.workstreamId = workstreamId
        _redoId = State(initialValue: redoId)
    }

    var body: some View {
        let r = home?.redo.first { $0.id == redoId }
        Group {
            if let r, let home {
                if size == .regular && ms {
                    HStack(spacing: 0) {
                        page(r, home).frame(minWidth: 380)
                        Divider().ignoresSafeArea()
                        ScrollView { parts(r).padding(12) }
                            .background(Kit.rests)
                            .frame(minWidth: 300, idealWidth: 420, maxWidth: 480)
                    }
                } else {
                    page(r, home)
                }
            } else if home != nil {
                EmptyNote(title: "Nothing to redo here", detail: saved ?? "This question isn't waiting to be redone any more.", icon: "checkmark.circle")
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(r.map { "Redo \(BankRow.qName($0.key))" } ?? "Redo")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: lib.version) {
            if case .success(let v) = await MathsPrepLibrary.read("testsHome", workstreamId, folder: store.folder) { home = MathsPrepHomeData(v) }
        }
        .task(id: redoId + "|" + (r.map { "\($0.from?.page ?? -1) \($0.from?.y ?? 0)" } ?? "")) { await draw(r) }
    }

    private func page(_ r: MathsPrepRedo, _ h: MathsPrepHomeData) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let saved {
                    Label(saved, systemImage: "checkmark.circle.fill").font(.nx(.callout, .medium)).foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("mp-redo-saved")
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Redo \(BankRow.qName(r.key))").font(.nx(size: 20, .semibold, display: true))
                        .accessibilityIdentifier("mp-redo-title")
                    Text([r.topics.map { "\($0) \(h.unitTitle($0))".trimmingCharacters(in: .whitespaces) }.joined(separator: ", "),
                          MathsPrepLibrary.plural(r.marks, "mark"), MathsPrepLibrary.nameOf(r.paper), "\(r.got) of \(r.of) last time"]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                    Text("Work it out fresh, on paper or a board, then check it.").font(.nx(.callout)).foregroundStyle(.secondary)
                }
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit()
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
                        .accessibilityIdentifier("mp-redo-pdf")
                } else if looked {
                    Button { store.openBoard = .init(path: r.paper, focus: nil) } label: { Label("Open it on its board", systemImage: "rectangle.on.rectangle") }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 140)
                }
                Button { ms.toggle() } label: {
                    Label(ms ? "Hide the markscheme" : "Markscheme", systemImage: "checkmark.seal")
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("m", modifiers: [])
                .accessibilityIdentifier("mp-redo-ms")
                if ms && size != .regular { parts(r) }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Marks, out of \(r.of)").font(.nx(.callout, .medium))
                    FlowRow(spacing: 5) {
                        ForEach(0...max(1, r.of), id: \.self) { k in
                            Button { got = k } label: {
                                Text("\(k)").font(.nx(.callout, .semibold)).monospacedDigit()
                                    .frame(minWidth: 36, minHeight: 36)
                                    .foregroundStyle(got == k ? Kit.page : Kit.ink)
                                    .background(got == k ? Theme.accent : Kit.hover, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(got == k ? .isSelected : [])
                            .accessibilityIdentifier("mp-redo-m-\(k)")
                        }
                    }
                    Button { save(r, h) } label: { Text("Save").font(.nx(.body, .semibold)).frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                        .disabled(got == nil || !lib.canWrite(store))
                        .accessibilityIdentifier("mp-redo-save")
                }
                .padding(14)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            }
            .padding(16)
            .frame(maxWidth: 860, alignment: .leading)
        }
    }

    private func parts(_ r: MathsPrepRedo) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(r.parts, id: \.self) { part in
                MathsMsPart(workstreamId: workstreamId, paper: r.paper, q: part, many: r.parts.count > 1)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mp-ms-pane")
    }

    @MainActor
    private func draw(_ r: MathsPrepRedo?) async {
        guard let r else { return }
        picture = nil
        if let f = r.from, r.paper.lowercased().hasSuffix(".pdf") {
            let t = r.to ?? (f.page, 1.0)
            // the paper opened and drawn off the main thread; the spinner meanwhile
            looked = false
            let drawn = await BankClip.rememberedPDF("redo|\(r.paper)#\(r.key)|\(f.page) \(f.y)", root: store.folder, path: r.paper, from: f, to: t, width: 900)
            guard !Task.isCancelled else { return }
            picture = drawn
        }
        looked = true
    }

    private func save(_ r: MathsPrepRedo, _ h: MathsPrepHomeData) {
        guard let g = got else { return }
        lib.change(store, workstreamId, "testsRedo", [("q", .string(r.id)), ("got", .number(Double(g))), ("of", .number(Double(r.of)))],
                   file: MathsPrepLibrary.testsFile(store, workstreamId)) { v in
            guard v != nil else { return }
            saved = g >= r.of ? "Full marks: it is off your list." : "\(g) of \(r.of): it comes back in three days."
            got = nil
            ms = false
            looked = false
            // on to the next one that is ready, or back to the list
            if let next = h.redo.first(where: { $0.due && $0.id != r.id }) { redoId = next.id } else { dismiss() }
        }
    }
}
