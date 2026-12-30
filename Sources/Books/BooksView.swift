import NexusCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Books: every .epub of the data folder with its cover and how far he is, what he is in the middle of first, and Add a book (the
/// laptop's shelf, nexus desktop/src/books/Shelf.tsx; the shared backend's `books`). A book opens in the reader (BookView).
struct BooksView: View {
    var go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @State private var shelf: BookPage.Shelf?
    @State private var problem: String?
    @State private var old = false
    @State private var find = ""
    @State private var adding = false
    @State private var showing = false
    /// something the shelf shows changed: read again (while a book is open over it, once he is back)
    @State private var changes = 0
    @State private var stale = false

    private var canAdd: Bool { store.snapshot.readOnlyReason == nil && !old }

    var body: some View {
        ScrollView {
            Group {
                if old {
                    EmptyNote(title: "Books can’t be opened here yet", detail: "Your books are safe. Read them on your laptop, or update Nexus on this \(Device.name).", icon: "books.vertical")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("books-old")
                } else if let shelf {
                    page(shelf)
                } else if problem == nil {
                    LoadingNote(what: "Reading your books").padding(.top, 24)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Device.isPhone ? 16 : 28)
            .padding(.bottom, 40)
        }
        .background(Kit.page)
        .safeAreaInset(edge: .bottom) {
            if let problem { ProblemNote(what: "Couldn’t read your books", safe: "Nothing was changed.", details: problem, id: "books-problem") { changes += 1 }.padding(16) }
        }
        .navigationTitle("Books")
        .navigationBarTitleDisplayMode(Device.isPhone ? .inline : .automatic)
        .phoneName("Books", taken: 60)
        .toolbar {
            if canAdd && !(shelf?.all.isEmpty ?? true) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: pick) { Label("Add a book", systemImage: "plus") }
                        .disabled(adding)
                        .accessibilityIdentifier("books-add")
                }
            }
        }
        // a book dragged over from the Files app
        .onDrop(of: [.epub, .fileURL], isTargeted: nil) { p in canAdd && FilePicker.dropped(p) { add($0) } }
        .task(id: "\(store.snapshot.loadedAt)|\(store.notebooksVersion)|\(changes)") { await load() }
        .refreshable { await load() }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { heard($0) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { heard($0) }
        .onAppear {
            showing = true
            if stale { stale = false; changes += 1 }
        }
        .onDisappear { showing = false }
    }

    @ViewBuilder private func page(_ s: BookPage.Shelf) -> some View {
        if s.all.isEmpty {
            VStack(spacing: 0) {
                EmptyNote(title: "No books yet", detail: "Add an .epub, or put one anywhere in your folder: it shows here, and what you highlight is kept in a note.", icon: "books.vertical")
                if canAdd {
                    Button(action: pick) { Label("Add a book", systemImage: "plus") }
                        .mainButton().disabled(adding)
                        .accessibilityIdentifier("books-add")
                }
            }
            .padding(.top, 40)
        } else {
            let l = s.shown(find)
            VStack(alignment: .leading, spacing: 18) {
                Text(s.words).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("books-count")
                // (the laptop shows it from the same number of books)
                if s.all.count > 12 {
                    TextField("Find a book", text: $find)
                        .textFieldStyle(.roundedBorder).autocorrectionDisabled().frame(maxWidth: 360)
                        .accessibilityIdentifier("books-find")
                }
                if !l.going.isEmpty { part("Continue reading", l.going) }
                if !l.rest.isEmpty { part(l.going.isEmpty ? nil : "All books", l.rest) }
                if l.going.isEmpty && l.rest.isEmpty {
                    Text("No book of yours has that in its title or author.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
            }
            .padding(.top, 4)
        }
    }

    private func part(_ name: String?, _ books: [BookPage.Book]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let name {
                PagePart(name, page: "books", id: name == "All books" ? "all" : "going", count: "\(books.count)", startsOpen: true) {
                    Text(name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                } content: { tiles(books) }
            } else {
                tiles(books)
            }
        }
    }

    private func tiles(_ books: [BookPage.Book]) -> some View {
        // three on an upright iPhone, up to seven or so on a wide iPad
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Device.isPhone ? 100 : 148, maximum: 200), spacing: Device.isPhone ? 16 : 24, alignment: .top)], alignment: .leading, spacing: 28) {
            ForEach(books) { b in
                Button { go(.book(b.path, nil, nil)) } label: { BookTile(book: b, folder: store.folder) }
                    .buttonStyle(.plain)
                    .contextMenu { menu(b) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(b.spoken)
                    .accessibilityIdentifier("book-\((b.path as NSString).lastPathComponent)")
            }
        }
    }

    @ViewBuilder private func menu(_ b: BookPage.Book) -> some View {
        Button { go(.book(b.path, nil, nil)) } label: { Label("Open", systemImage: "book") }
        if let n = b.note {
            Button { show(n) } label: { Label("Open its highlights as a note", systemImage: "doc.text") }
        }
        Button { go(.files((b.path as NSString).deletingLastPathComponent)) } label: { Label("Show in Files", systemImage: "folder") }
        Button { PdfShare.present(store.folder.appendingPathComponent(b.path)) } label: { Label("Share…", systemImage: "square.and.arrow.up") }
    }

    /// Files opens it, in its folder.
    private func show(_ rel: String) {
        store.fileOpen = rel
        go(.files((rel as NSString).deletingLastPathComponent))
    }

    // MARK: reading and adding

    private func heard(_ n: Notification) {
        guard BookPage.onShelf(n.userInfo?["touched"] as? [String]) else { return }
        if showing { changes += 1 } else { stale = true }
    }

    private func load() async {
        let folder = store.folder
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("books", [], folder: folder) }.value
            let s = BookPage.Shelf(v)
            if s != shelf { shelf = s }
            problem = nil
        } catch {
            let words = WebPageHost.words(error)
            if words.hasPrefix("unknown command") { old = true; return }
            problem = words
        }
    }

    private func pick() { FilePicker.pick([.epub]) { add($0) } }

    private func add(_ urls: [URL]) {
        guard !urls.isEmpty, !adding else { return }
        adding = true
        Task { @MainActor in
            _ = await BookAdd.add(urls, store: store) { go(.book($0, nil, nil)) }
            adding = false
            changes += 1
        }
    }
}

