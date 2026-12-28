import SwiftUI
import NexusCore

/// The Planner's and the Calendar's page on the iPad (Dec 28 2026, the laptop's new layout): the days fill the middle down to the foot,
/// a list to drag from opens at the right, and the Calendar's month and calendars at the left. Which stand beside the days and which
/// come over them: NexusCore PlanColumnsPlan. Not a `Panes`: that one lays a sheet of glass over its list to close what was picked, and
/// here the days under the open list have to take what is dragged out of it. On the iPhone a screen shows these its own way.
///
///     PlanColumns(left: leftOpen, side: bankOpen, width: $width) { days } leftColumn: { month } sideColumn: { bank }
struct PlanColumns<Days: View, Left: View, Side: View>: View {
    let left: Bool
    let side: Bool
    /// the page's width, for what the screen decides by it (0 until it is known)
    @Binding var width: CGFloat
    @ViewBuilder let days: Days
    @ViewBuilder let leftColumn: Left
    @ViewBuilder let sideColumn: Side

    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let plan = PlanColumnsPlan.at(width, left: left, side: side)
        HStack(spacing: 0) {
            if left && plan.leftBeside { Color.clear.frame(width: PlanColumnsPlan.leftWidth) }
            days.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if side && plan.sideBeside { Color.clear.frame(width: PlanColumnsPlan.sideWidth) }
        }
        // the same view beside the days and over them: what is typed in it and where it was scrolled stay through a turn of the iPad
        .overlay(alignment: .leading) {
            ZStack { if left { column(leftColumn, PlanColumnsPlan.leftWidth, over: !plan.leftBeside, edge: .leading) } }
        }
        .overlay(alignment: .trailing) {
            ZStack { if side { column(sideColumn, PlanColumnsPlan.sideWidth, over: !plan.sideBeside, edge: .trailing) } }
        }
        .background(Kit.page)
        .clipped()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func column<C: View>(_ content: C, _ wide: CGFloat, over: Bool, edge: Edge) -> some View {
        content
            .frame(width: wide)
            .frame(maxHeight: .infinity, alignment: .top)
            .background { Kit.page.shadow(color: .black.opacity(over ? 0.22 : 0), radius: 18, x: edge == .leading ? 4 : -4) }
            .overlay(alignment: edge == .leading ? .trailing : .leading) { PlanLine(upright: true) }
            .transition(still ? .opacity : .move(edge: edge).combined(with: .opacity))
    }
}

/// The hairline between the parts of the page.
struct PlanLine: View {
    var upright = false
    var body: some View {
        Kit.line.frame(width: upright ? 1 : nil, height: upright ? nil : 1).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The page's one bar: what he looks at at the left, what to do about it at the right, a hairline under it.
struct PlanBar<Content: View>: View {
    @Environment(\.space) private var space
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 8) { content }
            .padding(.horizontal, space.colPad)
            .frame(maxWidth: .infinity, minHeight: space.row + 4)
            .overlay(alignment: .bottom) { PlanLine() }
    }
}

/// The line at the page's foot: what the days come to, and the one thing to do about it.
struct PlanFoot<Content: View>: View {
    @Environment(\.space) private var space
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) { content; Spacer(minLength: 0) }
            .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            .padding(.leading, space.colPad)
            // (the iPad's feedback button floats at the right end)
            .padding(.trailing, 72)
            .frame(maxWidth: .infinity, minHeight: space.row)
            .overlay(alignment: .top) { PlanLine() }
    }
}

/// A side column's head: its name, what to do with it in a few faint words, and its cross.
struct PlanColumnHead: View {
    @Environment(\.space) private var space
    let title: String
    let hint: String
    /// what the cross is called and its id
    let closeName: String
    let closeId: String
    let close: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.nx(size: 16, .semibold, display: true)).foregroundStyle(Kit.ink)
            Text(hint).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Kit.muted)
                    .frame(width: space.tap, height: space.tap).contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(closeName)
            .accessibilityIdentifier(closeId)
        }
        .padding(.leading, space.colPad).padding(.trailing, space.colPad - 6)
        .frame(minHeight: space.row)
    }
}
