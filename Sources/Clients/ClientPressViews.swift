import AVFoundation
import NexusCore
import SwiftUI

// The parts of a client's Invitations that ask the laptop for something (ClientPresses): pairing, the presses that wait or failed, and the
// sheet that makes a code, lets someone in or changes what they get.

/// "Pair this iPad", or that it is paired: a row of the page.
struct PressPairRow: View {
    var open: () -> Void
    @State private var presses = ClientPresses.shared

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: presses.paired ? PressKey.icon : "qrcode.viewfinder").font(.title3).foregroundStyle(presses.paired ? Kit.muted : Theme.accent).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    Text(sub).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("client-press-pair")
    }

    private var title: String {
        switch presses.pairing?.state {
        case .paired: return "This \(Device.name) is paired"
        case .asked: return "Pairing this \(Device.name)"
        case .removed, nil: return "Pair this \(Device.name)"
        }
    }
    private var sub: String {
        switch presses.pairing?.state {
        case .paired: return "Your laptop does what you ask for here"
        case .asked: return "Waiting for your laptop"
        case .removed: return "Your laptop removed it. Pair it again to make changes here."
        case nil: return "Send, ship, make codes and let people in from here"
        }
    }
}

/// What the laptop said no to, until he has read it.
struct PressFailedRow: View {
    let press: ClientPressed
    /// puts his words back where he wrote them
    var again: (() -> Void)?
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.soon).frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(press.words).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Text(why).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                if let said { Text(said).font(.nx(.subheadline)).foregroundStyle(Kit.ink) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("client-press-failed")
            Spacer(minLength: 4)
            if let again {
                PressButton("Edit again", id: "client-press-again-words", action: again)
            } else {
                Button("OK") { ClientPresses.shared.markRead(press.id) }.softButton().accessibilityIdentifier("client-press-read")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }
    private var said: String? {
        let parts: [String] = [press.title, press.text].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }
    private var why: String {
        if press.state == .late { return "Your laptop didn't answer within 7 days, so it won't be done now. Ask again if you still want it." }
        return "It wasn't done. \(press.why ?? "Your laptop didn't say why.")"
    }
}

/// Copies a code or link made on this device, and says so for a moment.
struct PressCopyButton: View {
    let made: ClientPresses.Made
    let link: Bool
    var main = false
    @State private var copied = false

    var body: some View {
        let label = Label(copied ? "Copied" : link ? "Copy link" : "Copy code", systemImage: copied ? "checkmark" : link ? "link" : "doc.on.doc")
        let button = Button {
            UIPasteboard.general.string = link ? ClientAccess.link(made.token) : made.code
            copied = true
            Task { try? await Task.sleep(for: .seconds(1.6)); copied = false }
        } label: { label }
        .accessibilityIdentifier(link ? "client-press-copy-link" : "client-press-copy-code")
        if main { button.mainButton() } else { button.softButton() }
    }
}

// MARK: pairing

struct PressPairView: View {
    @Environment(NexusStore.self) private var store
    @State private var presses = ClientPresses.shared
    @State private var problem: String?
    @State private var working = false
    @State private var again = false
    @State private var forgetting = false

