import NexusCore
import PDFKit
import Security
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Signing a PDF with a digital ID on the iPad and iPhone (Dec 23 2026; the laptop's IdSign.tsx): make an ID or bring in a .p12 or
// .pfx, sign on the page, in a form's signature field or with nothing on the page, certify, and see every signature checked. The
// signing and checking is the laptop's digital.ts in PdfEngine's page. The ID is in this device's Keychain only, still locked with
// its password; Nexus keeps the password at most until it closes.

/// A digital ID on this device, without its key.
struct PdfDigitalId: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var email: String
    var org: String
    var issuer: String
    var selfMade: Bool
    /// ISO, when it runs out
    var to: String

    init?(about: [String: Any]) {
        guard let name = about["name"] as? String, let to = about["to"] as? String else { return nil }
        id = UUID().uuidString
        self.name = name
        self.to = to
        email = about["email"] as? String ?? ""
        org = about["org"] as? String ?? ""
        issuer = about["issuer"] as? String ?? ""
        selfMade = about["self"] as? Bool ?? false
    }

    var line: String {
        [email, !selfMade && !issuer.isEmpty ? "from \(issuer)" : "made by you", "until \(PdfSign.day(to))"].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var ranOut: Bool { PdfSign.date(to).map { $0 < Date() } ?? false }
}

/// The IDs, in the Keychain: this device only (never in a backup to another one, never in iCloud's), readable while it is unlocked.
@MainActor
enum PdfDigitalIds {
    static let service = "app.nexus.mobile.pdf-id"
    /// a UI test's IDs stay in memory and leave nothing on the simulator
    private static let testing = ProcessInfo.processInfo.arguments.contains("-NexusTestPdfSigned")
    private static var kept: [String: (PdfDigitalId, Data)] = [:]
    /// passwords typed with "Don't ask again", until Nexus closes
    static var passwords: [String: String] = [:]

    private static func query(_ id: String? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrSynchronizable as String: false]
        if let id { q[kSecAttrAccount as String] = id }
        return q
    }

    static func all() -> [PdfDigitalId] {
        if testing { return kept.values.map(\.0).sorted { $0.name < $1.name } }
        var q = query()
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let list = out as? [[String: Any]] else { return [] }
        return list.compactMap { ($0[kSecAttrGeneric as String] as? Data).flatMap { try? JSONDecoder().decode(PdfDigitalId.self, from: $0) } }.sorted { $0.name < $1.name }
    }

    static func add(_ i: PdfDigitalId, _ file: Data) throws {
        if testing { kept[i.id] = (i, file); return }
        var q = query(i.id)
        q[kSecAttrLabel as String] = "Nexus digital ID: \(i.name)"
        q[kSecAttrGeneric as String] = try JSONEncoder().encode(i)
        q[kSecValueData as String] = file
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let s = SecItemAdd(q as CFDictionary, nil)
        guard s == errSecSuccess else {
            let why = SecCopyErrorMessageString(s, nil).map { $0 as String } ?? "error \(s)"
            throw PdfEngine.Failure(message: "The ID couldn’t be kept in this device’s Keychain: \(why)")
        }
    }

    /// the .p12 itself
    static func file(_ id: String) throws -> Data {
        if testing, let k = kept[id] { return k.1 }
        var q = query(id)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else {
            throw PdfEngine.Failure(message: "That ID isn’t in this device’s Keychain any more")
        }
        return d
    }

    static func remove(_ id: String) {
        kept[id] = nil
        passwords[id] = nil
        if !testing { SecItemDelete(query(id) as CFDictionary) }
    }
}

/// Signing asked for: a new box, or an empty signature field of the form (its page from 0 and its box, as PDFKit has them).
struct PdfSignAsk {
    struct Field {
        let page: Int
        let rect: CGRect
    }
    var field: Field?
}

/// What the signature says and looks like, chosen before its box is put on the page.
struct PdfSignLook {
    var id: PdfDigitalId
    var password: String
    var reason = ""
    var place = ""
    var showName = true
    var showDate = true
    var showReason = true
    /// his drawn signature, a PNG
    var picture: Data?
    /// 0: not certified; else digital.ts's Certify
    var certify = 0
}

