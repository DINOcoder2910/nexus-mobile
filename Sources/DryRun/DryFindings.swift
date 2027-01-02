import NexusCore
import SwiftUI

/// What the run came to: the finding with its fix, the numbers taken for granted, the rest, and what was not tested.
struct DryVerdict: View {
    let model: DryModel
    let result: DryRun.Result
    let showLine: (Int, String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let tried = result.tried(was: model.plain)
            if let tried { fix(tried) }
            if let t = result.trial, !t.fix { broken(t) }
            if result.trial?.fix != true || (result.bad && tried?.helped == false) { main }
            ForEach(result.rest) { f in DryMore(title: f.title, tone: f.level == .note ? Kit.faint : f.level == .warn ? Theme.soon : Theme.late, id: "dry-more") { explain(f, big: false) } }
            if !result.notDone.isEmpty {
                DryMore(title: "What it did not test", tone: Kit.faint, id: "dry-notdone") {
                    ForEach(result.notDone, id: \.self) { Text($0).font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
                }
            }
        }
    }

    private func fix(_ t: (title: String, words: String, helped: Bool)) -> some View {
        DryCard(fill: t.helped ? Kit.accentWash : Kit.rests, id: "dry-trial") {
            Text("Trying a fix, not saved").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            Text(t.title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            Text(t.words).font(.nx(.callout)).foregroundStyle(Kit.ink)
            DryButtons {
                DryButton("Keep", kind: t.helped ? .primary : .tone, id: "dry-keep") { model.keep() }
                DryButton("Put back", id: "dry-back") { model.attempt(nil) }
            }
        }
    }

    private func broken(_ t: DryRun.Trial) -> some View {
        DryCard(fill: Kit.warnWash, id: "dry-trial") {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.text).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    Text("Only pretended, nothing is saved").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 4)
                DryButton("Mend it", id: "dry-mend", wide: false) { model.attempt(nil) }
            }
        }
    }

    private var main: some View {
        DryCard(fill: result.bad ? Kit.lateWash : result.verdict == "good" ? Kit.accentWash : Kit.rests, id: "dry-main") {
            Text(result.trial?.fix == false && !result.bad && result.first == nil ? "It still does what it did" : result.title)
                .font(.nx(.title3, .semibold)).foregroundStyle(result.bad ? Theme.late : Kit.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("dry-title")
            if let f = result.first {
                explain(f, big: true)
            } else {
                if !result.words.isEmpty { Text(result.words).font(.nx(.callout)).foregroundStyle(Kit.ink) }
                ForEach(Array(result.problems.prefix(12).enumerated()), id: \.offset) { _, p in
                    Button { showLine(p.line, p.file) } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(p.text).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text("line \(p.line)").foregroundStyle(Kit.muted)
                        }
                        .font(.nx(.callout)).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("dry-problem")
                }
            }
        }
        .contextMenu { more(result.first) }
    }

    @ViewBuilder private func explain(_ f: DryRun.Finding, big: Bool) -> some View {
        Text(f.words).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
        DryButtons {
            if let t = f.fix, result.trial == nil { DryButton("Try that fix", kind: big ? .primary : .tone, id: "dry-fix") { model.attempt(t) } }
            if let l = f.line { DryButton("Show the line", id: "dry-show-line") { showLine(l, f.file) } }
            Menu { more(f) } label: { Image(systemName: "ellipsis").foregroundStyle(Kit.ink).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("More with this").accessibilityIdentifier("dry-finding-more")
        }
        if !f.assumed.isEmpty {
            Text("Taken for granted. Change what you know better.").font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.top, 4)
            ForEach(f.assumed) { a in
                DryNumber(label: a.label, value: a.value, unit: a.unit, min: a.min, max: a.max, note: a.note, id: "dry-assumed-\(a.set)") { model.set(a.part, a.set, $0) }
            }
        }
    }

    @ViewBuilder private func more(_ f: DryRun.Finding?) -> some View {
        if let f {
            Button { model.makeTask(f) } label: { Label("Make it a task", systemImage: "checkmark.circle") }
            Button { model.about(f.on) } label: { Label("Show the parts it is about", systemImage: "scope") }
        }
        Button { model.log(f) } label: { Label("Note it in the project’s log", systemImage: "text.badge.plus") }
        Button { model.askClaude(f) } label: { Label("Ask Claude about it", systemImage: "sparkles") }
    }
}

