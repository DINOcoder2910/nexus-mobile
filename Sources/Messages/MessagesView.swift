import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation
import NexusCore

/// Messages (the laptop's Messages place): end-to-end encrypted chats with friends on Nexus (MessagesService). The chats on the
/// left and the open one on the right on the iPad, one after the other on the iPhone. Replies, reactions, edits, deletes, read
/// ticks, photos, files and voice notes; People shows each friend's safety number. Calls stay on the laptop for now.
struct MessagesView: View {
    @State private var msg = MessagesService.shared
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var open: String?
    @State private var sheet: MsgSheet?
    @State private var query = ""
    @State private var showArchived = false
    /// All · Unread · Groups over the list, as the laptop's chips
    @State private var only = "all"

    var body: some View {
        Group {
            if !msg.setUp {
                MsgSetup()
            } else if sizeClass == .compact {
                list.navigationDestination(item: $open) { id in MsgChat(conv: id, onOpen: { open = $0 }).id(id) }
            } else {
                HStack(spacing: 0) {
                    list.frame(width: 340)
                    Group {
                        if let id = open { MsgChat(conv: id, onOpen: { open = $0 }).id(id) } else {
                            Text("Pick a chat, or start one with New chat.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Kit.rests)
                }
            }
        }
        .navigationTitle("Messages")
        .navigationBarTitleDisplayMode(Device.isPhonePage(sizeClass) ? .inline : .automatic)
        .phoneName("Messages")
        .toolbar {
            if msg.setUp {
                ToolbarItem(placement: .primaryAction) {
                    Button { sheet = .people } label: { Label("People", systemImage: "person.2") }.accessibilityIdentifier("msg-people-btn")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { sheet = .new } label: { Label("New chat", systemImage: "square.and.pencil") }.accessibilityIdentifier("msg-new-btn")
                }
            }
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .new: MsgNewChat { id in sheet = nil; open = id }
            case .people: MsgPeople()
            }
        }
        .task { msg.start() }
        .onChange(of: msg.version) { _, _ in if open == nil && sizeClass != .compact { open = msg.rows.first?.id } }
    }

    private var list: some View {
        List(plain: true) {
            if query.isEmpty && !showArchived {
                // study groups: who studies now, leaderboards, sessions (StudyFriends.swift)
                Button { PagePushes.ask(.studyFriends) } label: {
                    HStack {
                        Label("Study with friends", systemImage: "timer").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.accent)
                        Spacer()
                        Image(systemName: "chevron.right").font(.nx(.footnote)).foregroundStyle(Kit.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("msg-study-btn")
            }
            // words in any chat (as the laptop's search): a tap opens that chat
            let hits = msg.search(query)
            if !hits.isEmpty {
                Section("In messages") {
                    ForEach(hits, id: \.id) { h in
                        Button { open = h.conv; query = "" } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(h.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                                Text(h.line).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("msg-hit")
                    }
                }
            }
            let rows = msg.rows
            if showArchived {
                Button { showArchived = false } label: { Label("Archived chats", systemImage: "chevron.left").font(.nx(.subheadline, .semibold)) }
                    .accessibilityIdentifier("msg-archived-back")
            } else if rows.contains(where: \.archived) {
                Button { showArchived = true } label: {
                    HStack { Label("Archived", systemImage: "archivebox"); Spacer(); Text("\(rows.filter(\.archived).count)").foregroundStyle(Kit.faint) }
                        .font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted)
                }
                .accessibilityIdentifier("msg-archived")
            }
            if !showArchived && query.isEmpty {
                let unread = rows.filter { !$0.archived && ($0.unread > 0 || $0.marked) }
                HStack {
                    Picker("Show", selection: $only) {
                        Text("All").tag("all")
                        Text(unread.isEmpty ? "Unread" : "Unread \(unread.count)").tag("unread")
                        Text("Groups").tag("groups")
                        Text("@").tag("mentions")
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 300).accessibilityIdentifier("msg-chips")
                    Spacer()
                    if only == "unread" && !unread.isEmpty {
                        Button("Mark all read") { Task { for r in unread { await msg.markRead(r.id) } } }
                            .font(.nx(.footnote, .semibold)).buttonStyle(.borderless).accessibilityIdentifier("msg-read-all")
                    }
                }
            }
            ForEach(rows.filter { $0.archived == showArchived && (showArchived || only == "all" || (only == "unread" ? $0.unread > 0 || $0.marked || $0.id == open : only == "mentions" ? $0.mentioned || $0.id == open : $0.kind != "dm")) }) { r in
                rowButton(r)
                    .swipeActions(edge: .trailing) {
                        Button { msg.setFlag(r.id, archived: !r.archived) } label: { Label(r.archived ? "Unarchive" : "Archive", systemImage: r.archived ? "tray.and.arrow.up" : "archivebox") }.tint(Kit.muted)
                    }
                    .swipeActions(edge: .leading) {
                        Button { flipUnread(r) } label: { Label(r.unread > 0 ? "Read" : "Unread", systemImage: r.unread > 0 ? "envelope.open" : "envelope.badge") }.tint(Theme.accent)
                    }
                    .contextMenu {
                        if !r.archived { Button { msg.setFlag(r.id, top: !r.top) } label: { Label(r.top ? "Off the top" : "Keep on top", systemImage: r.top ? "pin.slash" : "pin") } }
                        Button { msg.setFlag(r.id, archived: !r.archived) } label: { Label(r.archived ? "Take out of Archived" : "Archive", systemImage: "archivebox") }
                        Button { flipUnread(r) } label: { Label(r.unread > 0 ? "Mark as read" : "Mark as unread", systemImage: "envelope.badge") }
                        Button { msg.setMuted(r.id, !r.muted) } label: { Label(r.muted ? "Unmute" : "Mute", systemImage: r.muted ? "bell" : "bell.slash") }
                    }
            }
        }
        .searchable(text: $query, prompt: "Find words in any chat")
        .listStyle(.plain)
        .overlay {
            if msg.rows.isEmpty {
                Text("No chats yet. Start one with New chat.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
        }
        .safeAreaInset(edge: .top) { banner }
    }

    private var banner: some View {
        HStack(spacing: 5) {
            Image(systemName: "lock.fill").font(.system(size: 11))
            Text("End-to-end encrypted").font(.nx(.caption, .medium))
            if let p = msg.problem { Text("· \(p)").font(.nx(.caption)).foregroundStyle(Theme.late).lineLimit(1) }
            Spacer()
        }
        .foregroundStyle(Theme.accent).padding(.horizontal, 16).padding(.vertical, 6)
    }

    private func flipUnread(_ r: MessagesService.Row) {
        if r.unread > 0 { Task { await msg.markRead(r.id) } } else { if open == r.id { open = nil }; msg.setFlag(r.id, unread: true) }
    }

    private func rowButton(_ r: MessagesService.Row) -> some View {
            Button { open = r.id } label: {
                HStack(spacing: 10) {
                    MsgAvatar(name: r.title, group: r.kind != "dm")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                        if open != r.id, let d = UserDefaults.standard.string(forKey: "msg-draft-" + r.id)?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty {
                            (Text("Draft: ").font(.nx(.footnote, .semibold)) + Text(d).font(.nx(.footnote))).foregroundStyle(Theme.accent).lineLimit(1).accessibilityIdentifier("msg-conv-draft")
                        } else if let st = r.status {
                            Text("◉ " + st).font(.nx(.footnote)).foregroundStyle(Theme.accent).lineLimit(1).accessibilityIdentifier("msg-conv-status")
                        } else {
                            Text(MsgRich.plain(r.last)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if r.top { Image(systemName: "pin.fill").font(.nx(.caption)).foregroundStyle(Kit.faint).accessibilityIdentifier("msg-conv-top") }
                    if r.muted { Image(systemName: "bell.slash").font(.nx(.caption)).foregroundStyle(Kit.faint).accessibilityIdentifier("msg-conv-muted") }
                    if r.mentioned {
                        Text("@").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Theme.accent.opacity(0.16))).accessibilityIdentifier("msg-mention-badge")
                    }
                    if r.unread > 0 {
                        Text("\(r.unread)").font(.nx(.caption, .semibold)).foregroundStyle(r.muted ? Kit.muted : .white)
                            .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(r.muted ? Kit.rests : Theme.accent))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(open == r.id ? Kit.selected : Color.clear)
            .accessibilityIdentifier("msg-conv")
    }
}

enum MsgSheet: String, Identifiable {
    case new, people
    var id: String { rawValue }
}

struct MsgAvatar: View {
    var name: String
    var group = false
    private var initials: String {
        var out = ""
        for w in name.split(separator: " ").prefix(2) { if let c = w.first { out.append(c) } }
        return out.uppercased()
    }
    var body: some View {
        ZStack {
            Circle().fill(Kit.accentWash)
            if group { Image(systemName: "person.2.fill").font(.system(size: 14)).foregroundStyle(Theme.accent) } else {
                Text(initials).font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent)
            }
        }
        .frame(width: 38, height: 38)
    }
}

/// Joining: an invite from a friend (or from your own laptop), or this device added to your account with a code from your laptop.
struct MsgSetup: View {
    @State private var msg = MessagesService.shared
    @State private var name = ""
    @State private var invite = ""
    @State private var addDevice = false
    @State private var server = ""
    @State private var code = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                VStack(spacing: 14) {
                    EmptyNote(title: "Chat with friends who use Nexus", detail: "Only the people in a chat can read it: not the server on your G14, not Nexus.", icon: "bubble.left.and.bubble.right")
                    Picker("How", selection: $addDevice) {
                        Text("I have an invite").tag(false)
                        Text("I have a code").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            if addDevice {
                Section {
                    TextField("Server (https://…:8443)", text: $server).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Code", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                } footer: {
                    Text("The code adds this \(Device.name) to your own account. On your laptop, Messages › People › Add a device shows the server and the code.")
                }
            } else {
                Section {
                    TextField("Your name", text: $name).accessibilityIdentifier("msg-setup-name")
                    TextField("Invite (paste it whole)", text: $invite).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("msg-setup-invite")
                }
            }
            Section {
                Button { join() } label: { Text(busy ? "Joining…" : "Join").frame(maxWidth: .infinity) }
                    .mainButton().controlSize(.large).disabled(busy).accessibilityIdentifier("msg-setup-go")
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if let error { Text(error).font(.nx(.footnote)).foregroundStyle(Theme.late).accessibilityIdentifier("msg-setup-err") }
            }
        }
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private func join() {
        busy = true
        error = nil
        Task {
            do {
                if addDevice { try await msg.setup(name: "", invite: "", link: code, server: server) } else { try await msg.setup(name: name, invite: invite) }
            } catch { self.error = (error as? MessagesService.Failure)?.words ?? error.localizedDescription }
            busy = false
        }
    }
}

/// The chat's title and buttons in the page's bar; no title: nothing there (it stands beside another page, with its own head).
private struct MsgChatBar<Mute: View, Timer: View>: ViewModifier {
    let title: String?
    @ViewBuilder let mute: Mute
    @ViewBuilder let timer: Timer

    func body(content: Content) -> some View {
        if let title {
            content.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { mute }
                    ToolbarItem(placement: .primaryAction) { timer }
                }
        } else { content }
    }
}

/// One chat: its messages and the composer.
struct MsgChat: View {
    var conv: String
    /// opens another chat (Reply privately)
    var onOpen: ((String) -> Void)? = nil
    /// it stands beside another page (Study with friends): a head of its own with Close, the page's bar left alone
    var beside: (() -> Void)?
    @State private var msg = MessagesService.shared
    @State private var text = ""
    @Environment(\.space) private var space
    @State private var reply: MsgItem?
    @State private var editing: MsgItem?
    @State private var error: String?
    @State private var photo: PhotosPickerItem?
    @State private var lastTyped = Date.distantPast
    @StateObject private var voice = MsgVoiceRecorder()
    @FocusState private var focused: Bool
    @State private var forwarding: MsgItem?
    @State private var polling = false
    /// messages whose ||spoilers|| were tapped open
    @State private var unspoiled: Set<String> = []
    /// a message to scroll to (a reply's quote was tapped)
    @State private var jumpTo: String?
    @Environment(NexusStore.self) private var store
    private let quick = ["👍", "❤️", "😂", "😮", "😢", "🙏"]

    private var items: [MsgItem] { msg.messages(conv) }
    private var title: String { msg.convs.first { $0.id == conv }.map(msg.title) ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            if let beside { besideHead(beside) }
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    if let p = msg.pinned(conv).first {
                        // the latest pin, for everyone in the chat: a tap shows it
                        HStack(spacing: 8) {
                            Image(systemName: "pin.fill").foregroundStyle(Theme.accent)
                            Button { withAnimation { proxy.scrollTo(p.id, anchor: .center) } } label: {
                                (Text(p.name + "  ").font(.nx(.footnote, .semibold)) + Text(p.file != nil && p.text.isEmpty ? p.gist : p.text).font(.nx(.footnote)))
                                    .foregroundStyle(Kit.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            Button { act { try await msg.pin(conv, p.id, on: false) } } label: { Image(systemName: "xmark").font(.nx(.caption)) }
                                .accessibilityLabel("Unpin")
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8).background(Theme.accent.opacity(0.07))
                        .accessibilityElement(children: .contain).accessibilityIdentifier("msg-pinned")
                    }
                    if let st = msg.statusOf(conv: conv) {
                        Text("◉ " + st).font(.nx(.footnote)).foregroundStyle(Theme.accent).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.vertical, 6).accessibilityIdentifier("msg-status")
                    }
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(items) { m in bubble(m).id(m.id) }
                            let who = msg.typingNames(conv)
                            if !who.isEmpty {
                                Text("\(who.joined(separator: ", ")) \(who.count > 1 ? "are" : "is") typing…").font(.nx(.footnote)).italic()
                                    .foregroundStyle(Kit.muted).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("msg-typing")
                            }
                            Color.clear.frame(height: 1).id("end")
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                    }
                    .accessibilityIdentifier("msg-log")
                    .onAppear { proxy.scrollTo("end", anchor: .bottom) }
                    .onChange(of: items.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                    .onChange(of: jumpTo) { _, to in if let to { withAnimation { proxy.scrollTo(to, anchor: .center) }; jumpTo = nil } }
                }
            }
            if let error { Text(error).font(.nx(.footnote)).foregroundStyle(Theme.late).padding(.horizontal, 14).padding(.top, 4) }
            if let p = editing ?? reply {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(editing != nil ? "Editing" : "Replying to \(p.mine ? "yourself" : p.name)").font(.nx(.caption, .semibold))
                        Text(p.file != nil ? p.gist : p.text).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                    Spacer()
                    Button { reply = nil; if editing != nil { text = "" }; editing = nil } label: { Image(systemName: "xmark") }
                }
                .padding(.horizontal, 14).padding(.vertical, 6).background(Kit.rests).accessibilityIdentifier("msg-pre")
            }
            ForEach(msg.outbox.filter { $0.conv == conv }) { q in
                HStack(spacing: 8) {
                    Image(systemName: "clock").font(.nx(.caption))
                    Text("Waiting for a connection: ").font(.nx(.footnote)).foregroundStyle(Kit.muted) + Text(q.text).font(.nx(.footnote))
                    Spacer(minLength: 4)
                    Button { msg.cancelQueued(q.id) } label: { Image(systemName: "xmark") }.accessibilityLabel("Don't send it")
                }
                .lineLimit(1).padding(.horizontal, 14).padding(.vertical, 6)
                .accessibilityIdentifier("msg-queued")
            }
            composer
        }
        .modifier(MsgChatBar(title: beside == nil ? title : nil) { muteButton } timer: { timerMenu })
        .task { msg.prune(conv); await msg.markRead(conv) }
        // what's typed stays with the chat on this device until it's sent
        .onAppear { if text.isEmpty { text = UserDefaults.standard.string(forKey: "msg-draft-" + conv) ?? "" } }
        .onChange(of: text) { _, v in UserDefaults.standard.set(v, forKey: "msg-draft-" + conv) }
        .onChange(of: items.count) { _, _ in Task { await msg.markRead(conv) } }
        .onChange(of: photo) { _, p in if let p { sendPhoto(p) } }
        .sheet(item: $forwarding) { m in MsgForwardSheet(from: conv, item: m) }
        .sheet(isPresented: $polling) { MsgNewPoll(conv: conv) }
    }

    private var muteButton: some View {
        let on = msg.muted.contains(conv)
        return Button { msg.setMuted(conv, !on) } label: { Image(systemName: on ? "bell.slash" : "bell") }
            .accessibilityLabel(on ? "Unmute" : "Mute this chat on this device").accessibilityIdentifier("msg-mute")
    }

    private var timerMenu: some View {
        let t = msg.timer(conv)
        return Menu {
            Section("Disappearing messages, for everyone here") {
                ForEach([(0.0, "Off"), (3600.0, "1 hour"), (86400.0, "1 day"), (604800.0, "1 week"), (7776000.0, "90 days")], id: \.0) { secs, label in
                    Button { Task { try? await msg.setTimer(conv, secs) } } label: { if t == secs { Label(label, systemImage: "checkmark") } else { Text(label) } }
                }
            }
        } label: { Image(systemName: t > 0 ? "timer.circle.fill" : "timer") }
            .accessibilityLabel(t > 0 ? "Disappearing messages: \(MsgModel.timerWord(t))" : "Disappearing messages: off").accessibilityIdentifier("msg-timer")
    }

    private func besideHead(_ close: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Text("Chat").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Group {
                muteButton.frame(minWidth: space.tap, minHeight: space.tap)
                timerMenu.frame(minWidth: space.tap, minHeight: space.tap)
                Button(action: close) { Image(systemName: "xmark").frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle()) }
                    .accessibilityLabel("Close the chat").accessibilityIdentifier("friends-chat-close")
            }
            .foregroundStyle(Kit.muted)
        }
        .padding(.horizontal, space.colPad).padding(.vertical, 8)
    }

    @ViewBuilder private func bubble(_ m: MsgItem) -> some View {
        if m.system {
            Label(m.text, systemImage: m.call ? "phone" : "info.circle").font(.nx(.caption)).foregroundStyle(m.missed ? Theme.late : Kit.muted).padding(.vertical, 4)
        } else if let ses = m.session, !m.deleted {
            // a study session's card stands on its own (not one combined bubble), so its Join is a button of its own
            VStack(alignment: m.mine ? .trailing : .leading, spacing: 3) {
                if !m.mine { Text(m.name).font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted) }
                MsgSessionBody(conv: conv, id: m.id, session: ses)
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 14).fill(m.mine ? Kit.accentWash : Kit.paper))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Kit.line, lineWidth: m.mine ? 0 : 1))
            }
            .frame(maxWidth: .infinity, alignment: m.mine ? .trailing : .leading)
        } else {
            VStack(alignment: m.mine ? .trailing : .leading, spacing: 3) {
                VStack(alignment: .leading, spacing: 4) {
                    if m.fwd { Label("Forwarded", systemImage: "arrowshape.turn.up.right").font(.nx(.caption2)).italic().foregroundStyle(Kit.faint) }
                    if let p = m.poll { MsgPollBody(conv: conv, id: m.id, poll: p, me: msg.me, asker: m.mine) }
                    if let p = m.plan, !m.deleted {
                        // a study call planned on a laptop: when, who's in, I'm in (calls start from the laptop for now)
                        let inIt = p.going.contains(msg.me)
                        HStack(spacing: 10) {
                            Image(systemName: "calendar").foregroundStyle(Theme.accent).frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8).fill(Theme.accent.opacity(0.14)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(p.title).font(.nx(.subheadline, .semibold))
                                Text("\(p.video ? "Video" : "Voice") call · \(Date(timeIntervalSince1970: p.at / 1000).formatted(date: .abbreviated, time: .shortened))").font(.nx(.caption)).foregroundStyle(Kit.muted)
                                Text("Going: " + p.going.map { $0 == msg.me ? "You" : msg.name($0) }.joined(separator: ", ")).font(.nx(.caption)).foregroundStyle(Kit.faint)
                            }
                            Spacer(minLength: 6)
                            Button(inIt ? "Can't make it" : "I'm in") { Task { try? await msg.rsvp(conv, m.id, !inIt) } }
                                .font(.nx(.caption, .semibold)).softButton().accessibilityIdentifier("msg-plan-in")
                        }
                        .accessibilityElement(children: .contain).accessibilityIdentifier("msg-plan")
                    }
                    if let l = m.list, !m.deleted { MsgListBody(conv: conv, id: m.id, list: l) }
                    if let card = m.card, !m.deleted {
                        HStack(spacing: 8) {
                            Image(systemName: "checklist").foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(card.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                                if let d = card.due { Text("due " + d).font(.nx(.caption)).foregroundStyle(Kit.faint) }
                            }
                            Spacer(minLength: 6)
                            if !m.mine {
                                Button("Add to my tasks") { store.addPlaced(title: card.title, workstream: QuickAdd.home(card.title, store: store), due: card.due, from: "a message from \(m.name)") }
                                    .font(.nx(.caption, .semibold)).softButton().accessibilityIdentifier("msg-card-add")
                            }
                        }
                        .padding(8).background(RoundedRectangle(cornerRadius: 10).fill(Kit.paper))
                        .accessibilityElement(children: .contain).accessibilityIdentifier("msg-card")
                    }
                    if let l = m.link, !m.deleted { MsgLinkBox(link: l) }
                    if let n = m.replyName {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(n).font(.nx(.caption, .semibold))
                            Text(m.replyText ?? "Deleted message").font(.nx(.caption)).lineLimit(2)
                        }
                        .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Kit.ink.opacity(0.06)))
                        // a tap goes to the message it answers (as the laptop)
                        .onTapGesture { if let r = m.replyId { jumpTo = r } }
                        .accessibilityIdentifier("msg-quote")
                    }
                    if let f = m.file, !m.deleted { MsgFileBody(conv: conv, id: m.id, file: f) }
                    if m.deleted {
                        Text(m.mine ? "You deleted this message" : "This message was deleted").font(.nx(.subheadline)).italic().foregroundStyle(Kit.muted)
                    } else if !m.text.isEmpty && m.text != m.card?.title {
                        Text(MsgRich.attributed(m.text, hide: !unspoiled.contains(m.id))).font(.nx(.body)).foregroundStyle(Kit.ink).tint(Theme.accent).textSelection(.enabled)
                    }
                    HStack(spacing: 4) {
                        Spacer(minLength: 0)
                        if m.edited && !m.deleted { Text("edited").font(.nx(.caption2)) }
                        Text(Date(timeIntervalSince1970: m.at / 1000), style: .time).font(.nx(.caption2))
                        if m.expires != nil { Image(systemName: "timer").font(.nx(.caption2)).foregroundStyle(Kit.faint).accessibilityIdentifier("msg-expires") }
                        if m.mine && !m.deleted {
                            Text(m.read ? "✓✓" : "✓").font(.nx(.caption2, .semibold)).foregroundStyle(m.read ? Theme.accent : Kit.faint).accessibilityIdentifier("msg-tick")
                        }
                    }
                    .foregroundStyle(Kit.faint)
                }
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 14).fill(m.mine ? Kit.accentWash : Kit.paper))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(m.mention ? Theme.accent : Kit.line, lineWidth: m.mention ? 1.5 : m.mine ? 0 : 1))
                .frame(maxWidth: 460, alignment: m.mine ? .trailing : .leading)
                .contextMenu { if !m.deleted { menu(m) } }
                // a tap shows its ||spoilers||; a double tap gives it 👍 (again takes it back), as on the laptop
                .simultaneousGesture(TapGesture().onEnded { if m.text.contains("||") { unspoiled.insert(m.id) } })
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    guard !m.deleted, m.poll == nil else { return }
                    let had = m.reactions.first(where: { $0.emoji == "👍" })?.who.contains(msg.me) == true
                    Task { try? await msg.react(conv, m.id, had ? "" : "👍") }
                })
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("msg-bubble")
                if !m.reactions.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(m.reactions, id: \.emoji) { r in
                            // a tap adds yours or takes it back (as the laptop's reaction buttons)
                            let mine = r.who.contains(msg.me)
                            Button { Task { try? await msg.react(conv, m.id, mine ? "" : r.emoji) } } label: {
                                Text(r.who.count > 1 ? "\(r.emoji) \(r.who.count)" : r.emoji).font(.nx(.caption))
                                    .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Kit.rests))
                                    .overlay(Capsule().stroke(mine ? Theme.accent : .clear, lineWidth: 1.5))
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("msg-react-chip")
                        }
                    }
                    .accessibilityIdentifier("msg-react")
                }
            }
            .frame(maxWidth: .infinity, alignment: m.mine ? .trailing : .leading)
        }
    }

    @ViewBuilder private func menu(_ m: MsgItem) -> some View {
        ControlGroup {
            ForEach(quick, id: \.self) { e in
                Button(e) { toggle(m, e) }
            }
        }
        Button { reply = m; editing = nil; focused = true } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
        if !m.mine, !m.system, let row = msg.rows.first(where: { $0.id == conv }), row.kind != "dm", let go = onOpen {
            // in a group: answer in your own chat with them, their words quoted in its box (as the laptop)
            Button {
                Task {
                    guard let id = try? await msg.newChat([m.from], title: "") else { return }
                    let q = String(m.text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(120))
                    let key = "msg-draft-" + id
                    UserDefaults.standard.set((q.isEmpty ? "" : "“\(q)” (\(row.title)) ") + (UserDefaults.standard.string(forKey: key) ?? ""), forKey: key)
                    go(id)
                }
            } label: { Label("Reply privately", systemImage: "arrowshape.turn.up.left.circle") }
        }
        Button { UIPasteboard.general.string = m.text } label: { Label("Copy", systemImage: "doc.on.doc") }
        if m.poll == nil {
            Button { forwarding = m } label: { Label("Forward", systemImage: "arrowshape.turn.up.right") }
        }
        let isPinned = msg.pinned(conv).contains { $0.id == m.id }
        Button { act { try await msg.pin(conv, m.id, on: !isPinned) } } label: { Label(isPinned ? "Unpin" : "Pin for everyone", systemImage: isPinned ? "pin.slash" : "pin") }
        if m.mine && m.file == nil {
            Button { editing = m; reply = nil; text = m.text; focused = true } label: { Label("Edit", systemImage: "pencil") }
        }
        if m.mine {
            Button(role: .destructive) { act { try await msg.delete(conv, m.id) } } label: { Label("Delete for everyone", systemImage: "trash") }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if msg.convs.first(where: { $0.id == conv })?.kind != "dm" {
                Button { polling = true } label: { Image(systemName: "chart.bar.doc.horizontal").font(.system(size: 19)) }
                    .accessibilityLabel("A poll").accessibilityIdentifier("msg-poll-btn")
            }
            PhotosPicker(selection: $photo, matching: .any(of: [.images, .videos])) { Image(systemName: "paperclip").font(.system(size: 19)) }
                .accessibilityIdentifier("msg-attach")
            if voice.recording {
                HStack {
                    Circle().fill(Theme.late).frame(width: 8, height: 8)
                    Text(MsgModel.mmss(voice.seconds)).font(.nx(.subheadline)).monospacedDigit()
                    Spacer()
                    Button { voice.stop(keep: false) } label: { Image(systemName: "xmark") }
                }
                .padding(.horizontal, 12).padding(.vertical, 9).background(RoundedRectangle(cornerRadius: 18).fill(Kit.rests))
            } else {
                TextField("Message", text: $text, axis: .vertical)
                    .lineLimit(1...6).focused($focused)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Kit.rests))
                    .onChange(of: text) { _, v in
                        if !v.isEmpty && Date().timeIntervalSince(lastTyped) > 4 { lastTyped = Date(); msg.typed(conv) }
                    }
                    .onSubmit { send() }
                    .accessibilityIdentifier("msg-box")
            }
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button { send() } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 30)) }.accessibilityIdentifier("msg-send")
            } else if voice.recording {
                Button { if let r = voice.stop(keep: true) { sendVoice(r.0, r.1) } } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 30)) }
                    .accessibilityIdentifier("msg-voice-send")
            } else {
                Button { voice.start { error = $0 } } label: { Image(systemName: "mic.circle.fill").font(.system(size: 30)) }.accessibilityIdentifier("msg-voice")
            }
        }
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Kit.page)
    }

    /// a reaction: the same one again takes it back
    private func toggle(_ m: MsgItem, _ e: String) {
        let mine = m.reactions.first(where: { $0.emoji == e })?.who.contains(msg.me) == true
        let emoji = mine ? "" : e
        act { try await msg.react(conv, m.id, emoji) }
    }
    private func act(_ f: @escaping () async throws -> Void) {
        Task { do { try await f() } catch { self.error = (error as? MessagesService.Failure)?.words ?? error.localizedDescription } }
    }
    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let r = reply
        let e = editing
        text = ""
        reply = nil
        editing = nil
        error = nil
        act {
            if let e { try await msg.edit(conv, e.id, t) } else { try await msg.send(conv, t, reply: r?.id) }
        }
    }
    private func sendPhoto(_ p: PhotosPickerItem) {
        photo = nil
        let video = p.supportedContentTypes.contains { $0.conforms(to: .movie) }
        act {
            guard let d = try await p.loadTransferable(type: Data.self) else { return }
            try await msg.sendFile(conv, data: d, name: video ? "Video.mov" : "Photo.jpg", mime: video ? "video/quicktime" : "image/jpeg")
        }
    }
    private func sendVoice(_ d: Data, _ secs: Double) {
        act { try await msg.sendFile(conv, data: d, name: "Voice note.m4a", mime: "audio/mp4", voice: true, dur: secs) }
    }
}

