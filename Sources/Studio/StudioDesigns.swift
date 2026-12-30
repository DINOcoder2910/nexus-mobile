import NexusCore
import SwiftUI
import UIKit

/// Studio designs, decks and films shared with him, or by him (nexus docs/studio.md "2D. Together" and "On the iPad and iPhone" › "Designs"):
/// the rooms of the Messages relay he is in, each opened with a key of its own (NexusCore StudioRooms). A key comes wrapped for this
/// device from another one of someone in the room, or with the design's link; it stays in the Keychain, beside the Messages account.
/// This device gives the key on to devices that lack it, as the laptop does (backend msg/room.rs `give_missing`).
@MainActor
@Observable
final class StudioRoomsService {
    static let shared = StudioRoomsService()
    enum Found: Equatable { case looking, here, offline, failed(String) }

    private(set) var found: Found = .looking
    private(set) var rooms: [StudioRooms.Room] = []
    /// room -> its key, 32 bytes
    private var keys: [String: Data] = [:]
    /// what a link opened, before the list has it
    private var linked: [String: StudioRooms.Kind] = [:]
    /// "<room> <device>": devices this one gave a key to since it started, so one is not given again and again
    private var given: Set<String> = []

    private init() {
        guard !MessagesService.test, let t = Keychain.get("rooms", service: MessagesService.keychain), let v = try? JSONValue.parse(t) else { return }
        for (room, k) in v.object ?? [] {
            if let s = k.string, let d = Data(base64Encoded: s), d.count == 32 { keys[room] = d }
        }
    }

    private func keep(_ room: String, _ key: Data) {
        guard keys[room] != key else { return }
        keys[room] = key
        if MessagesService.test { return }
        var all: [(String, JSONValue)] = []
        for (r, k) in keys { all.append((r, .string(k.base64EncodedString()))) }
        Keychain.set(JSONValue.object(all).text, for: "rooms", service: MessagesService.keychain)
    }

    /// Signed out of Messages: the keys go with the account.
    func forget() {
        keys = [:]
        linked = [:]
        rooms = []
        given = []
        found = .looking
        Keychain.set("", for: "rooms", service: MessagesService.keychain)
    }

    /// What a room is of, as far as this device knows yet.
    func kind(_ room: String) -> StudioRooms.Kind? {
        if let r = rooms.first(where: { $0.id == room }), r.title != nil { return r.kind }
        return linked[room]
    }

    private func called(_ id: String) -> String? { MessagesService.shared.people.first { $0.id == id }?.name }

    /// The rooms as the relay has them now. Without a connection the last ones stay, and `found` says so.
    func load() async {
        let msg = MessagesService.shared
        guard let me = msg.account else { rooms = []; return }
        do {
            let v = try await msg.ask("GET", "rooms", timeout: 12)
            await meet(v["rooms"]?.array ?? [])
            guard msg.account?.device == me.device else { return }
            rooms = StudioRooms.rooms(v, keys: keys, me: me.account, name: { self.called($0) })
            found = .here
            for r in rooms where !r.missing.isEmpty { await giveMissing(r.id, members: r.members, missing: r.missing) }
        } catch {
            if Task.isCancelled { return }
            found = Self.trouble(error)
        }
    }

    static func trouble(_ error: Error) -> Found {
        guard let f = error as? MessagesService.Failure else { return .offline }
        switch f.status {
        case 0, 502, 503, 504: return .offline
        case 404: return .failed("The Messages server is older than this Nexus and can't share designs or films yet. It needs updating on the computer that runs it.")
        default: return .failed(f.words)
        }
    }

    /// Who is in these rooms, looked up when this device doesn't know them yet, and the keys they gave it.
    private func meet(_ found: [JSONValue]) async {
        let msg = MessagesService.shared
        var strangers = false
        for r in found {
            for (m, _) in r["members"]?.object ?? [] where called(m) == nil { strangers = true }
            if let from = r["grant"]?["dev"]?.string, msg.devicePub(from) == nil { strangers = true }
        }
        if strangers { try? await msg.refresh() }
        guard let a = msg.account, let secret = Data(base64Encoded: a.secret) else { return }
        for r in found {
            guard let id = r["id"]?.string, keys[id] == nil else { continue }
            if let k = StudioRooms.key(room: id, grant: r["grant"], secret: secret, device: a.device, pub: { msg.devicePub($0) }) { keep(id, k) }
        }
    }

    /// This device's key to a room: the one it has, or one it was given since.
    func key(_ room: String) async throws -> Data {
        if let k = keys[room] { return k }
        await load()
        if let k = keys[room] { return k }
        switch found {
        case .offline: throw MessagesService.Failure(words: "The computer that keeps shared designs isn't answering right now, or you're offline.")
        case .failed(let words): throw MessagesService.Failure(words: words, status: 400)
        case .here, .looking: throw MessagesService.Failure(words: Self.noKey, status: 400)
        }
    }
    static var noKey: String { "This \(Device.name) has no key to it yet. It comes when another device of someone in it is next on." }

