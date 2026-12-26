import SwiftUI
import NexusCore

/// Today on one line, ending now: each notice over the time it came, a focus mode's time shaded behind what it held. A place on the
/// line is a finger wide: what came closer together than that stacks in it, and a press on several asks which.
struct NoticesDay: View {
    let model: NoticesModel
    let width: CGFloat
    let show: (String) -> Void

    private var inner: CGFloat { max(1, width - 32) }

    var body: some View {
        // a few that came at once say nothing about the day: the list alone does
        if let d = line, d.cols.count > 2 { card(d) }
    }

    private var line: NoticeGroups.DayLine? {
        NoticeGroups.dayLine(model.list, now: model.now, columns: max(5, Int(inner / 44)), groups: model.groups,
                             hours: max(3, min(9, Int(inner / 62))), clear: Double(min(0.4, 72 / inner)))
    }

    private func card(_ d: NoticeGroups.DayLine) -> some View {
        let total: Int = d.cols.reduce(0) { $0 + $1.list.count }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Today").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text("\(total) came in").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("notices-day")
            VStack(alignment: .leading, spacing: 6) {
                NoticesLine(line: d, width: inner, over: overIds, needs: Set(model.needs.map(\.id)), show: show)
                Rectangle().fill(Kit.ink.opacity(0.22)).frame(height: 2)
                hours(d)
            }
            // a drawing to scale: the words on it grow only as far as they fit
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .padding(16)
        .background(wash, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
    }

    private var overIds: Set<String> { Set(model.groups.flatMap { $0.over.map(\.id) }) }

    private var wash: LinearGradient {
        LinearGradient(colors: [Theme.workstream("blue", key: "").opacity(0.09), Theme.accent.opacity(0.11)], startPoint: .leading, endPoint: .trailing)
    }

    private func hours(_ d: NoticeGroups.DayLine) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(d.hours.indices, id: \.self) { i in
                Text(d.hours[i].label).foregroundStyle(Kit.muted).fixedSize().offset(x: CGFloat(d.hours[i].x) * inner)
            }
            Text("now").fontWeight(.semibold).foregroundStyle(Kit.ink).frame(maxWidth: .infinity, alignment: .trailing)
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
    let over: Set<String>
    let needs: Set<String>
    let show: (String) -> Void

    private var tall: Int { min(5, line.cols.map(\.list.count).max() ?? 1) }
    private var height: CGFloat { max(44, CGFloat(tall) * 34 + 6) + (line.spans.isEmpty ? 0 : 20) }
    /// one place on the line
    private var place: CGFloat { width / CGFloat(max(5, Int(width / 44))) }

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
            .fill(Theme.workstream("slate", key: "").opacity(0.16))
            .overlay(alignment: .topLeading) {
                if w > 60 {
                    Text(s.name).font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted).lineLimit(1).padding(.horizontal, 7).padding(.top, 4)
                }
            }
            .frame(width: w, height: height)
            .offset(x: CGFloat(s.x) * width)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(s.name): \(s.n) came in")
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

    /// the oldest at the foot, as on the laptop
    private func stack(_ c: NoticeGroups.DayLine.Column) -> some View {
        let shown: [NoticeEntry] = c.list.count > 5 ? Array(c.list.prefix(4)) : c.list
        // room between two for their rings
        return VStack(spacing: 10) {
            if c.list.count > 5 { Text("+\(c.list.count - 4)").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted).frame(height: 24) }
            ForEach(shown.reversed()) { n in NoticeMark(kind: n.kind, over: over.contains(n.id), needs: needs.contains(n.id)) }
        }
        .padding(.bottom, 6)
        .frame(width: place)
        .frame(minHeight: 44, alignment: .bottom)
        .contentShape(Rectangle())
    }
}

private struct NoticeMark: View {
    let kind: String
    let over: Bool
    let needs: Bool

    var body: some View {
        let c: Color = NoticeLook.colour(kind)
        Image(systemName: NoticeLook.icon(kind)).font(.system(size: 11, weight: .semibold)).foregroundStyle(over ? c : Kit.page)
            .frame(width: 24, height: 24)
            .background(over ? c.opacity(0.22) : c, in: Circle())
            // what still needs him has a ring
            .overlay { if needs { Circle().strokeBorder(c, lineWidth: 2).padding(-4) } }
    }
}