/// A photo, video, voice note or file in a message: fetched (sealed) from the server, opened here, kept on this device.
struct MsgFileBody: View {
    var conv: String
    var id: String
    var file: MsgFile
    @State private var data: Data?
    @State private var problem: String?
    @State private var player: AVAudioPlayer?
    @State private var shareURL: URL?

    var body: some View {
        Group {
            if file.kind == "image", let d = data, let img = UIImage(data: d) {
                Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: 300, maxHeight: 300).clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("msg-image")
            } else if file.kind == "audio" {
                HStack(spacing: 8) {
                    Button { play() } label: { Image(systemName: player?.isPlaying == true ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 28)) }
                        .foregroundStyle(Theme.accent).disabled(data == nil)
                    Text(file.voice ? "Voice note · \(MsgModel.mmss(file.dur))" : file.name).font(.nx(.subheadline))
                }
                .accessibilityIdentifier("msg-audio")
            } else {
                HStack(spacing: 8) {
                    Image(systemName: file.kind == "video" ? "film" : "doc").font(.system(size: 20)).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.name).font(.nx(.subheadline, .medium)).lineLimit(1)
                        Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                    if let u = shareURL { ShareLink(item: u) { Image(systemName: "square.and.arrow.up") } }
                }
                .accessibilityIdentifier("msg-file")
            }
            if let problem { Text(problem).font(.nx(.caption)).foregroundStyle(Theme.late) }
        }
        .task {
            do {
                let d = try await MessagesService.shared.file(conv, id)
                data = d
                let u = FileManager.default.temporaryDirectory.appendingPathComponent(file.name.isEmpty ? id : file.name)
                try? d.write(to: u)
                shareURL = u
            } catch { problem = (error as? MessagesService.Failure)?.words ?? "That file couldn't be opened." }
        }
    }

    private func play() {
        if let p = player, p.isPlaying { p.pause(); player = p; return }
        guard let d = data else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        guard let p = player ?? (try? AVAudioPlayer(data: d)) else { problem = "This voice note can't play here (recorded as WebM)."; return }
        p.play()
        player = p
    }
}

