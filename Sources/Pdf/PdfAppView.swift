import NexusCore
import PDFKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Nexus PDF over the window while it is open (App.swift puts it on the window's root).
    func nexusPdfHost() -> some View { modifier(PdfHost()) }
}

private struct PdfHost: ViewModifier {
    @Bindable private var pdf = NexusPdf.shared
    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $pdf.shown, onDismiss: {
            let after = pdf.afterClose
            pdf.afterClose = nil
            after?()
        }) { PdfAppView() }
    }
}

/// Nexus PDF: the tabs along the top, the tools under them, the PDF, and the start page when no PDF is in front.
struct PdfAppView: View {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Bindable private var pdf = NexusPdf.shared
    @AppStorage("pdfAuthor") private var author = ""
    @State private var closing: PdfTab?

    var body: some View {
        VStack(spacing: 0) {
            tabsRow
            Divider()
            if let t = pdf.active {
                PdfTabView(tab: t).id(t.id)
            } else {
                PdfStart()
            }
        }
        .background(Kit.page)
        .swipeBack { pdf.shown = false }
        .onAppear {
            PdfMark.me = author
            PdfMark.measure = { s, size, bold in
                let f = UIFont(name: bold ? "Helvetica-Bold" : "Helvetica", size: CGFloat(size)) ?? .systemFont(ofSize: CGFloat(size))
                return Double((s as NSString).size(withAttributes: [.font: f]).width)
            }
        }
        .onChange(of: author) { _, a in PdfMark.me = a }
        .confirmationDialog(closing.map { "Save the changes to “\($0.name)”?" } ?? "", isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }),
                            titleVisibility: .visible) {
            if let t = closing {
                if !t.unsaved {
                    Button("Save") { if PdfSaving.save(t, store: store, sync: sync) { pdf.close(t) }; closing = nil }
                }
                Button("Don't save", role: .destructive) { pdf.close(t); closing = nil }
                Button("Cancel", role: .cancel) { closing = nil }
            }
        }
        .alert("Nexus PDF", isPresented: Binding(get: { pdf.problem != nil }, set: { if !$0 { pdf.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(pdf.problem ?? "") }
        .sheet(isPresented: $pdf.making) { PdfMakeSheet() }
        .pdfRequestHost()
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }

    private var tabsRow: some View {
        HStack(spacing: 6) {
            Button { pdf.shown = false } label: { Image(systemName: "xmark").font(.nx(.body, .semibold)).frame(width: 36, height: 36) }
                .accessibilityLabel("Close Nexus PDF")
                .accessibilityIdentifier("pdf-app-close")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    Button { pdf.showStart() } label: {
                        Label("Nexus PDF", systemImage: "doc.richtext").labelStyle(.iconOnly).frame(width: 34, height: 30)
                            .background(pdf.activeId == nil ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius))
                    }
                    .accessibilityLabel("Start page")
                    .accessibilityIdentifier("pdf-start-tab")
                    ForEach(pdf.tabs) { t in tabChip(t) }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Kit.rests)
    }

    private func tabChip(_ t: PdfTab) -> some View {
        let on = pdf.activeId == t.id
        return HStack(spacing: 4) {
            Button { pdf.activeId = t.id } label: {
                HStack(spacing: 5) {
                    Image(systemName: "doc.text").font(.nx(.caption))
                    Text(t.name).font(.nx(.subheadline, on ? .semibold : .regular)).lineLimit(1).frame(maxWidth: Device.isPhone ? 120 : 200)
                    if t.dirty { Circle().fill(Theme.accent).frame(width: 6, height: 6).accessibilityLabel("not saved") }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pdf-tab")
            Button { if t.dirty { closing = t } else { pdf.close(t) } } label: { Image(systemName: "xmark").font(.nx(.caption2, .bold)).foregroundStyle(Kit.muted) }
                .buttonStyle(.plain)
                .accessibilityLabel("Close " + t.name)
                .accessibilityIdentifier("pdf-tab-close")
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(on ? Kit.page : .clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius))
        .overlay(RoundedRectangle(cornerRadius: Kit.chipRadius).stroke(on ? Kit.line : .clear))
        .accessibilityElement(children: .contain)
    }
}

/// Save for a tab: into its file, then the data folder and sync told. Says what went wrong instead of throwing.
@MainActor
enum PdfSaving {
    @discardableResult
    static func save(_ t: PdfTab, store: NexusStore, sync: SyncService) -> Bool {
        do {
            try t.save()
            if let p = t.dataPath {
                store.didWrite(touched: [p])
                sync.wake(touched: [p])
            }
            return true
        } catch {
            NexusPdf.shared.problem = "Couldn't save “\(t.name)”: \(error.localizedDescription)"
            return false
        }
    }
}

/// A PDF as a file for the share sheet and Save to Files.
struct PdfFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// One PDF open: its tools, the side (pages, contents, comments, layers), the page, and the bars for what is picked.
struct PdfTabView: View {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Bindable var tab: PdfTab
    @AppStorage("pdfFingerDraws") private var fingerDraws = false
    @AppStorage("pdfAuthor") private var author = ""
    /// the side beside the page (iPad) is kept open or shut between launches; as a sheet over the page (iPhone, narrow
    /// iPad) it always starts shut, or a side opened once covers every PDF opened after it (PR 158 run 2)
    @AppStorage("pdfSide") private var sideKept = true
    @State private var sideSheet = false
    private var sideOn: Binding<Bool> { wide ? $sideKept : $sideSheet }
    @State private var side: PdfSide.Pane = .pages
    @State private var finding = false
    @State private var asked: PdfAsk?
    @State private var picked: PDFSelection?
    @State private var organizing = false
    @State private var halfShare = 0.5
    @State private var halfLink = PdfLink(same: false)
    /// Print or save, Earlier copies, All tools and Form data share one sheet
    @State private var pane: PdfPane?
    @State private var fieldsSheet = false
    @State private var exporting = false
    @State private var exportDoc = PdfFile(data: Data())
    @State private var nameSheet = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoAt: (page: Int, at: CGPoint)?
    @State private var choosingPhoto = false
    @State private var password = ""
    @State private var saved = false
    @FocusState private var findFocus: Bool

    private var wide: Bool { !Device.isPhone }
    /// the one sheet's screen: picked here, or asked for by the tab (a Pages tool, signing with a digital ID)
    private var paneShown: Binding<PdfPane?> {
        Binding(get: {
            if let pane { return pane }
            if let t = tab.pageTool { return .pageTool(t) }
            if let s = tab.signing { return .digital(s) }
            return nil
        }, set: { p in
            pane = p
            if p == nil { tab.pageTool = nil; tab.signing = nil }
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            if tab.locked { lockedPage } else if let problem = tab.problem { problemPage(problem) } else {
                if let draft = tab.form {
                    PdfFormBar(tab: tab, draft: draft, fields: wide ? nil : { fieldsSheet = true })
                } else {
                    PdfToolbar(tab: tab, finding: $finding, sideOn: sideOn, organize: { withAnimation(Kit.snap) { organizing = true } }, print: { pane = .print }, save: save,
                               more: AnyView(moreMenu))
                }
                Divider()
                if tab.form == nil { PdfSignedBar(tab: tab) { pane = .signatures } }
                if tab.form == nil, tab.asking == nil { PdfAskMineBar(tab: tab) }
                if finding && tab.form == nil { findBar; Divider() }
                HStack(spacing: 0) {
                    if let draft = tab.form, wide {
                        PdfFieldsPanel(tab: tab, draft: draft).frame(width: 300)
                        Divider()
                    } else if sideKept && wide {
                        PdfSide(tab: tab, pane: $side).frame(width: tab.layers == nil ? 260 : 310)
                        Divider()
                    }
                    if let other = besideTab { halves(other) } else { canvas }
                }
            }
        }
        .sheet(isPresented: Binding(get: { fieldsSheet && tab.form != nil }, set: { fieldsSheet = $0 })) {
            if let draft = tab.form { PdfFieldsPanel(tab: tab, draft: draft, close: { fieldsSheet = false }).presentationDetents([.medium, .large]) }
        }
        .sheet(isPresented: Binding(get: { sideSheet && !wide && tab.form == nil }, set: { sideSheet = $0 })) {
            PdfSide(tab: tab, pane: $side)
                .modifier(PdfCardSheets(cards: tab.cards, front: true))
                .modifier(SheetUndoBar())
                .presentationDetents([.medium, .large])
        }
        .modifier(PdfCardsHost(tab: tab, covered: sideSheet && !wide && tab.form == nil, uncover: { sideSheet = false }))
        .sheet(item: Binding(get: { sheetAsk }, set: { asked = $0 })) { a in askSheet(a) }
        .sheet(item: paneShown) { p in
            switch p {
            case .print: PdfPrintSheet(tab: tab)
            case .versions: PdfVersionsSheet(tab: tab)
            case .tools: PdfAllTools(tab: tab)
            case .formData: PdfFormDataSheet(tab: tab)
            case .signatures: PdfOwnSheet { close in PdfTSignatures(tab: tab, close: close).navigationTitle("Digital signatures") }
            case .digital(let ask): PdfOwnSheet { close in PdfTDigital(tab: tab, ask: ask, close: close) }
            case .pageTool(let t): PdfPageToolSheet(tab: tab, tool: t)
            }
        }
        .alert("Your name on comments", isPresented: $nameSheet) {
            TextField("Name", text: $author)
            Button("Done") {}
        } message: { Text("Shown beside each comment, reply and dated stamp you make.") }
        .fileExporter(isPresented: $exporting, document: exportDoc, contentType: .pdf, defaultFilename: tab.name) { r in
            if case .success(let u) = r, tab.unsaved { tab.moved(to: u) }
        }
        .photosPicker(isPresented: $choosingPhoto, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in placePhoto(item) }
        .onChange(of: tab.tool) { _, _ in picked = nil; tab.cards.picked = nil }
        .onAppear { if tab.dirty == false { tab.refreshUndo() } }
        .overlay(alignment: .top) { PdfEditStatus(tab: tab).padding(.top, 96) }
        .overlay(alignment: .top) {
            if saved {
                Text("Saved into the PDF").font(.nx(.subheadline, .semibold)).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule()).padding(.top, 60).transition(.opacity)
                    .accessibilityIdentifier("pdf-saved")
            }
        }
        .background(KeyCommands(tab: tab, save: save, find: { finding = true; findFocus = true }))
        .overlay {
            if organizing {
                PdfOrganize(tab: tab, close: { withAnimation(Kit.snap) { organizing = false } })
                    .transition(.move(edge: .bottom))
            }
        }
        .overlay {
            switch tab.reading {
            case .mindMap: PdfMindMapScreen(tab: tab, close: { tab.reading = nil })
            case .translation(let language): PdfTranslationScreen(tab: tab, language: language, close: { tab.reading = nil })
            case nil: EmptyView()
            }
        }
    }

    // MARK: pieces

    private var canvas: some View {
        ZStack(alignment: .bottom) {
            PdfCanvas(tab: tab, ask: { asked = $0; afterAsk($0) }, picked: { picked = $0 })
                .ignoresSafeArea(.container, edges: .bottom)
            if tab.placing != nil { PdfPlaceSign(tab: tab).ignoresSafeArea(.container, edges: .bottom) }
            if let d = tab.asking {
                PdfAskBoxes(tab: tab, draft: d, people: d.people, own: d.own, who: d.who).ignoresSafeArea(.container, edges: .bottom)
                PdfAskBar(tab: tab, draft: d).padding(12)
            } else if tab.placing != nil { PdfPlaceBar(tab: tab).padding(12) } else { bars.padding(12) }
        }
    }

    /// Show beside (PdfReader.swift): the open PDF in the other half; never on the iPhone, nor while a form is prepared
    private var besideTab: PdfTab? {
        guard wide, tab.form == nil, let id = tab.besideId else { return nil }
        return NexusPdf.shared.tabs.first { $0.id == id }
    }

    /// this PDF, with the tools (its name underlined), and the other to read, the divider between them
    private func halves(_ other: PdfTab) -> some View {
        GeometryReader { g in
            let left = max(160, (g.size.width - 16) * halfShare)
            HStack(spacing: 0) {
                if tab.besideFirst {
                    PdfHalf(tab: tab, other: other, link: halfLink).frame(width: left)
                    PdfDivider(share: $halfShare, whole: g.size.width)
                    activeHalf
                } else {
                    activeHalf.frame(width: left)
                    PdfDivider(share: $halfShare, whole: g.size.width)
                    PdfHalf(tab: tab, other: other, link: halfLink)
                }
            }
        }
    }

    private var activeHalf: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(tab.name).font(.nx(.subheadline, .semibold)).lineLimit(1).accessibilityIdentifier("pdf-half-active")
                Spacer(minLength: 0)
                Text("With the tools").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 38)
            .background(Kit.page)
            Rectangle().fill(Theme.accent).frame(height: 2)
            canvas
        }
    }

    /// ⋯ › Show beside: another place in this PDF, or another open one
    @ViewBuilder private var besideMenu: some View {
        if wide {
            Menu {
                Button("This PDF, at another place") { tab.besideId = tab.id }.accessibilityIdentifier("pdf-beside-self")
                ForEach(NexusPdf.shared.tabs.filter { $0.id != tab.id }) { t in Button(t.name) { tab.besideId = t.id } }
                if tab.besideId != nil { Button("Close the other half") { tab.besideId = nil } }
            } label: { Label("Show beside", systemImage: "rectangle.split.2x1") }
                .accessibilityIdentifier("pdf-more-beside")
        }
    }

    private var lockedPage: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.doc").font(.system(size: 44)).foregroundStyle(Kit.muted)
            Text("“\(tab.name)” has a password").font(.nx(.headline))
            SecureField("Password", text: $password).textFieldStyle(.kit).frame(maxWidth: 280)
                .onSubmit { if !tab.unlock(password) { NexusPdf.shared.problem = "That password didn't open it." } }
            Button("Open") { if !tab.unlock(password) { NexusPdf.shared.problem = "That password didn't open it." } }.buttonStyle(.kitPrimary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func problemPage(_ s: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 40)).foregroundStyle(Kit.muted)
            Text(s).font(.nx(.body)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Kit.muted)
            TextField("Find in this PDF", text: $tab.find)
                .textFieldStyle(.plain)
                .focused($findFocus)
                .submitLabel(.search)
                .onSubmit { if tab.found.isEmpty { tab.runFind() } else { tab.step(1) } }
                .onChange(of: tab.find) { _, _ in tab.runFind() }
                .accessibilityIdentifier("pdf-find-field")
            Text(tab.find.isEmpty ? "" : tab.found.isEmpty ? "None" : "\(tab.foundAt + 1) of \(tab.found.count)")
                .font(.nx(.caption)).foregroundStyle(Kit.muted).monospacedDigit()
                .accessibilityIdentifier("pdf-find-count")
            Button { tab.step(-1) } label: { Image(systemName: "chevron.up") }.disabled(tab.found.isEmpty).accessibilityLabel("Previous")
            Button { tab.step(1) } label: { Image(systemName: "chevron.down") }.disabled(tab.found.isEmpty).accessibilityLabel("Next")
            Button("Done") { finding = false; tab.find = ""; tab.runFind() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .onAppear { findFocus = true }
    }

    /// the bars over the page's foot: words picked, a mark picked, points being tapped
    @ViewBuilder
    private var bars: some View {
        if let sel = picked, tab.tool == .select {
            // the names where they fit in one line; the iPhone has the marks as pictures (six names there broke in mid-word)
            VStack(spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    wordsBar(sel, icons: false)
                    wordsBar(sel, icons: true)
                }
                if tab.cards.on, let light = PdfLights.of(sel, in: tab.doc) { PdfCardButtons(tab: tab, light: light, done: clearPicked) }
            }
            .softButton()
            .font(.nx(.subheadline))
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius))
            .accessibilityElement(children: .contain)
        } else if let pick = tab.pickedPicture, tab.tool == .edit, tab.editKind == .content {
            PdfPictureBar(tab: tab, pick: pick)
        } else if let l = tab.cards.picked, tab.cards.on, tab.tool == .select {
            PdfCardButtons(tab: tab, light: l)
                .softButton()
                .font(.nx(.subheadline))
                .padding(8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius))
                .accessibilityElement(children: .contain)
        } else if let m = tab.selectedMark, tab.tool == .select {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Text(m.name).font(.nx(.subheadline, .semibold)).accessibilityIdentifier("pdf-picked-name")
                    if m.kind != .stamp || m.img == nil {
                        PdfColours(color: Binding(get: { m.color }, set: { c in var n = m; n.color = c; tab.change(n, name: "Colour") }))
                    }
                    Button { asked = .note(m.id) } label: { Label("Comment", systemImage: "text.bubble") }.accessibilityIdentifier("pdf-picked-comment")
                    Button(role: .destructive) { tab.remove(m.id) } label: { Label("Delete", systemImage: "trash") }.accessibilityIdentifier("pdf-picked-delete")
                }
                if tab.cards.on, let light = PdfLights.of(m) { PdfCardButtons(tab: tab, light: light) }
            }
            .softButton()
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius))
            .accessibilityElement(children: .contain)
        } else if !tab.pending.isEmpty {
            HStack(spacing: 10) {
                Text("\(tab.pending.count / 2) points · tap more, then Done").font(.nx(.subheadline))
                Button("Done") { tab.finishPending() }.mainButton().tint(Theme.accent).accessibilityIdentifier("pdf-points-done")
                Button("Cancel") { tab.endPending() }.softButton()
            }
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius))
            .accessibilityElement(children: .contain)
        }
    }

    private func wordsBar(_ sel: PDFSelection, icons: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(PdfTextStyle.allCases) { s in
                Button { tab.mark(sel, as: s); clearPicked() } label: { barLabel(s.title, s.icon, icons) }.accessibilityIdentifier("pdf-words-" + s.rawValue)
            }
            Divider().frame(height: 20)
            Button { commentOn(sel) } label: { barLabel("Comment", "text.bubble", icons) }.accessibilityIdentifier("pdf-words-comment")
            Button { UIPasteboard.general.string = sel.string; clearPicked() } label: { barLabel("Copy", "doc.on.doc", icons) }
                .accessibilityIdentifier("pdf-words-copy")
        }
    }
    @ViewBuilder
    private func barLabel(_ title: String, _ icon: String, _ icons: Bool) -> some View {
        if icons { Image(systemName: icon).frame(minWidth: 22, minHeight: 22).accessibilityLabel(title) } else { Text(title).lineLimit(1).fixedSize() }
    }

    private var moreMenu: some View {
        Menu {
            Section("View") {
                Picker("Pages", selection: $tab.layout) { ForEach(PdfLayout.allCases) { Text($0.title).tag($0) } }
                Toggle("Dark pages", isOn: $tab.dark)
                besideMenu
            }
            Section("Form") {
                Button { tab.startForm() } label: { Label("Prepare form", systemImage: "rectangle.and.pencil.and.ellipsis") }
                    .accessibilityIdentifier("pdf-prepare-form")
                Button { pane = .formData } label: { Label("Form data…", systemImage: "tablecells") }
                    .accessibilityIdentifier("pdf-form-data")
            }
            Section("Edit") {
                Button { tab.tool = .edit } label: { Label("Edit words and pictures", systemImage: "character.cursor.ibeam") }
                Menu { PdfPagesMenu(tab: tab) } label: { Label("Pages", systemImage: "doc.on.doc") }.accessibilityIdentifier("pdf-more-pages")
                Button { NexusPdf.shared.making = true } label: { Label("Make a PDF…", systemImage: "doc.badge.gearshape") }
                    .accessibilityIdentifier("pdf-more-make")
            }
            if PdfAllTools.available {
                Button { pane = .tools } label: { Label("All tools…", systemImage: "square.grid.3x3") }.accessibilityIdentifier("pdf-all-tools")
            }
            Section {
                Button { pane = .print } label: { Label("Print or save…", systemImage: "printer") }.accessibilityIdentifier("pdf-print-menu")
                Button { pane = .versions } label: { Label("Earlier copies", systemImage: "clock.arrow.circlepath") }
                Button { saveCopy() } label: { Label("Save a copy…", systemImage: "square.and.arrow.down.on.square") }
                Button { share() } label: { Label("Share…", systemImage: "square.and.arrow.up") }
            }
            Section {
                Toggle("Draw with a finger too", isOn: $fingerDraws)
                Toggle("Pen pressure", isOn: $tab.press)
                Button { nameSheet = true } label: { Label(author.isEmpty ? "Your name on comments…" : "Comments by \(author)", systemImage: "person") }
            }
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 34, height: 34)
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("pdf-more")
    }

    // MARK: asks from the page

    /// the asks that need a sheet; a picture goes to the photo picker instead
    private var sheetAsk: PdfAsk? {
        if case .image = asked { return nil }
        return asked
    }

    private func afterAsk(_ a: PdfAsk) {
        if case .image(let p, let at) = a {
            photoAt = (p, at)
            asked = nil
            choosingPhoto = true
        }
    }

    @ViewBuilder
    private func askSheet(_ a: PdfAsk) -> some View {
        switch a {
        case .note(let id), .callout(let id): PdfCommentSheet(tab: tab, id: id)
        case .textBox(let p, let at, let existing): PdfTextBoxSheet(tab: tab, page: p, at: at, existing: existing)
        case .sign(let p, let at): PdfSignSheet(digital: { signDigitally(nil) }) { png in place(png, kind: "signature", page: p, at: at, width: 160) }
        case .image: EmptyView()
        case .date(let a, let fmt): PdfDateSheet(tab: tab, field: a, fmt: fmt)
        case .signField(let p, let r): PdfSignSheet(digital: { signDigitally(PdfSignAsk.Field(page: p, rect: r)) }) { png in placeIn(png, page: p, rect: r) }
        case .editWords(let p, let l): PdfWordsSheet(tab: tab, page: p, line: l)
        case .addWords(let p, let at, let dir): PdfWordsSheet(tab: tab, page: p, line: nil, at: at, dir: dir)
        case .link(let p, let a, let r): PdfLinkSheet(tab: tab, page: p, existing: a, rect: r)
        }
    }

    /// With a digital ID… in Sign: its own sheet once this one is gone
    private func signDigitally(_ field: PdfSignAsk.Field?) {
        asked = nil
        tab.tool = .select
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { tab.signing = PdfSignAsk(field: field) }
    }

    /// Sign here: the signature fitted into the form's signature field
    private func placeIn(_ data: Data, page: Int, rect r: CGRect) {
        guard let img = UIImage(data: data), img.size.width > 0, img.size.height > 0 else { return }
        let aspect = Double(img.size.width / img.size.height)
        let w = min(Double(r.width) - 4, (Double(r.height) - 4) * aspect)
        place(data, kind: "signature", page: page, at: CGPoint(x: r.midX, y: r.midY), width: max(20, w))
    }

    /// a signature or a picture onto the page, `at` its middle
    private func place(_ data: Data, kind: String, page: Int, at: CGPoint, width: Double) {
        guard let img = UIImage(data: data), img.size.width > 0 else { return }
        let h = width * Double(img.size.height / img.size.width)
        let mime = kind == "signature" ? "image/png" : "image/jpeg"
        let x = Double(at.x), y = Double(at.y)
        let m = PdfMark(page: page, kind: .stamp, color: "#000000", width: 1, rect: [x - width / 2, y - h / 2, x + width / 2, y + h / 2],
                        stamp: kind, img: "data:\(mime);base64," + data.base64EncodedString())
        tab.add(m, name: kind == "signature" ? "Sign" : "Add picture")
        tab.tool = .select
        tab.selected = m.id
    }

    private func placePhoto(_ item: PhotosPickerItem?) {
        guard let item, let at = photoAt else { return }
        photoItem = nil
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self), let ui = UIImage(data: data) else { return }
            // at most 1600 points across, as a JPEG: a phone photo stays light in the PDF
            let k = min(1, 1600 / max(ui.size.width, ui.size.height))
            let size = CGSize(width: ui.size.width * k, height: ui.size.height * k)
            let format = UIGraphicsImageRendererFormat.preferred()
            format.scale = 1
            format.preferredRange = .standard
            let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in ui.draw(in: CGRect(origin: .zero, size: size)) }
            guard let jpeg = small.jpegData(compressionQuality: 0.85) else { return }
            place(jpeg, kind: "image", page: at.page, at: at.at, width: 220)
        }
    }

    private func commentOn(_ sel: PDFSelection) {
        guard let p = sel.pages.first, let d = tab.doc, !tab.held({ t in if t === tab { commentOn(sel) } }) else { return }
        let b = sel.bounds(for: p)
        let m = PdfMark(page: d.index(for: p), kind: .note, color: tab.colors[.note] ?? "#ffd54a", width: 1,
                        rect: [Double(b.maxX) + 4, Double(b.maxY) - 22, Double(b.maxX) + 26, Double(b.maxY)], quote: sel.string)
        tab.add(m, name: "Comment")
        clearPicked()
        asked = .note(m.id)
    }

    private func clearPicked() {
        tab.view?.clearSelection()
        picked = nil
    }

    // MARK: saving

    private func save() {
        if tab.unsaved { saveCopy(); return }
        guard PdfSaving.save(tab, store: store, sync: sync) else { return }
        withAnimation { saved = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation { saved = false } }
    }

    private func saveCopy() {
        guard let data = tab.bytes() else { return }
        exportDoc = PdfFile(data: data)
        exporting = true
    }

    /// the PDF as it is now (marks and all), to AirDrop, Mail or Messages
    private func share() {
        guard let data = tab.bytes() else { return }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-share", isDirectory: true).appendingPathComponent(tab.name + ".pdf")
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: u)) != nil else { return }
        PdfShare.present(u)
    }
}

