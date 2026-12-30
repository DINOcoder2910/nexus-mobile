import SwiftUI
import NexusCore

/// The day as one band across the top, dark in both themes (the laptop's notices/Notices.tsx `DayBand`): each notice on its hour, what
/// needs him lit, a focus mode's time as a lighter stretch. A press on one goes to it in the lists. A place on the line is as wide as a
/// finger needs: what came closer together than that stacks in it, and a press on several asks which.
struct NoticesDay: View {
    let model: NoticesModel
    let tab: NoticeGroups.Tab
    let width: CGFloat
    let show: (String) -> Void
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across

    /// The iPhone's band is lower, so what needs him starts higher.
    private var low: Bool { Device.isPhone && across == .compact }
    private var inner: CGFloat { max(1, width - 2 * space.colPad) }
    private var columns: Int { max(5, Int(inner / max(space.tap, 34))) }
    private var day: String { tab == .today ? NoticeGroups.dayOf(model.now) : NoticeGroups.dayBefore(model.now) }

    private var line: NoticeGroups.DayLine? {
        guard tab != .earlier else { return nil }
        return NoticeGroups.dayLine(model.list, now: model.now, columns: columns, groups: model.groups, day: day,
                                    hours: max(3, min(9, Int(inner / 62))), clear: Double(min(0.2, 52 / inner)))
    }

    var body: some View {
        if let d = line { band(d).environment(\.colorScheme, .dark) }
    }

    private func band(_ d: NoticeGroups.DayLine) -> some View {
        VStack(alignment: .leading, spacing: low ? 6 : 10) {
            sum(d)
            VStack(alignment: .leading, spacing: 5) {
                NoticesLine(line: d, width: inner, place: inner / CGFloat(columns), over: overIds, needs: Set(model.needs.map(\.id)), most: low ? 2 : 3, show: show)
                Rectangle().fill(Kit.ink.opacity(0.3)).frame(height: 1)
                hours(d)
            }
            // a drawing to scale: the words on it grow only as far as they fit
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, low ? 8 : space.partGap / 2)
        .frame(width: width, alignment: .leading)
        .background { wash }
    }

    private func sum(_ d: NoticeGroups.DayLine) -> some View {
        let needs: Int = tab == .today ? model.needs.count : 0
        return FlowRow(spacing: 8) {
            if needs > 0 { Text("\(needs) need\(needs == 1 ? "s" : "") you").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
            Text(d.said).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("notices-day")
    }

    private var overIds: Set<String> { Set(model.groups.flatMap { $0.over.map(\.id) }) }

    private var wash: some View {
        ZStack {
            Kit.page
            LinearGradient(colors: [Theme.workstream("blue", key: "").opacity(0.22), Theme.accent.opacity(0.22)], startPoint: .leading, endPoint: .trailing)
        }
    }

    private func hours(_ d: NoticeGroups.DayLine) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(d.hours.indices, id: \.self) { i in
                Text(d.hours[i].label).foregroundStyle(Kit.muted).fixedSize().offset(x: CGFloat(d.hours[i].x) * inner)
            }
            if let at = d.nowAt {
                let word = Text("now").fontWeight(.semibold).foregroundStyle(Kit.ink)
                // (just after midnight the line runs on past now)
                if at > 0.9 { word.frame(maxWidth: .infinity, alignment: .trailing) } else { word.fixedSize().offset(x: CGFloat(at) * inner) }
            }
        }
        .font(.nx(.caption2))
        .monospacedDigit()
        .frame(width: inner, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

private struct NoticesLine: View {
    let line: NoticeGroups.DayLine
    let width: CGFloat
    /// one place on the line
    let place: CGFloat
    let over: Set<String>
    let needs: Set<String>
    /// this many stand on each other; more are a number over them
    let most: Int
    let show: (String) -> Void
    @Environment(\.space) private var space

    private var tall: Int { min(most, line.cols.map(\.list.count).max() ?? 1) }
    private var height: CGFloat { max(space.tap, CGFloat(tall) * 32 + 4) + (line.spans.isEmpty ? 0 : 20) }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ForEach(line.spans.indices, id: \.self) { i in span(line.spans[i]) }
            ForEach(line.cols.indices, id: \.self) { i in
                column(line.cols[i]).offset(x: CGFloat(line.cols[i].x) * width - place / 2)
            }
        }
        .frame(width: width, height: height, alignment: .bottomLeading)
    }

    private func span(_ s: NoticeGroups.DayLine.Span) -> some View {
        let w: CGFloat = CGFloat(s.w) * width
        return UnevenRoundedRectangle(topLeadingRadius: Kit.chipRadius, topTrailingRadius: Kit.chipRadius)
            .fill(Color.white.opacity(0.09))
            .overlay(alignment: .topLeading) {
                if w > 50 {
                    Text(w > 170 ? "\(s.name), \(s.n) came quietly" : s.name).font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted).lineLimit(1)
                        .padding(.horizontal, 7).padding(.top, 4)
                }
            }
            .frame(width: w, height: height)
            .offset(x: CGFloat(s.x) * width)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(s.name): \(s.n) came in")
            .accessibilityIdentifier("notices-span")
    }

    @ViewBuilder
    private func column(_ c: NoticeGroups.DayLine.Column) -> some View {
        if c.list.count == 1, let n = c.list.first {
            Button { show(n.id) } label: { stack(c) }
                .buttonStyle(.plain)
                .accessibilityLabel(say(n))
                .accessibilityIdentifier("notice-mark")
        } else {
            Menu {
                ForEach(c.list) { n in
                    Button { show(n.id) } label: { Label(say(n), systemImage: NoticeLook.icon(n.kind)) }
                }
            } label: { stack(c) }
                .buttonStyle(.plain)
                .accessibilityLabel(c.list.map { say($0) }.joined(separator: ", "))
                .accessibilityIdentifier("notice-marks")
        }
    }

    private func say(_ n: NoticeEntry) -> String { "\(NoticeGroups.timeOf(n.at)) \(NoticeLook.name(n.kind)): \(n.title)" }

    /// what needs him first, so a high stack never hides it behind its number; else the oldest at the foot
    private func stack(_ c: NoticeGroups.DayLine.Column) -> some View {
        let sorted: [NoticeEntry] = c.list.filter { needs.contains($0.id) } + c.list.filter { !needs.contains($0.id) }
        let many: Bool = c.list.count > most
        let shown: [NoticeEntry] = many ? Array(sorted.prefix(most - 1)) : c.list
        // room between two for their rings
        return VStack(spacing: 8) {
            if many { Text("+\(c.list.count - shown.count)").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted).frame(height: 24) }
            ForEach(shown.reversed()) { n in NoticeMark(kind: n.kind, over: over.contains(n.id), needs: needs.contains(n.id)) }
        }
        .padding(.bottom, 6)
        .frame(width: place)
        .frame(minHeight: space.tap, alignment: .bottom)
        .contentShape(Rectangle())
    }
}

/// Lit with a ring while it needs him, else its colour on a quiet disc, fainter once it is over.
private struct NoticeMark: View {
    let kind: String
    let over: Bool
    let needs: Bool

    var body: some View {
        let c: Color = NoticeLook.colour(kind)
        Image(systemName: NoticeLook.icon(kind)).font(.system(size: 11, weight: .semibold)).foregroundStyle(needs ? Kit.page : c)
            .frame(width: 24, height: 24)
            .background(needs ? c : c.opacity(0.2), in: Circle())
            .overlay { if needs { Circle().strokeBorder(c.opacity(0.45), lineWidth: 3).padding(-3) } }
            .opacity(over ? 0.5 : 1)
    }
}