extension PdfTab {
    /// The PDF signed as it is now, shown as a change with Undo; the signed bytes are what Save writes, untouched. `rect` in the
    /// page's own points.
    func signDigitally(_ look: PdfSignLook, page: Int? = nil, rect: CGRect? = nil, field: PdfSignAsk.Field? = nil) async throws {
        if form != nil { finishForm() }
        guard let now = bytes() else { throw PdfError.write }
        let was = revision, file = try PdfDigitalIds.file(look.id.id)
        var o: [String: Any] = ["reason": look.reason.trimmingCharacters(in: .whitespacesAndNewlines), "place": look.place.trimmingCharacters(in: .whitespacesAndNewlines),
                                "show": ["name": look.showName, "date": look.showDate, "reason": look.showReason], "page": page ?? self.page]
        if let r = rect { o["rect"] = Self.corners(r) }
        if let f = field { o["fieldAt"] = ["page": f.page, "rect": Self.corners(f.rect)] as [String: Any] }
        if rect != nil || field != nil, let p = look.picture { o["picture"] = p.base64EncodedString() }
        if look.certify > 0 { o["certify"] = look.certify }
        let r = try await PdfEngine.shared.call("sign", [now.base64EncodedString(), file.base64EncodedString(), look.password, o], within: 180)
        guard let s = r["pdf"] as? String, let out = Data(base64Encoded: s), let d = PDFDocument(data: out) else { throw PdfEngine.Failure(message: "The signed PDF couldn’t be read, so nothing was changed.") }
        guard revision == was else { throw PdfEngine.Failure(message: "The PDF was changed while it was being signed. Sign it again.") }
        changeAnyway = false
        replace(with: d, from: out, name: look.certify > 0 ? "Certify" : "Sign with a digital ID", signed: true)
        notice = look.certify > 0 ? "Certified: Save writes it into the file" : "Signed: Save writes it into the file"
    }

    private static func corners(_ r: CGRect) -> [Double] { [Double(r.minX), Double(r.minY), Double(r.maxX), Double(r.maxY)] }
}

/// A sheet of its own round one of All tools' screens.
struct PdfOwnSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder let content: (@escaping () -> Void) -> Content

    var body: some View {
        NavigationStack {
            content({ dismiss() })
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("pdf-own-close") } }
        }
    }
}

// MARK: the ID and the look

struct PdfTDigital: View {
    let tab: PdfTab
    let ask: PdfSignAsk
    let close: () -> Void

    enum Step { case sign, make, bring }
    @State private var step: Step = .sign
    @State private var ids: [PdfDigitalId] = []
    @State private var pick = ""
    @State private var password = ""
    @State private var keep = false
    @State private var reason = ""
    @State private var place = ""
    @State private var onPage = true
    @State private var showName = true
    @State private var showDate = true
    @State private var showReason = true
    @State private var drawn: [URL] = []
    @State private var picture: URL?
    @State private var certify = 0
    @State private var busy: String?
    @State private var problem: String?
    @State private var forgetting: PdfDigitalId?
    // a new one, or one brought in
    @State private var newName = ""
    @State private var newEmail = ""
    @State private var newOrg = ""
    @State private var newPassword = ""
    @State private var again = ""
    /// the box being typed in: return goes on to the next one, so none has to be looked for under the keyboard
    private enum Box { case name, email, org, password, again }
    @FocusState private var box: Box?
    @State private var choosing = false
    @State private var file: (name: String, data: Data)?

    private var signed: Bool { tab.sealed }
    private var closed: Bool { PdfSign.closed(tab.signs ?? []) }