/// ⌘S, ⌘F, ⌘Z, ⇧⌘Z with a keyboard, as on the laptop
private struct KeyCommands: View {
    let tab: PdfTab
    let save: () -> Void
    let find: () -> Void
    var body: some View {
        ZStack {
            Button("Save") { save() }.keyboardShortcut("s", modifiers: .command)
            Button("Find") { find() }.keyboardShortcut("f", modifiers: .command)
            Button("Undo") { tab.undoLast() }.keyboardShortcut("z", modifiers: .command).disabled(!tab.canUndo)
            Button("Redo") { tab.redoLast() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!tab.canRedo)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A row of colours to pick from (the laptop's swatches).
struct PdfColours: View {
    @Binding var color: String
    static let all = ["#111111", "#d93025", "#e8710a", "#ffd54f", "#188038", "#1a73e8", "#1d2650", "#a142f4"]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Self.all, id: \.self) { c in
                Button { color = c } label: {
                    Circle().fill(Color(uiColor: PdfMarkAnnotation.ui(c))).frame(width: 22, height: 22)
                        .overlay(Circle().stroke(Kit.ink, lineWidth: color.lowercased() == c ? 2 : 0).padding(-3))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Colour " + c)
            }
        }
    }
}

/// The sheets the PDF window opens from its toolbar and ⋯ menu.
enum PdfPane: Identifiable {
    case print, versions, tools, formData, signatures
    /// signing with a digital ID, asked for from Sign through `tab.signing`
    case digital(PdfSignAsk)
    /// one of Edit's Pages tools (page numbers, watermark, crop…), asked for through `tab.pageTool`
    case pageTool(PdfPageTool)
    var id: String {
        switch self {
        case .print: return "print"
        case .versions: return "versions"
        case .tools: return "tools"
        case .formData: return "formData"
        case .signatures: return "signatures"
        case .digital: return "digital"
        case .pageTool(let t): return "page-" + t.rawValue
        }
    }
}
