import SwiftUI
import NexusCore

/// The G14 in What's new › What you're on (Dec 24 2026, the laptop's Roadmap › Ships card): every part it runs with its version, an
/// Update for one that has a newer version, and "Update by itself" (on unless he turns it off). The G14 does the updating and says how
/// it went in the data folder; this follows the two files (`shipping/parts.json`, `shipping/updates.json`), closer while something is
/// on its way, and writes his presses over what is there, which sync carries. Worded by NexusCore's G14Parts, like the laptop.
@MainActor @Observable
final class G14PartsLook {
    private(set) var settings = G14Parts.Settings()
    private(set) var word: G14Parts.Word?
    private(set) var stale = ""
    private(set) var today = Days.today()
    /// why a press wasn't saved, until the next one is
    private(set) var problem = ""

    var moving: Bool { G14Parts.moving(word, settings) }

    /// reads the files while the page shows (WhatsNewView's `.task`, started again when `moving` changes)
    func follow(_ store: NexusStore) async {
        TestHooks.g14Parts(store)
        while !Task.isCancelled {
            load(store)
            try? await Task.sleep(for: .seconds(moving ? 5 : 30))
        }
    }

    /// sets only what changed, so the list isn't drawn again at every look
    private func load(_ store: NexusStore) {
        let s = G14Parts.read(json(store, G14Parts.file)), w = G14Parts.word(json(store, G14Parts.partsFile))
        let old = G14Parts.stale(w), day = Days.today()
        if s != settings { settings = s }
        if w != word { word = w }
        if old != stale { stale = old }
        if day != today { today = day }
    }

    func save(_ store: NexusStore, auto: Bool? = nil, update: G14Parts.Press? = nil) {
        do {
            let w = G14Parts.word(json(store, G14Parts.partsFile))
            let s = try G14Parts.set(json(store, G14Parts.file), word: w, auto: auto, update: update, by: WhatsNew.deviceName)
            try FolderAccess.write(store.folder.appendingPathComponent(G14Parts.file), G14Parts.json(s).pretty + "\n")
            problem = ""
            store.didWrite(touched: [G14Parts.file])
        } catch {
            problem = "Not saved: \(error.localizedDescription)"
        }
        load(store)
    }

    private func json(_ store: NexusStore, _ rel: String) -> JSONValue? {
        guard let t = try? String(contentsOf: store.folder.appendingPathComponent(rel), encoding: .utf8) else { return nil }
        return try? JSONValue.parse(t)
    }
}

/// The rows, inside What you're on's section: the G14 in a line, the switch, then a quiet row for each part.
struct G14PartsRows: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    let look: G14PartsLook

    @ViewBuilder var body: some View {
        head
        Toggle(isOn: Binding(get: { look.settings.auto }, set: { look.save(store, auto: $0) })) {
            Text("Update by itself").font(.nx(.body)).foregroundStyle(Kit.ink)
        }
        .accessibilityIdentifier("g14parts-auto")
        if let w = look.word {
            ForEach(w.parts) { p in
                row(G14Parts.row(p, w, look.settings, today: look.today))
            }
        }
    }

    /// beside each other, and under each other with the largest text sizes
    private var beside: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    }

    private var head: some View {
        let h = look.word.map { G14Parts.head($0, look.settings) }
        return beside {
            VStack(alignment: .leading, spacing: 3) {
                Text("The G14").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                if let h {
                    Text(h.text).font(.nx(.subheadline, .semibold)).foregroundStyle(h.tone == .bad ? Theme.late : Kit.ink)
                    if !h.more.isEmpty { Text(h.more).font(.nx(.footnote)).foregroundStyle(.secondary) }
                    if !look.stale.isEmpty { Text(look.stale).font(.nx(.footnote)).foregroundStyle(Theme.soon) }
                } else {
                    Text(G14Parts.none).font(.nx(.footnote)).foregroundStyle(.secondary)
                }
                if !look.problem.isEmpty { Text(look.problem).font(.nx(.footnote)).foregroundStyle(Theme.late) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("g14parts-head")
            if h?.all == true {
                Button("Update all") { look.save(store, update: .all) }
                    .softButton().controlSize(.small)
                    .accessibilityIdentifier("g14parts-all")
            }
        }
    }

    private func row(_ r: G14Parts.Row) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            title(r)
            if !r.lines.isEmpty || r.press != nil {
                beside {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(r.lines, id: \.text) { l in
                            Text(l.text).foregroundStyle(l.bad ? AnyShapeStyle(Theme.late) : AnyShapeStyle(.secondary))
                        }
                    }
                    .font(.nx(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("g14part-says-\(r.key)")
                    if let press = r.press {
                        Button(press) { look.save(store, update: .part(r.key)) }
                            .softButton().controlSize(.small)
                            .accessibilityLabel("\(press): \(r.label)")
                            .accessibilityIdentifier("g14part-update-\(r.key)")
                    }
                }
            }
        }
    }

    /// the part and its version on one line, or the version beneath when they don't fit
    private func title(_ r: G14Parts.Row) -> some View {
        let name = Text(r.label).font(.nx(.body)).foregroundStyle(Kit.ink)
        let version = Text(r.version).font(.nx(.footnote)).foregroundStyle(.secondary).monospacedDigit()
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                name.lineLimit(1)
                Spacer(minLength: 0)
                version.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) { name; version }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(r.what)
        .accessibilityIdentifier("g14part-\(r.key)")
    }
}
