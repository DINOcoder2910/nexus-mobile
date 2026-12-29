import SwiftUI
import NexusCore

/// The Make smaller box (one for every place it is offered): which way, how far it is, and what came of it: the size before and after,
/// Share, and Undo. In Files, Hide closes it and the work goes on; for a thing shared into Nexus nothing is kept unless you say so.
struct SmallerSheet: View {
    let ask: SmallerAsk
    /// a shared thing's smaller file taken on into the Share to Nexus sheet, to be put in a place
    var keep: ((URL) -> Void)?
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var jobs = SmallerJobs.shared
    @State private var job: UUID?
    @State private var bySize = false
    @State private var typed = "10"
    @State private var ready = false
    @FocusState private var typing: Bool

    private var mb: Double? { Smaller.typed(typed) }
    private var thing: String { ask.kind == .film ? "The video" : "The file" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let j = jobs.job(job) { working(j) } else if ready { pick }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(Kit.page)
            .navigationTitle("Make smaller")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // (while it works, its own Cancel and Hide stand under the bar)
                    if jobs.job(job)?.going != true { Button(job == nil ? "Cancel" : "Done") { dismiss() }.accessibilityIdentifier("smaller-done") }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(ask.rel == nil && jobs.job(job)?.going == true)
        .onAppear(perform: begin)
        .onDisappear {
            if ask.rel == nil, let j = jobs.job(job), j.going { jobs.cancel(j.id) }
            jobs.close(job)
        }
    }

    private func begin() {
        guard !ready else { return }
        ready = true
        if let j = jobs.going(ask.url) { show(j.id); return }
        switch ask.open {
        case .choose: break
        case .typing:
            bySize = true
            // (the iPad's number pad is a bubble that opened before the box had its place and stood on it: there it comes on a tap)
            typing = Device.isPhone
        case .go(let mb): go(mb)
        }
    }
    private func show(_ id: UUID) { job = id; jobs.shown = id }
    private func go(_ mb: Double?) { typing = false; show(jobs.start(ask, mb: mb, store: store)) }

    // MARK: which way

