import SwiftUI
import NexusCore

/// A class's pages and files with when each was last touched, newest first: Home's line of pictures, Notebooks and Files read the same.
enum ClassPages {
    struct Item: Identifiable, Hashable, Sendable {
        /// board, pdf, image, doc, note, sheet, audio, video or file (the laptop's FileItem.kind)
        var kind: String
        var name: String
        var path: String
        var edited: Date
        /// the notebook of the class a page is in; nil: a loose page, or a file
        var notebook: String?
        /// a file in the class's study folder
        var study = false
        var id: String { path }
        var isPage: Bool { kind == "board" }
    }
    struct Read: Hashable, Sendable {
        var pages: [Item] = []
        var files: [Item] = []
    }
    /// off the main thread; `notebooks` are the class's own (SubjectNotebooks.match)
    static func read(_ w: Workstream, notebooks: [String], root: URL) async -> Read { Read() }
}

/// One page or file: its picture, its name and when it was touched.
struct ClassTile: View {
    let item: ClassPages.Item
    let actions: NotebookActions
    let open: (ClassPages.Item) -> Void
    var body: some View { EmptyView() }
}

extension View {
    /// what a tapped tile opens (a page as a board, a PDF, a book, a picture...): put once on the screen that holds the tiles
    func classOpens(_ item: Binding<ClassPages.Item?>) -> some View { self }
}
