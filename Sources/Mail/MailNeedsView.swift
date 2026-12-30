import NexusCore
import SwiftUI

/// Mail with no conversation open: "Needs you" (Dec 23 2026, the laptop's NeedsMail.tsx). A sentence, the same mail as a line in time
/// (who has waited left of now, what is due right of it), then the rows with what to do about each. On the iPad it is the reading side;
/// on the iPhone and where the page has no side it stands in the list's place, with the way back at its top.
struct MailNeedsView: View {
    let look: MailNeedsLook
    let reads: [String: MailBox.Read]
    /// the list to go back to, where this page took its place (nil: beside the list)
    var backTo: String?
    var back: () -> Void = {}
    let open: (MailNeeds.Need) -> Void
    let reply: (MailNeeds.Need) -> Void
    /// the rest of a kind, in its own list
    let more: (String) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.space) private var space
    @State private var tasking: MailNeeds.Need?
    @State private var taskLine = ""
    private static let shown = 5

    private var stacked: Bool { sizeClass == .compact || type.isAccessibilitySize }
    private var asking: Binding<Bool> { Binding(get: { tasking != nil }, set: { if !$0 { tasking = nil } }) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { t in
            ScrollView { page(t.date.timeIntervalSince1970 * 1000) }
                .contentMargins(.bottom, Device.isPhone ? 84 : 0, for: .scrollContent)
        }
        .overlay { if look.needs == nil && look.problem == nil { LoadingNote(what: "Looking for what needs you", page: true) } }
        .alert("Make a task from this email", isPresented: asking) {
            TextField("The task", text: $taskLine)
            Button("Cancel", role: .cancel) {}
            Button("Add the task") {
                if let n = tasking { MailTask.add(store, line: taskLine, link: MailLinks.web(n.row.id)?.absoluteString ?? "", subject: n.row.subject) }
            }
        } message: { Text("Type it as you would in capture: \"by fri\" gives it a deadline. It keeps a link back to this email.") }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-needs")
    }

    private func page(_ now: Double) -> some View {
        let today = Days.today()
        return VStack(alignment: .leading, spacing: space.partGap) {
            if let name = backTo {
                Button(action: back) {
                    Label(name, systemImage: "chevron.left").font(.nx(.callout, .medium)).foregroundStyle(Theme.accent)
                        .frame(minHeight: space.tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, -space.partGap)
                .accessibilityLabel("Back to \(name)")
                .accessibilityIdentifier("mail-needs-back")
            }
            if let needs = look.needs, !needs.isEmpty {
                head(needs, today: today, now: now)
                ForEach(MailNeeds.Kind.allCases, id: \.self) { k in
                    let rows = needs.filter { $0.kind == k }
                    if !rows.isEmpty { section(k, rows, today: today, now: now) }
                }
                olderDrafts
            } else if let p = look.problem {
                Text(p).font(.nx(.subheadline)).foregroundStyle(Theme.soon)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).kitSurface(Kit.warnWash)
                    .accessibilityIdentifier("mail-needs-error")
            } else if look.needs != nil {
                EmptyNote(title: "Nothing needs you", detail: "No reply is owed, no deadline is near and no draft is waiting.")
                    .padding(.top, 60)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("mail-needs-none")
                olderDrafts.frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.top, backTo == nil ? space.colPad : 4)
        // (the feedback button floats over the corner of an iPad's page)
        .padding(.bottom, Device.isPhone ? 4 : 64)
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private func head(_ needs: [MailNeeds.Need], today: String, now: Double) -> some View {
        // two or more, or the rows say it all
        let onLine = needs.filter { $0.kind == .reply || ($0.kind == .due && ($0.due ?? "") >= today) }
        return VStack(alignment: .leading, spacing: 6) {
            Text("Needs you").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                .accessibilityAddTraits(.isHeader)
            Text(MailNeeds.says(needs, today: today, now: now)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("mail-needs-says")
            if onLine.count > 1 {
                MailNeedsLine(needs: onLine, today: today, now: now, open: open).padding(.top, space.partGap / 2)
            }
        }
    }

    /// the drafts left too long, or empty: one quiet line that opens Drafts
    @ViewBuilder private var olderDrafts: some View {
        if look.older > 0 {
            Button { more("drafts") } label: {
                Text(MailNeeds.olderWords(look.older)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .frame(minHeight: space.tap).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mail-needs-old")
        }
    }

    private func section(_ k: MailNeeds.Kind, _ rows: [MailNeeds.Need], today: String, now: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(k.title).foregroundStyle(Kit.muted)
                if rows.count > 1 { Text("\(rows.count)").foregroundStyle(Kit.faint).monospacedDigit() }
            }
            .font(.nx(.subheadline, .medium))
            .padding(.bottom, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(rows.prefix(Self.shown)) { n in
                Rectangle().fill(Kit.line).frame(height: 1).accessibilityHidden(true)
                row(n, today: today, now: now)
            }
            if rows.count > Self.shown {
                Rectangle().fill(Kit.line).frame(height: 1).accessibilityHidden(true)
                Button { more(MailNeeds.view(k, MailService.shared.status)) } label: {
                    Text("\(rows.count - Self.shown) more").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent)
                        .frame(minHeight: space.tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mail-needs-\(k.rawValue)-more")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-needs-\(k.rawValue)")
    }

    @ViewBuilder private func row(_ n: MailNeeds.Need, today: String, now: Double) -> some View {
        if stacked {
            VStack(alignment: .leading, spacing: 8) {
                words(n, today: today, now: now)
                act(n).padding(.leading, 46)
            }
            .padding(.vertical, 8)
        } else {
            HStack(alignment: .center, spacing: 12) {
                words(n, today: today, now: now)
                act(n)
            }
            .padding(.vertical, 6)
            .frame(minHeight: space.row2)
        }
    }

    private func words(_ n: MailNeeds.Need, today: String, now: Double) -> some View {
        let line = reads[n.row.id]?.summary ?? ""
        let late = n.kind == .due && (n.due.map { $0 < today } ?? false)
        // a draft with no one to read it yet goes by its subject
        let nobody: Bool = n.kind == .draft && MailNeeds.nobody(n.row)
        let subject: String = n.row.subject.isEmpty ? "(no subject)" : n.row.subject
        return Button { open(n) } label: {
            HStack(alignment: .top, spacing: 12) {
                if nobody {
                    Image(systemName: "pencil").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        .frame(width: 34, height: 34).background(Kit.muted.opacity(0.14), in: Circle()).accessibilityHidden(true)
                } else { MailAvatar(name: n.row.from) }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(nobody ? subject : n.row.from).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(MailNeeds.side(n, today: today, now: now)).font(.nx(.caption, late ? .semibold : .regular))
                            .foregroundStyle(late ? Theme.late : Kit.muted).lineLimit(1).layoutPriority(1)
                    }
                    Text(nobody ? (n.row.snippet.isEmpty ? "To no one yet" : n.row.snippet) : subject).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                    let first = line.isEmpty ? n.row.snippet : MailNeeds.friendly(line)
                    if !nobody && !first.isEmpty && !space.compact { Text(first).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
                }
                .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mail-needs-row-\(n.kind.rawValue)-\(n.row.id)")
    }

    private func act(_ n: MailNeeds.Need) -> some View {
        let a = Self.action(n.kind)
        return Button {
            switch n.kind {
            case .reply, .wait: reply(n)
            case .due: taskLine = MailNeeds.taskLine(n); tasking = n
            case .draft: open(n)
            }
        } label: { Label(a.word, systemImage: a.icon).lineLimit(1).fixedSize() }
        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
        .accessibilityLabel("\(a.word): \(n.row.from), \(n.row.subject)")
        .accessibilityIdentifier("mail-needs-\(n.kind.rawValue)-act")
    }

    private static func action(_ k: MailNeeds.Kind) -> (word: String, icon: String) {
        switch k {
        case .reply: return ("Reply", "arrowshape.turn.up.left")
        case .due: return ("Make a task", "checklist")
        case .wait: return ("Follow up", "arrowshape.turn.up.left")
        case .draft: return ("Finish", "pencil")
        }
    }
}

/// Who has waited and what is due, on one line with now in it: a tap opens the mail. Those that would stand on each other share a place.
private struct MailNeedsLine: View {
    let needs: [MailNeeds.Need]
    let today: String
    let now: Double
    let open: (MailNeeds.Need) -> Void

    private struct Placed: Identifiable {
        let x: Double
        let needs: [MailNeeds.Need]
        var id: String { needs.first?.id ?? "" }
    }
    private struct Tick: Identifiable {
        let days: Double
        let word: String
        var id: Double { days }
    }
    private static let height: CGFloat = 86
    private static let rail: CGFloat = 54
    private static let dot: CGFloat = 30

    private var past: Bool { needs.contains { $0.kind == .reply } }
    private var ahead: Bool { needs.contains { $0.kind == .due } }
    private var scale: MailNeeds.Line { MailNeeds.Line(past: past, ahead: ahead) }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                railLine(g.size.width)
                ForEach(ticks(g.size.width)) { t in tick(t, g.size.width) }
                ForEach(placed(g.size.width)) { p in place(p, g.size.width) }
            }
        }
        .frame(height: Self.height)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Who has waited, and what is due")
        .accessibilityIdentifier("mail-needs-line")
    }

    private func at(_ percent: Double, _ width: CGFloat) -> CGFloat { width * CGFloat(percent / 100) }

    private func railLine(_ width: CGFloat) -> some View {
        let from = at(scale.x(-7), width), to = at(scale.x(0), width)
        return ZStack(alignment: .topLeading) {
            Capsule().fill(Kit.selected).frame(width: width, height: 2).offset(y: Self.rail - 1)
            if past {
                Capsule().fill(LinearGradient(colors: [Theme.key, Theme.accent], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, to - from), height: 2).offset(x: from, y: Self.rail - 1)
            }
        }
        .accessibilityHidden(true)
    }

    /// on a narrow line with both sides, the marks three days off give their room to the others
    private func ticks(_ width: CGFloat) -> [Tick] {
        var out: [Tick] = [Tick(days: 0, word: "Now")]
        if past { out += [Tick(days: -7, word: "A week ago"), Tick(days: -3, word: "3 days ago"), Tick(days: -1, word: "A day ago")] }
        if ahead { out += [Tick(days: 1, word: "Tomorrow"), Tick(days: 3, word: "In 3 days"), Tick(days: 7, word: "In a week")] }
        return past && ahead && width < 540 ? out.filter { abs($0.days) != 3 } : out
    }

    private func tick(_ t: Tick, _ width: CGFloat) -> some View {
        let x = at(scale.x(t.days), width), isNow = t.days == 0
        let half: CGFloat = isNow ? 14 : 34
        return ZStack {
            Capsule().fill(isNow ? Kit.ink : Kit.faint.opacity(0.6)).frame(width: isNow ? 2 : 1, height: isNow ? 14 : 8)
                .position(x: x, y: Self.rail)
            Text(t.word).font(.nx(.caption2, isNow ? .semibold : .regular)).foregroundStyle(isNow ? Kit.ink : Kit.muted)
                .lineLimit(1).fixedSize()
                .position(x: min(max(x, half), max(half, width - half)), y: Self.rail + 20)
        }
        .accessibilityHidden(true)
    }

    private func placed(_ width: CGFloat) -> [Placed] {
        let all: [(x: Double, item: MailNeeds.Need)] = needs.map { n in
            let x: Double = n.kind == .due ? scale.day(n.due ?? today, today: today) : scale.time(n.row.at, now: now)
            return (x: x, item: n)
        }
        let gap: Double = max(7, 100 * Double(Self.dot + 6) / Double(max(width, 1)))
        return MailNeeds.clusters(all, gap: gap).map { Placed(x: $0.x, needs: $0.items) }
    }

    private func place(_ p: Placed, _ width: CGFloat) -> some View {
        let x = at(p.x, width)
        let first = Array(p.needs.prefix(3)), more = p.needs.count - first.count
        let wide = CGFloat(first.count) * Self.dot + (more > 0 ? 26 : 0)
        let middle = min(max(x, wide / 2), max(wide / 2, width - wide / 2))
        return ZStack {
            Rectangle().fill(Kit.faint.opacity(0.5)).frame(width: 1, height: Self.rail - 40)
                .position(x: x, y: (Self.rail + 38) / 2)
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(first) { n in dot(n) }
                if more > 0 { Text("+\(more)").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted).frame(width: 26) }
            }
            .position(x: middle, y: 20)
        }
    }

    private func dot(_ n: MailNeeds.Need) -> some View {
        Button { open(n) } label: {
            Group {
                if n.kind == .due {
                    Image(systemName: "flag").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.key)
                        .frame(width: Self.dot - 2, height: Self.dot - 2).background(Theme.key.opacity(0.16), in: Circle())
                } else { MailAvatar(name: n.row.from, size: Self.dot - 2) }
            }
            .frame(width: Self.dot, height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(n.row.from): \(n.row.subject)")
        .accessibilityAction { open(n) }
        .accessibilityIdentifier("mail-needs-dot-\(n.row.id)")
    }
}

/// The way to Needs you where the page has no side (an iPhone, a narrow window): one line over the Inbox, "3 waiting, next due Fri", gone when nothing waits.
struct MailNeedsRow: View {
    let words: String
    let tap: () -> Void
    @Environment(\.space) private var space
    var body: some View {
        Button(action: tap) {
            HStack(spacing: 8) {
                Text("Needs you").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.faint)
            }
            .padding(.horizontal, Device.isPhone ? 0 : 14)
            .frame(minHeight: Device.isPhone ? 44 : space.tap)
            .background(Device.isPhone ? Color.clear : Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            // (on the iPhone it is the one quiet line under the bar, as PhoneLine is)
            .overlay(alignment: .bottom) { if Device.isPhone { Kit.line.frame(height: 1).accessibilityHidden(true) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Needs you: \(words)")
        .accessibilityAction { tap() }
        .accessibilityIdentifier("mail-needs-open")
    }
}