/// Voice notes: AAC in an .m4a, which the laptop plays too.
@MainActor
final class MsgVoiceRecorder: ObservableObject {
    @Published var recording = false
    @Published var seconds: Double = 0
    private var rec: AVAudioRecorder?
    private var timer: Timer?
    private var url: URL { FileManager.default.temporaryDirectory.appendingPathComponent("nexus-voice-note.m4a") }

    func start(_ fail: @escaping (String) -> Void) {
        AVAudioApplication.requestRecordPermission { ok in
            Task { @MainActor in
                guard ok else { fail("Nexus can't use the microphone (Settings › Nexus › Microphone)."); return }
                do {
                    try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                    try AVAudioSession.sharedInstance().setActive(true)
                    let r = try AVAudioRecorder(url: self.url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
                    r.record()
                    self.rec = r
                    self.recording = true
                    self.seconds = 0
                    self.timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in Task { @MainActor in self.seconds = self.rec?.currentTime ?? 0 } }
                } catch { fail("The voice note couldn't start.") }
            }
        }
    }

    @discardableResult
    func stop(keep: Bool) -> (Data, Double)? {
        let secs = rec?.currentTime ?? 0
        rec?.stop()
        rec = nil
        timer?.invalidate()
        timer = nil
        recording = false
        guard keep, secs > 0.5, let d = try? Data(contentsOf: url) else { return nil }
        return (d, secs)
    }
}

