import SwiftUI
import NexusCore

/// Claude's written day brief (the laptop's app/briefai.js): at most one call a day on its own, with the cheap model, from the planner's
/// facts only (no files read); kept on this device for the day, so opening Home again does not ask again; Refresh asks again. Off in
/// Settings › Claude, or when Claude can't be reached: then the plain-logic brief shows, and a failure is not retried until tomorrow.
@MainActor
@Observable
final class DayBriefWriter {
    static let shared = DayBriefWriter()
    private(set) var cache: DayBrief.Cache?
    private(set) var busy = false
    private(set) var error: String?
    @ObservationIgnored private var triedDay = ""

    static let onKey = "claude.brief"
    static let modelKey = "claude.briefModel"
    private static let cacheKey = "claude.briefCache"

    /// Settings › Claude › Day brief written by Claude (on unless turned off).
    var on: Bool = UserDefaults.standard.object(forKey: "claude.brief") as? Bool ?? true {
        didSet { UserDefaults.standard.set(on, forKey: Self.onKey) }
    }
    var model: String { UserDefaults.standard.string(forKey: Self.modelKey) ?? "haiku" }

    init() {
        if !ClaudeDemo.active, let d = UserDefaults.standard.data(forKey: Self.cacheKey) { cache = try? JSONDecoder().decode(DayBrief.Cache.self, from: d) }
    }

    /// Today's written brief, or nil (the plain one shows).
    func text(today: String) -> String? { on ? cache.flatMap { $0.valid(today: today) ? $0.text : nil } : nil }

    /// Once a day on its own: writes today's brief when there is none yet and it was not tried today.
    func ensure(_ store: NexusStore, calendar: CalendarStore) {
        guard on, store.snapshot.isDataFolder, !busy, triedDay != store.today, !(cache?.valid(today: store.today) ?? false) else { return }
        Task { await write(store, calendar: calendar) }
    }

    func write(_ store: NexusStore, calendar: CalendarStore) async {
        guard !busy else { return }
        let day = store.today
        busy = true; error = nil; triedDay = day
        defer { busy = false }
        let p = store.planning
        let base = DayBrief.build(p)
        var events: [(title: String, start: String)] = []
        if calendar.canRead {
            events = calendar.events(on: day).filter { !$0.allDay }.prefix(6).map { (title: $0.title, start: ClaudeConversation.clock($0.start)) }
        }
        let req = ClaudeRequest(model: model, system: DayBrief.system, messages: [.user(DayBrief.prompt(DayBrief.facts(p, brief: base, events: events)))], maxTokens: 400)
        do {
            let r = try await ClaudeConversation.ask(req) { _ in }
            guard let text = DayBrief.clean(r.text) else { error = "Claude's brief was empty or too long, so the plain summary stays."; return }
            let c = DayBrief.Cache(day: day, text: text, model: model, generatedAt: Date().timeIntervalSince1970)
            cache = c
            if !ClaudeDemo.active, let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: Self.cacheKey) }
        } catch {
            self.error = (error as? ClaudeError)?.message ?? error.localizedDescription
        }
    }
}

/// The day brief for the top of Home: the plain-logic brief, or Claude's when it has written today's, with Refresh and the Plan / API
/// chip. `showsGreeting`: the "Good morning." line above it (Home's header may show its own).
struct DayBriefCard: View {
    var showsGreeting = false
    /// Home, opened from the two lines on its sky (HomeSky.swift, which gives it its surface), with Claude's edge at the left when
    /// Claude wrote it.
    var plain = false
    /// Home's Claude card (Dec 21 2026, the laptop's Home FromClaude): the top of today's brief from the Claude place (what needs you,
    /// what it did for you today) and one button to the place, which this opens. Nil: the brief alone (the chat's empty screen).
    var openClaude: (() -> Void)? = nil
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    private var writer: DayBriefWriter { .shared }

