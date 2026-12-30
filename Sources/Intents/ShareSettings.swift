import SwiftUI
import NexusCore

/// Settings › Share into Nexus: how to make the Shortcut that puts Nexus in the Share Sheet (ShareToNexusIntent; SaveToNexusIntent
/// saves without asking). Free signing
/// can't carry a share extension, so the Share Sheet reaches Nexus through a Shortcut instead.
struct ShareSettings: View {
    var body: some View {
        Section {
            NavigationLink {
                ShareHowTo()
            } label: {
                Label("Share into Nexus", systemImage: "square.and.arrow.down")
            }
        } footer: {
            Text("Share a photo, a PDF, a file or a link from any app, then send it to Capture with a note, your Wallet, a notebook, or a place you pick.")
        }
    }
}

struct ShareHowTo: View {
    @Environment(\.openURL) private var openURL

    private let steps: [(String, String)] = [
        ("Open Shortcuts and make a new shortcut", "Tap + in the Shortcuts app."),
        ("Add “Share to Nexus”", "Search for Nexus and tap Share to Nexus (Save to Nexus saves without asking where)."),
        ("Show it in the Share Sheet", "Tap the shortcut's ⓘ (Details) and turn on Show in Share Sheet."),
        ("Pass on what was shared", "Tap Items in the Share to Nexus action and pick Shortcut Input."),
        ("Name it Nexus", "Tap the name at the top. It now shows when you tap Share in any app."),
    ]

    var body: some View {
        List {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(i + 1)")
                            .font(.nx(.subheadline, .bold)).foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Theme.accent, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.0).font(.nx(.body, .medium))
                            Text(s.1).font(.nx(.callout)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                Button {
                    if let u = URL(string: "shortcuts://create-shortcut") { openURL(u) }
                } label: {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                }
            } header: {
                Text("Once, to set it up")
            }

            Section("Where things land") {
                Label("Nexus opens on what you shared and asks where it goes.", systemImage: "square.and.arrow.down")
                Label("Capture: the Capture box with the photo or link; add a note and Claude sorts it.", systemImage: "plus.bubble")
                Label("Wallet: a pass, a card, an ID or a password goes in locked. Claude doesn’t see it.", systemImage: "lock")
                Label("A notebook: a PDF or a photo becomes a board in the notebook you pick.", systemImage: "rectangle.on.rectangle")
                Label("A place: files go in a course's or project's Files, a link becomes one of its tasks; or Drop sends it to your other devices.", systemImage: "folder")
                Label("Save to Nexus instead saves without asking: boards in \(Shared.defaultNotebook), links as tasks in the Inbox.", systemImage: "tray")
            }
            .font(.nx(.callout))
        }
        .navigationTitle("Share into Nexus")
        .navigationBarTitleDisplayMode(.inline)
    }
}
