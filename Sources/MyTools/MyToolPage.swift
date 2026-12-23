import SwiftUI
import NexusCore

/// One of his tools, open (the laptop's OneTool in MyTools.tsx): its page under the one tool bar, with undo and redo for what he changed
/// in it, and Change it beside it (a sheet on the iPhone) to have Claude change the tool itself.
struct MyToolPage: View {
    let id: String
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var size
    private var tools: MyTools { .shared }

    @State private var web: MyToolWeb?
    @State private var tool: MyTool?
    @State private var page = ""
    @State private var kept: JSONValue = .object([])
    @State private var steps = MyToolSteps()
    @State private var stopped: (error: String, first: Bool)?
    @State private var problem: String?
    @State private var panel = false
    @State private var rename: MyTool?
    @State private var saving: Task<Void, Never>?

    private var wide: Bool { !Device.isPhone && size == .regular }
    private var mine: MyTools.Making? { tools.making.flatMap { $0.of == id ? $0 : nil } }

    var body: some View {
        VStack(spacing: 0) {
            if Device.isPhone, let tool {
                // (the iPhone's bar is full of the tool's buttons)
                Text(tool.name).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 4)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("mytool-name")
            }
            if let stopped, mine?.going != true {
                ProblemNote(what: stopped.first ? "This tool stopped before it could draw." : "Something in this tool didn’t work.",
                            safe: stopped.first ? "Nothing of yours was changed." : "Whatever it changed is in History, with Undo.",
                            details: stopped.error, actionLabel: "Fix it", id: "mytool-problem") { fix(stopped.error) }
                    .padding(12)
            }
            HStack(spacing: 0) {
                box
                if panel, wide, let tool {
                    Divider()
                    MyToolChange(tool: tool, close: { panel = false }).frame(width: 340)
                }
            }
        }
        .background(Kit.page)
        .navigationTitle(tool?.name ?? "Your tools")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(NameInTheBar(on: !Device.isPhone))
        .toolbar {
            ToolBarItems(undo: ToolStep(can: !steps.done.isEmpty, run: { back() }), redo: ToolStep(can: !steps.undone.isEmpty, run: { again() })) {
            } claude: {
                Button { panel.toggle() } label: { changeLabel }
                    .tint(Theme.claude)
                    .disabled(tool == nil)
                    .accessibilityIdentifier("mytool-change")
            } main: {
            } more: {
                if let tool {
                    Button { panel = true } label: { Label("Earlier versions", systemImage: "clock.arrow.circlepath") }.accessibilityIdentifier("mytool-versions")
                    MyToolMenu(tool: tool, rename: $rename, removed: { dismiss() })
                }
            }
        }
        .sheet(isPresented: Binding(get: { panel && !wide }, set: { panel = $0 })) {
            if let tool { MyToolChange(tool: tool, close: { panel = false }).presentationDetents([.medium, .large]) }
        }
        .modifier(MyToolRename(tool: $rename))
        .task(id: tools.version) { await load() }
        .onDisappear {
            if saving != nil { Task { @MainActor in await saveKept() } }
            // (the page's wire would keep this screen in memory; `load` puts it back when it shows again)
            web?.onMessage = nil
            web?.onLost = nil
        }
    }

    /// in words on the iPad, where the bar's other sparkles opens Claude's panel (a Label there shows its picture alone)
    @ViewBuilder private var changeLabel: some View {
        if Device.isPhone { Label("Change it", systemImage: "sparkles") } else { Text("Change it") }
    }

    @ViewBuilder private var box: some View {
        if let problem {
            VStack { ProblemNote(what: problem).padding(16); Spacer(minLength: 0) }.frame(maxWidth: .infinity)
        } else if let web {
            MyToolWebBox(tool: web)
                // (down under the tab bar, as every page here goes; the tool's own foot leaves the room)
                .ignoresSafeArea(.container, edges: .bottom)
                .overlay(alignment: .bottom) {
                    if let m = mine, m.going, !panel {
                        LoadingNote(what: m.step, claude: true, since: m.since, onStop: { tools.stop() }, now: true)
                            .padding(14)
                            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                            .padding(.bottom, 24)
                    }
                }
        } else {
            LoadingNote(what: "Opening your tool", page: true)
        }
    }

    // MARK: the page

    /// Reads the tool again (it, or his data, changed): a new page goes on screen, the same one draws again.
    private func load() async {
        do {
            let v = try await MyTools.call("myTool", [("id", .string(id))], folder: store.folder)
            guard let t = MyTool(v), !Task.isCancelled else { return }
            tool = t
            problem = nil
            let on = v["page"]?.string ?? ""
            // what he just typed into it isn't in the file yet: that is the newer one
            let keeps = saving == nil ? v["kept"] ?? .object([]) : kept
            if on != page || web == nil {
                page = on
                kept = keeps
                stopped = nil
                start()
            } else {
                if let web { wire(web) }
                let news = keeps != kept
                kept = keeps
                web?.changed(today: store.today, kept: news ? keeps : nil)
            }
        } catch {
            if !Task.isCancelled { problem = MyTools.words(error) }
        }
    }

    private func start() {
        let w = web ?? MyToolWeb()
        wire(w)
        w.open(shown)
        web = w
    }

    private func wire(_ w: MyToolWeb) {
        w.onMessage = { [weak w] m in if let w { hear(m, w) } }
        w.onLost = { [weak w] in w?.open(shown) }
    }

    private var shown: MyToolWeb.Page { .init(name: tool?.name ?? "", page: page, kept: kept, today: store.today) }

    private func hear(_ m: MyToolMessage, _ w: MyToolWeb) {
        switch m {
        case .get(let n, let what, let with):
            let folder = store.folder
            Task { @MainActor in w.answer(n, await MyTools.read(id, what, with, folder: folder)) }
        case .change(let n, let list):
            guard w.pressed else {
                w.answer(n, .failure(SharedBackend.Failure(description: "A tool changes things only when you press something in it")))
                return
            }
            Task { @MainActor in
                do {
                    if let action = try await change(list) { steps.changed(list, action: action) }
                    w.answer(n, .success(.null))
                } catch { w.answer(n, .failure(error)) }
            }
        case .keep(let k):
            guard k != kept else { return }
            steps.kept(kept, k)
            keep(k)
        case .open(let to):
            if w.pressed { open(to) }
        case .key(let k, let shift):
            switch k {
            case "z": if shift { again() } else { back() }
            case "y": again()
            case "k": store.goAnywhere = true
            case "escape": panel = false
            default: break
            }
        case .drew: stopped = nil
        case .fail(let e, let first): stopped = (e, first)
        }
    }

    private func open(_ to: MyToolMessage.Place) {
        switch to {
        case .task(let t): if store.task(t) != nil { store.openTaskId = t }
        case .subject(let s): if store.workstream(s) != nil { go(.subject(s)) }
        case .place(let p): WindowRouter.shared.link = URL(string: "nexus://\(p)")
        }
    }

    // MARK: what it changes, and what it keeps

    /// One press's changes: one action in History, said in the bar with Undo. Its id, or nil when nothing changed.
    private func change(_ list: JSONValue) async throws -> String? {
        let files = touched(list)
        let r = try await MyTools.call("myToolDo", [("id", .string(id)), ("do", list)], folder: store.folder)
        store.reload()
        store.didWrite(touched: files)
        guard let a = r["action"], let action = a["id"]?.string else { return nil }
        store.toast = .init(message: a["words"]?.string ?? "Changed", action: .init(label: "Undo", testId: "toast-undo-action") { back(action: action) })
        return action
    }

    /// The files a change writes, when all of it is to tasks that are here (sync then looks at those only).
    private func touched(_ list: JSONValue) -> [String]? {
        var out = [NexusStore.actionsFile]
        for x in list.array ?? [] {
            guard let t = x["id"]?.string.flatMap({ store.task($0) }) else { return nil }
            out.append(t.file)
        }
        return out
    }

    private func back(action: String? = nil) {
        guard let s = steps.back(action: action) else { return }
        switch s {
        case .keep(let before, _): show(before)
        case .change(_, let a):
            Task { @MainActor in if !(await store.undoAction(a)) { steps.failed(back: s) } }
        }
    }

    private func again() {
        guard let s = steps.again() else { return }
        switch s {
        case .keep(_, let after):
            show(after)
            steps.redone(s)
        case .change(let list, _):
            Task { @MainActor in
                do {
                    if let action = try await change(list) { steps.redone(.change(list: list, action: action)) }
                } catch {
                    steps.failed(again: s)
                    store.toast = .init(message: MyTools.words(error))
                }
            }
        }
    }

    private func show(_ k: JSONValue) {
        keep(k)
        web?.changed(today: store.today, kept: k)
    }

    /// Kept a moment after the last change, and at once when he leaves.
    private func keep(_ k: JSONValue) {
        kept = k
        saving?.cancel()
        saving = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            await saveKept()
        }
    }

    /// (`saving` stands until the file has it: what `load` reads before then is older than what is on screen)
    private func saveKept() async {
        let k = kept
        do {
            _ = try await MyTools.call("myToolKeep", [("id", .string(id)), ("kept", k)], folder: store.folder)
            if kept == k { saving = nil }
            store.didWrite(touched: ["Tools/\(id)/kept.json"])
        } catch {
            saving = nil
            store.toast = .init(message: MyTools.words(error))
        }
    }

    private func fix(_ error: String) {
        guard let tool else { return }
        tools.make(store, of: id, ask: tool.asks.last?.text ?? tool.about, fix: (error, page))
    }
}