    var body: some View {
        Form {
            if closed {
                Section { PdfTResult(text: "Whoever certified this PDF allowed no changes, and signing is one.", bad: true) }
            } else {
                switch step {
                case .sign: signing
                case .make: making
                case .bring: bringing
                }
            }
        }
        .disabled(busy != nil)
        .safeAreaInset(edge: .bottom) { foot }
        .navigationTitle(step == .make ? "Make a digital ID" : step == .bring ? "Bring in a digital ID" : ask.field == nil ? "Sign with a digital ID" : "Sign this field")
        .onAppear { read() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: Self.kinds) { r in
            guard case .success(let u) = r else { return }
            let access = u.startAccessingSecurityScopedResource()
            defer { if access { u.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: u) { file = (u.lastPathComponent, d); problem = nil } else { problem = "That file couldn’t be read" }
        }
        .confirmationDialog("Delete \(forgetting?.name ?? "")’s digital ID?", isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }), titleVisibility: .visible, presenting: forgetting) { i in
            Button("Delete it", role: .destructive) { PdfDigitalIds.remove(i.id); read() }
        } message: { _ in
            Text("It goes from this device for good, and nothing new can be signed with it. What it signed stays signed. Save a copy first if you might want it again.")
        }
    }

    private static let kinds: [UTType] = [.pkcs12, UTType(filenameExtension: "pfx"), UTType(filenameExtension: "p12")].compactMap { $0 }

    /// what went wrong and what to press, in sight however long the form is
    @ViewBuilder private var foot: some View {
        if !closed {
            VStack(alignment: .leading, spacing: 8) {
                if let busy { PdfTBusy(text: busy) }
                if let problem {
                    Text(problem).font(.nx(.subheadline)).foregroundStyle(Color.red).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("pdf-digital-err")
                }
                HStack(spacing: 10) {
                    if step != .sign, !ids.isEmpty { Button("Back") { go(.sign) }.softButton() }
                    if step == .make { Button("I have one") { go(.bring) }.softButton().accessibilityIdentifier("pdf-id-bring") }
                    if step == .bring, ids.isEmpty { Button("Make one") { go(.make) }.softButton() }
                    Spacer(minLength: 0)
                    Button(goWords) { act() }
                        .mainButton()
                        .disabled(busy != nil || (step == .sign && pick.isEmpty))
                        .accessibilityIdentifier("pdf-digital-go")
                }
            }
            .padding(12)
            .background(.bar)
        }
    }

    private var goWords: String {
        switch step {
        case .make: return "Make it"
        case .bring: return "Bring it in"
        case .sign: return onPage && ask.field == nil ? "Place it on the page" : "Sign"
        }
    }

    // MARK: sign

    @ViewBuilder private var signing: some View {
        Section("Your digital IDs") {
            ForEach(ids) { i in idRow(i) }
            Button { go(.make) } label: { Label("Make one", systemImage: "plus") }.accessibilityIdentifier("pdf-id-make")
            Button { go(.bring) } label: { Label("Bring one in", systemImage: "folder") }.accessibilityIdentifier("pdf-id-bring-row")
        }
        if PdfDigitalIds.passwords[pick] == nil {
            Section {
                SecureField("Password of this ID", text: $password).textContentType(.password).accessibilityIdentifier("pdf-digital-pw")
                Toggle("Don’t ask again until Nexus closes", isOn: $keep).accessibilityIdentifier("pdf-digital-keep")
            }
        }
        Section {
            TextField("Reason (optional)", text: $reason).accessibilityIdentifier("pdf-digital-reason")
            TextField("Place (optional)", text: $place).accessibilityIdentifier("pdf-digital-place")
        }
        Section {
            if ask.field == nil {
                Picker("Where", selection: $onPage) {
                    Text("A box on the page").tag(true)
                    Text("Nothing on the page").tag(false)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("pdf-digital-where")
            }
            if onPage {
                Toggle("Name", isOn: $showName)
                Toggle("Date", isOn: $showDate)
                Toggle("Reason and place", isOn: $showReason)
                if !drawn.isEmpty { pictures }
            }
        } header: { Text("What it looks like") }
        Section {
            if signed {
                Text("This PDF is signed already. Yours is added after, and the ones in it stay valid.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else {
                Picker("After you sign", selection: $certify) {
                    Text("Any change shows on your signature").tag(0)
                    Text("Certify: others may fill in the form and sign").tag(2)
                    Text("Certify: they may also add comments").tag(3)
                    Text("Certify: no changes at all, not even another signature").tag(1)
                }
                .pickerStyle(.navigationLink)
                .accessibilityIdentifier("pdf-digital-certify")
            }
        }
    }

    private func idRow(_ i: PdfDigitalId) -> some View {
        HStack(spacing: 10) {
            Button {
                pick = i.id
                password = ""
                problem = nil
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: pick == i.id ? "checkmark.circle.fill" : "circle").foregroundStyle(pick == i.id ? Theme.accent : Kit.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                        Text(i.line).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(pick == i.id ? .isSelected : [])
            .accessibilityIdentifier("pdf-id")
            Menu {
                Button { copyOut(i) } label: { Label("Save a copy of it…", systemImage: "square.and.arrow.up") }
                Button(role: .destructive) { forgetting = i } label: { Label("Delete it", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis.circle").frame(width: 34, height: 34) }
            .accessibilityLabel("More for \(i.name)")
            .accessibilityIdentifier("pdf-id-more")
        }
        .accessibilityElement(children: .contain)
    }

    private var pictures: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(drawn.prefix(4), id: \.self) { u in
                    Button { picture = u } label: {
                        Image(uiImage: UIImage(contentsOfFile: u.path) ?? UIImage()).resizable().scaledToFit().frame(width: 110, height: 44).padding(6)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: Kit.chipRadius))
                            .overlay(RoundedRectangle(cornerRadius: Kit.chipRadius).stroke(picture == u ? Theme.accent : Kit.line, lineWidth: picture == u ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Your drawn signature")
                    .accessibilityAddTraits(picture == u ? .isSelected : [])
                }
                Button("Only words") { picture = nil }.softButton()
            }
            .padding(2)
        }
    }

    // MARK: make one, bring one in

    @ViewBuilder private var making: some View {
        Section {
            Text("A digital ID is a key and a certificate with your name on it. Signing with it shows who signed, and shows it when the PDF is changed after. It is kept on this device only.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
        Section {
            TextField("Name, as the signature should show it", text: $newName).textContentType(.name)
                .focused($box, equals: .name).submitLabel(.next).onSubmit { box = .email }
                .accessibilityIdentifier("pdf-id-name")
            TextField("Email (optional)", text: $newEmail).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($box, equals: .email).submitLabel(.next).onSubmit { box = .org }
                .accessibilityIdentifier("pdf-id-email")
            TextField("School or company (optional)", text: $newOrg).focused($box, equals: .org).submitLabel(.next).onSubmit { box = .password }
                .accessibilityIdentifier("pdf-id-org")
        }
        Section {
            // (not `.newPassword`: iOS would offer a strong one of its own over the keyboard, and nobody could type it on the laptop)
            SecureField("Password", text: $newPassword).textContentType(.oneTimeCode)
                .focused($box, equals: .password).submitLabel(.next).onSubmit { box = .again }
                .accessibilityIdentifier("pdf-id-pw")
            SecureField("The same again", text: $again).textContentType(.oneTimeCode)
                .focused($box, equals: .again).submitLabel(.done)
                .accessibilityIdentifier("pdf-id-again")
        } footer: {
            Text("You type the password each time you sign. Nexus doesn’t keep it and can’t get it back. An ID you make yourself proves the PDF wasn’t changed; other people’s apps will say they don’t know its issuer, as nobody but you vouches for the name.")
        }
    }

    @ViewBuilder private var bringing: some View {
        Section {
            Button { choosing = true } label: { Label(file?.name ?? "Choose the file", systemImage: "folder") }.accessibilityIdentifier("pdf-id-file")
            SecureField("Its password", text: $newPassword).textContentType(.oneTimeCode).accessibilityIdentifier("pdf-id-pw")
        } header: {
            Text("The .p12 or .pfx file your school, company or government gave you, or one saved from another computer.").textCase(nil)
        } footer: {
            Text("A copy is kept in this device’s Keychain, still locked with that password.")
        }
    }

    // MARK: work

    private func read() {
        ids = PdfDigitalIds.all()
        if !ids.contains(where: { $0.id == pick }) { pick = ids.first?.id ?? "" }
        if ids.isEmpty, step == .sign { step = .make }
        if drawn.isEmpty {
            drawn = PdfSignatures.all()
            picture = drawn.first
        }
    }

    private func go(_ s: Step) {
        step = s
        problem = nil
    }

    private func act() {
        guard busy == nil else { return }
        problem = nil
        let doing = step == .make ? "Making your ID…" : step == .bring ? "Opening it…" : "Signing…"
        busy = doing
        Task { @MainActor in
            defer { busy = nil }
            do {
                switch step {
                case .make: try await make()
                case .bring: try await bring()
                case .sign: try await sign()
                }
            } catch { problem = error.localizedDescription }
        }
    }

    private func make() async throws {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { throw PdfEngine.Failure(message: "Type your name first") }
        guard newPassword == again else { throw PdfEngine.Failure(message: "The two passwords aren’t the same") }
        let o: [String: Any] = ["name": newName, "email": newEmail, "org": newOrg, "password": newPassword]
        let r = try await PdfEngine.shared.call("idMake", [o], within: 120)
        guard let s = r["data"] as? String, let d = Data(base64Encoded: s) else { throw PdfEngine.Failure(message: "The ID couldn’t be made") }
        try store(r, d)
    }

    private func bring() async throws {
        guard let file else { throw PdfEngine.Failure(message: "Choose the file first") }
        try store(try await PdfEngine.shared.call("idOpen", [file.data.base64EncodedString(), newPassword]), file.data)
        self.file = nil
    }

    private func store(_ r: [String: Any], _ d: Data) throws {
        guard let about = r["about"] as? [String: Any], let i = PdfDigitalId(about: about) else { throw PdfEngine.Failure(message: "Nexus couldn’t read this ID") }
        try PdfDigitalIds.add(i, d)
        // (typed a moment ago: it fills the box, so the first signature doesn't ask for it again)
        password = newPassword
        newPassword = ""
        again = ""
        newName = ""
        newEmail = ""
        newOrg = ""
        step = .sign
        read()
        pick = i.id
    }

    private func sign() async throws {
        guard let i = ids.first(where: { $0.id == pick }) else { return }
        if i.ranOut { throw PdfEngine.Failure(message: "This ID ran out on \(PdfSign.day(i.to)): make a new one, or bring in a newer one") }
        let word = PdfDigitalIds.passwords[pick] ?? password
        guard !word.isEmpty else { throw PdfEngine.Failure(message: "Type the ID’s password") }
        let shown = ask.field != nil || onPage
        let told = showReason && !(reason + place).trimmingCharacters(in: .whitespaces).isEmpty
        if shown, picture == nil, !showName, !showDate, !told { throw PdfEngine.Failure(message: "The box would be empty: turn something on to show in it") }
        // a wrong password is said here, not after the box is on the page
        _ = try await PdfEngine.shared.call("idOpen", [try PdfDigitalIds.file(i.id).base64EncodedString(), word])
        if keep { PdfDigitalIds.passwords[i.id] = word }
        let look = PdfSignLook(id: i, password: word, reason: reason, place: place, showName: showName, showDate: showDate, showReason: showReason,
                               picture: shown ? picture.flatMap(Self.png) : nil, certify: signed ? 0 : certify)
        if let f = ask.field {
            try await tab.signDigitally(look, field: f)
        } else if onPage {
            tab.tool = .select
            tab.placing = look
        } else {
            try await tab.signDigitally(look)
        }
        close()
    }

    /// his drawn signature, no wider than the box needs
    private static func png(_ u: URL) -> Data? {
        guard let img = UIImage(contentsOfFile: u.path), img.size.width > 0 else { return nil }
        let k = min(1, 1200 / (img.size.width * img.scale)), size = CGSize(width: img.size.width * img.scale * k, height: img.size.height * img.scale * k)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = false
        fmt.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: fmt).pngData { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// the .p12 to the share sheet (Save to Files, AirDrop): it needs its password wherever it is used
    private func copyOut(_ i: PdfDigitalId) {
        do {
            let safe = i.name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-")
            let u = FileManager.default.temporaryDirectory.appendingPathComponent(safe + ".p12")
            try PdfDigitalIds.file(i.id).write(to: u, options: .completeFileProtection)
            PdfShare.present(u)
        } catch { problem = error.localizedDescription }
    }
}

// MARK: the box on the page

/// Over the pages while the signature's box is put on: a drag draws it, one tap puts one of the usual size, two fingers scroll.
struct PdfPlaceSign: UIViewRepresentable {
    let tab: PdfTab

    func makeUIView(context: Context) -> PdfPlaceView {
        let v = PdfPlaceView()
        v.tab = tab
        return v
    }
    func updateUIView(_ v: PdfPlaceView, context: Context) { v.tab = tab }
}

final class PdfPlaceView: UIView {
    weak var tab: PdfTab?
    private let box = CAShapeLayer()
    private var from: CGPoint?
    private var scrolled = CGPoint.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityLabel = "Where the signature goes"
        accessibilityIdentifier = "pdf-digital-place-on"
        box.fillColor = Kit.ui.accent.withAlphaComponent(0.15).cgColor
        box.strokeColor = Kit.ui.accent.cgColor
        box.lineWidth = 2
        layer.addSublayer(box)
        let one = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        one.maximumNumberOfTouches = 1
        let two = UIPanGestureRecognizer(target: self, action: #selector(scrolling(_:)))
        two.minimumNumberOfTouches = 2
        for g in [one, two, UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))] as [UIGestureRecognizer] { addGestureRecognizer(g) }
    }

    required init?(coder: NSCoder) { nil }

    /// where a point of this view is on the page under it
    private func at(_ p: CGPoint) -> (PDFPage, PDFView)? {
        guard let v = tab?.view, let page = v.page(for: convert(p, to: v), nearest: true) else { return nil }
        return (page, v)
    }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            let t = g.translation(in: self)
            from = CGPoint(x: p.x - t.x, y: p.y - t.y)
        case .changed:
            guard let from else { return }
            box.path = UIBezierPath(rect: Self.rect(from, p)).cgPath
        case .ended:
            guard let from else { return }
            let r = Self.rect(from, p)
            if r.width < 24 || r.height < 12 { usual(from) } else { place(r, on: from) }
        default:
            from = nil
            box.path = nil
        }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) { usual(g.location(in: self)) }

    @objc private func scrolling(_ g: UIPanGestureRecognizer) {
        guard let v = tab?.view, let s = Self.scroll(in: v) else { return }
        if g.state == .began { scrolled = s.contentOffset }
        let d = g.translation(in: self), inset = s.adjustedContentInset
        let most = max(-inset.top, s.contentSize.height + inset.bottom - s.bounds.height)
        s.contentOffset = CGPoint(x: s.contentOffset.x, y: min(most, max(-inset.top, scrolled.y - d.y)))
    }

    /// 210 by 62 points of the page, its top left where he tapped
    private func usual(_ p: CGPoint) {
        guard let (_, v) = at(p) else { return }
        place(CGRect(x: p.x, y: p.y, width: 210 * v.scaleFactor, height: 62 * v.scaleFactor), on: p)
    }

    /// the box put on the page he began on
    private func place(_ r: CGRect, on p: CGPoint) {
        guard let t = tab, let look = t.placing, let (page, v) = at(p), let i = t.doc?.index(for: page) else { return }
        var on = v.convert(convert(r, to: v), to: page).standardized
        // kept on the page
        let b = page.bounds(for: .cropBox)
        on.size = CGSize(width: min(on.width, b.width), height: min(on.height, b.height))
        on.origin = CGPoint(x: min(max(b.minX, on.minX), b.maxX - on.width), y: min(max(b.minY, on.minY), b.maxY - on.height))
        t.placing = nil
        t.busy = "Signing…"
        Task { @MainActor in
            do {
                try await t.signDigitally(look, page: i, rect: on)
                t.busy = nil
            } catch {
                t.busy = nil
                t.notice = error.localizedDescription
            }
        }
    }

    private static func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect { CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }
    private static func scroll(in v: UIView) -> UIScrollView? {
        if let s = v as? UIScrollView { return s }
        for c in v.subviews { if let s = scroll(in: c) { return s } }
        return nil
    }
}

struct PdfPlaceBar: View {
    let tab: PdfTab
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Drag a box where the signature goes, or tap once. Two fingers scroll.").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { tab.go(page: tab.page - 1) } label: { Image(systemName: "chevron.up") }.disabled(tab.page <= 0).accessibilityLabel("Page before")
                Text("Page \(tab.page + 1) of \(tab.pageCount)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
                Button { tab.go(page: tab.page + 1) } label: { Image(systemName: "chevron.down") }.disabled(tab.page >= tab.pageCount - 1).accessibilityLabel("Next page")
                Spacer(minLength: 0)
                Button("Cancel") { tab.placing = nil }.accessibilityIdentifier("pdf-digital-place-cancel")
            }
            .softButton()
        }
        .frame(maxWidth: 460)
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf-digital-placing")
    }
}