    @ViewBuilder private var pick: some View {
        file(ask.name, size: (try? ask.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize)
        VStack(spacing: 0) {
            way(false, "Keep the quality", "The smallest file that looks the same", "smaller-keep")
            Divider().padding(.leading, 48)
            way(true, "Under a size", "The best quality that fits", "smaller-size")
        }
        .kitSurface()
        if bySize {
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { sizes }
                    VStack(alignment: .leading, spacing: 8) { sizes }
                }
                HStack(spacing: 8) {
                    TextField("10", text: $typed)
                        .textFieldStyle(KitFieldStyle())
                        .keyboardType(.decimalPad)
                        .focused($typing)
                        .frame(maxWidth: 120)
                        .accessibilityLabel("Megabytes")
                        .accessibilityIdentifier("smaller-mb")
                    Text("MB").font(.nx(.body)).foregroundStyle(Kit.muted)
                }
            }
        }
        Text("A new file is made\(ask.rel == nil ? ", to share on" : " beside it"). \(thing) itself isn’t touched.")
            .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        Button { go(bySize ? mb : nil) } label: { Text("Make smaller").frame(maxWidth: .infinity) }
            .mainButton()
            .controlSize(.large)
            .disabled(bySize && mb == nil)
            .accessibilityIdentifier("smaller-go")
    }

    private var sizes: some View {
        ForEach(Smaller.sizes) { s in
            Button { typed = String(Int(s.mb)) } label: {
                Text("\(Int(s.mb)) MB" + (s.takes.map { " \($0)" } ?? "")).font(.nx(.callout, mb == s.mb ? .semibold : .regular)).fixedSize()
            }
            .softButton()
            .tint(mb == s.mb ? Theme.accent : Kit.muted)
            .accessibilityAddTraits(mb == s.mb ? .isSelected : [])
            .accessibilityIdentifier("smaller-mb-\(Int(s.mb))")
        }
    }

    private func way(_ v: Bool, _ title: String, _ sub: String, _ id: String) -> some View {
        Button { bySize = v; typing = false } label: {
            HStack(spacing: 12) {
                Image(systemName: bySize == v ? "checkmark.circle.fill" : "circle").font(.nx(.title3)).foregroundStyle(bySize == v ? Theme.accent : Kit.faint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    Text(sub).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(bySize == v ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func file(_ name: String, size: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(2).truncationMode(.middle).accessibilityIdentifier("smaller-file")
            if let size { Text(SmallerJobs.size(size)).font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize() }
        }
    }

    // MARK: how far, and what came of it

    @ViewBuilder private func working(_ j: SmallerJobs.Job) -> some View {
        if j.going {
            file(ask.name, size: nil)
            ProgressView(value: min(1, max(0, j.k))).tint(Theme.accent).accessibilityLabel("How far it is").accessibilityIdentifier("smaller-bar")
            Text([j.note, "\(Int(j.k * 100))%", j.left.map(Smaller.left)].compactMap { $0 }.joined(separator: " · "))
                .font(.nx(.callout)).monospacedDigit().foregroundStyle(Kit.muted).accessibilityIdentifier("smaller-now")
            if ask.kind == .film { Text("Keep Nexus open while it is made.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            HStack(spacing: 10) {
                Button("Cancel") { jobs.cancel(j.id); dismiss() }.softButton().accessibilityIdentifier("smaller-cancel")
                if ask.rel != nil { Button("Hide") { dismiss() }.softButton().accessibilityIdentifier("smaller-hide") }
            }
        } else if let made = j.made, let out = j.out {
            file(made.lastPathComponent, size: nil)
            sums(out)
            Text(Smaller.howGood(ask.kind, mb: j.mb, out)).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("smaller-how")
            Button { PdfShare.present(made) } label: { Label("Share…", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                .mainButton().controlSize(.large).accessibilityIdentifier("smaller-share")
            HStack(spacing: 10) {
                if let keep { Button("Keep it in Nexus…") { dismiss(); keep(made) }.softButton().accessibilityIdentifier("smaller-place") }
                Button("Undo") { jobs.undo(ask, made); dismiss() }.softButton().accessibilityIdentifier("smaller-undo")
            }
        } else {
            file(ask.name, size: j.out?.before)
            Text(j.out.map { Smaller.whyNot(mb: j.mb, $0) } ?? j.error ?? "It didn’t work.").font(.nx(.body)).foregroundStyle(Kit.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("smaller-why").accessibilityValue(TestHooks.smallerSaw)
            if let why = j.out?.why, why != .under {
                Button(why == .cant ? "Another size…" : "Under a size…") { jobs.close(j.id); job = nil; bySize = true }
                    .softButton().accessibilityIdentifier("smaller-other")
            }
        }
    }

    private func sums(_ o: Smaller.Out) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { sum("Before", o.before); Image(systemName: "arrow.right").foregroundStyle(Kit.faint); sum("After", o.after); Spacer(minLength: 0); off(o) }
            VStack(alignment: .leading, spacing: 10) { sum("Before", o.before); sum("After", o.after); off(o) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Before \(SmallerJobs.size(o.before)), after \(SmallerJobs.size(o.after)), \(o.percentOff)% smaller")
        .accessibilityIdentifier("smaller-sums")
    }
    private func sum(_ word: String, _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(word).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            Text(SmallerJobs.size(n)).font(.nx(.title3, .semibold)).monospacedDigit().foregroundStyle(Kit.ink).fixedSize()
        }
    }
    private func off(_ o: Smaller.Out) -> some View {
        Text("\(o.percentOff)% smaller").font(.nx(.callout, .medium)).foregroundStyle(Theme.accent).fixedSize()
    }
}

/// Files' hold menu: the ways, for a file that can be made smaller.
struct SmallerMenu: View {
    let url: URL
    let rel: String
    let open: (SmallerAsk) -> Void

    var body: some View {
        if let kind = Smaller.kind(name: url.lastPathComponent) {
            Menu {
                Button { ask(kind, .go(nil)) } label: { Label("Keep the quality", systemImage: "sparkles") }.accessibilityIdentifier("files-smaller-keep")
                Divider()
                ForEach(Smaller.sizes) { s in
                    Button(s.label) { ask(kind, .go(s.mb)) }.accessibilityIdentifier("files-smaller-\(Int(s.mb))")
                }
                Button("Under a size…") { ask(kind, .typing) }.accessibilityIdentifier("files-smaller-size")
            } label: { Label("Make smaller", systemImage: "arrow.down.right.and.arrow.up.left") }
        }
    }
    private func ask(_ kind: Smaller.Kind, _ how: SmallerAsk.Open) {
        open(SmallerAsk(url: url, name: url.lastPathComponent, kind: kind, rel: rel, open: how))
    }
}
