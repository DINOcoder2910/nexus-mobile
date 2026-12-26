import CoreImage
import NexusCore
import SwiftUI
import UIKit

/// One form open on this device: its files, what they come to by the laptop's own rules (StudioFormCore), and each answer filled in here.
@MainActor
@Observable
final class StudioFormModel {
    let id: String
    private(set) var entry: StudioFormEntry?
    /// nil with an entry: form.json can't be read
    private(set) var page: StudioFormPage?
    private(set) var looked = false

    @ObservationIgnored private var store: NexusStore?
    @ObservationIgnored private var files: StudioFormFiles?
    @ObservationIgnored private let core = StudioFormCore()
    @ObservationIgnored private var turn = 0

    init(id: String) { self.id = id }

    var canWrite: Bool {
        guard let store else { return false }
        return store.snapshot.isDataFolder && store.snapshot.readOnlyReason == nil
    }

    func load(_ store: NexusStore) async {
        self.store = store
        turn += 1
        let mine: Int = turn
        let folder: URL = store.folder, id: String = self.id
        let fresh: StudioFormFiles? = await Task.detached(priority: .userInitiated) { StudioForms.read(id, folder) }.value
        // (a newer look is on its way)
        guard mine == turn else { return }
        looked = true
        if fresh != files || page == nil {
            files = fresh
            entry = fresh?.entry
            page = fresh.flatMap { core.open($0) }
        }
        if let entry { StudioFormSeen.look(entry) }
    }

    func person(_ id: String) -> StudioFormPerson? { core.person(id) }

    /// The form as it is now, with the files it shows, for the page it is filled in on.
    func sheet() async -> (form: String, files: [String: String])? {
        guard let store, let files, let page else { return nil }
        let folder: URL = store.folder, id: String = self.id, names: [String] = page.files
        let got: [String: String] = await Task.detached(priority: .userInitiated) { StudioForms.files(names, of: id, folder) }.value
        return (files.form, got)
    }

    /// One person's answer, added to this device's own file, the one file of a form it writes. The laptop takes it from there.
    func keep(_ answer: String) throws {
        guard let store, canWrite else { throw StudioForms.NotKept() }
        let rel: String = StudioForms.herePath(id, device: BoardLog.device)
        let file: URL = store.folder.appendingPathComponent(rel)
        let line: String = try StudioForms.line(answer)
        try FolderAccess.append(file, (StudioShelf.endsOpen(file) ? "\n" : "") + line)
        store.didWrite(touched: [rel])
    }
}

/// A form's answers (all together, or one by one), its link, and filling it in here.
struct StudioFormView: View {
    enum Way: Hashable { case all, people }

    let id: String
    @Environment(NexusStore.self) private var store
    @State private var model: StudioFormModel
    @State private var way: Way = .all
    @State private var link = false
    @State private var filling = false
    @State private var person: StudioFormPage.Person?

    init(id: String) {
        self.id = id
        _model = State(initialValue: StudioFormModel(id: id))
    }

