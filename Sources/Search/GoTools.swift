import SwiftUI
import UIKit
import UniformTypeIdentifiers
import CoreImage
import NexusCore

/// The small tools in Go anywhere (Dec 24 2026, the laptop's Alt+Space): a tool's word and then words ("upper hello", "qr https://…",
/// "pick tea or coffee", "speed test") answers above what is found. The answers are NexusCore SmallTools; here are their rows, and
/// what shows beside the list (iPad) or under them (iPhone): the code, the whole of a long answer, the speed test's numbers.
/// What was copied is only read through the system's Paste button, which asks nothing.
@MainActor
@Observable
final class GoTools {
    typealias Item = GoAnywhereSheet.Item

    /// what a press on a tool's row does (a text answer is Act.copyText)
    enum Do {
        case none, again, qr(String), speed, stop, paste(SmallTools.Tool)
        /// its name's row: its word goes into the field
        case start(SmallTools.Tool)
    }

    /// what the Paste button gave, used while nothing is typed after the word
    var pasted: String?
    /// which go a pick, a flip or a roll is on
    var goes = 1
    let speed = SpeedTest()
    @ObservationIgnored private var using: SmallTools.Tool?
    @ObservationIgnored private var drawnFor = ""
    @ObservationIgnored private var drawnOut: SmallTools.Out?
    @ObservationIgnored private var qrFor = ""
    @ObservationIgnored private var qrImage: UIImage?
    /// the last code made, as a PNG to share
    @ObservationIgnored private(set) var qrFile: URL?

    /// The line changed: a new draw counts from one, and another tool forgets what was pasted and stops the test.
    func typed(_ line: String) {
        goes = 1
        if TravelMoney.line(line, rates: TravelRates.shared.now.rates) != nil { Task { await TravelRates.shared.refresh() } }
        let now = SmallTools.toolOf(line)?.tool
        if now != using { using = now; pasted = nil; speed.stop() }
    }

    func left() { speed.stop() }

    /// the names, found by typing them ("qr", "case", "tools" for all)
    static let names: [Item] = SmallTools.Tool.allCases.map { t in
        Item(id: "c:tool-" + t.rawValue, title: t.verb, sub: "\(t.name): \(t.hint)", icon: t.icon, act: .tool(.start(t)), also: "\(t.name) \(t.also)")
    }
    static func isName(_ it: Item) -> Bool { it.id.hasPrefix("c:tool-") }
    static func isAnswer(_ it: Item) -> Bool { it.id.hasPrefix("tool:") }

    /// the return key, or a tap
    private static var press: String { Device.isPhone ? "tap" : "↩" }

    /// The rows for a tool's word and what was typed after it.
    func rows(_ tool: SmallTools.Tool, _ rest: String) -> [Item] {
        var out: [Item] = []
        func add(_ id: String, _ title: String, _ sub: String?, _ act: GoAnywhereSheet.Act) {
            out.append(Item(id: "tool:\(tool.rawValue):\(id)", title: title, sub: sub, icon: tool.icon, head: out.isEmpty ? tool.name : nil, act: act))
        }
        let from: String? = rest.isEmpty ? "what you copied last" : nil
        let text: String = rest.isEmpty ? pasted ?? "" : rest
        if tool == .speed {
            speedRow(add)
        } else if tool.draws {
            let o = draw(tool, rest)
            add(o.id, o.title, o.sub?.replacingOccurrences(of: "Enter goes again", with: Device.isPhone ? "tap for another go" : "↩ goes again"), .tool(o.bad ? .none : .again))
        } else if tool == .qr {
            let t = SmallTools.trimmed(text)
            if t.utf8.count > 2000 {
                add("long", "That is too long for a QR code: 2,000 letters at most.", from, .tool(.none))
            } else if !t.isEmpty {
                add("go", String(t.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(140)),
                    ["\(Self.press) copies the picture", from].compactMap { $0 }.joined(separator: " · "), .tool(.qr(t)))
            }
        } else {
            for o in answers(tool, text, typed: !rest.isEmpty) {
                let sub: [String] = [o.sub, o.id == "now" ? nil : from].compactMap { $0 }
                add(o.id, o.title, sub.isEmpty ? nil : sub.joined(separator: " · "), o.text.map { .copyText($0) } ?? .tool(.none))
            }
        }
        // nothing typed: what was copied, by the Paste button (it stays, for the next thing copied)
        if rest.isEmpty && tool.usesClip {
            if pasted != nil && SmallTools.trimmed(text).isEmpty { add("empty", "There are no words in what you copied", nil, .tool(.none)) }
            add("paste", "Use what you copied", "or type it after “\(tool.starts.trimmingCharacters(in: .whitespaces))”", .tool(.paste(tool)))
        }
        return out
    }

