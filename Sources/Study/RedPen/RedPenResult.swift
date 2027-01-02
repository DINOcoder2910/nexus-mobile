import SwiftUI
import NexusCore

/// How a marked answer went: the marks, one sentence, the slip when it has happened before, Fix it and Ask why, then the markscheme's
/// lines. A line pressed shows what was needed and lets him change its mark. On a board the marks themselves are on his writing, so
/// `short` lists only the one pressed and those with no line to stand beside.
struct RedPenResult: View {
    @Environment(NexusStore.self) private var store
    let run: RedPenRun
    var short = false
    /// Claude opens over what is showing, so a sheet closes first
    var close: (() -> Void)?
    /// answering again, where Fix it has no unit to find questions for
    var again: (() -> Void)?
    @State private var making = false
    @State private var fixSet: BankSetTarget?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let words = run.busy {
                LoadingNote(what: words).accessibilityIdentifier("redpen-busy")
            } else if let r = run.record {
                result(r)
            }
            if let f = run.failed {
                Text(f).font(.nx(.callout)).foregroundStyle(Theme.late).accessibilityIdentifier("redpen-problem")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fullScreenCover(item: $fixSet) { t in RedPenSetCover(workstreamId: run.workstreamId, set: t.id) }
    }

    @ViewBuilder private func result(_ r: RedPen.Record) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(RedPen.marks(r.got)).font(.nx(size: 38, .bold)).contentTransition(.numericText())
            Text("of \(RedPen.marks(r.of))").font(.nx(size: 22, .semibold)).foregroundStyle(Kit.muted)
            Spacer(minLength: 8)
            Text(r.against).font(.nx(.caption)).foregroundStyle(Kit.muted).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("redpen-score")
        Text(r.sentence).font(.nx(.body)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("redpen-sentence")
        if r.off {
            Text("The points don't add up to the question's marks, so check them.").font(.nx(.callout)).foregroundStyle(Theme.dynamic(Tok.warn))
        }
        if let words = r.slip?.words {
            Label(words, systemImage: "arrow.triangle.2.circlepath").font(.nx(.callout, .medium)).foregroundStyle(Theme.dynamic(Tok.warn))
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Kit.warnWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .accessibilityElement(children: .ignore).accessibilityLabel(words)
                .accessibilityIdentifier("redpen-slip")
        }
        buttons(r)
        points(r)
    }

    @ViewBuilder private func buttons(_ r: RedPen.Record) -> some View {
        HStack(spacing: 10) {
            if !r.full {
                if !r.units.isEmpty {
                    Button { fixIt(r) } label: { Text("Fix it with 2 questions").frame(maxWidth: .infinity, minHeight: 30) }
                        .mainButton().disabled(making).accessibilityIdentifier("redpen-fix")
                } else if let again {
                    Button(action: again) { Text("Try it again").frame(maxWidth: .infinity, minHeight: 30) }
                        .mainButton().accessibilityIdentifier("redpen-again")
                }
                Button { ask(r) } label: { Text("Ask why").frame(minHeight: 30) }
                    .buttonStyle(.kit).accessibilityIdentifier("redpen-ask")
            }
        }
    }

    @ViewBuilder private func points(_ r: RedPen.Record) -> some View {
        let drawn: Set<Int> = Set(r.lines.map(\.n))
        let shown: [Int] = r.points.indices.filter { i in
            !short || run.picked == i || !(r.points[i].line.map { drawn.contains($0) } ?? false)
        }
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown, id: \.self) { i in
                    RedPenPointRow(at: i, point: r.points[i], open: run.picked == i,
                                   press: { withAnimation(Kit.spring) { run.picked = run.picked == i ? nil : i } },
                                   give: { n in run.fix(store, point: i, got: n) })
                    if i != shown.last { Divider() }
                }
            }
            .padding(.horizontal, 12)
            .kitSurface()
        }
    }

    private func fixIt(_ r: RedPen.Record) {
        guard !making else { return }
        making = true
        Task { @MainActor in
            let ask = PracticeSets.Ask(n: 2, pick: .fresh, units: r.units, title: "Fix it: " + r.units.joined(separator: ", "))
            if let made = await PracticeRun.make(store, run.workstreamId, ask) { fixSet = BankSetTarget(id: made) }
            making = false
        }
    }

    private func ask(_ r: RedPen.Record) {
        let words = RedPen.askWhy(r)
        close?()
        // the sheet is on its way out: the chat comes up after it
        Task { @MainActor in
            if close != nil { try? await Task.sleep(for: .milliseconds(450)) }
            ClaudeChatSession.open(looking: "A marked answer", draft: words)
        }
    }
}

