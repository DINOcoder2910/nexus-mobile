import SwiftUI
import NexusCore

/// Settings › Laptop: your laptop together with this iPhone or iPad, Phone Link-style (DeviceLinkService; the laptop's Settings ›
/// Phone and iPad is the other half). The laptop's battery and when it was last heard from, and the three buttons that are also in
/// Control Center, the Action button and Shortcuts.
struct LaptopSettings: View {
    @Environment(SyncService.self) private var sync
    @Environment(NexusStore.self) private var store
    private var link: DeviceLinkService { DeviceLinkService.shared }
    @State private var busy = false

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
            if let note = link.note {
                Text(note).font(.nx(.caption)).foregroundStyle(.secondary).accessibilityIdentifier("laptop-note")
            }
        } header: { Text("Laptop") } footer: {
            Text("Copy on one and paste on the other, and ring the laptop when you can't find it, all through the hub. The laptop's alerts (Ring my phone, files in Drop, a long timer, its battery low, Claude finished) come through the ntfy app. On the iPhone these buttons are also in Control Center (Edit › Add a Control › Nexus) and for the Action button and Shortcuts. iOS asks before Nexus reads what you copied: Settings › Apps › Nexus › Paste from Other Apps › Allow stops the question.")
        }
        .task { link.seedForTest() }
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
