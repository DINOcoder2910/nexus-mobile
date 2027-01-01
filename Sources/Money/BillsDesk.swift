import SwiftUI
import NexusCore

/// Money › Invoices on the iPad and iPhone (nexus docs/data-format.md "Invoices and quotes", backend `bills.rs` through SharedBackend):
/// what Invoices under In and out (BillsSection) and a bill's page (BillPage) read and do. Each of the two has one of its own, with the
/// sheet it has open; MoneyView keeps the first, and opens what its `open` says over any part. Nothing here sends anything: the PDF goes out from his own mail, by the share sheet.
@MainActor
@Observable
final class BillsDesk {
    private(set) var page: Bills.Page?
    private(set) var loaded = false
    var problem: String?
    /// what is going on, in words
    private(set) var busy: String?
    var sheet: BillSheet?
    var open: BillLink?
    /// a PDF on show
    var look: PdfOpen?
    /// the letters a bill's PDF couldn't print, by bill, said until it is made again
    private(set) var missing: [String: String] = [:]
    /// what waits for the sheet to be gone (a page to open, the PDF his details were asked for)
    @ObservationIgnored var after: (() -> Void)?

    static let file = "income/bills.yaml"

    func bill(_ id: String) -> Bills.Bill? { page?.bills.first { $0.id == id } }

    private static func said(_ e: Error) -> String { (e as? SharedBackend.Failure)?.description ?? e.localizedDescription }

    func load(_ store: NexusStore) async {
        let folder = store.folder
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("bills", [], folder: folder) }.value
            let next = Bills.Page(v)
            if next != page { page = next }
            problem = next.broken.map { "\(Self.file) could not be read: \($0)" }
        } catch {
            problem = "Couldn't read the invoices: \(Self.said(error))"
        }
        loaded = true
    }

    /// One command, with Undo on the bar when it changed something; nil when it didn't work, and `problem` says why.
    @discardableResult
    func run(_ cmd: String, _ args: [(String, JSONValue)], store: NexusStore, busy words: String? = nil) async -> JSONValue? {
        guard store.snapshot.readOnlyReason == nil else { problem = "The folder is read-only here, so nothing was written."; return nil }
        guard busy == nil else { return nil }
        let folder = store.folder
        busy = words ?? "Saving"
        defer { busy = nil }
        do {
            let v = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                // another screen, or sync, may have written them since
                SharedBackend.shared.changed([BillsDesk.file, "income/earnings.yaml"])
                return try SharedBackend.shared.call(cmd, args, folder: folder)
            }.value
            store.reload()
            var touched = [Self.file, NexusStore.actionsFile]
            if cmd == "billPaid" || cmd == "billUnpaid" { touched.append(MoneyInSection.file) }
            if let made = v["path"]?.string { touched.append(made) }
            store.didWrite(touched: touched)
            store.offerUndo(v)
            await load(store)
            return v
        } catch {
            problem = Self.said(error)
            return nil
        }
    }

    // MARK: the PDF

    /// The bill's PDF as it is now, made when there is none, it is older than the bill, or its file hasn't come here yet. Asks who it is
    /// from first when that is missing, then goes on with `then`.
    private func fresh(_ id: String, again: Bool, store: NexusStore, then: @escaping (URL, String) -> Void) async {
        guard let b = bill(id) else { return }
        let root = store.folder
        if !again, let path = b.pdf, !b.pdfOld, FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) {
            then(root.appendingPathComponent(path), path)
            return
        }
        guard page?.from.name.isEmpty == false else {
            sheet = .details(asked: true) { [self] in Task { await self.fresh(id, again: true, store: store, then: then) } }
            return
        }
        guard let v = await run("billPdf", [("id", .string(id))], store: store, busy: "Making the PDF"), let path = v["path"]?.string else { return }
        missing[id] = Bills.missing(v["missing"])
        then(root.appendingPathComponent(path), path)
    }

    func makePdf(_ b: Bills.Bill, store: NexusStore) async { await fresh(b.id, again: true, store: store) { _, _ in } }
    func lookAt(_ b: Bills.Bill, store: NexusStore) async { await fresh(b.id, again: false, store: store) { [self] _, path in look = PdfOpen(path: path) } }
    func share(_ b: Bills.Bill, store: NexusStore) async { await fresh(b.id, again: false, store: store) { url, _ in PdfShare.present(url) } }

    // MARK: starting one

    func start(_ kind: Bills.Kind, store: NexusStore) {
        problem = nil
        sheet = .edit(BillDraft(new: kind, page, today: store.today, point: Self.point))
    }

    /// a quote for someone who said yes, filled in from their email or brand; its page opens
    func start(_ r: Bills.Ready, store: NexusStore) async {
        let args: [(String, JSONValue)] = [("kind", .string("quote"))] + r.source
        if let id = await run("billSave", args, store: store)?["bill"]?.string { open = BillLink(id: id) }
    }

    /// the decimal key of his keyboard
    static var point: String { Locale.current.decimalSeparator ?? "." }
}

struct BillLink: Hashable, Identifiable { let id: String }

/// The sheets of Invoices, one at a time.
enum BillSheet: Identifiable {
    case edit(BillDraft)
    case paid(Bills.Bill)
    case words(Bills.Bill)
    /// `asked`: a PDF needs his name first; `then` goes on with it once it is there
    case details(asked: Bool, then: (() -> Void)?)

    var id: String {
        switch self {
        case .edit(let d): return "edit-" + (d.id ?? "new")
        case .paid(let b): return "paid-" + b.id
        case .words(let b): return "words-" + b.id
        case .details: return "details"
        }
    }
}

/// The sheets and the PDF over the page a desk belongs to.
struct BillsOver: ViewModifier {
    @Bindable var desk: BillsDesk

    func body(content: Content) -> some View {
        content
            .sheet(item: $desk.sheet, onDismiss: {
                let next = desk.after
                desk.after = nil
                next?()
            }) { s in sheet(s) }
            .pdfPage($desk.look)
    }

    @ViewBuilder private func sheet(_ s: BillSheet) -> some View {
        switch s {
        case .edit(let d): BillEditor(desk: desk, draft: d)
        case .paid(let b): BillPaidSheet(desk: desk, bill: b)
        case .words(let b): BillWordsSheet(desk: desk, bill: b)
        case .details(let asked, let then): BillDetailsSheet(desk: desk, asked: asked, then: then)
        }
    }
}

/// A box in one of these sheets under its own name, so the name stays in sight once it is filled in, at every type size. These words
/// are printed on the PDF as they are typed, so they are plain, with no bold or links (tools/swift-check/prose.py).
struct BillField: View {
    let name: String
    @Binding var text: String
    let id: String
    var hint = ""
    var many = false
    var keys: UIKeyboardType = .default

    /// the iPad's number pad is a bubble, and the first press beside it (on Save) only closes it
    private var pad: UIKeyboardType { Device.isPhone || ![.decimalPad, .phonePad].contains(keys) ? keys : .numbersAndPunctuation }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityHidden(true)
            TextField(hint, text: $text, axis: many ? .vertical : .horizontal)
                .lineLimit(many ? 1...6 : 1...1)
                .font(.nx(.body))
                .keyboardType(pad)
                .textInputAutocapitalization(keys == .emailAddress || keys == .URL ? .never : nil)
                .autocorrectionDisabled(keys != .default)
                .accessibilityLabel(name)
                .accessibilityIdentifier(id)
        }
        .padding(.vertical, 2)
    }
}
