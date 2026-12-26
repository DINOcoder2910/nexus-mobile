import SwiftUI
import Observation
import NexusCore

/// What runs where on this iPad or iPhone (Settings › Claude; the laptop's desktop/src/claude/Engines.tsx): each part's own pick, kept on
/// this device (UserDefaults "claude.engines", the shape of the laptop's `engines`), and the models installed on the G14, listed by
/// its hub. ClaudeClient reads the picks at each question. The rules are NexusCore's Engines and HubModels.
@MainActor
@Observable
final class EnginePicks {
    static let shared = EnginePicks()
    nonisolated static let key = "claude.engines"

    /// The G14's models as last looked for.
    enum Models: Equatable {
        case unknown, looking
        case found([HubModels.Model])
        case problem(String)
    }

    private(set) var picks: [String: EnginePick]
    private(set) var models: Models = .unknown

    private init() {
        // (the simulator keeps what another test class picked)
        if EnginesDemo.active { UserDefaults.standard.removeObject(forKey: Self.key) }
        picks = Self.kept()
    }

    /// The picks as kept, for ClaudeClient (any thread).
    nonisolated static func kept() -> [String: EnginePick] { Engines.read(UserDefaults.standard.string(forKey: key)) }

    /// nil: the part runs as the Plan / API switch says again.
    func set(_ part: String, _ pick: EnginePick?) {
        var next = picks
        next[part] = pick
        picks = next
        UserDefaults.standard.set(Engines.write(next), forKey: Self.key)
    }

    /// Asks the hub which models the G14 has.
    func look() async {
        if models == .looking { return }
        if case .found = models {} else { models = .looking }
        models = await Self.list()
    }

    private static func list() async -> Models {
        if EnginesDemo.active { return read(status: 200, body: EnginesDemo.tags) }
        guard var r = HubAsk.request(HubModels.tagsPath) else { return .problem("Set up Sync in Settings to use the G14's models.") }
        r.timeoutInterval = 12
        do {
            let (data, resp) = try await URLSession.shared.data(for: r)
            return read(status: (resp as? HTTPURLResponse)?.statusCode ?? 0, body: String(decoding: data, as: UTF8.self))
        } catch {
            return .problem(HubAsk.unreachable)
        }
    }

    private static func read(status: Int, body: String) -> Models {
        guard status == 200 else { return .problem(HubModels.problem(status: status, body: body)) }
        guard let found = HubModels.parse(body) else { return .problem(HubModels.update) }
        return found.isEmpty ? .problem(HubModels.none) : .found(found)
    }
}

extension HubAsk {
    static let unreachable = "Could not reach the hub. Check Tailscale or the home Wi-Fi."

    /// A request to a hub path for a caller that reads the answer itself (Ollama's, a line at a time); nil when sync isn't set up.
    static func request(_ path: String) -> URLRequest? {
        guard let h = hub else { return nil }
        var r = URLRequest(url: h.url.appendingPathComponent(path))
        r.setValue("Bearer " + h.token, forHTTPHeaderField: "Authorization")
        r.setValue(h.device, forHTTPHeaderField: "X-Nexus-Device")
        return r
    }
}

/// The UI check's hub and microphone (-NexusEnginesDemo, UITests/WhatRunsWhereTests): the G14's list, what is said, and how it comes back tidied.
/// Nothing asks the network, the microphone or Claude.
enum EnginesDemo {
    static let active = ProcessInfo.processInfo.arguments.contains("-NexusEnginesDemo")
    static let tags = #"{"models": [{"name": "qwen3.5:4b", "size": 3389983735}, {"name": "gemma3:12b", "size": 8149190253}, {"name": "gpt-oss:20b", "size": 13793441244}]}"#
    static let said = "um so I think we should we should do the call at like 3 no wait actually 4 because uh I have a class until 3:30"
    static let tidied = "I think we should do the call at 4 because I have a class until 3:30."
}

/// Settings › Claude › What runs where: a row a part, each with one menu. A part left alone runs as the switch above it says.
struct EnginesSection: View {
    private var engines: EnginePicks { .shared }

    var body: some View {
        Section {
            ForEach(Engines.parts) { p in EngineRow(part: p) }
            if case .problem(let why) = engines.models {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(why).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("engines-problem")
                    Spacer(minLength: 8)
                    Button("Look again") { Task { await engines.look() } }
                        .font(.nx(.footnote))
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("engines-look")
                }
            }
        } header: {
            Text("What runs where")
        } footer: {
            Text("Each part can run on your plan, on the API, or on a model installed on the G14. One that can't run says so; it never moves to the API by itself. Kept on this device.")
        }
    }
}

private struct EngineRow: View {
    let part: Engines.Part
    private var engines: EnginePicks { .shared }
    private var account: ClaudeAccount { .shared }
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let pick = engines.picks[part.id]
        // (at the largest text sizes the pick goes under the part's name)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(part.name)
                Text(part.hint).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Menu { choices(pick) } label: {
                HStack(spacing: 4) {
                    Text(Engines.words(pick)).multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
                .font(.nx(.callout))
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(part.name): \(Engines.words(pick))")
            .accessibilityIdentifier("engine-\(part.id)")
        }
        .task { if part.id == Engines.parts.first?.id { await engines.look() } }
    }

    @ViewBuilder
    private func choices(_ pick: EnginePick?) -> some View {
        choice("Same as above", nil, now: pick)
        Section {
            choice("Plan", EnginePick(on: .plan), now: pick)
            choice("API", EnginePick(on: .api), now: pick, detail: account.hasKey ? nil : "Add your API key first")
                .disabled(!account.hasKey)
        }
        Section("G14") {
            if let pick, pick.on == .g14, !names.contains(pick.model) { choice(pick.model, pick, now: pick, detail: gone) }
            switch engines.models {
            case .found(let list):
                ForEach(list) { m in choice(m.name, EnginePick(on: .g14, model: m.name), now: pick, detail: m.size.isEmpty ? nil : m.size) }
            case .problem(let why): Button(why) {}.disabled(true)
            case .unknown, .looking: Button("Looking for its models…") {}.disabled(true)
            }
        }
    }

    private var names: [String] {
        if case .found(let list) = engines.models { return list.map(\.name) }
        return []
    }
    /// what is said of a picked model the list doesn't have: only a list that came knows it isn't there
    private var gone: String? {
        if case .found = engines.models { return "Not on the G14 now" }
        return nil
    }

    private func choice(_ name: String, _ to: EnginePick?, now: EnginePick?, detail: String? = nil) -> some View {
        Button { engines.set(part.id, to) } label: {
            if to == now { Label(name, systemImage: "checkmark") } else { Text(name) }
            if let detail { Text(detail) }
        }
    }
}
