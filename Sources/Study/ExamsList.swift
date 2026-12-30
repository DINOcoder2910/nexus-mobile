import SwiftUI
import NexusCore

/// The rows of Exams: a day, whose it is and what, how ready (from 700 points wide), and at the right the one quiet fact. In a narrower
/// list how ready stands in words under the name.
struct ExamRow: View {
    enum Middle: Equatable { case none, ready(ExamsModel.HowReady), words(String, warn: Bool) }

    let day: String
    let color: Color
    let name: String
    var fact = ""
    var middle: Middle = .none
    let end: String
    var near = false
    var faint = false
    var on = false
    let wide: Bool
    let pick: () -> Void

    @Environment(\.space) private var space

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                Text(day).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.muted).lineLimit(1)
                    .frame(width: ExamRow.dayWidth, alignment: .leading)
                SubjectDot(color: color, size: 8)
                if wide { oneLine } else { twoLines }
                Text(end).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(near ? Theme.soon : Kit.muted).lineLimit(1)
                    .frame(minWidth: wide ? ExamRow.endWidth : nil, alignment: .trailing)
            }
            .padding(.horizontal, space.colPad)
            .padding(.vertical, wide ? 0 : 8)
            .frame(maxWidth: .infinity, minHeight: wide || under.isEmpty ? space.row : space.row2, alignment: .leading)
            .background(on ? Kit.selected : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    static let dayWidth: CGFloat = 58
    static let endWidth: CGFloat = 84
    static let middleWidth: CGFloat = 150

    private var title: Text {
        Text(name).font(.nx(.body, faint ? .regular : .medium)).foregroundColor(faint ? Kit.muted : Kit.ink)
    }

    private var oneLine: some View {
        Group {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                title.lineLimit(1)
                Text(fact).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            middleView.frame(width: ExamRow.middleWidth, alignment: .leading)
        }
    }

    private var twoLines: some View {
        VStack(alignment: .leading, spacing: 2) {
            title.lineLimit(2).multilineTextAlignment(.leading)
            if !under.isEmpty {
                Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2).multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var under: String {
        var said: [String] = fact.isEmpty ? [] : [fact]
        switch middle {
        case .ready(.part(let pct)): said.append("\(Int(pct.rounded()))% ready")
        case .ready(.notPractised): said.append("not practised")
        case .words(let w, _): said.append(w.lowercased())
        default: break
        }
        return said.joined(separator: " · ")
    }

    @ViewBuilder private var middleView: some View {
        switch middle {
        case .ready(.part(let pct)):
            ExamBar(part: pct / 100, color: color).accessibilityElement().accessibilityLabel("\(Int(pct.rounded()))% ready")
        case .ready(.notPractised): Text("Not practised").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        case .words(let w, let warn): Text(w).font(.nx(.subheadline)).foregroundStyle(warn ? Theme.soon : Kit.muted)
        default: Color.clear.frame(height: 1)
        }
    }
}

/// How far along, as a thin line.
struct ExamBar: View {
    let part: Double
    let color: Color

    var body: some View {
        Capsule().fill(Kit.selected).frame(height: 5)
            .overlay { GeometryReader { g in Capsule().fill(color).frame(width: max(5, g.size.width * CGFloat(part))) } }
    }
}

/// A heading over rows: a month or what they have in common, how many, and over the first the columns' names.
struct ExamGroup<Rows: View>: View {
    let name: String
    let count: Int
    var column: String?
    @ViewBuilder let rows: Rows
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    private let folds = PhoneFolds("exams")

    @ViewBuilder var body: some View {
        if Device.isPhone && across == .compact {
            VStack(alignment: .leading, spacing: 0) {
                PhoneFold(name, page: "exams", id: name, count: "\(count)", held: folds(name)) { EmptyView() }.padding(.horizontal, space.colPad)
                if folds(name).wrappedValue { rows }
            }
            .padding(.top, 8)
        } else {
            whole
        }
    }

    private var whole: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                Text("\(count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Spacer(minLength: 8)
                if let column {
                    Text(column).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: ExamRow.middleWidth, alignment: .leading)
                        .padding(.trailing, ExamRow.endWidth + 4)
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.bottom, 4)
            rows
        }
        .padding(.top, space.partGap)
    }
}

/// No exam set, but his own starred task for the final: one press makes that task the exam, its title kept; never a second task.
struct ExamFoundRow: View {
    let model: ExamsModel
    let subject: ExamsPage.Subject
    let found: ExamRoad.Found
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        HStack(spacing: 12) {
            Text(ExamRoadPins.dayMonth(found.date)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                .frame(width: ExamRow.dayWidth, alignment: .leading)
            SubjectDot(color: store.color(workstream: subject.id), size: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(subject.name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                Text(ExamsPage.fact("your task “\(found.title)”", found.time)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Make it the exam") { model.use(found, subject.id) }
                .softButton()
                .accessibilityIdentifier("exam-found-use")
        }
        .padding(.horizontal, space.colPad).padding(.vertical, 8)
        .frame(minHeight: space.row2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exam-found")
    }
}
