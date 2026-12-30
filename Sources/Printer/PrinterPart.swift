import SwiftUI
import NexusCore

/// The printer as a part of another screen (Dec 28 2026; the laptop's desktop/src/printer/PrinterPart.tsx): what prints now and how far,
/// what comes next, and Queue a print. The camera, temperatures, filament and archive are on the printer's own page, a tap on its name
/// away. The Workshop's front and Smart home have it. It only reads the printer.
struct PrinterPart: View {
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var model = PrintQueueModel()
    @State private var adding = false
    @Environment(\.horizontalSizeClass) private var across

    private var said: String {
        guard let n = model.now else { return "nothing heard from it yet" }
        if n.busy && model.live == nil { return "not heard from lately" }
        return n.words.lowercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if Device.isPhone && across == .compact {
                PhoneFold("Printer", page: "home", id: "printer", count: said, trail: { addButton }) {
                    openRow
                    inside
                }
            } else {
                head
                inside
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("printer-part")
        .task(id: store.snapshot.loadedAt) { await model.read(store, always: true) }
        .task { await model.watch(store) }
        .sheet(isPresented: $adding) { QueuePrintSheet(model: model) }
    }

    @ViewBuilder private var inside: some View {
            if !model.trouble.isEmpty {
                Button { go(.printer) } label: {
                    Label(model.trouble, systemImage: "exclamationmark.triangle")
                        .font(.nx(.subheadline)).foregroundStyle(Theme.soon).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("printer-part-trouble")
            }
            if let n = model.live { printing(n) }
            PrintQueueList(model: model, go: go)
            if let problem = model.problem, model.queue == nil {
                Text(problem).font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 10)
            } else if model.queue != nil && model.waiting.isEmpty && model.live == nil {
                Text("Nothing queued.").font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 10)
                    .accessibilityIdentifier("printer-part-none")
            }
    }

    /// (iPhone: the heading folds, so the printer's page has a row of its own)
    private var openRow: some View {
        Button { go(.printer) } label: {
            HStack { Text("Open the printer").font(.nx(.body)).foregroundStyle(Kit.ink); Spacer(); Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint) }
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Printer, \(said)")
        .accessibilityIdentifier("printer-open")
    }

    private var head: some View {
        HStack(spacing: 8) {
            Button { go(.printer) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Printer").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    Text(said).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                    Image(systemName: "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.faint)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Printer, \(said)")
            .accessibilityIdentifier("printer-open")
            Spacer(minLength: 0)
            addButton
        }
    }

    private var addButton: some View {
        Button { adding = true } label: {
            Label(Device.isPhone && across == .compact ? "Add" : "Queue a print", systemImage: "plus").font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1).fixedSize()
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Queue a print")
        .accessibilityIdentifier("printer-part-add")
    }

    private func printing(_ n: Printer.Now) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "printer").font(.nx(.subheadline)).foregroundStyle(Theme.accent).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.running?.name ?? Printer.jobName(n.job)).font(.nx(.body)).foregroundStyle(Kit.ink).lineLimit(2)
                Text(Printer.nowLine(n)).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let p = n.percent { BuildBar(share: Double(p) / 100).frame(width: 96).padding(.trailing, 8) }
        }
        .frame(minHeight: space.row2)
        .overlay(alignment: .bottom) { if !model.waiting.isEmpty { Rectangle().fill(Kit.line).frame(height: 1) } }
        .accessibilityElement(children: .combine)
        .accessibilityValue(n.percent.map { "\($0)%" } ?? "")
        .accessibilityIdentifier("printer-part-now")
    }
}
