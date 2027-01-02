import PhotosUI
import SwiftUI
import UIKit
import NexusCore

/// Logging what he spent from anywhere (Spending, Capture, Go anywhere, Siri, a receipt): the backend's `spendRead` says what a line or a
/// receipt is, `uniSpend` keeps it. Both are given this device's own rates (TravelRates), so it all works with no connection.
@MainActor
enum SpendIn {
    enum Ask: String { case line, capture, receipt }

    /// what every command that turns money is given: a bare number is home currency (the trip's during one), and the rates kept here
    static func always() -> [(String, JSONValue)] {
        Task { await TravelRates.shared.refresh() }
        return [("bare", .string("home")), ("rates", Spending.rates(TravelRates.shared.now))]
    }

    /// the trip it is for, when it is typed on that trip's page
    static func on(_ trip: String?) -> [(String, JSONValue)] { trip.map { [("trip", .string($0))] } ?? [] }

    /// What the words would be logged as; nil when they aren't money spent, or with a core that doesn't know the command.
    static func read(_ ask: Ask, _ text: String, _ store: NexusStore, trip: String? = nil) async -> Spending.Reading? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard store.snapshot.isDataFolder, !words.isEmpty else { return nil }
        // (every amount has a digit: most lines typed in Capture need no asking)
        if ask != .receipt && !words.contains(where: \.isNumber) { return nil }
        let args: [(String, JSONValue)] = [(ask.rawValue, .string(words))] + always() + on(trip)
        let folder = store.folder
        let v = await Task.detached(priority: .userInitiated) { try? SharedBackend.shared.call("spendRead", args, folder: folder) }.value
        guard let v, let r = Spending.reading(v) else { return nil }
        // "1000 yen" alone is for the converter, not something bought
        if ask == .capture && (r.what.isEmpty || r.amount == nil) { return nil }
        return r
    }

    /// `uniSpend` or `spendTrip`; the answer, or nil when it wasn't kept (the bar says why). Undo is on the bar, and Open when asked.
    @discardableResult
    static func run(_ cmd: String, _ args: [(String, JSONValue)], _ store: NexusStore, open: (@MainActor () -> Void)? = nil) async -> JSONValue? {
        guard store.snapshot.readOnlyReason == nil else {
            store.toast = .init(message: "The folder is read-only here, so nothing was written.")
            return nil
        }
        let folder = store.folder
        do {
            let r = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
            store.reload()
            store.didWrite(touched: [UniMoney.file, Spending.trips, "income/receipts", NexusStore.actionsFile])
            store.offerUndo(r)
            if let j = Spending.joined(r), let words = store.toast?.message, !words.contains("joined") { store.toast?.message = "\(words): \(j)" }
            if let open, let undo = store.toast?.action {
                store.toast?.action = .init(label: "Open", testId: "toast-spend-open", run: open)
                store.toast?.also = undo
            }
            return r
        } catch {
            store.toast = .init(message: NexusStore.words(error))
            return nil
        }
    }

    /// A line from Capture, Go anywhere or Siri, logged: one bar with Open and Undo. `leave` closes the sheet it was typed in.
    static func log(_ line: String, _ store: NexusStore, leave: (@MainActor () -> Void)? = nil) async -> Bool {
        let args: [(String, JSONValue)] = [("line", .string(line.trimmingCharacters(in: .whitespacesAndNewlines)))] + always()
        return await run("uniSpend", args, store, open: { leave?(); show() }) != nil
    }

    static func show() { WindowRouter.shared.link = URL(string: "nexus://spending") }

    /// A receipt's words, a row of it on each line (NexusCore ReceiptRows); "" when the photo has none.
    static func words(of picture: UIImage) async -> String {
        if let canned = TestHooks.receiptText { return canned }
        return (try? await TravelReader.receipt(picture)) ?? ""
    }
}

/// The one line that logs what he spent, said back before it is kept: Spending's, and a trip's page (`trip`).
struct SpendLine: View {
    @Environment(NexusStore.self) private var store
    var trip: String?
    var hint = "lunch 1200 yen"
    /// it was kept
    var added: () -> Void = {}
    /// a receipt's photo, where one can be added
    var receipt: ((UIImage) -> Void)?
    @State private var line = ""
    @State private var read: Spending.Reading?
    @State private var readFor = ""
    @State private var saving = false
    @FocusState private var typing: Bool