    /// "1000 yen", "5000 rupees in yen": the answer by the day's rates (Travel's; NC/TravelMoney), a press copies it.
    func money(_ line: String) -> [Item] {
        let r = TravelRates.shared.now
        guard let a = TravelMoney.line(line, rates: r.rates) else { return [] }
        let day = r.day.isEmpty ? "" : "Rate from \(TravelMoney.dayName(r.day)) · "
        return [Item(id: "tool:currency:go", title: "\(TravelMoney.money(a.amount, a.from)) = \(TravelMoney.money(a.value, a.to))",
                     sub: "\(day)\(Self.press) copies it", icon: "arrow.left.arrow.right", head: "Currency",
                     act: .copyText(TravelMoney.written(a.value, a.to)))]
    }

    private func speedRow(_ add: (String, String, String?, GoAnywhereSheet.Act) -> Void) {
        let press = Self.press
        if speed.on {
            let what = speed.step == .up ? "upload" : speed.step == .down ? "download" : "ping"
            add("go", "Testing the \(what)…", "\(press) stops it", .tool(.stop))
        } else if speed.step == .done {
            add("go", speed.short, "\(press) tests again", .tool(.speed))
        } else {
            add("go", speed.error ?? SmallTools.Tool.speed.verb,
                speed.error != nil ? "\(press) tries again" : "\(press) starts it, about 10 seconds; a lot of data on a fast mobile connection", .tool(.speed))
        }
    }

    private func answers(_ tool: SmallTools.Tool, _ text: String, typed: Bool) -> [SmallTools.Out] {
        let now = Int(Date().timeIntervalSince1970 * 1000)
        let out = SmallTools.textTool(tool, text, now: now)
        // (the keyboard's curly quotes, typed for JSON's straight ones)
        guard typed, tool == .json, out.first?.bad == true, text.contains(where: { "“”„".contains($0) }) else { return out }
        let straight = String(text.map { "“”„".contains($0) ? "\"" : $0 })
        let again = SmallTools.textTool(tool, straight, now: now)
        return again.first?.bad == true ? out : again
    }

    /// The answer of this go: drawn once, however often the list is made again.
    private func draw(_ tool: SmallTools.Tool, _ rest: String) -> SmallTools.Out {
        let key = "\(tool.rawValue)|\(rest)|\(goes)"
        if key == drawnFor, let o = drawnOut { return o }
        let o = SmallTools.draw(tool, rest, n: goes) { Double.random(in: 0..<1) }
        drawnFor = key
        drawnOut = o
        return o
    }

    /// what a draw's Copy gives, nil for another tool or nothing drawn
    func drawn(_ tool: SmallTools.Tool, _ rest: String) -> String? { tool.draws ? draw(tool, rest).text : nil }