/// One book: its cover, its title and author, and how far he is.
private struct BookTile: View {
    let book: BookPage.Book
    let folder: URL
    @State private var picture: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            cover.padding(.bottom, 8)
            Text(book.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
            Text(book.problem == nil ? book.author : "Can’t be opened").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
            if let p = book.progress {
                HStack(spacing: 8) {
                    GeometryReader { g in
                        Capsule().fill(Kit.selected)
                            .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: g.size.width * max(0.02, book.read)) }
                    }
                    .frame(height: 3)
                    Text(p).font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted)
                }
                .padding(.top, 5)
            }
        }
        .contentShape(Rectangle())
        .task(id: book.stamp) {
            guard book.cover, picture == nil else { return }
            picture = await BookCovers.picture(book, folder)
        }
    }

    /// every cover stands on the same line, whatever its shape
    private var cover: some View {
        Color.clear
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay(alignment: .bottomLeading) {
                if let picture {
                    Image(uiImage: picture).resizable().aspectRatio(contentMode: .fit).clipShape(edge).shadow(color: .black.opacity(0.18), radius: 6, y: 4)
                } else {
                    drawn
                }
            }
    }

    private var edge: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 7, topTrailingRadius: 7, style: .continuous)
    }

    private var drawn: some View {
        let tint = Theme.workstream(BookPage.tint(book.title), key: book.title)
        return VStack(alignment: .leading, spacing: 6) {
            Text(book.title).font(.nx(Device.isPhone ? .footnote : .headline, .semibold)).lineLimit(6).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Text(book.author).font(.nx(.caption)).opacity(0.75).lineLimit(2).multilineTextAlignment(.leading)
        }
        .foregroundStyle(Kit.ink)
        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tint.opacity(0.22))
        .overlay(alignment: .leading) { tint.opacity(0.45).frame(width: 8) }
        .background(Kit.rests)
        .clipShape(edge)
        .shadow(color: .black.opacity(0.14), radius: 6, y: 4)
    }
}