/// Break something and see what follows, and everything that could go wrong.
struct DryBreaks: View {
    let model: DryModel
    let result: DryRun.Result

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DryHead("Break something")
            FlowRow(spacing: 8) {
                ForEach(result.chips.filter { $0.icon == "battery" }) { chip($0) }
                Button { model.choose(!model.choosing) } label: { face("Loose wire", "powerplug", on: model.choosing) }
                    .buttonStyle(.plain).accessibilityAddTraits(model.choosing ? .isSelected : []).accessibilityIdentifier("dry-break-wire")
                ForEach(result.chips.filter { $0.icon != "battery" }) { chip($0) }
            }
            if model.choosing { Text("Touch the wire that comes off.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }

            DryHead("What could go wrong", trail: model.broke ? "\(fails.count) of \(model.broken.count) stop it" : nil).padding(.top, 14)
            if !model.broke && !model.breaking {
                Text("Takes each wire off, empties the battery, jams the motor, one at a time, and says what then stops working.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                DryButton("Try them all", id: "dry-wrong-go", wide: false) { model.breakAll() }.disabled(result.verdict == "nocode")
            }
            if model.breaking { LoadingNote(what: model.brokenOf > 0 ? "Tried \(model.broken.count) of \(model.brokenOf)" : "Trying each in turn") }
            if model.broke && model.broken.count < model.brokenOf { Text("Ran out of time after \(model.broken.count) of \(model.brokenOf).").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            ForEach(fails) { row($0) }
            let changes = model.broken.filter { $0.does == .changes }, same = model.broken.filter { $0.does == .same }
            if !changes.isEmpty { DryMore(title: "\(changes.count) only \(changes.count == 1 ? "changes" : "change") something", tone: Theme.soon, id: "dry-changes") { ForEach(changes) { row($0) } } }
            if !same.isEmpty { DryMore(title: "\(same.count) \(same.count == 1 ? "makes" : "make") no difference", tone: Kit.faint, id: "dry-same") { ForEach(same) { row($0) } } }
        }
    }

    private var fails: [DryRun.Broken] { model.broken.filter { $0.does == .fails } }

    private func chip(_ c: DryRun.Chip) -> some View {
        let on = result.trial?.key == c.trial.key
        return Button { model.attempt(on ? nil : c.trial) } label: { face(c.name, c.icon == "battery" ? "battery.25percent" : c.icon == "wifi" ? "wifi.slash" : "hand.raised", on: on) }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("dry-break-\(c.icon)")
    }

    private func face(_ words: String, _ icon: String, on: Bool) -> some View {
        HStack(spacing: 7) { Image(systemName: icon); Text(words) }
            .font(.nx(.subheadline, .medium)).foregroundStyle(on ? Kit.onAccent : Kit.ink)
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(on ? Theme.accent : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
    }

    private func row(_ b: DryRun.Broken) -> some View {
        Button { model.attempt(b.trial) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.then).font(.nx(.callout, .medium)).foregroundStyle(b.does == .fails ? Theme.late : Kit.ink)
                    Text(b.trial.text).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if result.trial?.key == b.trial.key { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
            }
            .padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Plays it").accessibilityIdentifier("dry-wrong-row")
    }
}

/// What happened, and what the sketch printed.
struct DryLog: View {
    let model: DryModel
    let result: DryRun.Result
    let showLine: (Int, String?) -> Void
    @State private var serial = false
    @State private var most = 40

    var body: some View {
        let list = result.happened.filter { ($0.kind == "serial") == serial }
        LazyVStack(alignment: .leading, spacing: 0) {
            KitSwitch(items: [(false, "What happened"), (true, "Serial")], selection: $serial, tall: true, ids: ["dry-tab-all", "dry-tab-serial"]).padding(.bottom, 6)
            if list.isEmpty { Text(serial ? "The sketch prints nothing." : "Nothing worth a line happened.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            ForEach(list.prefix(most)) { h in DryLogRow(model: model, h: h, serial: serial, showLine: showLine) }
            if list.count > most { DryButton("Show more", id: "dry-log-more", wide: false) { most += 100 } }
        }
    }
}

private struct DryLogRow: View {
    let model: DryModel
    let h: DryRun.Happened
    let serial: Bool
    let showLine: (Int, String?) -> Void

    var body: some View {
        let later = h.t > model.clock.t + 1e-6
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button {
                model.send("pause")
                model.seek(h.t)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(DryRun.time(h.t, start: model.bench?.start, places: 1)).monospacedDigit().foregroundStyle(Kit.muted).frame(minWidth: 58, alignment: .leading)
                    Text(h.text).font(serial ? .system(.footnote, design: .monospaced) : .nx(.subheadline)).foregroundStyle(h.bad ? Theme.late : Kit.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .font(.nx(.subheadline)).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Goes there").accessibilityIdentifier("dry-log-row")
            if let l = h.line {
                Button("\(l)") { showLine(l, h.file) }.buttonStyle(.plain).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Theme.accent)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()).accessibilityLabel("Line \(l) of the sketch")
            }
        }
        .opacity(later ? 0.5 : 1)
    }
}

/// The sketch, at a line.
struct DryCode: View {
    struct At: Identifiable { var line: Int?; var file: String?; var id: String { "\(file ?? "") \(line ?? 0)" } }
    @Environment(\.dismiss) private var dismiss
    let bench: DryRun.Bench
    let at: At
    let open: (() -> Void)?
    @State private var file = ""

    var body: some View {
        let source = bench.files.first { $0.name == file } ?? bench.files.first
        let lines = (source?.text ?? "").components(separatedBy: "\n")
        NavigationStack {
            ScrollViewReader { r in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(lines.indices, id: \.self) { i in line(i + 1, lines[i], lit: i + 1 == at.line && source?.name == (at.file ?? bench.files.first?.name)) }
                    }
                    .padding(.vertical, 8)
                }
                .task(id: file) { if let l = at.line { try? await Task.sleep(for: .milliseconds(80)); r.scrollTo(l, anchor: .center) } }
            }
            .background(Kit.page)
            .navigationTitle(source?.name ?? "The sketch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("dry-code-done") }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if bench.files.count > 1 { Menu { ForEach(bench.files, id: \.name) { f in Button(f.name) { file = f.name } } } label: { Label("Another file", systemImage: "doc.on.doc") } }
                    if let open { Button("Open") { dismiss(); open() }.accessibilityLabel("Open it in Files") }
                }
            }
        }
        .onAppear { file = at.file ?? bench.files.first?.name ?? "" }
    }

    private func line(_ n: Int, _ text: String, lit: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").foregroundStyle(lit ? Theme.accent : Kit.faint).frame(width: 36, alignment: .trailing)
            Text(text.isEmpty ? " " : text).foregroundStyle(Kit.ink).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(.footnote, design: .monospaced))
        .padding(.vertical, 2).padding(.trailing, 12)
        .background(lit ? Kit.accentWash : .clear)
        .id(n)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(lit ? "dry-code-lit" : "")
    }
}