// MARK: what the signatures say

/// Digital signatures: each one checked, and the form's fields still to sign.
struct PdfTSignatures: View {
    let tab: PdfTab
    let close: () -> Void
    @State private var signs: [PdfSign]?
    @State private var waiting: [(name: String, page: Int)] = []
    @State private var problem: String?

    var body: some View {
        Form {
            if let problem { Section { PdfTResult(text: problem, bad: true) } } else if let signs {
                if signs.isEmpty {
                    Section { PdfTResult(text: "No digital signatures in this PDF.") } footer: {
                        Text("Nobody has signed it with a digital ID. A signature drawn or typed on the page is a picture, so it can’t be checked.")
                    }
                }
                ForEach(Array(signs.enumerated()), id: \.offset) { _, s in one(s) }
                if !waiting.isEmpty {
                    Section("Waiting for a signature") {
                        ForEach(Array(waiting.enumerated()), id: \.offset) { _, w in
                            Button { goTo(w.page + 1) } label: {
                                HStack {
                                    Label(w.name.isEmpty ? "Signature field" : w.name, systemImage: "signature")
                                    Spacer()
                                    Text("Page \(w.page + 1)").foregroundStyle(Kit.muted)
                                }
                            }
                        }
                    }
                }
                if !signs.isEmpty { Section { Text(PdfSign.honest).font(.nx(.footnote)).foregroundStyle(Kit.muted) } }
            } else { Section { PdfTBusy(text: "Checking its signatures…") } }
        }
        .task { await look() }
    }

    private func one(_ s: PdfSign) -> some View {
        Section {
            HStack(spacing: 10) {
                PdfSignMark(tone: s.tone)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name).font(.nx(.headline))
                    Text(s.title).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("pdf-sign-status")
                }
                Spacer(minLength: 0)
                if let p = s.page { Button("Page \(p)") { goTo(p) }.softButton() }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(s.why).font(.nx(.callout))
                ForEach(s.notes, id: \.self) { Text($0).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            ForEach(s.rows(), id: \.0) { r in
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.0).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    Text(r.1).font(.nx(.callout))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func goTo(_ page: Int) {
        tab.go(page: page - 1)
        close()
    }

    private func look() async {
        guard signs == nil, let data = tab.bytes() else { return }
        do {
            let r = try await PdfEngine.shared.call("signFields", [data.base64EncodedString()])
            waiting = (r["fields"] as? [[String: Any]] ?? []).compactMap { f in
                guard f["signed"] as? Bool != true, let p = (f["page"] as? NSNumber)?.intValue, p >= 0 else { return nil }
                return (f["name"] as? String ?? "", p)
            }
            signs = PdfSign.hasOne(data) ? try await PdfTab.signatures(in: data) : []
        } catch { problem = error.localizedDescription }
    }
}
