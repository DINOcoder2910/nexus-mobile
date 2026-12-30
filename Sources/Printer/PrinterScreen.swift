import Network
import NexusCore
import SwiftUI
import UIKit

/// 3D printer on the iPad and iPhone (Dec 13 2026, Roadmap i8djte2d; the laptop's src/printer/Printer.tsx and PrintArchive.tsx):
/// the printer live as the laptop last saw it (`printer/now.json`: what it prints, how far, when it's done, layers, temperatures,
/// the AMS filament, the printer's own HMS messages), its camera live on the home network (this device connects to the printer
/// itself, with the address and access code typed once here; the code stays in the Keychain), and the Print archive the laptop
/// files from the printer's microSD card (each print's picture, its project, its timelapses played here as their pictures).
/// Nexus only reads the printer: nothing here starts, pauses or stops a print.
/// Its short part (PrinterPart: what prints now and the queue) stands on the Workshop's front and on Smart home and opens this page.
struct PrinterScreen: View {
    /// to a queued print's project
    var go: ((Screen) -> Void)?
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @State private var queue = PrintQueueModel()
    @State private var adding = false
    @State private var now: Printer.Now?
    @State private var archive: [Printer.Archived] = []
    @State private var playing: PlayItem?
    @State private var spot = false

    struct PlayItem: Identifiable { var folder: String; var file: String; var title: String; var id: String { folder + "/" + file } }

    private var root: URL { store.folder }
    private var phone: Bool { Device.isPhonePage(across) }

    private var content: some View {
        VStack(alignment: .leading, spacing: phone ? 12 : 22) {
            // (on the iPhone the card says it, once the printer has been heard from)
            if !phone || now == nil { Text(lede).font(.nx(.callout)).foregroundStyle(Kit.muted) }
            PrinterLive(now: now, spot: spot, setSpot: setSpot)
            queueSection
            if !archive.isEmpty { archiveSection }
        }
    }

    /// the app's one print queue, as on the Workshop's front (PrintQueueList.swift)
    private var queueSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            if phone {
                PhoneFold("Print queue", page: "printer", id: "queue", count: queue.waiting.isEmpty ? nil : "\(queue.waiting.count)", named: "printer-queue", trail: {
                    Button { adding = true } label: { Image(systemName: "plus").frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(Theme.accent)
                        .accessibilityLabel("Queue a print")
                        .accessibilityIdentifier("printer-queue-add")
                }) { queued }
            } else {
                HStack {
                    Text("Print queue").font(.nx(.title3, .semibold)).accessibilityIdentifier("printer-queue")
                    Spacer(minLength: 8)
                    Button { adding = true } label: { Label("Queue a print", systemImage: "plus") }
                        .softButton().accessibilityIdentifier("printer-queue-add")
                }
                queued
            }
        }
        .task(id: store.snapshot.loadedAt) { await queue.read(store, always: true) }
        .task { await queue.watch(store) }
        .sheet(isPresented: $adding) { QueuePrintSheet(model: queue) }
    }

    @ViewBuilder private var queued: some View {
        PrintQueueList(model: queue, go: go)
        if queue.queue != nil && queue.waiting.isEmpty {
            Text("Nothing queued.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
    }

    var body: some View {
        ScrollView {
            content
                .padding(.horizontal, phone ? phoneEdge : 20)
                .padding(.top, phone ? 6 : 20).padding(.bottom, 20)
                .padding(.bottom, 36) // the archive's last Timelapse button scrolls clear of the screen's foot (a button in the bottom 30 pt isn't hittable)
                .frame(maxWidth: 1100, alignment: .leading)
        }
        .accessibilityIdentifier("printer-page")
        .navigationTitle("3D printer")
        .navigationBarTitleDisplayMode(phone ? .inline : .automatic)
        .background(phone ? Kit.page : .clear)
        .phoneName("3D printer", taken: 24)
        .task(id: store.snapshot.loadedAt) { read() }
        .task {
            // the laptop writes now.json about once a minute while it prints: look again every few seconds
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                read()
            }
        }
        .sheet(item: $playing) { p in TimelapsePlayer(url: root.appendingPathComponent(p.folder).appendingPathComponent(p.file), title: p.title) }
    }

    /// one switch for every device: the laptop reads printer/settings.json before it spots anything
    private func setSpot(_ on: Bool) {
        spot = on
        try? FolderAccess.writeData(root.appendingPathComponent("printer/settings.json"), Data(Printer.spotSettings(on).utf8))
    }

    private var lede: String {
        guard let n = now else { return "Your Bambu printer as the laptop sees it, its camera live on your home network, and every print brought in from its card." }
        if n.busy { return "\(n.words) \(n.job)\(n.percent.map { ", \($0)%" } ?? "")\(n.eta.map { ", done at \($0)" } ?? "")." }
        return "The printer: \(n.words.lowercased()). \(archive.isEmpty ? "" : "\(archive.count) print\(archive.count == 1 ? "" : "s") in the archive.")"
    }

    private func read() {
        let r = root
        if let n = Printer.now(root: r) { now = n }
        spot = Printer.spotOn((try? Data(contentsOf: r.appendingPathComponent("printer/settings.json"))).map { String(decoding: $0, as: UTF8.self) })
        archive = Printer.archive(root: r)
    }
}

