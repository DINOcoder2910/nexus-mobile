import SwiftUI
import NexusCore

/// Where an ask stands, as a mark (the laptop's List.tsx Mark): an amber ? for his answer, a ring half full while it is built, a check
/// once it is, a ring for nobody's, a clock for later, a dashed ring for parked.
struct RoadmapMark: View {
    let mark: String
    @ScaledMetric(relativeTo: .subheadline) private var side: CGFloat = 18

    static func color(_ mark: String) -> Color {
        switch mark {
        case "waiting", "unclear": return Theme.soon
        case "building": return Theme.claude
        case "built", "done": return Theme.accent
        case "parked": return Kit.faint
        default: return Kit.muted
        }
    }

    var body: some View {
        let mark = mark
        Canvas { c, size in
            // (drawn on the laptop's 18 by 18)
            c.scaleBy(x: size.width / 18, y: size.height / 18)
            let tint = GraphicsContext.Shading.color(Self.color(mark))
            let full = ["waiting", "unclear", "built", "done"].contains(mark)
            let r: CGFloat = full ? 8 : 7
            let ring = Path(ellipseIn: CGRect(x: 9 - r, y: 9 - r, width: 2 * r, height: 2 * r))
            if full { c.fill(ring, with: tint) } else { c.stroke(ring, with: tint, style: StrokeStyle(lineWidth: 1.5, dash: mark == "parked" ? [2.6, 2.6] : [])) }
            var p = Path()
            let inner = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
            switch mark {
            case "building":
                p.addArc(center: CGPoint(x: 9, y: 9), radius: 4, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                p.closeSubpath()
                c.fill(p, with: tint)
            case "later":
                p.addLines([CGPoint(x: 9, y: 5.4), CGPoint(x: 9, y: 9), CGPoint(x: 11.3, y: 10.5)])
                c.stroke(p, with: tint, style: inner)
            case "built", "done":
                p.addLines([CGPoint(x: 5.6, y: 9.2), CGPoint(x: 7.9, y: 11.5), CGPoint(x: 12.4, y: 6.7)])
                c.stroke(p, with: .color(Kit.page), style: inner)
            case "waiting", "unclear":
                p.addArc(center: CGPoint(x: 9, y: 7.1), radius: 2, startAngle: .degrees(180), endAngle: .degrees(63), clockwise: false)
                p.addQuadCurve(to: CGPoint(x: 9, y: 10.2), control: CGPoint(x: 9, y: 9.3))
                p.move(to: CGPoint(x: 9, y: 12.6))
                p.addLine(to: CGPoint(x: 9, y: 12.7))
                c.stroke(p, with: .color(Kit.page), style: inner)
            default: break
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// The mark as a row starts with it: a press says it is done, and again that it isn't.
struct RoadmapTick: View {
    let id: String
    let said: RoadmapSaid
    /// the air before it, all of it to press
    var lead: CGFloat = 0
    let tick: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        Button(action: tick) {
            RoadmapMark(mark: said.mark)
                .frame(width: FramedLine.mark)
                .padding(.leading, lead).padding(.trailing, FramedLine.gap)
                .frame(minHeight: space.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(said.mark == "done" ? "Not done" : "Done")
        .accessibilityValue(said.state)
        .accessibilityIdentifier("roadmap.tick.\(id)")
    }
}

/// An ask or idea in the list: its mark, its name, the one fact that decides whether he opens it, its area where there is room, and how
/// long since it was touched. Everything else about it is in RoadmapPicked.
struct RoadmapRowLine: View {
    /// a slim list; one with no room for the areas beside the names; a wide one
    enum Room { case two, one, area }
    let id: String
    let said: RoadmapSaid
    let picked: Bool
    /// Claude works on it now
    let busy: Bool
    let room: Room
    /// the list isn't under the areas' names already
    let areas: Bool
    let pick: () -> Void
    let tick: () -> Void

    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    /// (between slim and wide what it asks him stands under the name: beside it there was no room for it, and the name was cut)
    private var two: Bool { room == .two || type.isAccessibilitySize || (room == .one && said.note != nil) }
    private var under: String? { room == .one ? nil : area }
    private var area: String? { busy ? "Claude is on it…" : areas ? said.area : nil }
    private var done: Bool { said.mark == "done" }

    var body: some View {
        HStack(spacing: 0) {
            RoadmapTick(id: id, said: said, lead: space.colPad, tick: tick)
            Button(action: pick) {
                Group { if two { twoLines } else { oneLine } }
                    .padding(.trailing, space.colPad)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(picked ? .isSelected : [])
            .accessibilityIdentifier((said.isAsk ? "roadmap.ask." : "idea.") + id)
        }
        .accessibilityElement(children: .contain)
    }

    private var title: some View {
        Text(written: said.title, links: false).font(.nx(.subheadline, .medium)).foregroundStyle(done ? Kit.muted : Kit.ink)
    }
    private var ago: some View {
        Text(said.ago).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1).fixedSize()
    }
    private func fact(_ n: RoadmapNote) -> some View {
        Text(written: n.text, links: false).font(.nx(two ? .footnote : .subheadline)).foregroundStyle(n.asks ? Theme.soon : Kit.muted).lineLimit(1)
    }

    /// the name has the room it needs; the fact what is left, or nothing where that is too little to read
    private var oneLine: some View {
        HStack(spacing: 14) {
            if let note = said.note {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        title.lineLimit(1).fixedSize()
                        fact(note).frame(minWidth: 90, idealWidth: 90, maxWidth: .infinity, alignment: .leading)
                    }
                    title.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                title.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
            if room == .area {
                Text(area ?? "").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).frame(width: 118, alignment: .leading)
            }
            ago.frame(minWidth: 38, alignment: .trailing)
        }
        .frame(minHeight: space.row)
    }

    private var twoLines: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                title.lineLimit(2).multilineTextAlignment(.leading)
                if let note = said.note { fact(note) } else if let under { Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ago
        }
        .padding(.vertical, 8)
        .frame(minHeight: said.note == nil && under == nil ? space.row : space.row2)
    }
}

/// His own line over the list; it keeps what is typed to itself, so a letter draws no rows again.
struct RoadmapAskBox: View {
    let model: IdeasModel
    @Binding var focus: Bool
    @State private var draft = ""
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: FramedLine.gap) {
            Image(systemName: "plus").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: FramedLine.mark)
                .padding(.bottom, 5) // (level with the field's words, which stand a little high in it)
                .accessibilityHidden(true)
            WrittenField(text: $draft, placeholder: "Ask for something, or say what’s wrong…", id: "ideas.input", focus: $focus, onSubmit: add)
            if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("Add", action: add)
                    .mainButton().controlSize(.small)
                    .disabled(model.error != nil)
                    .accessibilityIdentifier("ideas.add")
            }
        }
        .padding(.horizontal, space.colPad)
        .frame(minHeight: space.row)
    }

    private func add() { if model.add(draft) { draft = "" } }
}
