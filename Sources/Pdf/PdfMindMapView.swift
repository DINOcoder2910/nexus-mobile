import NexusCore
import PDFKit
import SwiftUI

/// The last map of each PDF, kept on this device (the laptop keeps its own the same way), newest last, 60 at most.
enum PdfKeptMaps {
    private struct Kept: Codable {
        let key: String
        let map: PdfMindMap
    }
    private static let name = "pdfMindMaps"

    private static func all() -> [Kept] {
        guard let d = UserDefaults.standard.data(forKey: name) else { return [] }
        return (try? JSONDecoder().decode([Kept].self, from: d)) ?? []
    }
    @MainActor static func key(_ tab: PdfTab) -> String { (tab.dataPath ?? tab.url.path).lowercased() }
    static func map(_ key: String) -> PdfMindMap? { all().last { $0.key == key }?.map }
    static func keep(_ map: PdfMindMap, _ key: String) {
        let list = all().filter { $0.key != key } + [Kept(key: key, map: map)]
        if let d = try? JSONEncoder().encode(Array(list.suffix(60))) { UserDefaults.standard.set(d, forKey: name) }
    }
}

/// A PDF's mind map (the laptop's MindMap.tsx): the subject in the middle, its branches left and right, each in its own colour with
/// the page it comes from. Drag moves it, pinch zooms, a tap picks a point: on the iPad its page opens beside the map, on the
/// iPhone a button goes there. Points fold, change, are added and taken out, with Undo. It is kept as a Brain note, a picture, or
/// copied as an outline. The iPhone starts with the outline, whose branches open; the map is one press away.
struct PdfMindMapScreen: View {
    let tab: PdfTab
    let close: () -> Void
    @Environment(NexusStore.self) private var store
    @State private var map: PdfMindMap?
    @State private var busy = false
    @State private var problem: String?
    @State private var folded: Set<Int> = []
    @State private var started = false
    @State private var picked: Int?
    @State private var past: [PdfMindMap] = []
    @State private var asOutline = Device.isPhone
    /// the point whose words are being written (`fresh`: a new one under it)
    @State private var editing: Int?
    @State private var writing = false
    @State private var fresh = false
    @State private var words = ""
    @State private var said: String?
    @State private var keptId: String?
    @State private var share = 0.6