/// A new chat: one person, or several with a group name.
struct MsgNewChat: View {
    var made: (String) -> Void
    @State private var msg = MessagesService.shared
    @State private var picked: Set<String> = []
    @State private var name = ""
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(msg.others) { p in
                        Button {
                            if picked.contains(p.id) { picked.remove(p.id) } else { picked.insert(p.id) }
                        } label: {
                            HStack {
                                MsgAvatar(name: p.name)
                                Text(p.name).foregroundStyle(Kit.ink)
                                Spacer()
                                if picked.contains(p.id) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("msg-new-person")
                    }
                } footer: {
                    Text(msg.others.isEmpty ? "Nobody else is on your server yet: People › Make an invite, and send it to a friend." : "")
                }
                if picked.count > 1 { Section("Group name") { TextField("Chem study", text: $name) } }
                if let error { Text(error).foregroundStyle(Theme.late) }
            }
            .navigationTitle("New chat")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        Task {
                            do { made(try await msg.newChat(Array(picked), title: picked.count > 1 ? name : "")) }
                            catch { self.error = (error as? MessagesService.Failure)?.words ?? error.localizedDescription }
                        }
                    }
                    .disabled(picked.isEmpty)
                    .accessibilityIdentifier("msg-new-go")
                }
            }
        }
    }
}