    /// In by a design's link, as this device's account in Messages. A link that ended still opens a design he is in anyway.
    func enter(_ link: StudioRooms.Link) async throws -> Data {
        let msg = MessagesService.shared
        do {
            let v = try await msg.ask("POST", "room_open", .object([("room", .string(link.room)), ("auth", .string(link.auth))]))
            guard let k = StudioRooms.key(link: link, wrap: v["wrap"]?.string ?? "") else {
                throw MessagesService.Failure(words: "This link is damaged. Ask for it again.", status: 400)
            }
            keep(link.room, k)
            linked[link.room] = StudioRooms.kind(room: link.room, head: v["room"]?["head"]?.string ?? "", key: k)
            return k
        } catch {
            if Task.isCancelled { throw error }
            if keys[link.room] == nil { await load() }
            if let k = keys[link.room], rooms.contains(where: { $0.id == link.room }) { return k }
            throw error
        }
    }

    /// Devices that joined Messages since get the key from whoever is in the room, this device too.
    func giveMissing(_ room: String, members: [String], missing: [String]) async {
        let msg = MessagesService.shared
        let due: [String] = missing.filter { !given.contains(room + " " + $0) }
        guard !due.isEmpty, let key = keys[room], let a = msg.account, let secret = Data(base64Encoded: a.secret) else { return }
        if due.contains(where: { msg.devicePub($0) == nil }) { try? await msg.refresh() }
        let to: [(String, String)] = msg.devices(of: members).filter { due.contains($0.0) }
        guard let g = StudioRooms.grant(room: room, key: key, secret: secret, device: a.device, to: to) else { return }
        for (d, _) in to { given.insert(room + " " + d) }
        do { _ = try await msg.ask("POST", "room_grant", .object([("room", .string(room)), ("grant", g)]), timeout: 15) }
        catch { for (d, _) in to { given.remove(room + " " + d) } }
    }
}

/// Where a shared design opens: over whatever is showing (a sheet, a board, another page), as its own full screen. Every link the app
/// presses comes here first (MailLinks.open, RootView.openLink).
@MainActor
enum StudioDesignBox {
    enum Target: Equatable {
        case room(String)
        case link(StudioRooms.Link)
        var room: String {
            switch self {
            case .room(let id): return id
            case .link(let l): return l.room
            }
        }
    }

    /// the design open now
    private static weak var current: StudioDesignPage?

    /// A design's link; false when it isn't one.
    static func open(_ url: URL) -> Bool {
        guard let l = StudioRooms.link(url.absoluteString) else { return false }
        open(.link(l))
        return true
    }

    static func open(_ target: Target) {
        if let now = current {
            if now.target.room == target.room { return }
            now.leave { open(target) }
            return
        }
        let page = StudioDesignPage(target)
        current = page
        let shown = present { close in AnyView(StudioDesignView(page: page.closing(close))) }
        // (nothing could be shown over what is up: the next press tries again)
        Task { @MainActor in
            let up: Bool = await shown.value
            if !up && current === page { current = nil }
        }
    }

    /// On a button for a link found in some words: the link itself doesn't say what it opens.
    static func words(_ link: StudioRooms.Link) -> String {
        StudioRoomsService.shared.kind(link.room).map { "Open the \($0.word)" } ?? "Open the shared design or film"
    }

    /// A design is open, or about to be.
    static var busy: Bool { current != nil }

    static func closed(_ page: StudioDesignPage) { if current === page { current = nil } }

    /// The list alone, over the app (`nexus://designs`); Studio's own page shows it as a part.
    static func showList() {
        _ = present { close in AnyView(StudioDesignsPage(close: close)) }
    }

    /// Once what is closing has closed: a sheet or the task panel a link was pressed in goes at the same moment.
    private static func present(_ make: @escaping (@escaping () -> Void) -> AnyView) -> Task<Bool, Never> {
        Task { @MainActor in
            for _ in 0..<25 {
                try? await Task.sleep(for: .milliseconds(120))
                guard let top = FilePicker.topController(), top.presentedViewController == nil, !(top is UIAlertController),
                      !top.isBeingPresented, !top.isBeingDismissed else { continue }
                let door = StudioDoor()
                let box = UIHostingController(rootView: make { door.shut() })
                door.controller = box
                box.modalPresentationStyle = .fullScreen
                top.present(box, animated: true)
                return true
            }
            return false
        }
    }
}

/// Closes a page StudioDesignBox put up, and anything over it.
@MainActor
private final class StudioDoor {
    weak var controller: UIViewController?
    func shut() { controller?.presentingViewController?.dismiss(animated: true) }
}