    private var words: String { line.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !saving && !words.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField(hint, text: $line)
                    .submitLabel(.done)
                    .textFieldStyle(.kit)
                    .autocorrectionDisabled()
                    .focused($typing)
                    .onSubmit { spend() }
                    .accessibilityLabel("What you spent")
                    .accessibilityIdentifier("spend-line")
                Button { spend() } label: { Text("Add").frame(minHeight: 30) }
                    .mainButton()
                    .fixedSize()
                    .disabled(!ready)
                    .accessibilityIdentifier("spend-add")
            }
            if let read, readFor == words, !words.isEmpty {
                Text(Spending.words(read)).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("spend-reading")
            } else if readFor == words, !words.isEmpty {
                Text("Add what it cost, like “lunch 1200 yen”.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            if let receipt { ReceiptButtons { receipt($0) } }
        }
        .task(id: line) { await readLine() }
    }

    private func readLine() async {
        let asked = words
        guard !asked.isEmpty else { read = nil; readFor = ""; return }
        try? await Task.sleep(for: .milliseconds(120))
        if Task.isCancelled { return }
        let r = await SpendIn.read(.line, asked, store, trip: trip)
        if Task.isCancelled { return }
        read = r
        readFor = asked
    }

    private func spend() {
        guard ready else { return }
        saving = true
        typing = false
        let asked = words
        Task {
            // words it can't read stay in the box, and the bar says how to write them
            if await SpendIn.run("uniSpend", [("line", .string(asked))] + SpendIn.always() + SpendIn.on(trip), store) != nil {
                line = ""
                added()
            }
            saving = false
        }
    }
}

/// What is being logged or changed, as the form holds it.
struct SpendDraft: Identifiable {
    let id = UUID()
    /// the entry it is; nil is a new one
    var entry: String?
    var what = ""
    var amount: Double?
    var currency: String
    var category = "other"
    var date: String
    var trip: String?
    /// its receipt in the data folder
    var photo: String?
    /// a photo just taken, read when the form opens
    var picture: UIImage?

    init(_ e: Spending.Entry) {
        entry = e.id; what = e.what; amount = e.amount; currency = e.currency; category = e.category; date = e.date; trip = e.trip; photo = e.photo
    }
    init(_ e: UniMoney.Entry) {
        entry = e.id; what = e.what; amount = e.amount; currency = e.currency; category = e.category.isEmpty ? "other" : e.category; date = e.date
    }
    init(picture: UIImage, today: String) {
        self.picture = picture
        currency = ""
        date = today
    }
}

/// A receipt over the whole screen: pinch or double tap to come closer (the Wallet's own zoom).
struct ReceiptPage: View {
    let picture: UIImage?
    let path: String?
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var read: UIImage?
    @State private var missing = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let p = picture ?? read {
                WalletZoom(picture: p).ignoresSafeArea()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Receipt")
                    .accessibilityIdentifier("receipt-big")
            } else if missing {
                Text("This photo isn’t on this device yet.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else {
                LoadingNote(what: "Opening the receipt", page: true)
            }
        }
        .overlay(alignment: .topTrailing) { WalletCloseButton { dismiss() } }
        .environment(\.colorScheme, .dark)
        .task {
            guard picture == nil, let path else { return }
            let url = store.folder.appendingPathComponent(path)
            read = await Task.detached(priority: .userInitiated) { TestLogPhotos.thumbnail(url, side: 2400) }.value
            missing = read == nil
        }
    }
}

/// The camera and the photo library for a receipt, as two buttons.
struct ReceiptButtons: View {
    let got: (UIImage) -> Void
    @State private var pick: PhotosPickerItem?
    @State private var camera = false

    var body: some View {
        HStack(spacing: 8) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { camera = true } label: { Label("Receipt", systemImage: "camera").frame(minHeight: 30) }
                    .softButton()
                    .accessibilityIdentifier("spend-camera")
            }
            PhotosPicker(selection: $pick, matching: .images) { Label("Photos", systemImage: "photo.on.rectangle").frame(minHeight: 30) }
                .softButton()
                .accessibilityIdentifier("spend-library")
            if TestHooks.receiptText != nil {
                // (a simulator has no camera, and the picker is another app's: the test's own photo)
                Button("Sample") { got(TestHooks.receiptPicture()) }.softButton().accessibilityIdentifier("spend-sample")
            }
        }
        .fixedSize()
        .onChange(of: pick) { _, item in
            guard let item else { return }
            pick = nil
            Task { @MainActor in
                let data = try? await item.loadTransferable(type: Data.self)
                if let img = data.flatMap({ UIImage(data: $0) }) { got(img) }
            }
        }
        .fullScreenCover(isPresented: $camera) {
            SnapCamera { img in
                camera = false
                if let img {
                    // (the form comes up once the camera has gone)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(600))
                        got(img)
                    }
                }
            }
            .ignoresSafeArea()
        }
    }
}
