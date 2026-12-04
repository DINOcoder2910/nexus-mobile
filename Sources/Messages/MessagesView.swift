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

    var body: some View {
        Group {
            if !msg.setUp {
                MsgSetup()
            } else if sizeClass == .compact {
                list.navigationDestination(item: $open) { id in MsgChat(conv: id).id(id) }
            } else {
                HStack(spacing: 0) {
                    list.frame(width: 340)
                    Group {
                        if let id = open { MsgChat(conv: id).id(id) } else {
                            Text("Pick a chat, or start one with New chat.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Kit.rests)
                }
            }
        }
        .navigationTitle("Messages")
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
        List(msg.rows) { r in
            Button { open = r.id } label: {
                HStack(spacing: 10) {
                    MsgAvatar(name: r.title, group: r.kind != "dm")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                        Text(r.last).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if r.muted { Image(systemName: "bell.slash").font(.nx(.caption)).foregroundStyle(Kit.faint).accessibilityIdentifier("msg-conv-muted") }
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
        .listStyle(.plain)
        .overlay {
            if msg.rows.isEmpty {
                Text("No chats yet. Start one with New chat.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
        }
        .safeAreaInset(edge: .top) {
            HStack(spacing: 5) {
                Image(systemName: "lock.fill").font(.system(size: 11))
                Text("End-to-end encrypted").font(.nx(.caption, .medium))
                if let p = msg.problem { Text("· \(p)").font(.nx(.caption)).foregroundStyle(Theme.late).lineLimit(1) }
                Spacer()
            }
            .foregroundStyle(Theme.accent).padding(.horizontal, 16).padding(.vertical, 6)
        }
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
                Text("Chat with friends who use Nexus. Only the people in a chat can read it: not the server on your G14, not Nexus.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Picker("How", selection: $addDevice) {
                    Text("I have an invite").tag(false)
                    Text("Add this device to my account").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if addDevice {
                Section {
                    TextField("Server (https://…:8443)", text: $server).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Code", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                } footer: {
                    Text("On your laptop: Messages › People › Add a device shows the server and a code.")
                }
            } else {
                Section {
                    TextField("Your name", text: $name).accessibilityIdentifier("msg-setup-name")
                    TextField("Invite (paste it whole)", text: $invite).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("msg-setup-invite")
                }
            }
            Section {
                Button(busy ? "Joining…" : "Join") { join() }.disabled(busy).accessibilityIdentifier("msg-setup-go")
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

/// One chat: its messages and the composer.
struct MsgChat: View {
    var conv: String
    @State private var msg = MessagesService.shared
    @State private var text = ""
    @State private var reply: MsgItem?
    @State private var editing: MsgItem?
    @State private var error: String?
    @State private var photo: PhotosPickerItem?
    @State private var lastTyped = Date.distantPast
    @StateObject private var voice = MsgVoiceRecorder()
    @FocusState private var focused: Bool
    private let quick = ["👍", "❤️", "😂", "😮", "😢", "🙏"]

    private var items: [MsgItem] { msg.messages(conv) }
    private var title: String { msg.convs.first { $0.id == conv }.map(msg.title) ?? "" }

    var body: some View {
        VStack(spacing: 0) {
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
            composer
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                let on = msg.muted.contains(conv)
                Button { msg.setMuted(conv, !on) } label: { Image(systemName: on ? "bell.slash" : "bell") }
                    .accessibilityLabel(on ? "Unmute" : "Mute this chat on this device").accessibilityIdentifier("msg-mute")
            }
        }
        .task { await msg.markRead(conv) }
        .onChange(of: items.count) { _, _ in Task { await msg.markRead(conv) } }
        .onChange(of: photo) { _, p in if let p { sendPhoto(p) } }
    }

    @ViewBuilder private func bubble(_ m: MsgItem) -> some View {
        if m.system {
            Label(m.text, systemImage: m.call ? "phone" : "info.circle").font(.nx(.caption)).foregroundStyle(m.missed ? Theme.late : Kit.muted).padding(.vertical, 4)
        } else {
            VStack(alignment: m.mine ? .trailing : .leading, spacing: 3) {
                VStack(alignment: .leading, spacing: 4) {
                    if let n = m.replyName {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(n).font(.nx(.caption, .semibold))
                            Text(m.replyText ?? "Deleted message").font(.nx(.caption)).lineLimit(2)
                        }
                        .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Kit.ink.opacity(0.06)))
                    }
                    if let f = m.file, !m.deleted { MsgFileBody(conv: conv, id: m.id, file: f) }
                    if m.deleted {
                        Text(m.mine ? "You deleted this message" : "This message was deleted").font(.nx(.subheadline)).italic().foregroundStyle(Kit.muted)
                    } else if !m.text.isEmpty {
                        Text(m.text).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled)
                    }
                    HStack(spacing: 4) {
                        Spacer(minLength: 0)
                        if m.edited && !m.deleted { Text("edited").font(.nx(.caption2)) }
                        Text(Date(timeIntervalSince1970: m.at / 1000), style: .time).font(.nx(.caption2))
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
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("msg-bubble")
                if !m.reactions.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(m.reactions, id: \.emoji) { r in
                            Text(r.who.count > 1 ? "\(r.emoji) \(r.who.count)" : r.emoji).font(.nx(.caption))
                                .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Kit.rests))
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
        Button { UIPasteboard.general.string = m.text } label: { Label("Copy", systemImage: "doc.on.doc") }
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