    var body: some View {
        VStack(spacing: 0) {
            head
            Divider()
            if busy {
                PdfTBusy(text: "Claude is making the map…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let problem {
                VStack(spacing: 12) {
                    PdfTResult(text: problem, bad: true)
                    Text("Nothing in the PDF was changed.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    Button("Try again") { Task { await make() } }.softButton()
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let map {
                content(map)
            } else {
                Spacer()
            }
        }
        .background(Kit.page)
        .task {
            guard map == nil, !busy else { return }
            if let kept = PdfKeptMaps.map(PdfKeptMaps.key(tab)) { show(kept) } else { await make() }
        }
        .alert(fresh ? "New point" : "Change the point", isPresented: $writing) {
            TextField("Words", text: $words)
            Button("Done") { reword() }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: the bar

    private var head: some View {
        HStack(spacing: 10) {
            Button { close() } label: { Image(systemName: "chevron.left").font(.nx(.body, .semibold)).frame(width: 36, height: 36) }
                .accessibilityLabel("Back to the PDF")
                .accessibilityIdentifier("pdf-map-close")
            Text(Device.isPhone ? "Mind map" : "\(tab.name): mind map").font(.nx(.headline)).lineLimit(1)
            Spacer(minLength: 4)
            if let map, !busy {
                Picker("Show as", selection: $asOutline) {
                    Image(systemName: "point.3.connected.trianglepath.dotted").accessibilityLabel("Map").tag(false)
                    Image(systemName: "list.bullet.indent").accessibilityLabel("Outline").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 96)
                .accessibilityIdentifier("pdf-map-as")
                Button { undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 36, height: 36) }
                    .disabled(past.isEmpty)
                    .accessibilityLabel("Undo")
                    .accessibilityIdentifier("pdf-map-undo")
                Menu { menu(map) } label: { Image(systemName: "square.and.arrow.down").frame(width: 36, height: 36) }
                    .accessibilityLabel("Keep the map")
                    .accessibilityIdentifier("pdf-map-keep")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Kit.rests)
    }

    @ViewBuilder private func menu(_ m: PdfMindMap) -> some View {
        Button { toBrain(m) } label: { Label("In your Brain, as a note", systemImage: "sparkles") }.accessibilityIdentifier("pdf-map-brain")
        Button { picture(m) } label: { Label("As a picture beside the PDF", systemImage: "photo") }.accessibilityIdentifier("pdf-map-png")
        Button {
            UIPasteboard.general.string = m.outline()
            tell("Copied as an outline")
        } label: { Label("Copy as an outline", systemImage: "doc.on.doc") }.accessibilityIdentifier("pdf-map-copy")
        Divider()
        Button { folded = [] } label: { Label("Open every point", systemImage: "arrow.up.left.and.arrow.down.right") }
        Button { folded = Set(m.every().filter { $0.level == 1 && !$0.node.kids.isEmpty }.map(\.node.id)) } label: {
            Label("Fold to the branches", systemImage: "arrow.down.right.and.arrow.up.left")
        }
        Button { Task { await make() } } label: { Label("Make it again", systemImage: "arrow.clockwise") }.accessibilityIdentifier("pdf-map-again")
    }

    // MARK: the map or its outline

    private func content(_ m: PdfMindMap) -> some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    if asOutline { outline(m) } else { PdfMapBoard(map: m, folded: folded, picked: $picked, fold: fold) }
                    foot(m)
                }
                .frame(width: beside(m) == nil ? g.size.width : max(160, (g.size.width - 16) * share))
                if let page = beside(m) {
                    PdfDivider(share: $share, whole: g.size.width)
                    PdfReader(doc: tab.doc, page: page - 1, id: "pdf-map-page")
                }
            }
            .onAppear { start(m, g.size) }
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// the picked point's page, shown beside the map on the iPad
    private func beside(_ m: PdfMindMap) -> Int? {
        guard !Device.isPhone, let p = picked, let f = m.find(p), f.level > 0 else { return nil }
        return f.node.page
    }

    private func outline(_ m: PdfMindMap) -> some View {
        let rows = shown(m)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(rows, id: \.node.id) { r in row(r.node, r.level, r.branch) }
            }
            .padding(12)
            .padding(.bottom, 90)
        }
        .accessibilityIdentifier("pdf-map-outline")
    }

    private struct Row {
        let node: PdfMindMap.Node
        let level: Int
        let branch: Int
    }

    private func shown(_ m: PdfMindMap) -> [Row] {
        var out = [Row(node: m.root, level: 0, branch: 0)]
        func walk(_ n: PdfMindMap.Node, _ level: Int, _ branch: Int) {
            out.append(Row(node: n, level: level, branch: branch))
            if !folded.contains(n.id) { for k in n.kids { walk(k, level + 1, branch) } }
        }
        for (i, k) in m.root.kids.enumerated() { walk(k, 1, i) }
        return out
    }

    private func row(_ n: PdfMindMap.Node, _ level: Int, _ branch: Int) -> some View {
        HStack(spacing: 8) {
            if level > 0 {
                Button { fold(n.id) } label: {
                    Image(systemName: folded.contains(n.id) ? "chevron.right" : "chevron.down")
                        .font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted).frame(width: 30, height: 36).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(n.kids.isEmpty ? 0 : 1)
                .disabled(n.kids.isEmpty)
                .accessibilityLabel(folded.contains(n.id) ? "Open \(n.text)" : "Fold \(n.text)")
                .accessibilityIdentifier("pdf-map-fold-\(n.id)")
            }
            Button { picked = n.id } label: {
                HStack(spacing: 8) {
                    if level == 1 { RoundedRectangle(cornerRadius: 2).fill(PdfMapLook.colour(branch)).frame(width: 4, height: 22) }
                    Text(n.text).font(.nx(level == 0 ? .title3 : .body, level < 2 ? .semibold : .regular)).foregroundStyle(Kit.ink)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if level > 0, let p = n.page { Text("p. \(p)").font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 6)
                .background(picked == n.id ? Kit.accentWash : .clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pdf-map-row-\(n.id)")
        }
        .padding(.leading, CGFloat(max(0, level - 1)) * 18)
    }

    /// what can be done with the picked point, and what was just done
    @ViewBuilder private func foot(_ m: PdfMindMap) -> some View {
        VStack(spacing: 8) {
            if let said {
                HStack(spacing: 10) {
                    Text(said).font(.nx(.subheadline)).accessibilityIdentifier("pdf-map-said")
                    if let id = keptId { Button("Undo") { unkeep(id) }.accessibilityIdentifier("pdf-map-brain-undo") }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
            }
            if let id = picked, let f = m.find(id) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { actions(f.node, f.level) }.softButton().padding(8)
                }
                .fixedSize(horizontal: !Device.isPhone, vertical: true)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius))
                .accessibilityElement(children: .contain)
            }
        }
        .padding(12)
        .padding(.bottom, 10)
    }

    @ViewBuilder private func actions(_ n: PdfMindMap.Node, _ level: Int) -> some View {
        if level > 0, let p = n.page {
            Button("Go to page \(p)") {
                tab.go(page: p - 1)
                close()
            }
            .accessibilityIdentifier("pdf-map-go")
        }
        if level > 0, !n.kids.isEmpty {
            Button(folded.contains(n.id) ? "Open" : "Fold") { fold(n.id) }.accessibilityIdentifier("pdf-map-fold")
        }
        Button("Change") {
            words = n.text
            fresh = false
            editing = n.id
            writing = true
        }
        .accessibilityIdentifier("pdf-map-change")
        if level < 3 { Button("Add a point") { add(n.id) }.accessibilityIdentifier("pdf-map-add") }
        if level > 0 { Button("Delete", role: .destructive) { change { $0.removing(n.id) }; picked = nil }.accessibilityIdentifier("pdf-map-delete") }
    }

    // MARK: making and changing it

    private func make() async {
        guard let d = tab.doc else { return }
        let before = map
        let pages = (0..<d.pageCount).map { d.page(at: $0)?.string ?? "" }
        guard pages.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            problem = "This PDF has no text to read (a scan needs Recognise text first)."
            return
        }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let q = try await PdfEngine.shared.call("mapAsk", [tab.name, pages])
            let answer = try await PdfTClaude.ask(q["system"] as? String ?? "", q["prompt"] as? String ?? "", maxTokens: 8000)
            let r = try await PdfEngine.shared.call("mapRead", [answer, tab.name, pages.count, q["read"] as? Int ?? pages.count])
            guard let o = r["map"] as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: o),
                  let made = try? JSONDecoder().decode(PdfMindMap.self, from: data) else {
                problem = "Claude's answer couldn't be read as a map."
                return
            }
            show(made)
            if let before { past = [before] }
            PdfKeptMaps.keep(made, PdfKeptMaps.key(tab))
        } catch {
            problem = "Claude couldn't make the map: \(error.localizedDescription)"
        }
    }

    private func show(_ m: PdfMindMap) {
        map = m
        picked = nil
        past = []
        started = false
    }

    /// what starts folded, so the map can be read at once at this size; an outline starts with its branches
    private func start(_ m: PdfMindMap, _ size: CGSize) {
        guard !started else { return }
        started = true
        if let f = m.folded {
            folded = Set(f)
        } else if asOutline {
            folded = Set(m.every().filter { $0.level > 0 && !$0.node.kids.isEmpty }.map(\.node.id))
        } else {
            folded = m.startFolded(measure: PdfMapLook.measure, w: size.width, h: size.height)
        }
    }

    private func change(_ f: (PdfMindMap) -> PdfMindMap) {
        guard let m = map else { return }
        past.append(m)
        let next = f(m)
        map = next
        PdfKeptMaps.keep(next, PdfKeptMaps.key(tab))
    }

    private func undo() {
        guard let m = past.popLast() else { return }
        map = m
        if let p = picked, m.find(p) == nil { picked = nil }
        PdfKeptMaps.keep(m, PdfKeptMaps.key(tab))
    }

    private func fold(_ id: Int) {
        withAnimation(Kit.snap) { folded.formSymmetricDifference([id]) }
        guard var m = map else { return }
        m.folded = Array(folded)
        map = m
        PdfKeptMaps.keep(m, PdfKeptMaps.key(tab))
    }

    /// the words are asked first, so a point never stands empty
    private func add(_ under: Int) {
        words = ""
        fresh = true
        editing = under
        writing = true
    }

    private func reword() {
        guard let id = editing else { return }
        editing = nil
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if fresh {
            var made: Int?
            change { m in
                let (more, new) = m.adding(under: id)
                made = new
                return more.rewording(new, text)
            }
            folded.remove(id)
            picked = made
        } else {
            change { $0.rewording(id, text) }
        }
    }

    // MARK: keeping it

    private func tell(_ s: String, kept: String? = nil) {
        said = s
        keptId = kept
        // (UI checks keep it longer: a simulator's first look at the screen on a cold Mac can take more than 8 s)
        let secs = ProcessInfo.processInfo.arguments.contains("-NexusTestSlowToast") ? 40 : 8
        Task {
            try? await Task.sleep(for: .seconds(secs))
            if said == s { said = nil; keptId = nil }
        }
    }

    private func toBrain(_ m: PdfMindMap) {
        let folder = store.folder
        var args: [(String, JSONValue)] = [("text", .string(m.outline())), ("title", .string("\(tab.name): mind map")), ("from", .string(Device.isPhone ? "iphone" : "ipad"))]
        if let p = tab.dataPath { args.append(("file", .string(p))) } // (a path in the data folder; `src` is one anywhere on the device)
        let sent = args
        Task {
            do {
                let kept = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("brainCapture", sent, folder: folder) }.value
                store.reload()
                tell("Kept in your Brain", kept: kept["id"]?.string)
            } catch { tell("Couldn't keep it: \(error.localizedDescription)") }
        }
    }

    private func unkeep(_ id: String) {
        let folder = store.folder
        Task {
            _ = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("brainRemove", [("id", .string(id))], folder: folder) }.value
            store.reload()
            tell("Taken out of your Brain")
        }
    }

    private func picture(_ m: PdfMindMap) {
        let laid = m.laid(folded: folded, measure: PdfMapLook.measure)
        let sheet = PdfMapDrawing(laid: laid, k: 1, picked: nil)
            .frame(width: laid.w, height: laid.h)
            .padding(36)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        let r = ImageRenderer(content: sheet)
        r.scale = CGFloat(min(3, 8000 / max(laid.w + 72, laid.h + 72)))
        guard let png = r.uiImage?.pngData() else { tell("Nexus couldn't draw the picture."); return }
        tell(PdfTOut.deliver([("\(tab.name) mind map.png", png)], tab: tab).words)
    }
}