/// People on your server: each one's safety number (compare it with theirs once), and an invite for a new friend (admins).
struct MsgPeople: View {
    @State private var msg = MessagesService.shared
    @State private var invite: String?
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(msg.others) { p in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.name).font(.nx(.subheadline, .semibold))
                        Text(msg.safety(p)).font(.system(.footnote, design: .monospaced)).foregroundStyle(Kit.muted).accessibilityIdentifier("msg-safety")
                    }
                }
                if msg.isAdmin {
                    Section {
                        if let invite {
                            Text(invite).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).accessibilityIdentifier("msg-invite")
                            ShareLink(item: invite) { Label("Send it", systemImage: "square.and.arrow.up") }
                        } else {
                            Button("Make an invite") {
                                Task {
                                    do { invite = try await msg.invite() } catch { self.error = (error as? MessagesService.Failure)?.words ?? error.localizedDescription }
                                }
                            }
                            .accessibilityIdentifier("msg-invite-btn")
                        }
                    } footer: {
                        Text("One use, for 7 days. Send it to a friend; they paste it in Messages.")
                    }
                }
                if let error { Text(error).foregroundStyle(Theme.late) }
                Section { Button("Sign out of Messages on this device", role: .destructive) { msg.signOut(); dismiss() } }
            }
            .navigationTitle("People")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}