// MARK: live

/// The printer live: its camera, what it prints and how far, its temperatures, problems, messages and filament. One view for the
/// printer's page and for the Second screen (Dec 24 2026), where it stands on its own (`open`: its title goes to the printer) without
/// the page's settings. The camera is on while a print runs, unless `auto` is off or he hid it, and only while this view shows: the
/// printer serves few connections, so it closes when the view goes or the app leaves the front.
struct PrinterLive: View {
    let now: Printer.Now?
    /// what watching for problems found is shown (the page's switch, `printer/settings.json`)
    let spot: Bool
    /// the page's own: turning that watching on or off. nil leaves the switch and the camera's settings out
    var setSpot: ((Bool) -> Void)?
    var auto = true
    var open: (() -> Void)?
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.dynamicTypeSize) private var type
    @State private var camera = PrinterCamera()
    @State private var watching = false
    /// he hid it: it doesn't come on by itself again
    @State private var hidden = false
    @State private var setup = false
    @AppStorage("printerIP") private var ip = ""

    private var canWatch: Bool { !ip.isEmpty && !(Keychain.get("printer", service: PrinterCameraSetup.service) ?? "").isEmpty }
    /// Watch live: the camera, or its setup where this device has none
    private func start() {
        guard canWatch, let code = Keychain.get("printer", service: PrinterCameraSetup.service) else { setup = true; return }
        hidden = false
        watching = true
        camera.start(ip: ip, code: code)
    }
    private func toggle() {
        guard watching else { start(); return }
        watching = false
        hidden = true
        camera.stop()
    }
    /// on by itself: it was on before the view or the app went away, or a print runs. Never the setup.
    private func resume() {
        guard canWatch, !camera.running, watching || (auto && !hidden && now?.busy == true) else { return }
        start()
    }

    var body: some View {
        card
            .onAppear { resume() }
            .onDisappear { camera.stop() }
            .onChange(of: now?.busy ?? false) { resume() }
            .onChange(of: phase) { _, to in
                if to == .background { camera.stop() } else if to == .active { resume() }
            }
            .sheet(isPresented: $setup) { PrinterCameraSetup(onDone: { setup = false; start() }) }
    }

    /// the camera's picture, while it is on
    private var picture: some View {
        Group {
            if watching || camera.image != nil {
                ZStack(alignment: .topLeading) {
                    if let img = camera.image {
                        Image(uiImage: img).resizable().aspectRatio(contentMode: .fit).accessibilityIdentifier("printer-camera")
                    } else {
                        Rectangle().fill(Kit.hover).aspectRatio(16 / 9, contentMode: .fit)
                            .overlay(Text(camera.error ?? "Connecting to the camera…").font(.nx(.callout)).foregroundStyle(Kit.muted).padding())
                    }
                    if camera.image != nil {
                        HStack(spacing: 5) { Circle().fill(Color(red: 1, green: 0.35, blue: 0.31)).frame(width: 7, height: 7); Text("Live") }
                            .font(.nx(.caption, .semibold)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: Capsule()).padding(10)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let n = now, n.busy, let p = n.percent, camera.image != nil {
                        Text("\(p)%\(n.eta.map { " · done \($0)" } ?? "")").font(.nx(.footnote, .semibold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 9).padding(.vertical, 3).background(.black.opacity(0.55), in: Capsule()).padding(10)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius))
                .frame(maxWidth: 720)
            }
        }
    }

    /// Watch live or Hide the camera, and the page's way to the camera's settings
    private var cameraButtons: some View {
        Group {
            HStack(spacing: 8) {
                Button { toggle() } label: {
                    Label(watching ? "Hide the camera" : "Watch live", systemImage: "video")
                }
                .softButton().accessibilityIdentifier("printer-camera-toggle")
                Button { setup = true } label: { Label("Camera", systemImage: "gearshape") }.buttonStyle(.borderless).accessibilityIdentifier("printer-camera-setup")
            }
        }
    }

    private func title(_ n: Printer.Now) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Chip(text: n.words, color: n.busy ? Theme.accent : Kit.muted, strong: true)
            Text(n.job.isEmpty ? "Nothing printing" : n.job).font(.nx(.title3, .semibold)).multilineTextAlignment(.leading).accessibilityIdentifier("printer-job")
            Text("as of \(String(n.at.suffix(5)))").font(.nx(.caption)).foregroundStyle(Kit.faint)
        }
    }

    /// what the printer last told
    private var told: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let n = now {
                if let open {
                    Button(action: open) {
                        HStack(spacing: 8) {
                            title(n)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the 3D printer")
                    .accessibilityIdentifier("printer-open")
                } else {
                    title(n)
                }
                if n.busy, let p = n.percent { ProgressView(value: Double(p), total: 100).tint(Theme.accent) }
                facts(n)
                if spot, !n.problems.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(n.problems.enumerated()), id: \.offset) { _, p in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.late)
                                Text(p.title).font(.nx(.footnote, .semibold)) + Text("  \(p.words)").font(.nx(.footnote))
                            }
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Kit.lateWash, in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityElement(children: .ignore).accessibilityLabel("\(p.title). \(p.words)")
                            .accessibilityIdentifier("printer-problem")
                        }
                    }
                }
                if !n.hms.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(n.hms, id: \.code) { h in
                            Button { if let u = URL(string: h.link) { openURL(u) } } label: {
                                Label { Text(h.words).font(.nx(.footnote, .semibold)) + Text("  HMS \(h.code)").font(.system(.caption, design: .monospaced)) } icon: { Image(systemName: "exclamationmark.triangle") }
                            }
                            .buttonStyle(.plain).padding(.horizontal, 10).padding(.vertical, 4)
                            .background(h.level <= 2 ? Kit.lateWash : Kit.warnWash, in: Capsule()).foregroundStyle(h.level <= 2 ? Theme.late : Theme.soon)
                        }
                        Text("The printer’s own messages. Nexus only shows them; it never pauses or stops a print.").font(.nx(.caption)).foregroundStyle(Kit.muted)
                            .accessibilityIdentifier("printer-hms")
                    }
                }
                if !n.filament.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(n.filament, id: \.slot) { f in
                                HStack(spacing: 6) {
                                    Circle().fill(f.color.isEmpty ? Kit.hover : Color(uiColor: Theme.uiColor(f.color))).frame(width: 13, height: 13).overlay(Circle().stroke(Kit.line))
                                    Text(f.type).font(.nx(.footnote, .semibold))
                                    Text("\(f.slot)\(f.remain.map { " · \($0)%" } ?? "")").font(.nx(.caption)).foregroundStyle(Kit.faint)
                                }
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(Kit.hover, in: Capsule()).overlay(Capsule().stroke(f.active ? Theme.accent : .clear, lineWidth: 1.5))
                            }
                        }
                    }
                }
            } else {
                Text("The laptop hasn’t told how the printer is yet (it watches while Nexus runs there).").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            picture
            if open == nil { cameraButtons }
            told
            if open != nil {
                // on its own card, one quiet word (this device's setup opens from it where there is none)
                Button { toggle() } label: { Label(watching ? "Hide the camera" : "Watch live", systemImage: "video").font(.nx(.callout)).frame(minHeight: 32).contentShape(Rectangle()) }
                    .buttonStyle(.borderless).tint(Theme.accent).accessibilityIdentifier("printer-camera-toggle")
            }
            if let setSpot {
                Toggle(isOn: Binding(get: { spot }, set: { setSpot($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Watch my prints for problems").font(.nx(.callout, .semibold))
                        Text(Device.isPhonePage(across) ? "A notice when one stops or looks wrong."
                             : "A notice on your phone and laptop when a print pauses, stops moving, runs too hot or cold, or the printer reports a problem. The laptop watches; Nexus never pauses or changes a print.")
                            .font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                }
                .tint(Theme.accent)
                .accessibilityIdentifier("printer-spot")
            }
        }
        .frame(maxWidth: open == nil ? nil : .infinity, alignment: .leading)
        .padding(16)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius))
    }

    private func facts(_ n: Printer.Now) -> some View {
        ViewThatFits {
            HStack(alignment: .top, spacing: 24) { factItems(n) }
            if Device.isPhonePage(across) && !type.isAccessibilitySize {
                // three beside each other, two rows
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: 3), alignment: .leading, spacing: 10) { factItems(n) }
            } else {
                VStack(alignment: .leading, spacing: 10) { factItems(n) }
            }
        }
    }
    private static func temp(_ v: Double?, _ to: Double?) -> String {
        guard let v else { return "–" }
        let now = "\(Int(v.rounded()))°"
        guard let to, to > 0 else { return now }
        return now + " / \(Int(to.rounded()))°"
    }
    private static func minutes(_ m: Int) -> String { m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m" }
    @ViewBuilder private func factItems(_ n: Printer.Now) -> some View {
        if n.busy, let p = n.percent { fact("\(p)%", "done") }
        if n.busy, let l = n.left { fact(Self.minutes(l), "left" + (n.eta.map { " · done at \($0)" } ?? "")) }
        if let ls = n.layers, ls > 0 { fact("\(n.layer ?? 0) / \(ls)", "layers") }
        fact(Self.temp(n.nozzle, n.nozzleTarget), "nozzle")
        fact(Self.temp(n.bed, n.bedTarget), "bed")
    }
    private func fact(_ big: String, _ small: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(big).font(.nx(.headline)).monospacedDigit()
            Text(small).font(.nx(.caption)).foregroundStyle(Kit.faint)
        }
    }
}