    var body: some View {
        content
            .background(Kit.page)
            .navigationTitle(model.entry?.name ?? "Studio")
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.load(store) }
            .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { n in changed(n) }
            .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { n in changed(n) }
            .sheet(isPresented: $link) { StudioFormLinkSheet(link: model.entry?.link ?? .none, name: model.entry?.name ?? "") }
            .sheet(item: $person) { p in StudioFormPersonSheet(model: model, first: p.id) }
            .fullScreenCover(isPresented: $filling) { StudioFormFill(model: model) }
    }

    private func changed(_ n: Notification) {
        if let paths = n.userInfo?["touched"] as? [String], !Studio.touches(paths, film: id) { return }
        Task { await model.load(store) }
    }

    @ViewBuilder private var content: some View {
        if let entry = model.entry {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let page = model.page {
                        top(entry, page)
                        answers(page)
                    } else {
                        EmptyNote(title: "This form can’t be read here", detail: "Its file is damaged or only partly here. Open it in Studio on your laptop.", icon: "exclamationmark.triangle")
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("form-broken")
                    }
                }
                .padding(16)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        } else if model.looked {
            EmptyNote(title: "This form isn’t here any more", detail: "It was taken away on your laptop.", icon: "list.bullet.clipboard")
        } else {
            LoadingNote(what: "Opening it", page: true)
        }
    }

    // MARK: the top

    @ViewBuilder private func top(_ entry: StudioFormEntry, _ page: StudioFormPage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if page.count > 0 { numbers(page) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons(page) }
                VStack(alignment: .leading, spacing: 8) { buttons(page) }
            }
            Text(linkLine(entry.link)).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("form-link-line")
        }
    }

    @ViewBuilder private func buttons(_ page: StudioFormPage) -> some View {
        if model.canWrite && page.asks > 0 && !page.broken {
            Button { filling = true } label: { Label("Fill it in", systemImage: "square.and.pencil") }
                .buttonStyle(.kitPrimary).accessibilityIdentifier("form-fill")
        }
        Button { link = true } label: { Label("The link", systemImage: "qrcode") }
            .buttonStyle(.kit).accessibilityIdentifier("form-link")
    }

    private func linkLine(_ l: StudioFormEntry.Link) -> String {
        switch l {
        case .none: return "Not shared yet. You share it in Studio on your laptop."
        case .broken: return "Its link can’t be read here."
        case .at(_, let on, _): return on ? "Taking answers from its link. New ones come in while Nexus is open on your laptop." : "Its link isn’t taking answers."
        }
    }

    private func numbers(_ page: StudioFormPage) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 28) { figures(page) }
            VStack(alignment: .leading, spacing: 10) { figures(page) }
        }
    }

    @ViewBuilder private func figures(_ page: StudioFormPage) -> some View {
        figure("\(page.count)", page.count == 1 ? "answer" : "answers").accessibilityIdentifier("form-count")
        if let a = page.average { figure(a, "average score") }
        if let u = page.usual { figure(u, "usual time") }
        if page.toMark > 0 { figure("\(page.toMark)", "to mark on your laptop") }
    }

    private func figure(_ n: String, _ what: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n).font(.nx(.title, .semibold)).monospacedDigit().foregroundStyle(Kit.ink)
            Text(what).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    // MARK: the answers

    @ViewBuilder private func answers(_ page: StudioFormPage) -> some View {
        if page.broken {
            EmptyNote(title: "Its answers can’t be read here", detail: "The file they are in is damaged or only partly here. Nothing was changed. Open the form in Studio on your laptop.", icon: "exclamationmark.triangle")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("form-answers-broken")
        } else if page.count == 0 {
            EmptyNote(title: "No answers yet", detail: "Press Fill it in and hand this \(Device.isPhone ? "iPhone" : "iPad") round, or send people the link.", icon: "list.bullet.clipboard")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("form-none")
        } else {
            KitSwitch(items: [(Way.all, "All together"), (Way.people, "One by one")], selection: $way)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("form-way")
            switch way {
            case .all:
                ForEach(page.cards) { c in
                    if c.head == true { StudioHead(title: c.ask).padding(.top, 8) } else { StudioFormCard(card: c, open: { open($0, page) }) }
                }
            case .people:
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(page.people) { p in row(p) }
                }
            }
        }
    }

    private func open(_ id: String, _ page: StudioFormPage) { person = page.people.first { $0.id == id } }

    private func row(_ p: StudioFormPage.Person) -> some View {
        Button { person = p } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Text(p.said).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .kitSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("form-person-\(p.id)")
    }
}