/// How the map is written: the laptop's colours for its branches, its letters.
enum PdfMapLook {
    private static let inks: [(light: String, dark: String)] = [
        ("#2769B7", "#3F7FCB"), ("#007F43", "#2B8F5B"), ("#9A5600", "#AD6B1C"), ("#6A57B3", "#7F6DC6"), ("#007F88", "#1D8F97"),
        ("#A14174", "#B5578A"), ("#AA442B", "#BD5A41"), ("#6F6E00", "#83821F"), ("#556B82", "#6A8098"),
    ]
    static func colour(_ i: Int) -> Color { Theme.dynamic(inks[i % inks.count]) }

    static func weight(_ w: Double) -> UIFont.Weight { w >= 650 ? .bold : w >= 600 ? .semibold : w >= 500 ? .medium : .regular }
    static func font(_ level: Int, _ k: Double) -> Font {
        let s = PdfMindMap.style(level)
        return Font(UIFont.systemFont(ofSize: s.size * k, weight: weight(s.weight)))
    }
    static func measure(_ s: String, _ size: Double, _ w: Double) -> Double {
        Double((s as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight(w))]).width)
    }
}

/// The lines and points of a laid map, `k` times its size, from its top left corner.
struct PdfMapDrawing: View {
    let laid: PdfMindMap.Laid
    let k: Double
    let picked: Int?
    var tap: ((PdfMindMap.Spot) -> Void)?
    var fold: ((Int) -> Void)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { g, _ in
                for l in laid.lines {
                    let a = at(l.x0, l.y0), b = at(l.x1, l.y1)
                    let c = (b.x - a.x) * 0.55
                    var p = Path()
                    p.move(to: a)
                    p.addCurve(to: b, control1: CGPoint(x: a.x + c, y: a.y), control2: CGPoint(x: b.x - c, y: b.y))
                    let wide: Double = l.level == 1 ? 3 : l.level == 2 ? 2 : 1.4
                    g.stroke(p, with: .color(PdfMapLook.colour(l.colour).opacity(0.75)), style: StrokeStyle(lineWidth: wide * k, lineCap: .round))
                }
            }
            .frame(width: laid.w * k, height: laid.h * k)
            .accessibilityHidden(true)
            ForEach(laid.spots) { s in
                spot(s)
                    .frame(width: s.w * k, height: s.h * k)
                    .position(at(s.x + s.w / 2, s.y + s.h / 2))
                if s.folded, let fold { more(s, fold) }
            }
        }
        .frame(width: laid.w * k, height: laid.h * k)
    }

    private func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x - laid.x) * k, y: (y - laid.y) * k) }

    private func fill(_ s: PdfMindMap.Spot) -> Color {
        switch s.level {
        case 0: return Kit.ink
        case 1: return PdfMapLook.colour(s.colour)
        case 2: return PdfMapLook.colour(s.colour).opacity(0.14)
        default: return .clear
        }
    }

    private func spot(_ s: PdfMindMap.Spot) -> some View {
        let st = PdfMindMap.style(s.level)
        // smaller than itself, it is drawn at its own size and shrunk: small letters are spaced wider, and ran into the page number
        let k = max(self.k, 1), shrink = self.k / k
        let round = min(s.h / 2, s.level == 0 ? 22 : 12) * k
        let ink: Color = s.level == 0 ? Kit.page : s.level == 1 ? .white : Kit.ink
        return Button { tap?(s) } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(s.lines.enumerated()), id: \.offset) { _, t in
                        Text(t).font(PdfMapLook.font(s.level, k)).foregroundStyle(ink).lineLimit(1).fixedSize()
                            .frame(height: st.size * st.lead * k)
                    }
                }
                Spacer(minLength: 0)
                if !s.tag.isEmpty {
                    Text(s.tag).font(.system(size: 11 * k, weight: .medium)).foregroundStyle(s.level == 1 ? Color.white.opacity(0.85) : Kit.muted).fixedSize()
                }
            }
            .padding(.horizontal, st.px * k)
            .frame(width: s.w * k, height: s.h * k)
            .background(fill(s), in: RoundedRectangle(cornerRadius: round))
            .overlay(RoundedRectangle(cornerRadius: round).stroke(picked == s.id ? Theme.accent : .clear, lineWidth: 2.5).padding(-3))
            .scaleEffect(shrink)
            .frame(width: s.w * self.k, height: s.h * self.k)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(s.tag.isEmpty ? s.text : "\(s.text), page \(s.page ?? 0)")
        .accessibilityIdentifier("pdf-map-point-\(s.id)")
    }

    /// how many points a folded one hides; pressed, it opens
    private func more(_ s: PdfMindMap.Spot, _ fold: @escaping (Int) -> Void) -> some View {
        let x = s.side > 0 ? s.x + s.w + 12 : s.x - 12
        return Button { fold(s.id) } label: {
            Text("\(s.hides)").font(.system(size: 11 * k, weight: .semibold)).foregroundStyle(Kit.muted)
                .frame(width: 22 * k, height: 22 * k)
                .background(Kit.rests, in: Circle())
                .overlay(Circle().stroke(Kit.line))
                .contentShape(Circle().inset(by: -8))
        }
        .buttonStyle(.plain)
        .position(at(x, s.y + s.h / 2))
        .accessibilityLabel("Open \(s.text), \(s.hides) under it")
        .accessibilityIdentifier("pdf-map-open-\(s.id)")
    }
}