// MARK: the archive

extension PrinterScreen {
    private var archiveSection: some View {
        VStack(alignment: .leading, spacing: phone ? 4 : 10) {
            if phone {
                PhoneFold("Print archive", page: "printer", id: "archive", count: "\(archive.count)", named: "printer-archive") { archived }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text("Print archive").font(.nx(.title3, .semibold)).accessibilityIdentifier("printer-archive")
                    Text("\(archive.count) print\(archive.count == 1 ? "" : "s") · brought in from the printer’s card on the laptop").font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
                archived
            }
        }
    }

    private var archived: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 10, alignment: .top)], spacing: 10) {
            ForEach(archive) { a in archiveRow(a) }
        }
    }

    private func archiveRow(_ a: Printer.Archived) -> some View {
        let last = a.prints.last
        return HStack(alignment: .top, spacing: 12) {
            Group {
                if let p = a.picture, let img = UIImage(contentsOfFile: root.appendingPathComponent(a.id).appendingPathComponent(p).path) {
                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "cube").font(.title2).foregroundStyle(Kit.faint)
                }
            }
            .frame(width: 76, height: 76).background(Kit.hover).clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius))
            VStack(alignment: .leading, spacing: 4) {
                Text(a.name).font(.nx(.body, .semibold)).lineLimit(1).accessibilityIdentifier("printer-arch-name")
                Text(rowWords(a, last)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                if let pn = a.projectName { Label(pn, systemImage: "folder").font(.nx(.caption)).foregroundStyle(Kit.muted) }
                HStack(spacing: 6) {
                    ForEach(a.timelapses, id: \.self) { f in
                        Button { playing = PlayItem(folder: a.id, file: f, title: "\(a.name) · \(f.replacingOccurrences(of: "Timelapse ", with: "").components(separatedBy: ".").first ?? f)") } label: {
                            Label(a.timelapses.count > 1 ? String(f.dropFirst(15).prefix(10)) : "Timelapse", systemImage: "play.fill")
                        }
                        .softButton().controlSize(.small).accessibilityIdentifier("printer-arch-play")
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
    }

    private func rowWords(_ a: Printer.Archived, _ p: Printer.ArchivePrint?) -> String {
        var w = [String((p?.end ?? p?.start ?? a.day).prefix(10))]
        if let r = p?.result { w.append(r) }
        if let m = p?.min, m > 0 { w.append(m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m") }
        if a.prints.count > 1 { w.append("printed \(a.prints.count) times") }
        w.append(ByteCountFormatter.string(fromByteCount: Int64(a.size), countStyle: .file))
        return w.joined(separator: " · ")
    }
}

/// The printer's camera: one TLS connection to port 6000 (the printer's own certificate is taken, as the laptop does, since it is
/// the address typed here), the login, then each picture as it comes (about one a second).
@Observable final class PrinterCamera {
    var image: UIImage?
    var error: String?
    private(set) var running = false
    @ObservationIgnored private var conn: NWConnection?
    @ObservationIgnored private var reader = Printer.CameraReader()

    /// the one that is open: the printer serves few connections, so a second place that watches takes it over (another window, or the
    /// printer's page opened from the Second screen)
    private static weak var on: PrinterCamera?

    func start(ip: String, code: String) {
        stop()
        if let other = Self.on, other !== self, other.running {
            other.stop()
            other.error = "The camera is on in another place in Nexus."
        }
        Self.on = self
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, done in done(true) }, .global())
        let c = NWConnection(host: NWEndpoint.Host(ip), port: 6000, using: NWParameters(tls: tls, tcp: NWProtocolTCP.Options()))
        conn = c
        reader = Printer.CameraReader()
        running = true
        error = nil
        c.stateUpdateHandler = { [weak self] st in
            DispatchQueue.main.async {
                guard let self, self.conn === c else { return }
                switch st {
                case .ready:
                    c.send(content: Printer.cameraLogin(code: code), completion: .contentProcessed { _ in })
                    self.receive(c)
                case .waiting(let e), .failed(let e):
                    self.error = "Can’t reach the printer’s camera at \(ip) (\(e.localizedDescription)). Is this device on the home network, and LAN liveview on (printer: Settings › General)?"
                default: break
                }
            }
        }
        c.start(queue: .global(qos: .userInitiated))
    }

    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, err in
            DispatchQueue.main.async {
                guard let self, self.conn === c else { return }
                if let data {
                    for jpg in self.reader.add(data) { if let img = UIImage(data: jpg) { self.image = img; self.error = nil } }
                }
                if self.reader.failed { self.error = "The camera sent something that isn’t a picture (check the access code)."; self.stop(); return }
                if let err { self.error = err.localizedDescription; self.stop(); return }
                if done { self.error = "The camera closed the connection (check the access code)."; self.stop(); return }
                self.receive(c)
            }
        }
    }

    func stop() {
        conn?.cancel()
        conn = nil
        running = false
        image = nil // the last picture isn't live any more
    }
}