    var body: some View {
        List {
            switch presses.pairing?.state {
            case .paired:
                EmptyNote(title: "This \(Device.name) is paired", detail: "Every change asks for \(PressKey.asks). Your laptop does it the next time Nexus is open there.", icon: "checkmark.shield").bareRow()
                Section {
                    Button("Forget this pairing", role: .destructive) { forgetting = true }.accessibilityIdentifier("client-press-forget")
                } footer: {
                    Text("Lost it, or giving it away? Remove it on your laptop, under Your iPad and iPhone. That stops it at once.")
                }
            case .asked where !again:
                EmptyNote(title: "Waiting for your laptop", detail: "Keep Nexus open there. It says when this \(Device.name) is in.", icon: "laptopcomputer").bareRow()
                Section {
                    Button("Scan again") { again = true }.accessibilityIdentifier("client-press-again")
                } footer: {
                    Text("The code on your laptop works for 10 minutes and for one device. If it ran out, make a new one there.")
                }
            default:
                scan
            }
        }
        .navigationTitle("Pair this \(Device.name)")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Forget this pairing?", isPresented: $forgetting, titleVisibility: .visible) {
            Button("Forget it", role: .destructive) { presses.forget() }
        } message: {
            Text("This \(Device.name) can't ask your laptop for anything until you pair it again. Codes you made here can still be copied here.")
        }
    }

    @ViewBuilder private var scan: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text("On your laptop, open a client's Invitations (or Codes and versions) and press **Pair a device**. Point this \(Device.name) at the code it shows.")
                    .font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                PressScanner(on: !working) { found($0) }
                    .frame(maxWidth: .infinity).frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                if working { LoadingNote(what: "Making this \(Device.name)'s key") }
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.nx(.subheadline)).foregroundStyle(Theme.soon).accessibilityIdentifier("client-press-problem")
                }
            }
            .padding(.vertical, 6)
        } footer: {
            Text("The key stays in this \(Device.name) and only \(PressKey.asks) opens it. Nobody can pair by sending you a link.")
        }
    }

    private func found(_ text: String) {
        guard !working else { return }
        working = true
        problem = nil
        Task {
            do {
                try await presses.pair(text, store)
                again = false
            } catch {
                problem = error.localizedDescription
                // (the same code is still in view: a moment to read why)
                try? await Task.sleep(for: .seconds(2))
            }
            working = false
        }
    }
}

/// The camera, looking for a QR. In the simulator, which has none, a button that hands over the stand-in laptop's.
struct PressScanner: View {
    let on: Bool
    let found: (String) -> Void
    @State private var allowed: Bool?
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black
            #if targetEnvironment(simulator)
            Button("Scan the test code") { found(PressStandIn.qr) }.buttonStyle(.borderedProminent).accessibilityIdentifier("client-press-scan-test")
            #else
            switch allowed {
            case true?: PressCamera(on: on, found: found)
            case false?:
                VStack(spacing: 12) {
                    Text("Nexus can't use the camera").font(.nx(.headline, .semibold)).foregroundStyle(.white)
                    Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }.buttonStyle(.borderedProminent)
                }
            case nil: ProgressView().tint(.white)
            }
            #endif
        }
        #if !targetEnvironment(simulator)
        .task { allowed = await AVCaptureDevice.requestAccess(for: .video) }
        #endif
    }
}

private struct PressCamera: UIViewRepresentable {
    let on: Bool
    let found: (String) -> Void

    func makeUIView(context: Context) -> Eye { Eye() }
    func updateUIView(_ v: Eye, context: Context) {
        v.found = found
        v.on = on
    }
    static func dismantleUIView(_ v: Eye, coordinator: ()) { v.stop() }

    final class Eye: UIView, AVCaptureMetadataOutputObjectsDelegate {
        var found: ((String) -> Void)?
        var on = true
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "nexus.press.camera")

        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        // swiftlint:disable:next force_cast
        private var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            accessibilityLabel = "Camera, looking for your laptop's code"
            preview.session = session
            preview.videoGravity = .resizeAspectFill
            let out = AVCaptureMetadataOutput()
            guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back), let input = try? AVCaptureDeviceInput(device: cam),
                  session.canAddInput(input), session.canAddOutput(out) else { return }
            session.addInput(input)
            session.addOutput(out)
            out.setMetadataObjectsDelegate(self, queue: .main)
            if out.availableMetadataObjectTypes.contains(.qr) { out.metadataObjectTypes = [.qr] }
            let s = session
            queue.async { s.startRunning() }
        }
        required init?(coder: NSCoder) { nil }

        func stop() {
            let s = session
            queue.async { s.stopRunning() }
        }

        /// The picture upright, however the iPad is held.
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let c = preview.connection, let way = window?.windowScene?.interfaceOrientation else { return }
            let angle: CGFloat
            switch way {
            case .landscapeRight: angle = 0
            case .landscapeLeft: angle = 180
            case .portraitUpsideDown: angle = 270
            default: angle = 90
            }
            if c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard on, let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            found?(text)
        }
    }
}

// MARK: making a code, letting someone in, changing what they get

/// One sheet for the three, as the laptop's: the version to start from, what differs, and for a code how often and how long it works.
struct ClientGiveView: View {
    enum What: Hashable { case invite(person: String?), letIn(String), change(String) }