private struct NameInTheBar: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content } else { content.titleOnPage() } }
}

/// Beside the tool: what he has asked for, version by version, and the box for the next change.
struct MyToolChange: View {
    let tool: MyTool
    let close: () -> Void
    @Environment(NexusStore.self) private var store
    private var tools: MyTools { .shared }
    @State private var text = ""

    private var mine: MyTools.Making? { tools.making.flatMap { $0.of == tool.id ? $0 : nil } }
    private var busy: Bool { tools.making?.going == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Change this tool").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Kit.muted).frame(width: 34, height: 34).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("mytool-panel-close")
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
            ScrollViewReader { at in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(tool.asks) { a in
                            turn(a)
                            if a != tool.asks.last { Divider() }
                        }
                        if let m = mine { now(m) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 16)
                }
                .onAppear { at.scrollTo("end", anchor: .bottom) }
                .onChange(of: tool.asks.count) { _, _ in withAnimation(Kit.snap) { at.scrollTo("end", anchor: .bottom) } }
                .onChange(of: mine) { _, _ in at.scrollTo("end", anchor: .bottom) }
            }
            Text(tool.can).font(.nx(.caption)).foregroundStyle(Kit.muted).padding(.horizontal, 16).padding(.vertical, 8)
                .accessibilityIdentifier("mytool-can")
            MyToolAsk(hint: "What should be different?", button: "Change it", id: "mytool-ask", busy: busy, text: $text) { send($0) }
                .padding(10)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                .padding(.horizontal, 12)
                // (on the iPad the app's feedback button floats in this corner: it sat on Change it)
                .padding(.bottom, Device.isPhone || KeyboardWatch.shared.up ? 12 : 72)
        }
        .background(Kit.page)
    }

    private func turn(_ a: MyTool.Ask) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(a.text).font(.nx(.callout)).foregroundStyle(Kit.ink)
            if !a.say.isEmpty { Text(a.say).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            HStack {
                Text(Self.when(a)).font(.nx(.caption)).foregroundStyle(Kit.faint).accessibilityIdentifier("mytool-version-\(a.version)")
                Spacer()
                if a != tool.asks.last {
                    Button("Go back to this") { back(a.version) }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                        .disabled(busy)
                        .accessibilityIdentifier("mytool-back-to-\(a.version)")
                }
            }
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder private func now(_ m: MyTools.Making) -> some View {
        if let e = m.error {
            ProblemNote(what: "Claude didn’t finish that change.", safe: "The tool is as it was.", details: e) { send(m.ask) }.padding(.vertical, 12)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                // (kept already, as the version above, while it is tried)
                if tool.asks.last?.text != m.ask { Text(m.ask).font(.nx(.callout)).foregroundStyle(Kit.ink) }
                LoadingNote(what: m.step, claude: true, since: m.since, onStop: { tools.stop() }, now: true)
            }
            .padding(.vertical, 12)
        }
    }

    /// "Version 2, Mon 21 Dec" (the file's times are UTC; the day is his)
    private static func when(_ a: MyTool.Ask) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let d = f.date(from: a.at) else { return "Version \(a.version)" }
        return "Version \(a.version), \(Days.label(Days.iso(d)))"
    }

    private func send(_ t: String) {
        text = ""
        tools.clear()
        tools.make(store, of: tool.id, ask: t)
    }

    private func back(_ v: Int) {
        Task { @MainActor in await tools.set(store, tool.id, "myToolBack", [("v", .number(Double(v)))]) }
    }
}