/// The list as a page of its own.
struct StudioDesignsPage: View {
    let close: () -> Void
    var body: some View {
        NavigationStack {
            ScrollView {
                StudioDesigns().padding(20).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .background(Kit.page)
            // (the part has its own heading)
            .navigationTitle("Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { close() }.accessibilityIdentifier("designs-close") }
            }
        }
    }
}

/// Shared designs, decks and films: a part of a page (Studio's), with its own heading.
struct StudioDesigns: View {
    @State private var box = StudioRoomsService.shared
    @State private var msg = MessagesService.shared
    @State private var joining = false
    @State private var linking = false
    @State private var link = ""
    @State private var wrong: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Shared designs and films").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button { linking.toggle(); wrong = nil } label: { Label("Open a link", systemImage: "link") }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("designs-link")
            }
            if linking { linkBox }
            if msg.setUp { shared } else { signedOut }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: msg.setUp) {
            // while it shows: a design shared meanwhile comes in, and a key another device gives
            while !Task.isCancelled {
                await box.load()
                try? await Task.sleep(for: .seconds(20))
            }
        }
        .onChange(of: msg.setUp) { _, on in if on { joining = false } }
        .sheet(isPresented: $joining) {
            NavigationStack {
                MsgSetup()
                    .navigationTitle("Messages").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { joining = false } } }
            }
        }
    }

    private var linkBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Paste a link", text: $link)
                    .textFieldStyle(.kit).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).submitLabel(.go)
                    .onSubmit { go() }
                    .accessibilityIdentifier("designs-link-box")
                Button("Open") { go() }.buttonStyle(.kitPrimary)
                    .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("designs-link-go")
            }
            if let wrong { Text(wrong).font(.nx(.footnote)).foregroundStyle(Theme.late).accessibilityIdentifier("designs-link-wrong") }
        }
    }

    private func go() {
        guard let l = StudioRooms.pasted(link) else {
            wrong = "That isn't a link to a design or a film. Copy the whole of it, with everything after the #."
            return
        }
        wrong = nil
        link = ""
        linking = false
        StudioDesignBox.open(.link(l))
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Designs and films are shared through Messages, so set it up on this \(Device.name) to see yours here. A link opens without it.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
            Button("Set up Messages") { joining = true }.buttonStyle(.kitPrimary).accessibilityIdentifier("designs-setup")
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
    }

    @ViewBuilder
    private var shared: some View {
        switch box.found {
        case .looking:
            if box.rooms.isEmpty { LoadingNote(what: "Looking for shared designs and films", rows: 2) }
        case .here:
            EmptyView()
        case .offline:
            trouble(box.rooms.isEmpty ? "Shared designs and films can't be reached right now. You may be offline, or the computer that keeps them is."
                                      : "Can't be reached right now, so these may be out of date.")
        case .failed(let words):
            trouble(words)
        }
        if box.rooms.isEmpty {
            if box.found == .here {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing is shared yet").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    Text("Share a design, a deck or a film from Studio on your laptop, and it is here for you too. What friends share with you comes here by itself.")
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .kitSurface()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("designs-empty")
            }
        } else {
            VStack(spacing: 8) { ForEach(box.rooms) { r in StudioDesignRow(room: r) } }
        }
    }

    private func trouble(_ words: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark").foregroundStyle(Theme.soon)
            Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.ink).accessibilityIdentifier("designs-trouble")
            Spacer(minLength: 8)
            Button("Try again") { Task { await box.load() } }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .accessibilityIdentifier("designs-again")
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface(Kit.warnWash)
    }
}

/// One shared design or film: what it is, whose, what he may do, who is in it now.
private struct StudioDesignRow: View {
    let room: StudioRooms.Room

    private var title: String { room.title ?? (room.mine ? "A \(room.kind.word) of yours" : "A \(room.kind.word) from \(room.byName)") }
    private var facts: String {
        if !room.hasKey { return StudioRoomsService.noKey }
        let kind: String = room.kind == .film ? "Film" : room.kind == .deck ? "Deck" : "Design"
        let whose: String = room.mine ? "yours" : "from \(room.byName)"
        let when: String = Date(timeIntervalSince1970: room.used / 1000).formatted(.relative(presentation: .named))
        return room.used > 0 ? "\(kind) \(whose) · \(room.may) · \(room.kind == .film ? "last used" : "changed") \(when)" : "\(kind) \(whose) · \(room.may)"
    }

    private var icon: String {
        guard room.hasKey else { return "key.slash" }
        return room.kind == .film ? "film" : room.kind == .deck ? "rectangle.on.rectangle" : "photo.artframe"
    }

    var body: some View {
        Button { StudioDesignBox.open(.room(room.id)) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.nx(.title3)).foregroundStyle(room.hasKey ? Theme.accent : Kit.faint)
                    .frame(width: 40, height: 40)
                    .background(room.hasKey ? Kit.accentWash : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text(facts).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.leading)
                    if !room.here.isEmpty {
                        Text("Open now: " + room.here.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Theme.accent).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if room.hasKey { Image(systemName: "chevron.right").font(.nx(.footnote)).foregroundStyle(Kit.faint) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!room.hasKey)
        .accessibilityIdentifier("design-row")
    }
}