/// The map to move and zoom: it fits the room until he moves it.
private struct PdfMapBoard: View {
    let map: PdfMindMap
    let folded: Set<Int>
    @Binding var picked: Int?
    let fold: (Int) -> Void
    /// where the map's middle lies from the room's, and how big it is; nil: fitted
    @State private var free: (x: Double, y: Double, k: Double)?
    @GestureState private var pull: CGSize = .zero
    @GestureState private var pinch: Double = 1

    var body: some View {
        let laid = map.laid(folded: folded, measure: PdfMapLook.measure)
        GeometryReader { g in
            let v = free ?? fitted(laid, g.size)
            let k = min(2.5, max(0.25, v.k * pinch))
            // a pinch grows it round the middle of the room
            let x = CGFloat(v.x * k / v.k) + pull.width, y = CGFloat(v.y * k / v.k) + pull.height
            ZStack {
                Kit.page.contentShape(Rectangle()).onTapGesture { picked = nil }
                PdfMapDrawing(laid: laid, k: k, picked: picked, tap: { picked = $0.id }, fold: fold)
                    .offset(x: x, y: y)
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .updating($pull) { d, s, _ in s = d.translation }
                    .onEnded { d in
                        let w = free ?? fitted(laid, g.size)
                        free = (w.x + Double(d.translation.width), w.y + Double(d.translation.height), w.k)
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($pinch) { m, s, _ in s = Double(m.magnification) }
                    .onEnded { m in
                        let w = free ?? fitted(laid, g.size)
                        let to = min(2.5, max(0.25, w.k * Double(m.magnification)))
                        free = (w.x * to / w.k, w.y * to / w.k, to)
                    }
            )
            .overlay(alignment: .topTrailing) {
                if free != nil {
                    Button("Fit") { withAnimation(Kit.snap) { free = nil } }.softButton().padding(12).accessibilityIdentifier("pdf-map-fit")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf-map-board")
    }

    /// the whole map in the room, never so small it can't be read
    private func fitted(_ l: PdfMindMap.Laid, _ s: CGSize) -> (x: Double, y: Double, k: Double) {
        let k = max(0.4, min(1.25, Double(s.width - 32) / max(1, l.w), Double(s.height - 130) / max(1, l.h)))
        return (0, -30, k)
    }
}
