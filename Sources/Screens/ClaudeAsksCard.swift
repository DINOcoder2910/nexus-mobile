import SwiftUI
import NexusCore

/// "Questions for you" (the laptop's ClaudeAsks.tsx): what a Claude needs only him to tell it, under who asks and from which
/// project, one line each. A tap opens what it is about and a field for the answer; the next one opens once it is answered. On
/// Home every subject's, on a subject's page its own (`subject`). Nothing when none wait. The answer goes into the question's note
/// and ticks it in one step (the laptop's projAnswer through the shared core).
struct ClaudeAsksCard: View {
    @Environment(NexusStore.self) private var store
    var subject: String? = nil
    @State private var openId: String?
    @State private var all = false
    @State private var typed: [String: String] = [:]

    /// how many show before "more" on Home
    private let few = 4

    var body: some View {
        let asks = ClaudeAsks.waiting(store.snapshot, subject: subject)
        Group {
            if !asks.isEmpty {
                Card(title: "Questions for you", count: asks.count, icon: "questionmark.bubble") {
                    ForEach(ClaudeAsks.grouped(shown(asks))) { g in group(g, among: asks) }
                    if asks.count > shown(asks).count {
                        Button("\(asks.count - shown(asks).count) more") { withAnimation(Kit.spring) { all = true } }
                            .font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).buttonStyle(.borderless)
                            .padding(.top, 4)
                            .accessibilityIdentifier("claude-asks-more")
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func shown(_ asks: [ClaudeAsks.Ask]) -> [ClaudeAsks.Ask] {
        guard subject == nil, !all else { return asks }
        return asks.enumerated().filter { $0.offset < few || $0.element.id == openId }.map(\.element)
    }

    private func group(_ g: ClaudeAsks.Group, among asks: [ClaudeAsks.Ask]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.claude).accessibilityHidden(true)
                Text(ClaudeAsks.asker(g.by)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .padding(.vertical, 4)
            ForEach(g.asks) { a in row(a, among: asks) }
        }
    }

    private func row(_ a: ClaudeAsks.Ask, among asks: [ClaudeAsks.Ask]) -> some View {
        let open = openId == a.id
        return VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(Kit.spring) { openId = open ? nil : a.id } } label: { line(a, open: open) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("claude-ask-open-\(a.id)")
            if open { answerBox(a, among: asks) }
        }
        .padding(.horizontal, open ? 12 : 0)
        .padding(.bottom, open ? 12 : 0)
        .background(open ? Kit.hover : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func line(_ a: ClaudeAsks.Ask, open: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(a.question).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if subject == nil, let t = store.task(a.id) {
                HStack(spacing: 5) {
                    Circle().fill(store.color(t)).frame(width: 7, height: 7)
                    Text(store.workstreamName(t)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                }
            }
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Kit.faint)
                .rotationEffect(.degrees(open ? 180 : 0))
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func answerBox(_ a: ClaudeAsks.Ask, among asks: [ClaudeAsks.Ask]) -> some View {
        let text = Binding(get: { typed[a.id] ?? "" }, set: { typed[a.id] = $0 })
        let said = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.context.isEmpty {
            Text(Self.linked(a.context)).font(.nx(.callout)).foregroundStyle(Kit.muted).tint(Theme.accent)
        }
        if store.snapshot.readOnlyReason == nil {
            TextField("Your answer", text: text, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...6)
                .accessibilityIdentifier("claude-ask-box-\(a.id)")
            HStack(spacing: 8) {
                Button("Answer") { save(a, said, among: asks) }
                    .buttonStyle(.borderedProminent)
                    .disabled(said.isEmpty)
                    .accessibilityIdentifier("claude-ask-send-\(a.id)")
                // it leaves the list, and the Claude is told to go on without it
                Button("Skip it") { save(a, "Not needed: skip this one.", among: asks) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("claude-ask-skip-\(a.id)")
            }
        }
    }

    private func save(_ a: ClaudeAsks.Ask, _ answer: String, among asks: [ClaudeAsks.Ask]) {
        guard !answer.isEmpty else { return }
        do {
            let r = try SharedBackend.shared.call("projAnswer", [("task", .string(a.id)), ("answer", .string(answer))], folder: store.folder)
            let before: JSONValue = r["before"] ?? .null
            typed[a.id] = nil
            let i = asks.firstIndex { $0.id == a.id } ?? 0
            openId = i + 1 < asks.count ? asks[i + 1].id : (i > 0 ? asks[i - 1].id : nil)
            store.reload()
            store.didWrite(listChanged: true)
            let p = ClaudeAsks.project(a.by)
            var bar = NexusStore.Toast(message: "Answered. \(p.isEmpty ? "Claude" : "The \(p) Claude") reads it next time")
            bar.action = NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action") { [store] in Self.undo(a.id, before, store) }
            store.toast = bar
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    /// the note as it was, and asked again (the laptop's Undo on an answer)
    private static func undo(_ id: String, _ before: JSONValue, _ store: NexusStore) {
        do {
            try SharedBackend.shared.call("taskEdit", [("id", .string(id)), ("set", .object([("note", before)])), ("tick", .bool(false))], folder: store.folder)
            store.reload()
            store.didWrite(listChanged: true)
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }

    /// its links open (a draft's Google Doc), each shown short
    static func linked(_ s: String) -> AttributedString {
        guard let found = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return AttributedString(s) }
        let ns = s as NSString
        var out = AttributedString()
        var at = 0
        for m in found.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            guard let url = m.url, url.scheme == "https" || url.scheme == "http" else { continue }
            out += AttributedString(ns.substring(with: NSRange(location: at, length: m.range.location - at)))
            let words = ns.substring(with: m.range).replacingOccurrences(of: #"^https?://(www\.)?"#, with: "", options: .regularExpression)
            var link = AttributedString(words.count > 34 ? String(words.prefix(33)) + "…" : words)
            link.link = url
            out += link
            at = m.range.location + m.range.length
        }
        out += AttributedString(ns.substring(from: at))
        return out
    }
}