    /// The code as a picture: whole pixels, black on white with a margin of its own, so it reads on a dark screen too.
    func qr(_ text: String) -> UIImage? {
        if text == qrFor, let i = qrImage { return i }
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(text.utf8), forKey: "inputMessage")
        f.setValue("M", forKey: "inputCorrectionLevel")
        guard let small = f.outputImage, let cg = CIContext().createCGImage(small, from: small.extent) else { return nil }
        let n = CGFloat(cg.width), each = max(4, (720 / (n + 6)).rounded(.down)), side = (n + 6) * each
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            c.cgContext.interpolationQuality = .none
            UIImage(cgImage: cg).draw(in: CGRect(x: 3 * each, y: 3 * each, width: n * each, height: n * each))
        }
        qrFor = text
        qrImage = image
        // (a file for Share, so what is sent has a name)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("QR code.png")
        qrFile = (try? image.pngData()?.write(to: file, options: .atomic)) != nil ? file : nil
        return image
    }

    func take(_ providers: [NSItemProvider]) {
        let words = providers.first { $0.canLoadObject(ofClass: NSString.self) }
        if let p = words {
            _ = p.loadObject(ofClass: NSString.self) { [weak self] s, _ in
                let got = (s as? NSString).map { String($0) } ?? ""
                Task { @MainActor in self?.pasted = got }
            }
        } else if let p = providers.first(where: { $0.canLoadObject(ofClass: NSURL.self) }) {
            _ = p.loadObject(ofClass: NSURL.self) { [weak self] u, _ in
                let got = (u as? NSURL)?.absoluteString ?? ""
                Task { @MainActor in self?.pasted = got }
            }
        } else {
            pasted = ""
        }
    }
}

/// "Use what you copied" with the system's Paste button: a press gives the words, and nothing asks to look at the clipboard.
struct GoPasteRow: View {
    let item: GoAnywhereSheet.Item
    let lit: Bool
    let tools: GoTools

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.on.clipboard").font(.nx(.body)).foregroundStyle(lit ? Kit.ink : Kit.muted).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.nx(.body)).foregroundStyle(Kit.ink)
                if let sub = item.sub { Text(sub).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(2) }
            }
            Spacer(minLength: 8)
            PasteButton(supportedContentTypes: [.plainText, .url]) { providers in
                Task { @MainActor in tools.take(providers) }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)
            .accessibilityIdentifier("go-tool-paste")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(lit ? Kit.accentWash : Color.clear, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("go-tool-paste-row")
    }
}

/// What a tool shows beside the list, or under its rows on the iPhone.
struct GoToolSide: View {
    let tools: GoTools
    let tool: SmallTools.Tool
    let rest: String
    /// the row the arrows are on
    let item: GoAnywhereSheet.Item?

    @State private var copied = false

    private enum Shown { case speed, qr(String), text(String), big(String) }

    /// what there is to show, nil for nothing past the row itself
    private var shown: Shown? {
        if tool == .speed { return tools.speed.on || tools.speed.step == .done ? .speed : nil }
        if let t = tools.drawn(tool, rest) { return .big(t) }
        switch item?.act {
        case .tool(.qr(let t)): return .qr(t)
        // (the iPhone's row says a short answer whole)
        case .copyText(let t): return !Device.isPhone || t.contains("\n") || t.count > 60 ? .text(t) : nil
        default: return nil
        }
    }

