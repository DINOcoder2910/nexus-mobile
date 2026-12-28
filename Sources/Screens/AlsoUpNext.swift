import SwiftUI
import NexusCore

/// Also up next on Today (Dec 9 2026, the laptop's NextUpList.tsx; backend nexus nextup.rs, the `today` view's `nextUp` through
/// SharedBackend): under Next up, one quiet card of what the other places want today, each row opening where it is dealt with: a
/// Learn lesson to carry on and Learn checks to try again (the class's Learn), a WhatsApp message flagged Reply later or Call back
/// (WhatsApp, the app), and mail back from snooze today (Mail at it). Habits stay in their own rings above. Nothing shows when
/// nothing waits, or on a core without `nextUp`.
@MainActor @Observable final class AlsoUpNextLibrary {
    static let shared = AlsoUpNextLibrary()

    struct Row: Identifiable, Hashable {
        var kind = "", ws = "", wsName = "", title = "", at = "", line = "", from = "", flag = "", id = "", url = ""
        var count = 0
        var key: String { kind == "learn" || kind == "learnChecks" ? "\(kind):\(at)" : "\(kind):\(kind == "tab" ? url : id)" }
    }
    private(set) var rows: [Row] = []

    func load(_ store: NexusStore) async {
        let folder = store.folder
        guard let v = await Task.detached(priority: .utility, operation: { try? SharedBackend.shared.call("today", [], folder: folder) }).value else { return }
        rows = (v["nextUp"]?.array ?? []).map { x in
            Row(kind: x["kind"]?.string ?? "", ws: x["ws"]?["id"]?.string ?? "", wsName: x["ws"]?["name"]?.string ?? "",
                title: x["title"]?.string ?? "", at: x["at"]?.string ?? "", line: x["line"]?.string ?? "", from: x["from"]?.string ?? "",
                flag: x["flag"]?.string ?? "", id: x["id"]?.string ?? "", url: x["url"]?.string ?? "", count: Int(x["count"]?.number ?? 0))
        }
    }
}

struct AlsoUpNextCard: View {
    var title = "Also up next"
    /// rows on the page under the list (Today), rather than on a surface
    var open = false
    /// only these kinds, under a heading that names them already (Also today)
    var kinds: Set<String>? = nil
    /// closes the sheet it stands in when a row opens a place behind it (the evening shutdown)
    var leaving: () -> Void = {}
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var lesson: AlsoUpNextLibrary.Row?

    var body: some View {
        let rows = AlsoUpNextLibrary.shared.rows.filter { kinds?.contains($0.kind) ?? true }
        VStack(alignment: .leading, spacing: open ? 0 : 4) {
            if kinds != nil {
                EmptyView()
            } else if open {
                SectionHead(title: title, note: "from Learn, WhatsApp and Mail").padding(.bottom, 8)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.nx(.subheadline, .semibold))
                    Text("from Learn, WhatsApp and Mail").font(.nx(.caption)).foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)
            }
            ForEach(rows, id: \.key) { r in
                if open && (kinds == nil || r.key != rows.first?.key) { Rectangle().fill(Kit.line).frame(height: 1) }
                Button { go(r) } label: { row(r) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("next-up-\(r.kind)")
            }
        }
        .padding(open ? 0 : 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(open ? Color.clear : Kit.rests))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("next-up-list")
        .sheet(item: $lesson) { r in
            NavigationStack {
                if let ws = store.workstream(r.ws) {
                    LearnView(workstream: ws, at: r.at.hasPrefix("learn:") ? String(r.at.dropFirst(6)) : r.at)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { lesson = nil } } }
                }
            }
        }
    }

    private func look(_ r: AlsoUpNextLibrary.Row) -> (String, String, String) {
        switch r.kind {
        case "learn": return ("graduationcap", "Carry on: \(r.title)", "\(r.wsName) · Learn")
        case "learnChecks": return ("arrow.counterclockwise", "\(r.count) Learn \(r.count == 1 ? "check" : "checks") to try again", "\(r.wsName) · \(r.title)")
        case "flag": return (r.flag == "call" ? "phone" : "bubble.left", "\(r.flag == "call" ? "Call" : "Reply to") \(r.from)", "WhatsApp" + (r.line.isEmpty ? "" : " · \(r.line)"))
        case "tab": return ("globe", r.title, "Browser · back today")
        default: return ("envelope", r.line.isEmpty ? "(no subject)" : r.line, "\(r.from) · back from snooze today")
        }
    }

    private func row(_ r: AlsoUpNextLibrary.Row) -> some View {
        let l = look(r)
        return HStack(spacing: 10) {
            Image(systemName: l.0).foregroundStyle(r.ws.isEmpty ? Theme.accent : store.color(workstream: r.ws)).frame(width: 22)
            // side by side on the iPad; on the iPhone each had half a line and neither could be read
            let lines = Device.isPhone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1)) : AnyLayout(HStackLayout(spacing: 10))
            lines {
                Text(l.1).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                Text(l.2).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .frame(minHeight: open ? 44 : nil)
        .contentShape(Rectangle())
    }

    private func go(_ r: AlsoUpNextLibrary.Row) {
        switch r.kind {
        case "learn", "learnChecks": lesson = r
        case "mail":
            leaving()
            MailService.shared.openNext = r.id
            WindowRouter.shared.link = URL(string: "nexus://mail")
        case "tab":
            leaving()
            if let u = URL(string: r.url) { openURL(u) }
        default:
            // WhatsApp is the phone's own app here (Nexus reads it on the laptop)
            if let u = URL(string: "whatsapp://") { openURL(u) }
        }
    }
}
