import SwiftUI

/// Nexus PDF's All tools (⋯ › All tools…): OCR, export, compress, passwords, redaction, Ask Claude and the rest (the laptop's
/// desktop/src/pdf/Tools.tsx, rounds 4, 5 and 7). Their thread fills this in: the tab gives the open PDF (`tab.doc`), its file
/// (`tab.url`, `tab.scoped`) and `tab.replace(with:name:)` for a result that shows as an unsaved change with Undo.
struct PdfAllTools: View {
    static let available = false
    let tab: PdfTab
    var body: some View { EmptyView() }
}