/// a poll in a message: tap an answer to vote (again to take it back; several when it allows), with counts and a bar
struct MsgPollBody: View {
    var conv: String
    var id: String
    var poll: MsgPoll
    var me: String
    var asker = false
    @State private var msg = MessagesService.shared

    /// a quiz shows its answer once you've answered (or always, to whoever asked)
    private var quiz: Bool { poll.answer != nil }
    private var shown: Bool { quiz && (asker || !mine.isEmpty) }
    private var total: Int {
        var n = 0
        for o in poll.opts { n += o.who.count }
        return n
    }
    private var mine: [Int] { poll.opts.indices.filter { poll.opts[$0].who.contains(me) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(poll.q).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
            Text(quiz ? (shown ? "Quiz · \(poll.opts[poll.answer!].who.count) of \(total) got it right" : "Quiz · \(total) answered · pick one")
                 : "\(poll.closed ? "Ended" : poll.multi ? "Pick any" : "Pick one") · \(total) \(total == 1 ? "vote" : "votes")").font(.nx(.caption)).foregroundStyle(Kit.faint)
            ForEach(Array(poll.opts.enumerated()), id: \.offset) { i, o in
                Button { vote(i) } label: { row(o, picked: mine.contains(i), i: i) }
                    .buttonStyle(.plain)
                    .disabled(poll.closed || (quiz && (asker || !mine.isEmpty)))
                    .accessibilityIdentifier("msg-poll-opt")
            }
            if shown, let w = poll.why { Text(w).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.leading, 8).overlay(alignment: .leading) { Rectangle().fill(Theme.accent).frame(width: 2) } }
        }
        .frame(minWidth: 220)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("msg-poll")
    }

    private func share(_ n: Int) -> CGFloat {
        let t: Int = total
        if t == 0 { return 0 }
        let f: CGFloat = CGFloat(n) / CGFloat(t)
        return f
    }

    @ViewBuilder private func row(_ o: MsgReaction, picked: Bool, i: Int) -> some View {
        let ok = shown && i == poll.answer, bad = shown && picked && i != poll.answer
        HStack(spacing: 6) {
            if ok { Image(systemName: "checkmark").font(.nx(.caption, .semibold)) }
            else if bad { Image(systemName: "xmark").font(.nx(.caption, .semibold)) }
            else if picked && !quiz { Image(systemName: "checkmark").font(.nx(.caption, .semibold)) }
            Text(o.emoji).font(.nx(.subheadline))
            Spacer(minLength: 8)
            if !quiz || shown { Text("\(o.who.count)").font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
        .foregroundStyle(ok ? Theme.accent : bad ? Theme.late : Kit.ink)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(alignment: .leading) {
            GeometryReader { g in Rectangle().fill(Theme.accent.opacity(0.14)).frame(width: (!quiz || shown) ? g.size.width * share(o.who.count) : 0) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(ok ? Theme.accent : bad ? Theme.late : (picked && !quiz) ? Theme.accent : Kit.line, lineWidth: ok || bad ? 1.5 : 1))
        .contentShape(Rectangle())
    }

    private func vote(_ i: Int) {
        var picks = mine
        if picks.contains(i) { picks.removeAll { $0 == i } } else if poll.multi { picks.append(i) } else { picks = [i] }
        let chosen = picks
        Task { try? await msg.vote(conv, id, chosen) }
    }
}

/// a new poll: the question and two to six answers, one pick or several
struct MsgNewPoll: View {
    var conv: String
    @State private var msg = MessagesService.shared
    @State private var q = ""
    @State private var opts = ["", "", ""]
    @State private var multi = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ask something", text: $q).accessibilityIdentifier("msg-poll-q")
                Section("Answers") {
                    ForEach(opts.indices, id: \.self) { i in
                        TextField("Answer \(i + 1)", text: $opts[i]).accessibilityIdentifier("msg-poll-a")
                    }
                    if opts.count < 6 { Button("Add an answer") { opts.append("") } }
                }
                Toggle("People can pick more than one", isOn: $multi)
                if let error { Text(error).foregroundStyle(Theme.late) }
            }
            .navigationTitle("A poll").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        Task {
                            do { try await msg.poll(conv, q, opts, multi: multi); dismiss() } catch { self.error = (error as? MessagesService.Failure)?.words ?? error.localizedDescription }
                        }
                    }
                    .accessibilityIdentifier("msg-poll-go")
                }
            }
        }
    }
}