    var body: some View {
        let base = DayBrief.build(store.planning)
        let written = writer.text(today: store.today)
        let short: String = plain ? DayBrief.underSky(base) : ""
        let words: String = written ?? (short.isEmpty ? base.text : short)
        VStack(alignment: .leading, spacing: 10) {
            if showsGreeting { Text(base.greeting).font(.nx(.title2, .semibold)) }
            if plain { Text("Day brief").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.muted) }
            if !words.isEmpty {
                Text(words)
                    .font(.nx(.body))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("day-brief")
            }
            HStack(spacing: 10) {
                if written != nil {
                    // (the iPhone's row has the Refresh and Plan · API beside it)
                    Label(Device.isPhone ? "By Claude" : "Written by Claude", systemImage: "sparkles").font(.nx(.caption)).foregroundStyle(Theme.claude)
                    // when (his Dec 10 ask): "Made 2 h ago", the exact time on a long press or hover
                    if let at = writer.cache?.generatedAt {
                        MadeAgo(at: Date(timeIntervalSince1970: at), verb: "·").font(.nx(.caption)).foregroundStyle(.secondary)
                            .accessibilityIdentifier("day-brief-made")
                    }
                } else if writer.busy {
                    ProgressView().controlSize(.mini)
                    Text("Claude is writing today's brief…").font(.nx(.caption)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if writer.on {
                    Button {
                        Task { await writer.write(store, calendar: calendar) }
                    } label: {
                        Label(written == nil ? "Write with Claude" : "Refresh", systemImage: "arrow.clockwise").font(.nx(.caption, .medium))
                    }
                    .buttonStyle(.borderless)
                    .disabled(writer.busy)
                    ClaudeModeChip(small: true)
                }
            }
            if let e = writer.error, written == nil, !writer.busy {
                Text(e).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(2)
            }
            if let openClaude, store.snapshot.isDataFolder { FromClaude(open: openClaude) }
        }
        .padding(.leading, plain ? (written == nil ? 0 : 16) : 16)
        .padding(plain ? [] : [.trailing, .vertical], 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { if !plain { RoundedRectangle(cornerRadius: 14).fill(Kit.rests) } }
        .overlay(alignment: .leading) {
            if plain, written != nil { Rectangle().fill(Theme.claude).frame(width: 3).allowsHitTesting(false) }
        }
        .task(id: store.today) { writer.ensure(store, calendar: calendar) }
    }
}

/// Home's Claude card's part from the Claude place: today's brief's top two needs and what Claude did for you today, with one button to
/// the place (the whole brief, its Undo and every job are there: ClaudePlace.swift).
struct FromClaude: View {
    let open: () -> Void
    @Environment(NexusStore.self) private var store
    private var now: ClaudeNow { .shared }

    var body: some View {
        let needs = now.needsToday(store.today)
        let did = now.doneToday(store.today)
        VStack(alignment: .leading, spacing: 8) {
            if now.read {
                ForEach(needs.prefix(2)) { n in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: n.kind == "reply" ? "arrowshape.turn.up.left" : "sparkles").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.claude)
                        Text(n.title).font(.nx(.callout, .semibold))
                        if !n.why.isEmpty { Text(n.why).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("home-claude-need")
                }
                Button(action: open) {
                    HStack(spacing: 4) {
                        Text(words(needs.count, did)).font(.nx(.callout, .medium)).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Theme.claude)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("home-claude-open")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 2)
        .task(id: store.snapshot.loadedAt) { await now.ensure(store) }
    }

    /// "1 more needs you · 2 done for you today · Open Claude" (the iPhone's line has room for the first two)
    private func words(_ needs: Int, _ did: Int) -> String {
        var w = "Nothing from Claude needs you"
        if needs > 3 { w = "\(needs - 2) more need you" } else if needs == 3 { w = "1 more needs you" } else if needs > 0 { w = "Claude’s brief" }
        if did > 0 { w += " · \(did) done for you today" }
        return Device.isPhone ? w : w + " · Open Claude"
    }
}
