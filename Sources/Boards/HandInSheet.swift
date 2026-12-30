import SwiftUI
import NexusCore

/// Hand in a problem set (as the laptop's board/handin.tsx): a board as one PDF with its pages matched to the questions, as Gradescope asks
/// for them. Pick a question, tap its pages; then the PDF and the list to follow while they are marked on Gradescope. Nexus uploads
/// nothing and says so. The questions are beside the pages on an iPad, above them on an iPhone and in a narrow window.
struct HandInSheet: View {
    @Bindable var m: HandInModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @State private var many = 5
    @State private var renaming: HandIn.Question?
    @State private var newName = ""
    @State private var sharing: SharedFile?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Group {
                switch m.step {
                case .reading(let what): LoadingNote(what: what, now: true, page: true)
                case .empty: EmptyNote(title: "There is nothing on this board to hand in yet.", icon: "checklist").frame(maxHeight: .infinity)
                case .failed(let why):
                    ProblemNote(what: "The pages could not be made: \(why)", id: "handin-failed") { Task { await m.again() } }
                        .padding(20).frame(maxHeight: .infinity, alignment: .top)
                case .match: if let h = m.plan { match(h) }
                case .done: done
                }
            }
            .background(Kit.page)
            .navigationTitle(m.step == .done ? "Your PDF is ready" : "Hand in \(m.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.disabled(m.saving).accessibilityIdentifier("handin-close") }
            }
        }
        .interactiveDismissDisabled(m.saving)
        .task { await m.start() }
        .onChange(of: phase) { _, now in if now != .active { Task { await m.flush() } } }
        .onDisappear { Task { await m.close() } }
        .sheet(item: $sharing) { f in ShareSheet(url: f.url) }
        .alert("Hand in", isPresented: Binding(get: { m.problem != nil }, set: { if !$0 { m.said(nil) } })) {
            Button("OK") { m.said(nil) }
        } message: { Text(m.problem ?? "") }
        .alert("Name of the question", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { q in
            TextField("Question name", text: $newName).accessibilityIdentifier("handin-name")
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { m.change { $0.rename(q.id, name) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("As the problem set calls it.") }
    }

    // MARK: matching

    private func match(_ h: HandIn) -> some View {
        GeometryReader { g in
            if g.size.width >= 680 && !type.isAccessibilitySize {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) { asked(h); pages(h) }.padding(20)
                    }
                    .accessibilityIdentifier("handin-pages")
                    ScrollView { questions(h).padding(16) }
                        .frame(width: 300)
                        .background(Kit.rests)
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14, pinnedViews: .sectionHeaders) {
                        questions(h)
                        Section { pages(h) } header: {
                            asked(h).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).background(Kit.page)
                        }
                    }
                    .padding(16)
                }
                .accessibilityIdentifier("handin-pages")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { foot(h) }
    }

    private func asked(_ h: HandIn) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let q = h.current {
                Text("Tap the pages that answer \(Text(q.name).fontWeight(.semibold))").foregroundStyle(Kit.ink)
            } else {
                Text("Say how many questions there are, then match the pages.").foregroundStyle(Kit.muted)
            }
            if h.wide { warn("This board is very wide: check that the writing is big enough to read") }
        }
        .font(.nx(.callout))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("handin-ask")
    }

    private func warn(_ words: String) -> some View {
        Label(words, systemImage: "exclamationmark.triangle").font(.nx(.footnote)).foregroundStyle(Theme.soon).fixedSize(horizontal: false, vertical: true)
    }

    private func pages(_ h: HandIn) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 240 : 145), spacing: 16, alignment: .top)], spacing: 20) {
            ForEach(Array(m.shots.enumerated()), id: \.offset) { i, shot in page(i + 1, shot, h) }
        }
    }

    private func page(_ p: Int, _ shot: UIImage, _ h: HandIn) -> some View {
        let no = h.number(p), of = h.answers(on: p), mine = h.current?.pages.contains(p) == true
        let title = no.map { "Page \($0)" } ?? "Left out"
        let shape = RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            Button { m.change { $0.press(p) } } label: {
                Image(uiImage: shot).resizable().scaledToFit()
                    .opacity(no == nil ? 0.35 : 1)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(mine ? Theme.accent : Kit.line, lineWidth: mine ? 3 : 1) }
                    .overlay(alignment: .topTrailing) {
                        if mine {
                            Image(systemName: "checkmark.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(Kit.onAccent, Theme.accent).padding(8)
                        }
                    }
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .disabled(h.current == nil)
            .accessibilityLabel(([no == nil ? "A page left out" : title] + of.map(\.name)).joined(separator: ", "))
            .accessibilityAddTraits(mine ? .isSelected : [])
            .accessibilityIdentifier("handin-page-\(p)")
            ViewThatFits(in: .horizontal) {
                HStack { caption(title); Spacer(minLength: 4); leave(p, out: no == nil) }
                VStack(alignment: .leading, spacing: 2) { caption(title); leave(p, out: no == nil) }
            }
            if no != nil {
                if of.isEmpty {
                    if !h.questions.isEmpty { Chip(text: "No question", color: Theme.soon) }
                } else {
                    ForEach(of) { q in Chip(text: q.name, color: q.id == h.picked ? Theme.accent : .secondary) }
                }
            }
        }
    }

    private func caption(_ title: String) -> some View { Text(title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1) }

    private func leave(_ p: Int, out: Bool) -> some View {
        Button(out ? "Put back" : "Leave out") { m.change { $0.leave(p) } }
            .font(.nx(.footnote)).lineLimit(1).buttonStyle(.borderless).accessibilityIdentifier("handin-leave-\(p)")
    }

    private func questions(_ h: HandIn) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if h.questions.isEmpty {
                Stepper(value: $many, in: 1...60) {
                    VStack(alignment: .leading) {
                        Text("How many questions?").font(.nx(.callout)).foregroundStyle(Kit.muted)
                        Text("\(many)").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    }
                }
                .accessibilityIdentifier("handin-many")
                Button("Make the list") { m.change { $0.start(many) } }.softButton().accessibilityIdentifier("handin-start")
            }
            if h.questions.contains(where: \.found) {
                Text("Found on the board. Check them: change a name or its pages, add or remove any.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("handin-found")
            }
            ForEach(Array(h.questions.enumerated()), id: \.element.id) { i, q in question(i + 1, q, h) }
            if !h.questions.isEmpty {
                Button { m.change { $0.add() } } label: { Label("Add a question", systemImage: "plus") }
                    .font(.nx(.callout)).buttonStyle(.borderless).padding(.vertical, 6).accessibilityIdentifier("handin-add")
            }
            ForEach(h.offered, id: \.name) { q in
                HStack {
                    Text("\(q.name) is on the board too").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    Spacer()
                    Button("Add it") { m.change { $0.take(q.name) } }.softButton().controlSize(.small)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func question(_ n: Int, _ q: HandIn.Question, _ h: HandIn) -> some View {
        let on = q.id == h.picked
        return HStack(spacing: 4) {
            Button { m.pick(q.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(q.name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                    Text(h.said(q) + (q.found ? " · found" : "")).font(.nx(.footnote)).foregroundStyle(q.pages.isEmpty ? Theme.soon : Kit.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("handin-q-\(n)")
            Menu {
                Button { newName = q.name; renaming = q } label: { Label("Rename…", systemImage: "pencil") }
                Button(role: .destructive) { m.change { $0.remove(q.id) } } label: { Label("Remove", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(q.name)")
            .accessibilityIdentifier("handin-more-\(n)")
        }
        .padding(.leading, 12).padding(.vertical, 4)
        .background(on ? Kit.accentWash : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }

    private func foot(_ h: HandIn) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !h.questions.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if !h.without.isEmpty { warn("No page yet: \(HandIn.few(h.without))") }
                    if !h.loose.isEmpty { warn("No question: \(h.loose.count > 1 ? "pages" : "page") \(HandIn.few(h.loose.map(String.init)))") }
                    if h.without.isEmpty && h.loose.isEmpty {
                        Label("Every question has its pages", systemImage: "checkmark").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("handin-check")
            }
            HStack(spacing: 12) {
                Picker("Paper", selection: Binding(get: { h.paper }, set: { p in Task { await m.use(p) } })) {
                    Text("Letter").tag(HandIn.Paper.letter)
                    Text("A4").tag(HandIn.Paper.a4)
                }
                .pickerStyle(.segmented).frame(maxWidth: 160).disabled(m.saving).accessibilityIdentifier("handin-paper")
                Spacer(minLength: 0)
                Button(m.saving ? "Saving…" : "Save the PDF") { Task { await m.save() } }
                    .mainButton().disabled(m.saving || !h.canSave).accessibilityIdentifier("handin-save")
            }
            Text("You upload the PDF to Gradescope yourself.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.rests)
    }

    // MARK: the list to follow

    private var done: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                let n = m.plan?.kept.count ?? 0
                Text("\(Text(m.file?.lastPathComponent ?? "").fontWeight(.semibold)), \(n) page\(n == 1 ? "" : "s"). \(m.list.isEmpty ? "Upload it on Gradescope yourself." : "Upload it on Gradescope, then pick these pages for each question:")")
                    .font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("handin-where")
                VStack(spacing: 0) { ForEach(Array(m.list.enumerated()), id: \.element.id) { i, l in tickLine(i + 1, l) } }
                VStack(alignment: .leading, spacing: 10) {
                    Button { if let url = m.file { sharing = SharedFile(url: url) } } label: { Label("Share the PDF…", systemImage: "square.and.arrow.up") }
                        .mainButton().accessibilityIdentifier("handin-share")
                    Button { m.saveBeside() } label: {
                        Label(m.beside == nil ? "Save beside the board" : "Saved beside the board", systemImage: m.beside == nil ? "folder" : "checkmark")
                    }
                    .softButton().disabled(m.beside != nil).accessibilityIdentifier("handin-beside")
                    if !m.list.isEmpty {
                        Button { UIPasteboard.general.string = HandIn.text(m.list); copied = true } label: {
                            Label(copied ? "Copied" : "Copy the list", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .softButton().accessibilityIdentifier("handin-copy")
                    }
                    Button("Back to the pages") { copied = false; m.back() }.buttonStyle(.borderless).padding(.top, 4).accessibilityIdentifier("handin-back")
                }
                .padding(.top, 6)
            }
            .padding(20)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("handin-done")
    }

    private func tickLine(_ n: Int, _ l: HandIn.Line) -> some View {
        let on = m.ticked.contains(l.id)
        return Button { if on { m.ticked.remove(l.id) } else { m.ticked.insert(l.id) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Theme.accent : Kit.muted)
                Text(l.name).foregroundStyle(on ? Kit.muted : Kit.ink).strikethrough(on)
                Spacer(minLength: 8)
                Text(l.text).fontWeight(.semibold).foregroundStyle(l.pages.isEmpty ? Theme.soon : on ? Kit.muted : Kit.ink)
            }
            .font(.nx(.body)).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(l.name), \(l.text)")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("handin-line-\(n)")
    }
}