/// One line of the markscheme: its sign, what he lost it for, and, pressed, what was needed with the mark to change.
struct RedPenPointRow: View {
    let at: Int
    let point: RedPen.Point
    let open: Bool
    let press: () -> Void
    let give: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: press) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: point.unsure ? "questionmark" : point.right ? "checkmark" : "xmark").font(.system(size: 15, weight: .bold))
                        .foregroundStyle(tone).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(point.said.isEmpty ? point.need : point.said).font(.nx(.callout)).foregroundStyle(.primary)
                        let under: String = RedPen.beside(point)
                        if !under.isEmpty { Text(under).font(.nx(.caption)).foregroundStyle(point.right && !point.unsure ? Kit.muted : tone) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 6)
                    Text("\(RedPen.marks(point.got)) of \(RedPen.marks(point.of))").font(.nx(.caption)).foregroundStyle(Kit.muted).monospacedDigit()
                }
                .padding(.vertical, 10).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("redpen-point-\(at + 1)")
            .accessibilityValue(point.unsure ? "not read" : point.right ? "right" : "lost")
            if open { more }
        }
    }

    private var tone: Color { point.unsure ? Theme.dynamic(Tok.warn) : point.right ? Theme.accent : Theme.late }

    private var more: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Needed: " + point.need).font(.nx(.callout)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("redpen-need")
            if !point.why.isEmpty { Text(point.why).font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Text("Your marks").font(.nx(.caption)).foregroundStyle(Kit.muted)
                ForEach(Array(0...Swift.max(1, Int(point.of))), id: \.self) { n in
                    let on: Bool = point.got == Double(n)
                    Button("\(n)") { give(Double(n)) }
                        .font(.nx(.callout, .semibold)).monospacedDigit()
                        .frame(minWidth: 44, minHeight: 44)
                        .foregroundStyle(on ? Theme.accent : Color.primary)
                        .background(on ? Kit.accentWash : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .buttonStyle(.plain)
                        .accessibilityLabel(n == 1 ? "1 mark" : "\(n) marks")
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("redpen-give-\(n)")
                }
            }
        }
        .padding(.leading, 30).padding(.bottom, 12)
    }
}

/// Fix it's two questions, over whatever the answer was marked on. Opening one's board full screen puts this away: the board is under it.
struct RedPenSetCover: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workstreamId: String
    let set: String

    var body: some View {
        NavigationStack {
            BankSetView(workstreamId: workstreamId, set: set)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("redpen-set-done") }
                }
        }
        .onChange(of: store.openBoard?.path) { dismiss() }
    }
}

/// The photos an answer was marked from, one under the other.
struct RedPenPhotos: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let record: RedPen.Record
    @State private var pages: [UIImage] = []

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(pages.enumerated()), id: \.offset) { i, img in
                Image(uiImage: img).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .accessibilityLabel("Your answer, page \(i + 1)")
                    .accessibilityIdentifier("redpen-photo-\(i + 1)")
            }
        }
        .task(id: record.key) {
            guard let w = store.snapshot.workstreams[workstreamId] else { return }
            let files: [URL] = record.pages().map { store.folder.appendingPathComponent(w.folder + "/study/" + $0) }
            pages = await Task.detached(priority: .userInitiated) { files.compactMap { (try? Data(contentsOf: $0)).flatMap { UIImage(data: $0) } } }.value
        }
    }
}
