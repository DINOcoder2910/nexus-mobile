import SwiftUI
import UIKit
import NexusCore

/// Settings › Laptop: your laptop together with this iPhone or iPad, Phone Link-style (DeviceLinkService; the laptop's Settings ›
/// Phone and iPad is the other half). The laptop's battery and when it was last heard from, and the three buttons that are also in
/// Control Center, the Action button and Shortcuts.
struct LaptopSettings: View {
    @Environment(SyncService.self) private var sync
    @Environment(NexusStore.self) private var store
    private var link: DeviceLinkService { DeviceLinkService.shared }
    @State private var busy = false
    /// the laptop's ask being answered with the camera
    @State private var asking: DeviceAsk?
    /// What the remote's last key did, shown under its keys (the Laptop section's note is a screen up by then)
    @State private var remoteNote: String?
    /// the live Remote (LaptopRemote.swift), over the whole screen
    @State private var remoteOpen = false

    var body: some View {
        // read again after a write here and after each sync
        let _ = (link.version, sync.lastSynced, store.snapshot.loadedAt)
        let laptop = link.laptop()
        Section {
            if let laptop {
                LabeledContent {
                    Text([laptop.battery?.words, laptop.at.isEmpty ? nil : "heard from \(DeviceLink.ago(laptop.at))"].compactMap { $0 }.joined(separator: " · "))
                } label: {
                    Label(laptop.device, systemImage: "laptopcomputer")
                }
            } else {
                Text(DeviceLinkService.noLaptop).foregroundStyle(.secondary).accessibilityIdentifier("laptop-none")
            }
            button("Send clipboard to laptop", "doc.on.clipboard", id: "laptop-send") { await link.sendClipboard() }
            button("Paste from laptop", "clipboard", id: "laptop-paste") { await link.pasteFromLaptop() }
            button("Ring my laptop", "bell.and.waves.left.and.right", id: "laptop-ring") { await link.ringLaptop() }
            // round 2: what the laptop has open, to go on with here; the photo it asked for, for one of its boards
            if let here = link.laptopHere() {
                Button {
                    store.openBoard = .init(path: here.path)
                } label: {
                    Label { Text("Continue “\(here.title)” from \(laptop?.device ?? "the laptop")") } icon: { Image(systemName: "arrow.right.circle") }
                }
                .accessibilityIdentifier("laptop-continue")
            }
            if let ask = link.laptopAsk() {
                Button {
                    // under the UI check a made-up picture straight away, so nothing waits on a camera or a sheet
                    if DeviceLinkService.testing { send(PhotoTaker.testImage(), for: ask) } else { asking = ask }
                } label: {
                    Label { Text("Take a photo for “\(ask.title)”") } icon: { Image(systemName: "camera") }
                }
                .disabled(busy)
                .accessibilityIdentifier("laptop-photo")
            }
            if let note = link.note {
                Text(note).font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("laptop-note")
            }
        } header: { SettingsHeading("Laptop", key: "laptop") } footer: {
            Text("Copy on one and paste on the other, and ring the laptop when you can't find it, all through the hub. The laptop's alerts (Ring my phone, files in Drop, a long timer, its battery low, Claude finished) come through the ntfy app. On the iPhone these buttons are also in Control Center (Edit › Add a Control › Nexus) and for the Action button and Shortcuts. iOS asks before Nexus reads what you copied: Settings › Apps › Nexus › Paste from Other Apps › Allow stops the question.")
        }
        // round 3: this phone as the laptop's remote (a page on, play, scroll, a place), whatever is on its screen
        Section {
            // (Dec 17 2026) the live Remote: a touchpad, typing, keys, windows, straight over Tailscale
            Button {
                remoteOpen = true
            } label: {
                Label("Open Remote", systemImage: "rectangle.and.hand.point.up.left")
            }
            .accessibilityIdentifier("laptop-remote-open")
            // (on the row, not on the section: a section hands its modifiers to each of its rows, and every one tried to open it at once)
            .fullScreenCover(isPresented: $remoteOpen) { LaptopRemoteView() }
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    remoteKey("Back", "chevron.left", "prev")
                    remoteKey("Play", "playpause", "play")
                    remoteKey("Next", "chevron.right", "next")
                }
                GridRow {
                    remoteKey("Up", "chevron.up", "up")
                    remoteKey("Today", "sun.max", "today")
                    remoteKey("Down", "chevron.down", "down")
                }
                GridRow {
                    remoteKey("Home", "house", "home")
                    remoteKey("Calendar", "calendar", "calendar")
                    Color.clear.frame(height: 1)
                }
            }
            .padding(.vertical, 4)
            if let remoteNote {
                Text(remoteNote).font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("laptop-remote-note")
            }
        } header: { Text("Laptop remote") } footer: {
            Text("Open Remote works the laptop live over Tailscale: a touchpad, typing, keys and shortcuts, play and volume, Nexus's places and its open windows. The keys here turn the pages of a PDF or a board, play or pause, scroll, or open Today, Home or the Calendar there, through the hub. Turn it off on the laptop in Settings › Phone and iPad.")
        }
        .task { link.seedForTest() }
        .sheet(item: $asking) { ask in
            PhotoTaker { image in
                asking = nil
                if let image { send(image, for: ask) }
            }
            .ignoresSafeArea()
        }
    }

    private func send(_ image: UIImage, for ask: DeviceAsk) {
        busy = true
        Task { _ = await link.sendPhoto(image, for: ask); busy = false }
    }

    private func remoteKey(_ title: String, _ icon: String, _ action: String) -> some View {
        Button {
            Task { remoteNote = await link.remote(action) }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium))
                Text(title).font(.nx(.caption))
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("laptop-remote-\(action)")
    }

    private func button(_ title: String, _ icon: String, id: String, _ run: @escaping () async -> String) -> some View {
        Button {
            busy = true
            Task {
                _ = await run()
                busy = false
            }
        } label: {
            Label(title, systemImage: icon)
        }
        .disabled(busy)
        .accessibilityIdentifier(id)
    }
}

/// The camera (the photo library where there is none, as on the simulator), for the laptop's ask.
struct PhotoTaker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    /// the UI check's photo: a plain teal picture
    static func testImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 64, height: 48)).image { c in
            UIColor.systemTeal.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        }
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