/// forward a message into another chat
struct MsgForwardSheet: View {
    var from: String
    var item: MsgItem
    @State private var msg = MessagesService.shared
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Text(item.file != nil ? item.gist : item.text).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                ForEach(msg.rows.filter { $0.id != from }) { r in
                    Button {
                        Task {
                            do { try await msg.forward(from, item.id, to: r.id); dismiss() } catch { self.error = (error as? MessagesService.Failure)?.words ?? error.localizedDescription }
                        }
                    } label: {
                        HStack(spacing: 10) { MsgAvatar(name: r.title, group: r.kind != "dm"); Text(r.title).foregroundStyle(Kit.ink) }
                    }
                    .accessibilityIdentifier("msg-forward-to")
                }
                if let error { Text(error).foregroundStyle(Theme.late) }
            }
            .navigationTitle("Forward to…").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}


/// a link's card in a bubble: its picture, site, title and a line of description; tapping opens the link
struct MsgLinkBox: View {
    let link: MsgLink
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button { if let u = URL(string: link.url) { openURL(u) } } label: {
            HStack(alignment: .top, spacing: 8) {
                if let i = link.img, let d = Data(base64Encoded: String(i.split(separator: ",").last ?? "")), let ui = UIImage(data: d) {
                    Image(uiImage: ui).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 7))
                }
                VStack(alignment: .leading, spacing: 2) {
                    if !link.site.isEmpty { Text(link.site).font(.nx(.caption2)).foregroundStyle(Kit.faint) }
                    Text(link.title).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink).lineLimit(2)
                    if !link.desc.isEmpty { Text(link.desc).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Kit.ink.opacity(0.05)))
            .overlay(alignment: .leading) { Rectangle().fill(Theme.accent).frame(width: 3) }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("msg-linkcard")
    }
}