    let client: Client
    let what: What
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var presses = ClientPresses.shared
    @State private var name: String
    @State private var version: String
    @State private var changes: [String: ClientMode]
    @State private var often = Often.once
    @State private var few: Int
    @State private var ends = false
    @State private var until = Date().addingTimeInterval(14 * 86_400)
    @State private var find = ""
    @State private var problem: String?
    @State private var made: ClientPress.NewInvite?

    enum Often: String, CaseIterable { case once, few, open }

    init(client: Client, what: What) {
        self.client = client
        self.what = what
        let a = client.access
        let first: String = a.invite(a.main)?.version ?? a.versions.first?.id ?? ""
        var (name, version, changes) = ("", first, [String: ClientMode]())
        switch what {
        case .invite(let id):
            let p = id.flatMap { a.person($0) }
            name = p?.shown ?? ""
            version = p?.version ?? first
        case .letIn: break
        case .change(let id):
            let p = a.person(id)
            version = p?.version ?? first
            changes = p?.changes ?? [:]
        }
        _name = State(initialValue: name)
        _version = State(initialValue: version)
        _changes = State(initialValue: changes)
        _few = State(initialValue: a.byCode || Self.person(what) != nil ? 2 : 5)
    }

    private static func person(_ w: What) -> String? {
        switch w { case .invite(let p): return p; case .letIn(let p), .change(let p): return p }
    }
    private var a: ClientAccess { client.access }
    private var who: ClientAccessPerson? { Self.person(what).flatMap { a.person($0) } }
    private var first: String { who?.first ?? "them" }
    private var isInvite: Bool { if case .invite = what { return true }; return false }
    /// a code for one person, by the computers it signs in; else an invitation, by how often it works
    private var isCode: Bool { isInvite && (a.byCode || who != nil) }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        if let made { ready(made) } else { form }
    }

    private var form: some View {
        List {
            if case .letIn = what, let note = who?.note {
                Text("“\(note)”").font(.nx(.body)).foregroundStyle(Kit.ink)
            }
            if isInvite && who == nil {
                Section("Who it's for") {
                    TextField("Their name", text: $name).textContentType(.name).autocorrectionDisabled().accessibilityIdentifier("client-give-name")
                }
            }
            Section("Start from a version") {
                ForEach(a.versions) { v in pick(v) }
            }
            if isInvite { limits }
            features
        }
        .searchable(text: $find, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find a feature")
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { foot }
    }

    private var title: String {
        switch what {
        case .invite: return isCode ? "Make \(first)'s code" : "Invite someone"
        case .letIn: return "Let \(first) in"
        case .change: return "What \(first) gets"
        }
    }

    private func pick(_ v: ClientAccessVersion) -> some View {
        Button {
            guard version != v.id else { return }
            version = v.id
            changes = [:]
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(v.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    Text(v.about.isEmpty ? a.words(v) : v.about).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: version == v.id ? "checkmark.circle.fill" : "circle").foregroundStyle(version == v.id ? Theme.accent : Kit.faint).font(.title3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(version == v.id ? .isSelected : [])
        .accessibilityIdentifier("client-give-version-\(v.id)")
    }

    private var limits: some View {
        Section(isCode ? "How many computers" : "How often it works") {
            Picker(isCode ? "How many computers" : "How often it works", selection: $often) {
                Text(isCode ? "One" : "Once").tag(Often.once)
                Text(isCode ? "A few" : "A few times").tag(Often.few)
                Text("Any number").tag(Often.open)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("client-give-often")
            if often == .few {
                Stepper(isCode ? "\(few) computers" : "\(few) times", value: $few, in: 2...1000)
            }
            if often == .open { Text("It works until you turn it off.").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            Toggle("Has a last day", isOn: $ends).accessibilityIdentifier("client-give-ends")
            if ends { DatePicker("Last day it works", selection: $until, in: Date()..., displayedComponents: .date) }
        }
    }

    @ViewBuilder private var features: some View {
        let v = a.version(version)
        let groups = a.features.listed(.choose, find: find)
        if groups.isEmpty && !find.isEmpty {
            Text("No feature says “\(find)”").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
        ForEach(groups) { g in
            Section {
                ForEach(g.items) { f in feature(f, v) }
            } header: {
                Text(g.name)
            } footer: {
                if g.id == groups.last?.id { Text("On offer: they can add it. Hidden: it never reaches their computer.") }
            }
        }
    }

    private func feature(_ f: ClientFeature, _ v: ClientAccessVersion?) -> some View {
        let mode = Binding<ClientMode>(get: { a.mode(f.id, in: v, changes: changes) }, set: { changes = a.changing(f.id, to: $0, in: v, changes: changes) })
        return Picker(selection: mode) {
            ForEach(ClientMode.allCases.reversed(), id: \.self) { Text($0.word).tag($0) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(f.name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                if !f.about.isEmpty { Text(f.about).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                if changes[f.id] != nil { Text("Changed").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent) }
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("client-give-feature-\(f.id)")
    }

    // MARK: the press

    private var foot: some View {
        VStack(spacing: 8) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.nx(.subheadline)).foregroundStyle(Theme.soon).accessibilityIdentifier("client-give-problem")
            }
            Button { Task { await go() } } label: {
                Label(does, systemImage: PressKey.icon).frame(maxWidth: .infinity)
            }
            .mainButton()
            .controlSize(.large)
            .disabled(!can)
            .accessibilityIdentifier("client-give-go")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }

    private var does: String {
        switch what {
        case .invite: return isCode ? "Make the code" : "Make the invitation"
        case .letIn: return "Let \(first) in"
        case .change: return "Save the change"
        }
    }

    private var can: Bool {
        guard !presses.busy, a.version(version) != nil else { return false }
        switch what {
        case .invite: return !trimmed.isEmpty
        case .letIn: return true
        case .change: return version != who?.version || changes != who?.changes
        }
    }

    private func go() async {
        problem = nil
        let gets = a.words(version: version, changes: changes)
        do {
            switch what {
            case .invite(let id):
                let uses: Int? = often == .open ? nil : often == .once ? 1 : few
                let i = ClientPress.NewInvite(name: trimmed, version: version, changes: changes, needs: a.allNeeds, uses: uses, until: ends ? Days.iso(until) : nil, person: id)
                let words: String = isCode ? "Make a code for \(trimmed)" : "Invite \(trimmed)"
                if try await presses.press(.invite(i), words, gets: gets, client: client.id, store) { made = i }
            case .letIn(let id):
                if try await set(id, "Let \(who?.shown ?? "them") in, on \(gets)") { dismiss() }
            case .change(let id):
                if try await set(id, "Give \(who?.shown ?? "them") \(gets)") { dismiss() }
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func set(_ id: String, _ words: String) async throws -> Bool {
        try await presses.press(.set(person: id, version: version, changes: changes, needs: a.allNeeds, rev: who?.rev ?? 0), words, client: client.id, store)
    }

    // MARK: the new code

    private func ready(_ i: ClientPress.NewInvite) -> some View {
        let link = a.hasLinks && i.person == nil
        let made = ClientPresses.Made(token: i.token, code: i.code)
        let press = presses.all.first { $0.about == i.id }
        let waits: Bool = press?.holds(a) ?? false
        let refused = press?.state == .refused
        return List {
            if refused, let press {
                PressFailedRow(press: press)
            } else {
                shown(i, made, link: link)
                Section {
                    Label(waits ? "Waiting for your laptop" : "Your laptop has made it", systemImage: waits ? "laptopcomputer" : "checkmark.circle")
                        .font(.nx(.body, .medium)).foregroundStyle(waits ? Kit.ink : Theme.accent)
                        .accessibilityElement(children: .ignore).accessibilityLabel(waits ? "Waiting for your laptop" : "Your laptop has made it")
                        .accessibilityIdentifier("client-give-stands")
                } footer: {
                    Text(waits ? "It starts to work once Nexus has been open on your laptop." : link ? "Send the link, or the code if a link is awkward." : "They type it once, when \(client.appName) first opens.")
                }
            }
        }
        .navigationTitle("\(i.name)'s \(link ? "invitation" : "code")")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func shown(_ i: ClientPress.NewInvite, _ made: ClientPresses.Made, link: Bool) -> some View {
        VStack(spacing: 10) {
            Text(i.code).font(.system(size: 40, weight: .semibold, design: .monospaced)).foregroundStyle(Kit.ink).minimumScaleFactor(0.6).lineLimit(1)
                .textSelection(.enabled).accessibilityIdentifier("client-give-code")
            Text(a.words(version: i.version, changes: i.changes)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            HStack(spacing: 10) {
                if link { PressCopyButton(made: made, link: true, main: true) }
                PressCopyButton(made: made, link: false, main: !link)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
