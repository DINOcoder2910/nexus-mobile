import Foundation
import NexusCore

/// `-NexusTestBooks` (UITests/BooksTests): two books in Books/, one with a cover, neither read yet: each launch starts from them.
extension TestHooks {
    static func books(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let files: [(String, Data)] = [("Alice in Wonderland.epub", BookSamples.alice), ("Looking-Glass.epub", BookSamples.glass)]
        let dir = store.folder.appendingPathComponent(BookPage.folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, data) in files { try? data.write(to: dir.appendingPathComponent(name), options: .atomic) }
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(BookPage.notes))
        SharedBackend.shared.changed(files.map { BookPage.folder + "/" + $0.0 } + [BookPage.notes])
        store.reload()
        // (Files and the shelf look at this, not at files that aren't YAML)
        store.notebooksVersion += 1
    }
}
