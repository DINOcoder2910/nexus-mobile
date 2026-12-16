import SwiftUI
import NexusCore

/// Claude's words as a page (NexusCore MarkdownBlocks; the laptop's Md.tsx): paragraphs, headings, lists, tables, quotes and rules,
/// each line's **bold**, *italic* and `code` as before. Used by Claude's replies (ClaudeReplyView) and so by the Spanish tutor.
struct MarkdownView: View {
    let text: String
    var spacing: CGFloat = 10

    var body: some View {
        let blocks = MarkdownBlocks.parse(text)
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in block(b) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func inline(_ s: String) -> Text { Text(ClaudeChatView.markdown(s)) }
    static func headingSize(_ level: Int) -> CGFloat {
        if level <= 1 { return 19 }
        return level == 2 ? 17.5 : 16
    }
    /// a list item's mark: its number in a numbered list, a dot otherwise (a ring one level in)
    static func marker(ordered: Bool, number: Int, sub: Bool) -> String {
        if sub { return "◦" }
        return ordered ? "\(number)." : "•"
    }

    @ViewBuilder
    private func block(_ b: MarkdownBlocks.Block) -> some View {
        switch b {
        case .paragraph(let lines):
            inline(lines.joined(separator: "\n")).fixedSize(horizontal: false, vertical: true)
        case .heading(let level, let t):
            inline(t).font(.nx(size: Self.headingSize(level), .semibold, display: true))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 2)
        case .list(let ordered, let start, let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { k, it in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Self.marker(ordered: ordered, number: start + k, sub: it.sub)).foregroundStyle(Kit.muted).monospacedDigit()
                        inline(it.text).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, it.sub ? 20 : 2)
                }
            }
        case .table(let head, let align, let rows):
            MarkdownTable(head: head, align: align, rows: rows)
        case .quote(let t):
            inline(t).foregroundStyle(Kit.muted)
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(Kit.line).frame(width: 3) }
        case .rule:
            Divider()
        }
    }
}

/// a reply's table, in the look of Claude's parts tables (ClaudePartsView PartTable)
struct MarkdownTable: View {
    let head: [String]
    let align: [MarkdownBlocks.Align]
    let rows: [[String]]

    private func al(_ c: Int) -> HorizontalAlignment {
        guard c < align.count else { return .leading }
        switch align[c] { case .trailing: return .trailing; case .center: return .center; default: return .leading }
    }

    var body: some View {
        let n = max(head.count, rows.map(\.count).max() ?? 0)
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 0) {
                if head.contains(where: { !$0.isEmpty }) {
                    GridRow {
                        ForEach(0..<n, id: \.self) { c in
                            Text(ClaudeChatView.markdown(c < head.count ? head[c] : "")).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                                .gridColumnAlignment(al(c))
                        }
                    }
                    .padding(.vertical, 8)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow(alignment: .firstTextBaseline) {
                        ForEach(0..<n, id: \.self) { c in
                            Text(ClaudeChatView.markdown(c < r.count ? r[c] : "")).font(.nx(.callout))
                                .frame(maxWidth: 320, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("md-table")
    }
}