    var body: some View {
        Group {
            if Device.isPhone {
                if let s = shown {
                    content(s)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .padding(.vertical, 6)
                }
            } else {
                ScrollView {
                    Group {
                        if let s = shown {
                            content(s)
                        } else {
                            Text("\(tool.name): \(tool.hint)").font(.nx(.callout)).foregroundStyle(Kit.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
                .background(Kit.rests)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("go-tool-side")
        .onChange(of: rest) { _, _ in copied = false }
        .onChange(of: item?.id) { _, _ in copied = false }
        .onChange(of: tools.goes) { _, _ in copied = false }
        .onChange(of: tools.pasted) { _, _ in copied = false }
    }

    @ViewBuilder
    private func content(_ s: Shown) -> some View {
        switch s {
        case .speed: GoSpeedNumbers(speed: tools.speed, copy: { copyButton("Copy", id: "go-tool-copy") { UIPasteboard.general.string = tools.speed.line } })
        case .big(let t):
            VStack(alignment: .leading, spacing: 12) {
                Text(t).font(.nx(.title)).fontWeight(.semibold).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("go-tool-drawn")
                copyButton("Copy", id: "go-tool-copy") { UIPasteboard.general.string = t }
            }
        case .text(let t): whole(t)
        case .qr(let t): code(t)
        }
    }

    private func whole(_ t: String) -> some View {
        // (a book pasted in would stall the screen: past this the start shows, and Copy still takes it all)
        let most = 40_000
        let cut = t.utf16.count > most
        return VStack(alignment: .leading, spacing: 12) {
            copyButton("Copy", id: "go-tool-copy") { UIPasteboard.general.string = t }
            if cut { Text("The start of it. Copy takes it all.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            Text(cut ? String(t.prefix(most)) : t)
                .font(tool == .json || tool == .base64 ? .system(.footnote, design: .monospaced) : .nx(.callout))
                .foregroundStyle(Kit.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("go-tool-text")
        }
    }

    @ViewBuilder
    private func code(_ t: String) -> some View {
        if let image = tools.qr(t) {
            VStack(alignment: .leading, spacing: 12) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: Device.isPhone ? 180 : 300)
                    .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .accessibilityLabel("QR code of \(t)")
                    .accessibilityIdentifier("go-tool-code")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { codeButtons(image) }
                    VStack(alignment: .leading, spacing: 8) { codeButtons(image) }
                }
                Text(t).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(6)
            }
        } else {
            Text("No code came of that.").font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
    }

    @ViewBuilder
    private func codeButtons(_ image: UIImage) -> some View {
        copyButton("Copy picture", id: "go-tool-copy") { UIPasteboard.general.image = image }
        if let file = tools.qrFile {
            ShareLink(item: file) { Label("Share", systemImage: "square.and.arrow.up") }
                .buttonStyle(KitButtonStyle(kind: .tone))
                .accessibilityIdentifier("go-tool-share")
        }
    }

    private func copyButton(_ name: String, id: String, _ copy: @escaping () -> Void) -> some View {
        Button { copy(); copied = true } label: {
            Label(copied ? "Copied" : name, systemImage: copied ? "checkmark" : "doc.on.doc")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(copied ? "Copied" : name)
        }
            .buttonStyle(KitButtonStyle(kind: .tone))
            .accessibilityIdentifier(id)
    }
}

/// The speed test's numbers as they come, with Stop while it runs.
struct GoSpeedNumbers<Copy: View>: View {
    let speed: SpeedTest
    @ViewBuilder let copy: () -> Copy

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 18) { cells }
                VStack(alignment: .leading, spacing: 10) { cells }
            }
            ProgressView(value: speed.at)
                .tint(Theme.accent)
                .accessibilityLabel("Speed test")
            if speed.on {
                Button { speed.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                    .buttonStyle(KitButtonStyle(kind: .tone))
                    .accessibilityIdentifier("go-speed-stop")
            } else {
                copy()
            }
            Text("Measured with Cloudflare’s speed test servers").font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
    }

    @ViewBuilder
    private var cells: some View {
        cell("down", "Download", speed.down, "Mbps", now: speed.step == .down)
        cell("up", "Upload", speed.up, "Mbps", now: speed.step == .up)
        cell("ping", "Ping", speed.ping, "ms", now: speed.step == .ping)
    }

    private func cell(_ id: String, _ label: String, _ v: Double?, _ unit: String, now: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.nx(.caption)).foregroundStyle(now ? Theme.accent : Kit.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(SmallTools.num(v)).font(.nx(.title2)).fontWeight(.semibold).monospacedDigit().foregroundStyle(Kit.ink)
                Text(unit).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("go-speed-" + id)
    }
}
