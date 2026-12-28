import SwiftUI
import NexusCore

/// Claude › Setup (Dec 28 2026, the laptop's desktop/src/claude/SetupTab.tsx): its parts in a list with the picked one beside it; on the
/// iPhone, a slim split and at the largest text each is a page. The same settings as Settings › Claude, a part each.
struct ClaudeSetup: View {
    /// the room the Claude place has (0: not measured yet)
    let width: CGFloat
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.space) private var space
    @State private var part: Part = .which

    enum Part: String, CaseIterable, Identifiable {
        case which, engines, models, usage
        var id: String { rawValue }
        var name: String {
            switch self {
            case .which: return "Which AI"
            case .engines: return "What runs where"
            case .models: return "Models and answers"
            case .usage: return "Usage"
            }
        }
        var note: String {
            switch self {
            case .which: return "your plan or your API key"
            case .engines: return "each part on the plan, the API or the G14"
            case .models: return "the chat, the day brief, how full a day gets"
            case .usage: return "API credits, your plan, every token"
            }
        }
        var icon: String {
            switch self {
            case .which: return "sparkles"
            case .engines: return "slider.horizontal.3"
            case .models: return "bubble.left"
            case .usage: return "gauge.with.dots.needle.33percent"
            }
        }
    }

    private var beside: Bool { !Device.isPhone && size == .regular && !type.isAccessibilitySize && (width == 0 || width >= 640) }

    var body: some View {
        if beside {
            HStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Part.allCases) { p in
                            Button { part = p } label: { line(p, on: part == p) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("claude-setup-\(p.rawValue)")
                                .accessibilityAddTraits(part == p ? .isSelected : [])
                        }
                    }
                    .padding(10)
                }
                .frame(width: width >= PanesPlan.wide ? 260 : 220)
                Kit.line.frame(width: 1).ignoresSafeArea(edges: .bottom).accessibilityHidden(true)
                page(part).id(part).frame(maxWidth: 760).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Part.allCases) { p in
                        NavigationLink {
                            page(p).background(Kit.page).navigationTitle(p.name).navigationBarTitleDisplayMode(.inline)
                        } label: { line(p, on: false, opens: true) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("claude-setup-\(p.rawValue)")
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, space.colPad - 10)
            }
        }
    }

    private func line(_ p: Part, on: Bool, opens: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: p.icon).font(.nx(.callout)).foregroundStyle(on ? Kit.ink : Kit.muted).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.nx(.body, on ? .medium : .regular)).foregroundStyle(Kit.ink)
                if opens { Text(p.note).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if opens { Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true) }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: opens ? space.row2 : space.row)
        .background(on ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    private func page(_ p: Part) -> some View {
        Form {
            switch p {
            case .which: ClaudeSettings(place: true)
            case .engines: EnginesSection()
            case .models: ClaudeChatSettings()
            case .usage: UsageSettings()
            }
        }
        .scrollContentBackground(.hidden)
    }
}
