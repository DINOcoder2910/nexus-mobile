import SwiftUI
import WidgetKit

// Go on the Home Screen and the Lock Screen: tiles that open Nexus on a thing at once (Capture, a task, Say it, Find) or a place.
// Each tile is a nexus:// link the app reads (NexusCore Launcher.link, RootView.launch); nothing is read from the hub, so it needs
// no widget key. The Lock Screen's round one opens Go itself.

struct NexusLaunchEntry: TimelineEntry { let date: Date }

struct NexusLaunchProvider: TimelineProvider {
    func placeholder(in context: Context) -> NexusLaunchEntry { .init(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (NexusLaunchEntry) -> Void) { completion(.init(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NexusLaunchEntry>) -> Void) {
        completion(Timeline(entries: [.init(date: Date())], policy: .never))
    }
}

struct NexusLaunchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NexusGo", provider: NexusLaunchProvider()) { _ in
            NexusLaunchView()
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Nexus Go")
        .description("One tap to capture, add a task, say it, or open Today, Study, Learn, Drop and Claude.")
        .supportedFamilies([.systemMedium, .systemLarge, .accessoryCircular])
    }
}

struct NexusLaunchView: View {
    @Environment(\.widgetFamily) private var family

    struct Tile { let title: String; let icon: String; let host: String; var strong = false }

    static let actions: [Tile] = [
        .init(title: "Capture", icon: "camera.viewfinder", host: "capture", strong: true),
        .init(title: "Task", icon: "plus", host: "add", strong: true),
        .init(title: "Say it", icon: "mic", host: "say", strong: true),
        .init(title: "Find", icon: "magnifyingglass", host: "search", strong: true),
    ]
    static let places: [Tile] = [
        .init(title: "Today", icon: "sun.max", host: "today"),
        .init(title: "Study", icon: "rectangle.on.rectangle.angled", host: "study"),
        .init(title: "Time", icon: "timer", host: "time"),
        .init(title: "Go", icon: "square.grid.2x2", host: "go"),
        .init(title: "Drop", icon: "paperplane", host: "drop"),
        .init(title: "Claude", icon: "sparkles", host: "claude"),
        .init(title: "Mail", icon: "envelope", host: "mail"),
        .init(title: "Recordings", icon: "waveform", host: "recordings"),
    ]

    /// Nexus's green (the app's Theme.accent).
    private static let accent = Color(red: 0.06, green: 0.48, blue: 0.29)

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "square.grid.2x2").font(.system(size: 20, weight: .semibold))
            }
            .widgetURL(URL(string: "nexus://go"))
            .widgetAccentable()
        case .systemLarge:
            VStack(spacing: 12) {
                row(Self.actions)
                row(Array(Self.places.prefix(4)))
                row(Array(Self.places.suffix(4)))
            }
        default:
            VStack(spacing: 10) {
                row(Self.actions)
                row(Array(Self.places.prefix(4)))
            }
        }
    }

    private func row(_ tiles: [Tile]) -> some View {
        HStack(spacing: 8) {
            ForEach(tiles, id: \.host) { t in
                Link(destination: URL(string: "nexus://" + t.host)!) {
                    VStack(spacing: 4) {
                        Image(systemName: t.icon).font(.system(size: 17, weight: .semibold))
                        Text(t.title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(t.strong ? Self.accent : Color.primary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(t.strong ? Self.accent.opacity(0.14) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }
}