/// The covers, small, kept while the app runs: a book's own picture can be megabytes.
@MainActor
private enum BookCovers {
    private static let kept = NSCache<NSString, UIImage>()

    static func picture(_ b: BookPage.Book, _ folder: URL) async -> UIImage? {
        let key = "\(b.path) \(b.stamp)" as NSString
        if let p = kept.object(forKey: key) { return p }
        let path = b.path
        let small = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let v = try? SharedBackend.shared.call("bookCover", [("path", .string(path))], folder: folder),
                  let data = BookPage.picture(v), let full = UIImage(data: data), full.size.width > 0, full.size.height > 0 else { return nil }
            let k = min(1, 600 / max(full.size.width, full.size.height))
            return full.preparingThumbnail(of: CGSize(width: full.size.width * k, height: full.size.height * k)) ?? full
        }.value
        if let small { kept.setObject(small, forKey: key) }
        return small
    }
}

/// Books from outside, copied into Books/ by the shared backend (`bookAdd`: one that is there already isn't copied twice, one that
/// can't be read is refused in plain words), told to sync, with Open and Undo.
@MainActor
enum BookAdd {
    /// The books that are in the folder now.
    static func add(_ urls: [URL], store: NexusStore, open: (@MainActor (String) -> Void)? = nil) async -> [String] {
        guard store.snapshot.readOnlyReason == nil else {
            store.toast = .init(message: "The folder is read-only here, so nothing was added.")
            return []
        }
        let folder = store.folder
        do {
            let v = try await Task.detached(priority: .userInitiated) { () -> JSONValue in
                // copies under a name every device can keep; a file of another app is only ours to read for this moment
                let fm = FileManager.default
                let at = fm.temporaryDirectory.appendingPathComponent("books-" + UUID().uuidString, isDirectory: true)
                defer { try? fm.removeItem(at: at) }
                var paths: [JSONValue] = []
                for (n, u) in urls.enumerated() {
                    let ours = u.startAccessingSecurityScopedResource()
                    defer { if ours { u.stopAccessingSecurityScopedResource() } }
                    let dir = at.appendingPathComponent("\(n)", isDirectory: true)
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    // (anything but an .epub keeps its name, so the backend says what is wrong with it)
                    let to = dir.appendingPathComponent(BookPage.opens(u.lastPathComponent) ? BookPage.safeName(u.lastPathComponent) : u.lastPathComponent)
                    try fm.copyItem(at: u, to: to)
                    paths.append(.string(to.path))
                }
                return try SharedBackend.shared.call("bookAdd", [("paths", .array(paths))], folder: folder)
            }.value
            let made = BookPage.Added(v)
            if !made.fresh.isEmpty { store.didWrite(listChanged: true, touched: made.fresh) }
            var toast = NexusStore.Toast(message: made.words)
            if let open, let one = made.paths.first { toast.action = .init(label: "Open", testId: "books-open") { open(one) } }
            if !made.fresh.isEmpty { toast.also = .init(label: "Undo", testId: "books-undo") { undo(made.fresh, store) } }
            store.toast = toast
            return made.paths
        } catch {
            let words = WebPageHost.words(error)
            store.toast = .init(message: words.hasPrefix("unknown command") ? "Nexus on this \(Device.name) can’t add books yet. Update it, or add the book on your laptop." : "The book could not be added: \(words)")
            return []
        }
    }

    /// Handed over by another app (Files › Share › Nexus, Open in…): a book of the data folder opens where it is, any other is added first.
    static func handed(_ url: URL, store: NexusStore, open: @escaping @MainActor (String) -> Void) {
        if let own = PdfOpen(url, root: store.folder) { open(own.path); return }
        Task { @MainActor in
            if let one = await add([url], store: store).first { open(one) }
        }
    }

    private static func undo(_ paths: [String], _ store: NexusStore) {
        do {
            for p in paths { try FilesBin.put(p, store) }
            store.toast = .init(message: paths.count == 1 ? "Undone: book added" : "Undone: books added")
        } catch { store.problem = "Couldn’t undo it: \(error.localizedDescription)" }
    }
}
