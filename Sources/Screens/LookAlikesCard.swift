import SwiftUI
import NexusCore

/// Open tasks whose titles say the same thing (TaskLenses.lookAlikes, the laptop's Look-alikes): keep one, the other is deleted
/// (Undo on the bar puts it back). Above the All lens.
struct LookAlikesCard: View {
    @Environment(NexusStore.self) private var store
    let planning: Planning

    var body: some View {
        let pairs = Array(TaskLenses.lookAlikes(planning).prefix(4))
        if !pairs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "square.on.square").font(.system(size: 13))
                    Text("Look-alikes").font(.nx(.subheadline, .semibold))
                    Text("these say the same thing: keep one").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .foregroundStyle(Kit.ink)
                ForEach(pairs.indices, id: \.self) { i in
                    let pair = pairs[i]
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { side(pair.0, drop: pair.1); side(pair.1, drop: pair.0) }
                        VStack(spacing: 8) { side(pair.0, drop: pair.1); side(pair.1, drop: pair.0) }
                    }
                    // a container's id is taken by everything inside it unless it contains them (docs/ci-lessons.md): Keep this keeps its own
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("look-alike")
                }
            }
            .padding(12)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("look-alikes")
        }
    }

    private func side(_ keep: NexusTask, drop: NexusTask) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(keep.title).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(2)
                Text(store.workstreamName(keep)).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 4)
            Button("Keep this") { store.delete(drop) }
                .buttonStyle(.plain).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                .accessibilityIdentifier("look-alike-keep")
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }
}
