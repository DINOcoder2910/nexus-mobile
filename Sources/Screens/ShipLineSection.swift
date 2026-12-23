import SwiftUI
import NexusCore

/// Settings › Sync › Shipping (the laptop's Roadmap › Ships "Shipping", Dec 12 2026; nexus docs/guide.md): where ships run and how
/// hard, and what is shipping where. The G14's mode (Normal, Battery cycle, Full power, Paused) and the Duo's (Off, On with a
/// how-hard slider, All in) are written to the data folder's `shipping/control.json`, which sync carries to the hub; the G14's ship
/// queue and the Duo's tester read it every pass. What each machine says back (`shipping/g14.json`, `shipping/duo.json`) and the
/// hub's queue (`machine.queue` of `GET /v2/status`) make the four lanes: waiting, testing, didn't ship, landed today. Replaces the
/// old "Ship queue on the G14" list, so the queue shows in one place. Worded by NexusCore's ShipControl, like the laptop.
struct ShipLineSection: View {
    @Environment(NexusStore.self) private var store
    /// the hub's `machine.queue` (nil without a hub or with one too old to say)
    let queue: JSONValue?
    @State private var control = ShipControl.Control()
    @State private var g14Word: JSONValue?
    @State private var duoWord: JSONValue?

    var body: some View {
        Section {
            runningNow
            g14Card
            duoCard
            lanes
        } header: {
            Text("Shipping")
        } footer: {
            Text("Your picks reach the G14 and the Duo through sync, within a minute or two. A run going finishes before a change bites.")
        }
        .task {
            while !Task.isCancelled {
                load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    // MARK: the lanes at work now, in all and on each machine (counted by the runs, not what the settings allow)

    private var runningNow: some View {
        let r = ShipControl.runningNow(control, g14: g14Word, duo: duoWord, queue: queue)
        return VStack(alignment: .leading, spacing: 2) {
            Text(r.lead).font(.nx(.headline)).monospacedDigit()
            Text(r.each).font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(r.lead). \(r.each)")
        .accessibilityIdentifier("shipline-now")
    }

    // MARK: the G14

    private var g14Card: some View {
        let l = ShipControl.g14Line(control, word: g14Word, queue: queue)
        return VStack(alignment: .leading, spacing: 8) {
            head("G14", icon: "server.rack", line: l, id: "shipline-g14-state")
            battery
            Picker("G14", selection: Binding(get: { control.g14Mode }, set: { save(g14Mode: $0) })) {
                Text("Normal").tag("normal")
                Text("Cycle").tag("cycle")
                Text("Full").tag("full")
                Text("Paused").tag("paused")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("shipline-g14-mode")
            Text(ShipControl.g14Words(control, word: g14Word))
                .font(.nx(.caption)).foregroundStyle(.secondary)
                .accessibilityIdentifier("shipline-g14-what")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var battery: some View {
        let b = g14Word?["battery"]
        if let p = b?["percent"]?.number {
            let pct = max(0, min(100, p))
            let top = ShipControl.cycleTop(control, word: g14Word)
            HStack(spacing: 8) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.15))
                        if control.g14Mode == "cycle" {
                            Rectangle().fill(Color.accentColor.opacity(0.18))
                                .frame(width: part(g.size.width, top - control.low))
                                .offset(x: part(g.size.width, control.low))
                        }
                        Capsule().fill(pct < 25 ? Color.red : pct < 50 ? Color.orange : Color.green)
                            .frame(width: part(g.size.width, Int(pct)))
                    }
                }
                .frame(height: 8)
                .clipShape(Capsule())
                Text(batteryWords(b, pct))
                    .font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("G14 battery \(batteryWords(b, pct))")
            .accessibilityIdentifier("shipline-battery")
        }
    }

    /// "72% · plugged in", and the G14's charge limit when it has one ("· charges to 60%")
    private func batteryWords(_ b: JSONValue?, _ pct: Double) -> String {
        var out = "\(Int(pct))% · \(b?["ac"]?.bool == true ? "plugged in" : "on battery")"
        if let cap = b?["cap"]?.number, cap < 100 { out += " · charges to \(Int(cap))%" }
        return out
    }

    /// pct of a width (a function: arithmetic in a builder times the type checker out)
    private func part(_ width: CGFloat, _ pct: Int) -> CGFloat {
        let p = CGFloat(pct)
        return width * p / 100
    }

    // MARK: the Duo

    private var duoCard: some View {
        let l = ShipControl.duoLine(control, word: duoWord)
        let lv = ShipControl.levels[max(0, min(ShipControl.levelMax - 1, control.level - 1))]
        return VStack(alignment: .leading, spacing: 8) {
            head("Duo", icon: "laptopcomputer", line: l, id: "shipline-duo-state")
            Picker("Duo", selection: Binding(get: { control.duoMode }, set: { save(duoMode: $0) })) {
                Text("Off").tag("off")
                Text("On").tag("on")
                Text("All in").tag("all")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("shipline-duo-mode")
            if control.duoMode == "on" {
                VStack(alignment: .leading, spacing: 2) {
                    Slider(value: Binding(get: { Double(control.level) }, set: { v in
                        if Int(v.rounded()) != control.level { save(level: Int(v.rounded())) }
                    }), in: 1...Double(ShipControl.levelMax), step: 1) { Text("How hard") }
                    .accessibilityIdentifier("shipline-duo-level")
                    Text("\(lv.name): \(lv.what)").font(.nx(.caption)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("shipline-duo-what")
                }
                Toggle("All in while I’m asleep", isOn: Binding(get: { control.sleepAllIn }, set: { save(sleepAllIn: $0) }))
                    .font(.nx(.body))
                    .accessibilityIdentifier("shipline-duo-sleep")
            } else if control.duoMode == "all" {
                Text("Closes your other apps (never Nexus or Claude) and uses every lane while you’re away from it. Back to On when you use it again after 10 minutes.")
                    .font(.nx(.caption)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("shipline-duo-what")
            }
        }
        .padding(.vertical, 4)
    }

    private func head(_ name: String, icon: String, line l: ShipControl.MachineLine, id: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(name, systemImage: icon).font(.nx(.headline))
            Text(l.state)
                .font(.nx(.caption)).bold()
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(color(l.tone).opacity(0.15)))
                .foregroundStyle(color(l.tone))
            Spacer(minLength: 0)
        }
        .modifier(Detail(text: l.detail))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private struct Detail: ViewModifier {
        let text: String
        func body(content: Content) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                content
                if !text.isEmpty { Text(text).font(.nx(.caption)).foregroundStyle(.secondary) }
            }
        }
    }

    // MARK: the lanes

    private var lanes: some View {
        let line = ShipControl.line(queue, duo: duoWord, g14: g14Word)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                lane("Waiting", "waiting", line.waiting, .secondary, empty: "Nothing waiting")
                lane("Testing", "testing", line.testing, .blue, empty: "Nothing testing")
                lane("Didn’t ship", "failed", line.failed, .orange, empty: "None")
                lane("Landed today", "landed", line.landed, .green, empty: "None yet")
            }
            .padding(.vertical, 4)
        }
    }

    private func lane(_ title: String, _ key: String, _ chips: [ShipControl.Chip], _ tone: Color, empty: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(tone).frame(width: 8, height: 8)
                Text(title).font(.nx(.subheadline)).bold()
                Text("\(chips.count)").font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit()
            }
            if chips.isEmpty { Text(empty).font(.nx(.caption)).foregroundStyle(.tertiary) }
            ForEach(chips.prefix(6)) { c in chip(c, key: key, tone: tone) }
            if chips.count > 6 { Text("and \(chips.count - 6) more").font(.nx(.caption)).foregroundStyle(.secondary) }
        }
        .frame(width: 190, alignment: .topLeading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(tone.opacity(0.06)))
    }

    private func chip(_ c: ShipControl.Chip, key: String, tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(c.title).font(.nx(.caption)).lineLimit(2)
            let sub = subline(c, key: key)
            if !sub.isEmpty { Text(sub).font(.nx(.caption2)).foregroundStyle(.secondary).lineLimit(2) }
            // how many times it failed and how long it has been trying (Dec 19; the queue's count)
            if let tw = ShipControl.triesWords(c) {
                HStack(spacing: 6) {
                    Text(tw.fails).font(.nx(.caption2)).bold().foregroundStyle(.red)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.red.opacity(0.12)))
                    if !tw.trying.isEmpty { Text(tw.trying).font(.nx(.caption2)).foregroundStyle(.secondary) }
                }
                .accessibilityIdentifier("shipline-tries")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(.secondarySystemGroupedBackground)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(tone.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("shipline-chip")
    }

    /// under a chip's title: urgent, where, why it's back, since when
    private func subline(_ c: ShipControl.Chip, key: String) -> String {
        var out: [String] = []
        if c.first { out.append("Urgent: goes first") }
        if let w = c.whereAt { out.append("on the \(w)") }
        if key == "failed" { out.append("back with its thread to fix") }
        if key == "waiting", c.fails > 0 { return out.joined(separator: " · ") } // its tries say how long
        if let s = key == "waiting" ? c.trying ?? c.since : c.since {
            if key == "landed" {
                out.append(s.formatted(date: .omitted, time: .shortened))
            } else {
                let secs: TimeInterval = Date().timeIntervalSince(s)
                out.append("for \(G14Status.dur(secs))")
            }
        }
        return out.joined(separator: " · ")
    }

    private func color(_ t: G14Status.Tone) -> Color {
        switch t {
        case .ok: return .green
        case .busy: return .blue
        case .warn: return .orange
        case .bad: return .red
        case .quiet: return .secondary
        }
    }

    // MARK: the files

    private func json(_ rel: String) -> JSONValue? {
        guard let t = try? String(contentsOf: store.folder.appendingPathComponent(rel), encoding: .utf8) else { return nil }
        return try? JSONValue.parse(t)
    }

    private func load() {
        control = ShipControl.read(json(ShipControl.file))
        g14Word = json(ShipControl.g14File)
        duoWord = json(ShipControl.duoFile)
    }

    /// a pick goes into shipping/control.json over what's there now (another device may have changed it), then sync carries it
    private func save(g14Mode: String? = nil, duoMode: String? = nil, level lv: Int? = nil, sleepAllIn: Bool? = nil) {
        let c = ShipControl.set(json(ShipControl.file), g14Mode: g14Mode, duoMode: duoMode, level: lv, sleepAllIn: sleepAllIn, by: Device.name)
        let url = store.folder.appendingPathComponent(ShipControl.file)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (ShipControl.json(c).pretty + "\n").write(to: url, atomically: true, encoding: .utf8)
        control = c
    }
}
