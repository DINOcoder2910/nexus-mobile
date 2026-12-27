import SwiftUI
import UIKit
import NexusCore

/// Settings › Home screen icons: places of Nexus as icons of their own (Dec 24 2026). Free signing allows three apps, so each icon
/// is a web clip that opens Nexus on its place (NexusCore HomeIcons, HomeIconServer).
struct HomeIconsSettings: View {
    var body: some View {
        Section {
            NavigationLink {
                HomeIconsView()
            } label: {
                Label("Home screen icons", systemImage: "square.grid.3x3.topleft.filled")
            }
            .accessibilityIdentifier("settings-homeicons")
        } footer: {
            Text("Mail, Calendar, Study and other places as icons of their own, each opening Nexus there.")
        }
    }
}

struct HomeIconsView: View {
    @AppStorage("homeIcons") private var raw = ""
    @State private var working = false
    /// what the button came to: nothing yet, or why it didn't work (under test, what was served)
    @State private var note: String?

    private let steps: [(String, String)] = [
        ("Press Allow in Safari", "It asks to download a configuration profile."),
        ("Install it in Settings", "Open the Settings app, press Profile Downloaded near the top, then Install."),
        ("Go to the Home Screen", "The icons are there."),
    ]

    var body: some View {
        let chosen = HomeIcons.chosen(raw)
        List {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 12, alignment: .top)], spacing: 16) {
                    ForEach(HomeIcons.places) { p in tile(p, on: chosen.contains(p)) }
                }
                .padding(.vertical, 8)
                Button { add(chosen) } label: {
                    Text("Add to Home Screen").frame(maxWidth: .infinity)
                }
                .mainButton()
                .disabled(chosen.isEmpty || working)
                .accessibilityIdentifier("homeicons-add")
                if let note {
                    Text(note).font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("homeicons-note")
                }
            } header: {
                Text("Choose the icons")
            } footer: {
                Text("To change them later, choose again and add again: the new set takes the old one's place.")
            }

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
            } header: {
                Text("Then")
            } footer: {
                Text("iOS marks the profile “Not Verified” because it was made on this \(Device.name). It only adds icons. Remove an icon as you would an app.")
            }

            Section {
                Label("Without a profile: in the Shortcuts app, make a shortcut with “Open a place in Nexus” and add it to the Home Screen with any picture.", systemImage: "square.2.layers.3d")
                    .font(.nx(.callout))
            }
        }
        .navigationTitle("Home screen icons")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ p: HomeIcons.Place, on: Bool) -> some View {
        Button {
            note = nil
            raw = Launcher.toggled(raw, p.id)
        } label: {
            VStack(spacing: 6) {
                Self.image(p.id)
                    .resizable().scaledToFit()
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        if on {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Theme.accent)
                                .offset(x: 6, y: 6)
                        }
                    }
                Text(p.name).font(.nx(.caption, .medium)).foregroundStyle(on ? Theme.accent : Kit.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("homeicon-" + p.id)
    }

    private func add(_ chosen: [HomeIcons.Place]) {
        // the app's own id as it was installed (the sideloading tool changes it)
        let app: String = Bundle.main.bundleIdentifier ?? ""
        guard let profile = HomeIcons.profile(chosen, app: app, picture: Self.picture) else {
            note = "The icons couldn't be made."
            return
        }
        working = true
        note = nil
        Task { @MainActor in
            let words: String? = await hand(profile)
            note = words
            working = false
        }
    }

    /// Opens the profile in Safari; words only when something is to be said.
    private func hand(_ profile: Data) async -> String? {
        guard let url = await HomeIconServer.shared.serve(profile) else { return "The profile couldn't be handed to Safari. Try again." }
        // the UI check: fetched here as Safari would, and Safari stays closed
        if ProcessInfo.processInfo.arguments.contains("-NexusTestHomeIcons") { return await Self.fetched(url) }
        let opened = await UIApplication.shared.open(url)
        if opened { return nil }
        HomeIconServer.shared.stop()
        return "Safari didn't open. Try again."
    }

    /// What the server gave at the address, and at another path on it (nothing).
    private static func fetched(_ url: URL) async -> String {
        guard let (data, reply) = try? await URLSession.shared.data(from: url), let http = reply as? HTTPURLResponse else { return "Nothing served" }
        let type: String = http.value(forHTTPHeaderField: "Content-Type") ?? "no type"
        var other = 0
        if let wrong = URL(string: "/other", relativeTo: url), let (_, r) = try? await URLSession.shared.data(from: wrong) {
            other = (r as? HTTPURLResponse)?.statusCode ?? 0
        }
        return "Served \(HomeIcons.count(data)) icons, \(http.statusCode), \(type), elsewhere \(other)"
    }

    private static func picture(_ id: String) -> Data? {
        guard let url = Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "HomeIcons") else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func image(_ id: String) -> Image {
        if let data = picture(id), let ui = UIImage(data: data) { return Image(uiImage: ui) }
        return Image(systemName: "app")
    }
}
