import SwiftUI
import NexusCore

/// A 3D file opened from Files, Drop, a task or an email (the laptop's files/ModelFile.tsx): a .glb, .stl or .3mf turned with a
/// finger, its parts with their sizes and whether each fits his printer's bed, taken apart, and its joints moved when
/// `<name>.joints.json` is beside it. Quick Look opens none of the three. Nothing here can start a print.
struct ModelOpen: Identifiable, Equatable {
    let url: URL
    var id: String { url.path }
    static func opens(_ url: URL) -> Bool { Model3D.opens(url.lastPathComponent) }
}

extension View {
    /// Shows a 3D file's page over the screen while `open` holds one.
    func modelPage(_ open: Binding<ModelOpen?>) -> some View {
        fullScreenCover(item: open) { o in ModelPage(url: o.url) }
    }
}

struct ModelPage: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var size
    let url: URL

    @State private var model: Model3D?
    @State private var joints: [ModelJoint] = []
    @State private var values: [String: Double] = [:]
    @State private var failure: String?
    @State private var picked: String?
    @State private var hidden: Set<String> = []
    @State private var apart = 0.0
    @State private var cut = 0.0
    @State private var recentre = 0

    private var name: String { url.lastPathComponent }
    private var movable: [ModelJoint] { joints.filter { $0.movable } }

    var body: some View {
        NavigationStack {
            Group {
                if let failure {
                    ContentUnavailableView("This 3D model didn’t open", systemImage: "cube", description: Text("The file itself is unchanged: \(failure)."))
                        .accessibilityIdentifier("model-failed")
                } else if let model {
                    page(model)
                } else {
                    ProgressView("Opening the 3D model")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Kit.page)
            .swipeBack { dismiss() }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("model-done") }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { recentre += 1 } label: { Label("Whole model", systemImage: "viewfinder") }
                        .disabled(model == nil)
                        .accessibilityIdentifier("model-whole")
                    ShareLink(item: url)
                }
            }
        }
        .task(id: url) { await load() }
    }

    private func load() async {
        let file = url
        let read = await Task.detached(priority: .userInitiated) { () -> Result<(Model3D, [ModelJoint]), Error> in
            Result {
                let m = try Model3D.read(try Data(contentsOf: file, options: .mappedIfSafe), name: file.lastPathComponent)
                let beside = file.deletingPathExtension().appendingPathExtension("joints.json")
                let j = file.pathExtension.lowercased() == "glb" ? (try? Data(contentsOf: beside)).map { ModelJoint.read($0) } : nil
                return (m, j ?? [])
            }
        }.value
        switch read {
        case .success(let r):
            joints = r.1
            model = r.0
        case .failure(let e):
            failure = (e as? Model3D.Failure)?.description ?? e.localizedDescription
        }
    }

    @ViewBuilder private func page(_ m: Model3D) -> some View {
        if size == .regular {
            HStack(spacing: 0) {
                stage(m)
                Divider()
                side(m).frame(width: 320)
            }
        } else {
            VStack(spacing: 0) {
                stage(m)
                Divider()
                side(m).frame(height: m.parts.count == 1 && movable.isEmpty ? 130 : 300)
            }
        }
    }

    private func stage(_ m: Model3D) -> some View {
        ModelView(model: m, selected: picked.map { [$0] } ?? [], onSelect: { picked = $0 }, explode: apart, hidden: hidden,
                  joints: joints, values: values, cut: cut > 0 ? cut : nil, recentre: recentre)
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 10) {
                    if m.parts.count > 1 {
                        Text("Take apart").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        Slider(value: $apart, in: 0...1).frame(maxWidth: 150).accessibilityIdentifier("model-apart")
                    }
                    Text("Cut").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    Slider(value: $cut, in: 0...0.95).frame(maxWidth: 150).accessibilityIdentifier("model-cut")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Kit.rests, in: Capsule())
                .padding(14)
            }
    }

    private func side(_ m: Model3D) -> some View {
        List {
            Section {
                ModelFitRow(model: m)
            }
            if !movable.isEmpty {
                Section("Move it") {
                    ForEach(movable) { j in jointRow(j) }
                }
            }
            if m.parts.count > 1 {
                Section(m.parts.count == 1 ? "1 part" : "\(m.parts.count) parts") {
                    ForEach(m.parts) { p in partRow(p) }
                }
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(.compact)
    }

    private func jointRow(_ j: ModelJoint) -> some View {
        let low = j.min ?? 0
        let high = max(low + 1, j.max ?? 360)
        let now = values[j.name] ?? 0
        let unit = j.kind == "turn" ? "°" : " mm"
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(j.name)
                Spacer()
                Text("\(Int(now.rounded()))\(unit)").foregroundStyle(Kit.muted).monospacedDigit()
            }
            Slider(value: Binding(get: { values[j.name] ?? 0 }, set: { values[j.name] = $0 }), in: low...high)
                .accessibilityIdentifier("model-joint-\(j.name)")
        }
    }

    private func partRow(_ p: Model3D.Part) -> some View {
        let fit = BedFit(p.size)
        let on = picked == p.name
        let off = hidden.contains(p.name)
        return HStack(spacing: 8) {
            Button { picked = on ? nil : p.name } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name.replacingOccurrences(of: "_", with: " ")).foregroundStyle(off ? Kit.faint : Kit.ink)
                    Text("\(BedFit.dims(p.size)) mm").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    if fit.how != .flat { Text(fit.words).font(.nx(.footnote)).foregroundStyle(fit.ok ? Kit.muted : Color.orange) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("model-part-\(p.name)")
            .accessibilityAddTraits(on ? .isSelected : [])
            Button { if off { hidden.remove(p.name) } else { hidden.insert(p.name) } } label: {
                Image(systemName: off ? "eye.slash" : "eye").frame(width: 36, height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(off ? Kit.ink : Kit.faint)
            .accessibilityLabel(off ? "Show \(p.name)" : "Hide \(p.name)")
            .accessibilityIdentifier("model-hide-\(p.name)")
        }
        .listRowBackground(on ? Kit.accentWash : Kit.page)
    }
}

/// does it fit the printer: the one shape's answer, or how many of the parts don't
private struct ModelFitRow: View {
    let model: Model3D

    var body: some View {
        let fits = model.parts.map { BedFit($0.size) }
        let big = fits.filter { !$0.ok }.count
        let one = model.parts.count == 1
        let all = big > 0 ? "\(big) of \(fits.count) parts too big for the \(BedFit.printer)" : "Every part fits the \(BedFit.printer)"
        let title = one ? fits[0].words : all
        let line = one ? "\(BedFit.dims(model.parts[0].size)) mm" : "The bed takes \(BedFit.mm(BedFit.bed)) mm each way"
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.nx(.headline)).foregroundStyle(big > 0 ? Color.orange : Kit.ink)
            Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("model-fit")
    }
}