// MARK: small parts

struct DryHead: View {
    let words: String
    var trail: String?
    init(_ words: String, trail: String? = nil) { self.words = words; self.trail = trail }
    var body: some View {
        HStack { Text(words).accessibilityAddTraits(.isHeader); Spacer(); if let trail { Text(trail) } }.font(.nx(.subheadline)).foregroundStyle(Kit.muted)
    }
}

struct DryCard<Content: View>: View {
    let fill: Color
    let id: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .kitSurface(fill)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(id)
    }
}

/// a button of 44 points; `wide`: it takes its share of the row
struct DryButton: View {
    let words: String
    var kind = KitButtonStyle.Kind.tone
    var id: String
    var wide = true
    let run: () -> Void
    init(_ words: String, kind: KitButtonStyle.Kind = .tone, id: String, wide: Bool = true, run: @escaping () -> Void) { self.words = words; self.kind = kind; self.id = id; self.wide = wide; self.run = run }
    var body: some View {
        Button(action: run) { Text(words).frame(maxWidth: wide ? .infinity : nil, minHeight: 44) }.buttonStyle(KitButtonStyle(kind: kind)).accessibilityIdentifier(id)
    }
}

/// in a row where they fit, else under each other
struct DryButtons<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ViewThatFits(in: .horizontal) { HStack(spacing: 8, content: content); VStack(alignment: .leading, spacing: 8, content: content) }.padding(.top, 2)
    }
}

/// a line that opens (the laptop's `dry-more`)
struct DryMore<Content: View>: View {
    let title: String
    let tone: Color
    let id: String
    @ViewBuilder let content: () -> Content
    @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(Kit.snap) { open.toggle() } } label: {
                HStack(spacing: 10) {
                    Circle().fill(tone).frame(width: 8, height: 8)
                    Text(title).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).rotationEffect(.degrees(open ? 90 : 0))
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(open ? "Open" : "Closed").accessibilityIdentifier(id)
            if open { VStack(alignment: .leading, spacing: 8, content: content).padding(.leading, 18) }
        }
    }
}

/// A number with its name and unit: saved on Return or when he leaves it.
struct DryNumber: View {
    let label: String
    let value: JSONValue
    let unit: String
    let min: Double?
    let max: Double?
    let note: String?
    let id: String
    let save: (JSONValue) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    private var held: String { value.number.map(DryRun.figure) ?? value.string ?? "" }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.nx(.callout)).foregroundStyle(Kit.ink)
                if let note, !note.isEmpty { Text(note).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 8)
            TextField(label, text: $text).multilineTextAlignment(.trailing).textFieldStyle(.kit).frame(width: 92).monospacedDigit()
                .keyboardType(value.number == nil ? .default : .numbersAndPunctuation).submitLabel(.done).focused($typing)
                .onSubmit { done() }
                .accessibilityLabel(label).accessibilityIdentifier(id)
            if !unit.isEmpty { Text(unit).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .frame(minHeight: 44)
        .onAppear { text = held }
        .onChange(of: held) { if !typing { text = held } }
        .onChange(of: typing) { if !typing { done() } }
    }

    private func done() {
        guard text != held else { return }
        if value.number == nil { save(.string(text)); return }
        guard let n = DryRun.number(text, min: min, max: max) else { text = held; return }
        text = DryRun.figure(n)
        if n != value.number { save(.number(n)) }
    }
}
