import NexusCore
import PDFKit
import PhotosUI
import SwiftUI

/// Edit's settings under the tools (the laptop's Edit bar): words and pictures or links, Add words with how they look, Add picture,
/// New link, and the Pages tools.
struct PdfEditOptions: View {
    @Bindable var tab: PdfTab
    @State private var photo: PhotosPickerItem?

    var body: some View {
        HStack(spacing: 12) {
            Picker("Edit", selection: $tab.editKind) { ForEach(PdfEditKind.allCases) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented).frame(width: Device.isPhone ? 210 : 300)
                .accessibilityIdentifier("pdf-edit-kind")
            if tab.editKind == .content {
                Button { tab.editAdding.toggle() } label: { Label("Add words", systemImage: "character.textbox") }
                    .softButton().controlSize(.small).tint(tab.editAdding ? Theme.accent : Kit.ink)
                    .accessibilityIdentifier("pdf-edit-add-words")
                    .accessibilityValue(tab.editAdding ? "on" : "off")
                Menu {
                    Picker("Font", selection: $tab.editLook.family) { ForEach(PdfFontFamily.allCases) { Text($0.title).tag($0) } }
                } label: { Label(tab.editLook.family.title, systemImage: "textformat") }
                    .tint(Kit.ink)
                Stepper("Size \(Int(tab.editLook.size))", value: $tab.editLook.size, in: 6...96, step: 1).fixedSize()
                PdfColours(color: $tab.editLook.color)
                PhotosPicker(selection: $photo, matching: .images) { Label("Add picture", systemImage: "photo.badge.plus") }
                    .softButton().controlSize(.small).tint(Kit.ink)
                    .accessibilityIdentifier("pdf-edit-add-picture")
                hint(tab.editAdding ? "Tap where the words go" : "Tap a line to change it, or a picture to move, size or swap it")
            } else {
                Button { tab.editAdding.toggle() } label: { Label("New link", systemImage: "link.badge.plus") }
                    .softButton().controlSize(.small).tint(tab.editAdding ? Theme.accent : Kit.ink)
                    .accessibilityIdentifier("pdf-edit-new-link")
                hint(tab.editAdding ? "Drag a box over what the link is on" : "Tap a link to change it or take it out")
            }
            Menu { PdfPagesMenu(tab: tab) } label: { Label("Pages", systemImage: "doc.on.doc") }
                .tint(Kit.ink)
                .accessibilityIdentifier("pdf-edit-pages")
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                tab.addPicture(page: tab.page, data)
            }
        }
    }

    private func hint(_ s: String) -> some View { Text(s).font(.nx(.caption)).foregroundStyle(Kit.muted) }
}

/// The picked picture's bar: Swap picture…, Delete.
struct PdfPictureBar: View {
    let tab: PdfTab
    let pick: PdfPicturePick
    @State private var photo: PhotosPickerItem?

    var body: some View {
        HStack(spacing: 10) {
            Text("Picture").font(.nx(.subheadline, .semibold))
            PhotosPicker(selection: $photo, matching: .images) { Label("Swap picture…", systemImage: "arrow.triangle.2.circlepath") }
                .accessibilityIdentifier("pdf-edit-swap")
            Button(role: .destructive) { tab.deletePicture(pick) } label: { Label("Delete", systemImage: "trash") }
                .accessibilityIdentifier("pdf-edit-delpic")
            Text("Drag to move, a corner to size").font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        .softButton()
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius))
        .accessibilityElement(children: .contain)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task { if let data = try? await item.loadTransferable(type: Data.self) { tab.swapPicture(pick, with: data) } }
        }
    }
}