/// The address and access code for the camera, typed once on this device (the code goes in the Keychain).
struct PrinterCameraSetup: View {
    static let service = "app.nexus.mobile.printer"
    let onDone: () -> Void
    @AppStorage("printerIP") private var ip = ""
    @State private var code = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("192.168.1.40", text: $ip).keyboardType(.decimalPad).textInputAutocapitalization(.never).accessibilityIdentifier("printer-ip")
                } header: { Text("The printer’s address") } footer: { Text("On the printer: Settings › Network (the same as on the laptop).") }
                Section {
                    SecureField(Keychain.get("printer", service: Self.service) == nil ? "Access code" : "Saved (type to change)", text: $code).accessibilityIdentifier("printer-code")
                } header: { Text("Access code") } footer: { Text("On the printer: Settings › Network › Access code. It stays in this device’s Keychain; Nexus only watches the camera.") }
            }
            .navigationTitle(Device.isPhone ? "Camera" : "Watch the camera here")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Watch") {
                        if !code.isEmpty { Keychain.set(code.trimmingCharacters(in: .whitespaces), for: "printer", service: Self.service) }
                        onDone()
                    }
                    .disabled(ip.trimmingCharacters(in: .whitespaces).isEmpty || (code.isEmpty && Keychain.get("printer", service: Self.service) == nil))
                    .accessibilityIdentifier("printer-camera-save")
                }
            }
        }
    }
}