/// What everyone said to one question.
private struct StudioFormCard: View {
    let card: StudioFormPage.Card
    let open: (String) -> Void
    @State private var more = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(card.ask).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(card.facts ?? "").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            }
            if card.answered == 0 {
                Text("Nobody answered this yet.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            } else {
                let bars: [StudioFormPage.Bar] = card.bars ?? []
                ForEach(bars.indices, id: \.self) { i in StudioFormBar(bar: bars[i]) }
                if let grid = card.grid { table(grid) }
                if let words = card.words, !words.isEmpty { said(words) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("form-card-\(card.id)")
    }

    /// Each row as bars of its own: a table of many columns has no room on an iPhone.
    private func table(_ g: StudioFormPage.Grid) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(g.rows.indices, id: \.self) { r in
                VStack(alignment: .leading, spacing: 8) {
                    Text(g.rows[r].name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    ForEach(cells(g, r).indices, id: \.self) { c in StudioFormBar(bar: cells(g, r)[c]) }
                }
            }
        }
    }

    private func cells(_ g: StudioFormPage.Grid, _ r: Int) -> [StudioFormPage.Bar] {
        let row: [Int] = g.rows[r].cells
        let most: Int = max(1, row.max() ?? 1)
        return zip(g.columns, row).map { (name: String, n: Int) in
            StudioFormPage.Bar(name: name, n: Double(n), share: "", wide: Double(n) / Double(most), right: false)
        }
    }

    private func said(_ words: [StudioFormPage.Words]) -> some View {
        let shown: [StudioFormPage.Words] = more ? words : Array(words.prefix(6))
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(shown.indices, id: \.self) { i in
                Button { open(shown[i].id) } label: {
                    Text(shown[i].text).font(.nx(.body)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Everything this person answered")
            }
            if words.count > 6 {
                Button(more ? "Fewer" : "\(words.count - 6) more") { more.toggle() }.buttonStyle(.kit)
            }
        }
    }
}

private struct StudioFormBar: View {
    let bar: StudioFormPage.Bar

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if bar.right { Image(systemName: "checkmark").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent) }
                Text(bar.name).font(.nx(.subheadline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(number).font(.nx(.subheadline, .medium)).monospacedDigit().foregroundStyle(Kit.ink)
                if !bar.share.isEmpty { Text(bar.share).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted) }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Kit.hover)
                    if bar.wide > 0 { Capsule().fill(Theme.accent).frame(width: max(6, g.size.width * min(1, bar.wide))) }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([bar.name, number, bar.share, bar.right ? "the right answer" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private var number: String { bar.n == bar.n.rounded() ? String(Int(bar.n)) : String(bar.n) }
}

/// Everything one person answered, with the ones before and after.
private struct StudioFormPersonSheet: View {
    let model: StudioFormModel
    @State private var at: String
    @Environment(\.dismiss) private var dismiss

    init(model: StudioFormModel, first: String) {
        self.model = model
        _at = State(initialValue: first)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let p = model.person(at) { one(p) } else { EmptyNote(title: "This answer isn’t here any more", icon: "list.bullet.clipboard") }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Kit.page)
            .navigationTitle("One answer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("form-person-done") }
                ToolbarItemGroup(placement: .primaryAction) {
                    step(-1, "Newer answer", "chevron.up")
                    step(1, "Older answer", "chevron.down")
                }
            }
        }
    }

    private func step(_ by: Int, _ name: String, _ icon: String) -> some View {
        let people: [StudioFormPage.Person] = model.page?.people ?? []
        let here: Int? = people.firstIndex { $0.id == at }
        let next: Int? = here.map { $0 + by }.flatMap { people.indices.contains($0) ? $0 : nil }
        return Button { if let next { at = people[next].id } } label: { Image(systemName: icon) }
            .disabled(next == nil)
            .accessibilityLabel(name)
            .accessibilityIdentifier(by < 0 ? "form-newer" : "form-older")
    }

    @ViewBuilder private func one(_ p: StudioFormPerson) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(p.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            Text(p.came).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            if let s = p.score { Text(s).font(.nx(.headline, .semibold)).monospacedDigit().foregroundStyle(Theme.accent).padding(.top, 4) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("form-person")
        ForEach(p.said) { q in
            VStack(alignment: .leading, spacing: 2) {
                Text(q.ask).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                Text(q.text).font(.nx(.body)).foregroundStyle(q.blank ? Kit.muted : Kit.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if let m = q.mark { Text(m).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
}

/// The form's link: its QR code, Share and Copy, and whether it is taking answers.
private struct StudioFormLinkSheet: View {
    let link: StudioFormEntry.Link
    let name: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var large = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) { inside }
                    .padding(20)
                    .frame(maxWidth: .infinity)
            }
            .background(Kit.page)
            .navigationTitle("The link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("form-link-done") } }
        }
    }

    @ViewBuilder private var inside: some View {
        switch link {
        case .none:
            EmptyNote(title: "Not shared yet", detail: "Open this form in Studio on your laptop and press Share. Its link and QR code then show here.", icon: "qrcode")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("form-not-shared")
        case .broken:
            EmptyNote(title: "Its link can’t be read here", detail: "Open the form in Studio on your laptop.", icon: "exclamationmark.triangle")
        case .at(let url, let on, _):
            Button { large = true } label: { StudioFormCode(url: url).frame(maxWidth: 300) }
                .buttonStyle(.plain)
                .accessibilityLabel("QR code of the link")
                .accessibilityHint("Shows it on the whole screen")
                .accessibilityIdentifier("form-qr")
                .fullScreenCover(isPresented: $large) { StudioFormCodeLarge(url: url, name: name) }
            Text("Press the code to show it on the whole screen, for a room.").font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.center)
            if let u = URL(string: url) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { send(u) }
                    VStack(spacing: 8) { send(u) }
                }
            }
            VStack(spacing: 4) {
                Text(on ? "Taking answers" : "Not taking answers").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("form-link-on")
                Text(on ? "New answers come in while Nexus is open on your laptop." : "Whoever opens the link is told so. You open it again in Studio on your laptop.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func send(_ u: URL) -> some View {
        ShareLink(item: u) { Label("Share", systemImage: "square.and.arrow.up") }
            .buttonStyle(.kitPrimary).accessibilityIdentifier("form-share")
        Button {
            UIPasteboard.general.url = u
            copied = true
        } label: { Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") }
            .buttonStyle(.kit).accessibilityIdentifier("form-copy")
    }
}

/// The code alone on white, dark or not: a camera reads dark on light best.
private struct StudioFormCode: View {
    let url: String

    var body: some View {
        Group {
            if let code = StudioFormCode.picture(url) {
                Image(uiImage: code).interpolation(.none).resizable().aspectRatio(1, contentMode: .fit)
            } else {
                Text("The code couldn’t be drawn.").font(.nx(.footnote)).foregroundStyle(.black)
            }
        }
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
    }

    static func picture(_ url: String) -> UIImage? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(url.utf8), forKey: "inputMessage")
        f.setValue("M", forKey: "inputCorrectionLevel")
        guard let small = f.outputImage, let cg = CIContext().createCGImage(small, from: small.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// As large as the screen lets it, for people across a room.
private struct StudioFormCodeLarge: View {
    let url: String
    let name: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Text(name).font(.nx(.title2, .semibold)).foregroundStyle(.black).lineLimit(2).minimumScaleFactor(0.6)
                Spacer(minLength: 8)
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.nx(.headline, .semibold)).foregroundStyle(.black).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("form-qr-close")
            }
            StudioFormCode(url: url).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityElement(children: .ignore).accessibilityLabel("QR code of the link")
        }
        .padding(16)
        .background(Color.white.ignoresSafeArea())
    }
}