/// A line of the page's own words to change (or new words to put in): the words, and the font they are written in.
struct PdfWordsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let tab: PdfTab
    let page: Int
    /// the line changed; nil for new words
    let line: PdfEditLine?
    var at: CGPoint = .zero
    var dir = CGVector(dx: 1, dy: 0)
    @State private var text = ""
    @State private var family = PdfFontFamily.sans
    @State private var bold = false
    @State private var italic = false
    @State private var color = "#111111"
    @State private var size = 12.0
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(line == nil ? "New words" : "The words", text: $text, axis: .vertical)
                        .font(Font(family.font(CGFloat(min(28, max(14, size))), bold: bold, italic: italic) as CTFont))
                        .foregroundStyle(Color(uiColor: PdfMarkAnnotation.ui(color)))
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(keep)
                        .accessibilityIdentifier("pdf-words-field")
                } footer: {
                    Text(line == nil ? "Written into the page itself, as the laptop does."
                         : "The old words are taken out of the page and these written where they were, in the nearest of Helvetica, Times or Courier at the same size.")
                }
                Section("Looks like") {
                    Picker("Font", selection: $family) { ForEach(PdfFontFamily.allCases) { Text($0.title).tag($0) } }
                    Toggle("Bold", isOn: $bold)
                    Toggle("Italic", isOn: $italic)
                    if line == nil { Stepper("Size \(Int(size))", value: $size, in: 6...96, step: 1) }
                    PdfColours(color: $color)
                }
                if line != nil {
                    Section {
                        Button("Take these words out", role: .destructive) { text = ""; keep() }.accessibilityIdentifier("pdf-words-takeout")
                    }
                }
            }
            .navigationTitle(line == nil ? "Add words" : "Change words")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Keep", action: keep).accessibilityIdentifier("pdf-words-keep") }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            if let l = line {
                text = l.text
                family = l.family
                bold = l.bold
                italic = l.italic
                color = PdfTab.editHex(PdfEditColour.of(line: l, page: tab.doc?.page(at: page)))
                size = l.size
            } else {
                family = tab.editLook.family
                color = tab.editLook.color
                size = tab.editLook.size
            }
            focused = true
        }
    }

    private func keep() {
        if let l = line {
            tab.changeWords(page: page, line: l, to: text, family: family, bold: bold, italic: italic, color: color)
        } else {
            tab.addWords(page: page, at: at, dir: dir, text: text, look: PdfEditLook(family: family, size: size, color: color), bold: bold, italic: italic)
        }
        dismiss()
    }
}

/// A link to make, change or take out: to a web address or a page of this PDF.
struct PdfLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    let tab: PdfTab
    let page: Int
    let existing: PDFAnnotation?
    let rect: CGRect
    @State private var toPage = false
    @State private var url = ""
    @State private var target = 1

    var body: some View {
        NavigationStack {
            Form {
                Picker("Goes to", selection: $toPage) {
                    Text("A web address").tag(false)
                    Text("A page").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("pdf-link-kind")
                if toPage {
                    Stepper("Page \(target) of \(max(1, tab.pageCount))", value: $target, in: 1...max(1, tab.pageCount))
                } else {
                    TextField("https://…", text: $url)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("pdf-link-url")
                }
                if existing != nil {
                    Button("Take the link out", role: .destructive) {
                        tab.setLink(page: page, old: existing, rect: rect, url: nil, toPage: nil)
                        dismiss()
                    }
                    .accessibilityIdentifier("pdf-edit-linkdel")
                }
            }
            .navigationTitle(existing == nil ? "New link" : "Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Keep") {
                        tab.setLink(page: page, old: existing, rect: rect, url: toPage ? nil : url, toPage: toPage ? target - 1 : nil)
                        dismiss()
                    }
                    .disabled(!toPage && url.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("pdf-link-keep")
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            guard let a = existing else { target = min(tab.pageCount, page + 2); return }
            if let u = a.url {
                url = u.absoluteString
            } else if let dest = a.destination ?? (a.action as? PDFActionGoTo)?.destination, let p = dest.page, let d = tab.doc {
                toPage = true
                target = d.index(for: p) + 1
            } else if let u = (a.action as? PDFActionURL)?.url {
                url = u.absoluteString
            }
        }
    }
}

/// What a change through the engine is doing ("Changing the words…") and then what came of it, a moment at the top of the page.
struct PdfEditStatus: View {
    let tab: PdfTab
    var body: some View {
        Group {
            if let b = tab.busy {
                HStack(spacing: 8) { ProgressView(); Text(b) }
            } else if let n = tab.notice {
                Text(n).accessibilityIdentifier("pdf-edit-notice")
                    .task(id: n) {
                        try? await Task.sleep(for: .seconds(3.5))
                        if tab.notice == n { withAnimation { tab.notice = nil } }
                    }
            }
        }
        .font(.nx(.subheadline, .semibold))
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .opacity(tab.busy == nil && tab.notice == nil ? 0 : 1)
        .allowsHitTesting(false)
    }
}