/// A timelapse: an MP4 plays as video; the P1S's AVI (Motion JPEG) plays as its pictures, 24 a second, with a slider.
struct TimelapsePlayer: View {
    let url: URL
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data?
    @State private var frames: [Range<Int>] = []
    @State private var i = 0.0
    @State private var playing = true
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if let problem { ProblemNote(what: problem) }
                else if let data, !frames.isEmpty, let img = UIImage(data: data.subdata(in: frames[min(Int(i), frames.count - 1)])) {
                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius))
                        .accessibilityIdentifier("printer-timelapse-frame")
                    HStack {
                        Button { playing.toggle() } label: { Image(systemName: playing ? "pause.fill" : "play.fill") }.accessibilityIdentifier("printer-timelapse-toggle")
                        Slider(value: $i, in: 0...Double(max(frames.count - 1, 1)), step: 1, onEditingChanged: { e in if e { playing = false } })
                        Text("\(frames.count) pictures").font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                } else { LoadingNote(what: "Reading the timelapse", page: true) }
            }
            .padding()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task {
            let u = url
            let r = await Task.detached(priority: .userInitiated) { () -> (Data, [Range<Int>])? in
                guard let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { return nil }
                return (d, Printer.mjpegFrames(d))
            }.value
            guard let r else { problem = "The timelapse isn’t on this device yet (it syncs from the laptop)."; return }
            if r.1.isEmpty { problem = "This timelapse isn’t pictures Nexus can show; open it on the laptop."; return }
            data = r.0
            frames = r.1
        }
        .task(id: playing) {
            while playing, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 41_666_667)
                if !frames.isEmpty { i = (i + 1).truncatingRemainder(dividingBy: Double(frames.count)) }
            }
        }
    }
}