/// a shared to-do list from the laptop's round 46: tick (it says who did) or add one
struct MsgListBody: View {
    var conv: String
    var id: String
    var list: MsgList
    @State private var msg = MessagesService.shared
    @State private var add = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(list.title).font(.nx(.subheadline, .semibold))
                Text("\(list.items.filter { $0.done != nil }.count)/\(list.items.count)").font(.nx(.caption)).foregroundStyle(Kit.faint)
            }
            ForEach(Array(list.items.enumerated()), id: \.offset) { i, x in
                Button { Task { try? await msg.tick(conv, id, i, x.done == nil) } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: x.done != nil ? "checkmark.square.fill" : "square").foregroundStyle(x.done != nil ? Theme.accent : Kit.muted)
                        Text(x.text).strikethrough(x.done != nil).foregroundStyle(x.done != nil ? Kit.faint : Kit.ink)
                        Spacer(minLength: 6)
                        if let who = x.done { Text(who).font(.nx(.caption)).foregroundStyle(Kit.faint) }
                    }
                    .font(.nx(.subheadline)).frame(minHeight: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("msg-list-item")
            }
            TextField("+ Add one", text: $add).font(.nx(.subheadline)).textFieldStyle(.kit)
                .onSubmit { let t = add.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }; add = ""; Task { try? await msg.listAdd(conv, id, t) } }
                .accessibilityIdentifier("msg-list-add")
        }
        .frame(minWidth: 220, maxWidth: 360, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityIdentifier("msg-list")
    }
}

/// A study group's session (the laptop's friends/session.tsx): the shared countdown and who's in. Join asks which subject it counts
/// toward (the one studied last first, then the rest, then No subject) and starts this device's timer on it as a focus to the
/// session's end; a timer already running just becomes that focus. Either way the chat hears I'm in (`rsvp`).
struct MsgSessionBody: View {
    var conv: String
    var id: String
    var session: MsgSession
    @Environment(NexusStore.self) private var store
    @State private var msg = MessagesService.shared
    /// "Counts toward…" is open, with these subjects (worked out once, when Join was pressed)
    @State private var picking = false
    @State private var subjects: [Workstream] = []

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let now: Double = ctx.date.timeIntervalSince1970 * 1000
            let live: Bool = session.left(now: now) > 0
            let inIt: Bool = session.going.contains(msg.me)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "timer").foregroundStyle(Theme.accent).frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8).fill(Theme.accent.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(session.title).font(.nx(.subheadline, .semibold))
                        Text(session.line(now: now)).font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted).accessibilityIdentifier("msg-session-left")
                    }
                    Spacer(minLength: 6)
                    if live && inIt {
                        Label("In", systemImage: "checkmark").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint).accessibilityIdentifier("msg-session-in")
                    } else if live {
                        Button("Join") { pressJoin() }
                            .font(.nx(.caption, .semibold)).softButton().accessibilityIdentifier("msg-session-join")
                    }
                }
                if picking && live && !inIt {
                    CountsToward(subjects: subjects) { join(subject: $0) }
                }
            }
        }
        .frame(minWidth: 220, maxWidth: 360, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityIdentifier("msg-session")
    }

    /// Join with a timer running: it becomes the session's focus; with none: ask which subject first
    private func pressJoin() {
        if TimeTracker.shared.current != nil {
            join(subject: nil)
            return
        }
        if !picking {
            subjects = TimeLog.sessionSubjects(store.snapshot, entries: TimeTracker.shared.entries)
        }
        picking.toggle()
    }

    /// my timer runs to the session's end on `subject` (nil: words only), or the running one becomes that focus; the group sees I'm in
    private func join(subject: String?) {
        picking = false
        StudySessionTimer.join(session, subject: subject, store: store)
        Task { try? await msg.rsvp(conv, id, true) }
    }
}

/// "Counts toward": a chip for each subject, then No subject (the laptop's SubjectChips), for a session's card and its band
struct CountsToward: View {
    let subjects: [Workstream]
    let pick: (String?) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Counts toward…").font(.nx(.caption)).foregroundStyle(Kit.muted)
            FlowRow(spacing: 6) {
                ForEach(subjects, id: \.id) { w in
                    Button { pick(w.id) } label: {
                        HStack(spacing: 5) {
                            Circle().fill(store.color(workstream: w.id)).frame(width: 7, height: 7)
                            Text(w.name).font(.nx(.caption, .medium)).lineLimit(1).foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Capsule().fill(Kit.paper))
                        .overlay(Capsule().stroke(Kit.line, lineWidth: 1))
                        .frame(minHeight: space.tap).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("msg-session-subject-\(w.id)")
                }
                Button { pick(nil) } label: {
                    Text("No subject").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .overlay(Capsule().stroke(Kit.line, lineWidth: 1))
                        .frame(minHeight: space.tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("msg-session-subject-none")
            }
        }
    }
}
