import UIKit
import WebKit
import NexusCore

/// The laptop's rich-text block editor on the iPad (nexus docs/rich-text.md "Editors": the same editor in a web view): the page
/// Resources/RichText/rich.html (tools/richtext/editor.js, built from the laptop's code) edits a block's words as its doc with ProseMirror,
/// and hands them back as markdown on every change, the words the board keeps (content.texts) as on the laptop. The WritingSession that
/// owns it keeps everything else (the board's undo, drafts, comments, Review buttons, live words from the laptop) as with the plain editor;
/// places in the words cross the bridge as offsets in that markdown.
///
/// Settings › Notes › "Rich-text editor" switches it (on unless switched off); a block in Spanish practice uses the plain editor, which
/// turns the keyboard's checks off.
final class RichEditor: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let settingKey = "notes.richEditor"
    static var isOn: Bool { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }

    /// What the page last said about the caret: style, marks, the selection (markdown offsets), undo, counts, the caret's rectangle.
    struct State {
        var style: String = "body"
        var list: String?
        var marks: Set<String> = []
        var highlight: String?
        var color: String?
        var link: String?
        var canUndo = false
        var canRedo = false
        var selection = NSRange(location: 0, length: 0)
        var words = 0
        var chars = 0
        /// The caret in the page (points from the page's top left, not scrolled).
        var caret: CGRect?
    }

    weak var session: WritingSession?
    /// A text box outside a board (RichTextField.swift) has no session: it hears the page through these instead.
    var onChange: ((String) -> Void)?
    var onSize: ((CGFloat) -> Void)?
    var onFocus: ((Bool) -> Void)?
    var onCaret: (() -> Void)?
    var onReloaded: (() -> Void)?
    /// Runs once, when the page has loaded and has its words: a tap that came before (RichTextField), which the page never saw.
    var onLoaded: (() -> Void)?
    /// Return in a one-line field.
    var onSubmit: (() -> Void)?
    /// focus() was asked before the page had loaded: done once it has.
    private var focusWhenLoaded = false
    /// The app's data, for a text box's /task and task chips (a board block has its board's).
    weak var fieldStore: NexusStore?
    /// Tasks made from these words: what he had written, by task id, put back when the task is taken back.
    var made: [String: String] = [:]
    /// The same for cards made with @ (RichEditor+Cards.swift); the cards whose chips the page shows; what @ asked for, not answered yet.
    var madeCards: [String: String] = [:]
    var shownCards: Set<String> = []
    var askedCards: String?
    let web: RichWebView
    private(set) var loaded = false
    private var waiting: [String] = []
    private(set) var state = State()
    /// The words' height in the page (points at the session's styling scale).
    private(set) var contentHeight: CGFloat = 0
    /// Where an open menu (/, a table's) ends in the page; 0 with none open.
    private(set) var menuBottom: CGFloat = 0
    /// Comment rectangles asked for, by request.
    private var asks: [Int: ([CGRect?]) -> Void] = [:]
    private var askId = 0

    // MARK: a few kept ready (a page takes a moment to load)

    private static var idle: [RichEditor] = []

    /// One editor ready before the first block is opened (a board calls this when it shows).
    static func prewarm() {
        guard isOn, idle.isEmpty else { return }
        idle.append(RichEditor())
    }

    static func take(for session: WritingSession) -> RichEditor {
        let e = idle.popLast() ?? RichEditor()
        e.session = session
        e.web.session = session
        return e
    }

    /// An editor for a text box outside a board (RichTextField): no session, the box's closures instead.
    static func takeForField() -> RichEditor {
        let e = idle.popLast() ?? RichEditor()
        e.session = nil
        e.web.session = nil
        return e
    }

    /// The session is over: the page is emptied and kept for the next block.
    func release() {
        call("rich.close()")
        web.resignFirstResponder()
        web.removeFromSuperview()
        web.transform = .identity
        web.accessory = nil
        web.onReturn = nil
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentOffset = .zero
        session = nil
        web.session = nil
        onChange = nil; onSize = nil; onFocus = nil; onCaret = nil; onReloaded = nil; onLoaded = nil; onSubmit = nil
        focusWhenLoaded = false
        fieldStore = nil
        made = [:]
        madeCards = [:]; shownCards = []; askedCards = nil
        web.accessibilityIdentifier = nil
        state = State()
        contentHeight = 0
        menuBottom = 0
        if RichEditor.idle.count < 2 { RichEditor.idle.append(self) }
    }

    override init() {
        let config = WKWebViewConfiguration()
        let controller = WKUserContentController()
        config.userContentController = controller
        config.dataDetectorTypes = []
        web = RichWebView(frame: CGRect(x: 0, y: 0, width: 300, height: 60), configuration: config)
        super.init()
        controller.add(WeakMessages(self), name: "rich")
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.allowsLinkPreview = false
        web.navigationDelegate = self
        web.isInspectableIfAvailable()
        web.keepsAccessory()
        NotificationCenter.default.addObserver(forName: CardStore.named, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cardsNamed() }
        }
        if let url = Bundle.main.url(forResource: "rich", withExtension: "html", subdirectory: "RichText") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    // MARK: talking to the page

    /// Runs `js` once the page is there (in order).
    func call(_ js: String) {
        if loaded { web.evaluateJavaScript(js, completionHandler: nil) } else { waiting.append(js) }
    }

    /// A value as a JavaScript literal (JSON).
    static func lit(_ v: Any?) -> String {
        guard let v, !(v is NSNull) else { return "null" }
        if let d = try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed]), let s = String(data: d, encoding: .utf8) {
            // (U+2028 and U+2029 are line ends to JavaScript inside a string literal in older engines)
            return s.replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        }
        return "null"
    }

    /// The block's words into the page. caret: "start" | "end" | "all", or a range (markdown offsets).
    func open(md: String, jsonl: String?, look: [String: Any], caret: Any, chem: Bool, review: Bool, locked: Bool, lang: String?, marked: [NSRange], spanish: [[String]] = [], focus: Bool = true, line: Bool = false, hint: String? = nil, chat: Bool = false) {
        let o: [String: Any] = [
            "md": md, "jsonl": jsonl ?? NSNull(), "look": look, "caret": caret, "chem": chem, "review": review, "locked": locked,
            "lang": lang ?? NSNull(), "marked": marked.map { [$0.location, NSMaxRange($0)] }, "spanish": spanish.map(RichEditor.spanishRow), "focus": focus,
            "line": line, "hint": hint ?? NSNull(), "chat": chat,
        ]
        call("rich.open(\(RichEditor.lit(o)))")
    }

    static func caret(_ r: NSRange) -> [String: Int] { ["loc": r.location, "len": r.length] }

    func setMd(_ md: String, selection: NSRange) { call("rich.setMd(\(RichEditor.lit(md)), \(selection.location), \(selection.length))") }
    func remote(_ md: String) { call("rich.remote(\(RichEditor.lit(md)))") }
    func select(_ r: NSRange) { call("rich.select(\(r.location), \(r.length))") }
    func cmd(_ name: String, _ arg: Any? = nil) { call("rich.cmd(\(RichEditor.lit(name)), \(RichEditor.lit(arg)))") }
    func setLook(_ look: [String: Any]) { call("rich.setLook(\(RichEditor.lit(look)))") }
    func setOpts(chem: Bool, review: Bool, locked: Bool) { call("rich.setOpts(\(RichEditor.lit(["chem": chem, "review": review, "locked": locked])))") }
    func setMarked(_ list: [NSRange]) { call("rich.setMarked(\(RichEditor.lit(list.map { [$0.location, NSMaxRange($0)] })))") }
    /// Spanish underlines ([from, to, kind] in markdown offsets, BoardSpanish.swift).
    func setSpanish(_ list: [[String]]) { call("rich.setSpanish(\(RichEditor.lit(list.map(RichEditor.spanishRow))))") }
    static func spanishRow(_ r: [String]) -> [Any] { [Int(r[0]) ?? 0, Int(r[1]) ?? 0, r.count > 2 ? r[2] : "error"] }

    func focus() {
        if !loaded { focusWhenLoaded = true }
        RichWebView.focusing = true
        web.becomeFirstResponder()
        call("rich.focus()")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { RichWebView.focusing = false }
    }

    /// Return on an attached keyboard sends (Claude's box), and Shift+Return is the page's new line. Through the page, so the last letters are in.
    func sendsOnReturn() { web.onReturn = { [weak self] in self?.call("rich.submit()") } }

    func blur() { call("rich.blur()"); web.resignFirstResponder() }

    /// The rectangles (page points, not scrolled) of markdown ranges: the Writing view's comment cards.
    func rects(_ list: [NSRange], _ done: @escaping ([CGRect?]) -> Void) {
        guard loaded else { done(list.map { _ in nil }); return }
        web.evaluateJavaScript("rich.rects(\(RichEditor.lit(list.map { [$0.location, NSMaxRange($0)] })))") { out, _ in
            let rows = (out as? [Any]) ?? []
            done(list.indices.map { i in
                guard i < rows.count, let r = rows[i] as? [String: Any], let x = r["x"] as? Double, let y = r["y"] as? Double else { return nil }
                return CGRect(x: x, y: y, width: r["w"] as? Double ?? 1, height: r["h"] as? Double ?? 16)
            })
        }
    }

    // MARK: what the page says

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {}

    /// The page's process ended (memory pressure): load it again; the open block is put back by the session.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { reload() }

    func reload() {
        loaded = false
        web.reload()
    }

    /// The words the page shows, "" for none; nil when the page doesn't answer.
    func shownWords() async -> String? {
        await withCheckedContinuation { done in
            web.evaluateJavaScript("(document.querySelector('.ProseMirror')?.textContent || '').trim()") { out, _ in done.resume(returning: out as? String) }
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let t = m["t"] as? String else { return }
        switch t {
        case "loaded":
            let first = !loaded
            loaded = true
            let w = waiting; waiting = []
            for js in w { web.evaluateJavaScript(js, completionHandler: nil) }
            if !first || w.isEmpty { session?.richReloaded(); onReloaded?() }
            let early = onLoaded; onLoaded = nil
            early?()
            if focusWhenLoaded { focusWhenLoaded = false; focus() }
        case "submit":
            onSubmit?()
        case "change":
            if let md = m["md"] as? String { session?.richChanged(md); onChange?(md) }
        case "focus":
            onFocus?(m["on"] as? Bool ?? false)
        case "es":
            // a tap on a Spanish underline: where it starts in the markdown, its box in the page
            let n = { (k: String) in CGFloat((m[k] as? NSNumber)?.doubleValue ?? 0) }
            if let at = (m["at"] as? NSNumber)?.intValue { session?.richSpanishTapped(at: at, rect: CGRect(x: n("x"), y: n("y"), width: max(1, n("w")), height: max(1, n("h")))) }
        case "state":
            var s = State()
            s.style = m["style"] as? String ?? "body"
            s.list = m["list"] as? String
            if let marks = m["marks"] as? [String: Any] { s.marks = Set(marks.compactMap { ($0.value as? Bool) == true ? $0.key : nil }) }
            s.highlight = m["hl"] as? String
            s.color = m["color"] as? String
            s.link = m["link"] as? String
            s.canUndo = m["canUndo"] as? Bool ?? false
            s.canRedo = m["canRedo"] as? Bool ?? false
            if let sel = m["sel"] as? [String: Any] { s.selection = NSRange(location: sel["loc"] as? Int ?? 0, length: sel["len"] as? Int ?? 0) }
            s.words = m["words"] as? Int ?? 0
            s.chars = m["chars"] as? Int ?? 0
            if let c = m["caret"] as? [String: Any], let x = c["x"] as? Double, let y = c["y"] as? Double {
                s.caret = CGRect(x: x, y: y, width: 2, height: c["h"] as? Double ?? 18)
            }
            state = s
            session?.richStateChanged()
            onCaret?()
        case "size":
            contentHeight = CGFloat(m["h"] as? Double ?? 0)
            menuBottom = CGFloat(m["menu"] as? Double ?? 0)
            session?.richSized()
            onSize?(contentHeight)
        case "key":
            if let name = m["name"] as? String {
                // (Esc in a text box outside a board: the typing ends)
                if session == nil, name == "done" { blur() } else { session?.perform(name) }
            }
        case "taskAsk":
            if let id = (m["id"] as? NSNumber)?.intValue { askForTask(id, words: m["words"] as? String ?? "", kind: m["kind"] as? String ?? "task") }
        case "open":
            if let id = m["task"] as? String { openTask(id); return }
            if let day = m["day"] as? String {
                web.resignFirstResponder()
                CardOpen.open(day: day, store: session?.board?.store ?? fieldStore)
                return
            }
            // a chip or link in the words (a place opens Google Maps, a web link its page): only web addresses leave the app; an email
            // and a shared design open in it (MailLinks)
            if let s = m["url"] as? String, let u = URL(string: s), !MailLinks.open(u), ["https", "http"].contains(u.scheme?.lowercased() ?? "") { UIApplication.shared.open(u) }
        default: _ = cardMessage(t, m)
        }
    }

    // MARK: the block's look for the page

    /// BlockLook as the page's look: sizes at scale 1 (the page multiplies by `scale`), colours resolved for light or dark.
    static func look(_ look: BlockLook, scale: CGFloat, traits: UITraitCollection, box: TextBlockRender.Box?, page: UIEdgeInsets?) -> [String: Any] {
        func css(_ c: UIColor) -> String {
            let r = c.resolvedColor(with: traits)
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, a: CGFloat = 0
            r.getRed(&red, green: &green, blue: &blue, alpha: &a)
            let k = { (v: CGFloat) in Int((max(0, min(1, v)) * 255).rounded()) }
            return a >= 0.999 ? String(format: "#%02X%02X%02X", k(red), k(green), k(blue)) : "rgba(\(k(red)),\(k(green)),\(k(blue)),\(String(format: "%.3f", a)))"
        }
        func weight(_ w: UIFont.Weight) -> Int {
            let table: [(UIFont.Weight, Int)] = [(.ultraLight, 100), (.thin, 200), (.light, 300), (.regular, 400), (.medium, 500), (.semibold, 600), (.bold, 700), (.heavy, 800), (.black, 900)]
            return table.min { abs($0.0.rawValue - w.rawValue) < abs($1.0.rawValue - w.rawValue) }?.1 ?? 400
        }
        var styles: [String: Any] = [:]
        for s in BlockStyle.allCases {
            let st = look.style(s)
            // TextKit puts a line's extra height under its words, CSS shares it above and below: the page lifts each line by half of it
            // (`shift`), so the words sit where the closed block (BlockStyler) draws them
            let natural = look.font(size: st.size, weight: st.weight, mono: st.mono).lineHeight
            styles[s.rawValue] = ["size": st.size, "weight": weight(st.weight), "color": css(st.color), "line": st.line, "before": st.before, "after": st.after, "indent": st.indent,
                                  "shift": max(0, st.size * st.line - natural) / 2]
        }
        // where MDLayoutManager draws a list's marks, from the body font (in ems, so they follow a line's own size)
        let body = look.style(.body)
        let f = look.font(size: body.size, weight: body.weight)
        let em = { (v: CGFloat) in v / max(1, body.size) }
        let dash = ("-" as NSString).size(withAttributes: [.font: f]).width
        let brackets = ("[ ]" as NSString).size(withAttributes: [.font: f]).width
        let marks: [String: Any] = ["ascent": em(f.ascender), "xHeight": em(f.xHeight), "capHeight": em(f.capHeight), "dash": em(dash), "brackets": em(brackets),
                                    "quote": (look.size * 1.125).rounded()]
        var out: [String: Any] = [
            "size": look.size, "scale": scale, "family": look.family, "color": css(look.color), "muted": css(BlockLook.muted), "accent": css(BlockLook.accent),
            "rule": css(BlockLook.rule), "codeBack": css(BlockLook.codeBack), "dark": traits.userInterfaceStyle == .dark, "styles": styles, "marks": marks,
            "hl": Dictionary(uniqueKeysWithValues: BlockLook.highlights.map { ($0.key, css($0.color)) }),
            "colors": Dictionary(uniqueKeysWithValues: BlockLook.textColors.map { ($0.key, css($0.color)) }),
        ]
        if let box { out["padX"] = box.padX; out["padY"] = box.padY }
        if let page { out["fullscreen"] = true; out["page"] = ["top": page.top, "right": page.right, "bottom": page.bottom, "left": page.left] }
        return out
    }
}

/// The page's messages without the content controller keeping the editor alive.
private final class WeakMessages: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}

/// The editor's web view: the board's format bar over the keyboard (as the plain editor's inputAccessoryView), the block keys
/// (BlockTextView's, the same list), and the edit menu's Comment, Read aloud, flashcard and task rows.
final class RichWebView: WKWebView {
    weak var session: WritingSession?
    /// The view over the keyboard while this page is being typed in.
    var accessory: UIView?
    /// Return on an attached keyboard, taken before the page (RichEditor.sendsOnReturn).
    var onReturn: (() -> Void)?

    /// True while the app focuses the page itself (a block just opened): the keyboard comes up although no finger is on the page.
    static var focusing = false
    /// A page that moves the cursor itself after his tap (a design's comment box: the tap lands on the slide, the box opens a moment later):
    /// the keyboard comes for it too.
    var focusesItself = false

    /// The web view that WebKit's own text view belongs to.
    private static func of(_ content: AnyObject) -> RichWebView? {
        var v = content as? UIView
        while let x = v { if let w = x as? RichWebView { return w }; v = x.superview }
        return nil
    }

    override var keyCommands: [UIKeyCommand]? {
        // a text box outside a board (no session): the page's own keys (⌘B, ⌘I, …) do the work
        if session != nil { return BlockTextView.blockKeys(#selector(richKey(_:))) }
        guard onReturn != nil else { return nil }
        // (a key command answers an attached keyboard only: the on-screen Return stays the page's)
        let send = UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(returnKey))
        send.wantsPriorityOverSystemBehavior = true
        return [send]
    }

    @objc private func returnKey() { onReturn?() }

    @objc func richKey(_ sender: UIKeyCommand) {
        guard let action = sender.propertyList as? String else { return }
        session?.perform(action)
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context, let s = session, let extra = s.menuRows(s.selectedRange) else { return }
        builder.insertSibling(UIMenu(options: .displayInline, children: extra), afterMenu: .standardEdit)
    }

    /// Lets the page say `isInspectable` where the system has it (Safari's Web Inspector on a Mac, for debugging a sideloaded build).
    func isInspectableIfAvailable() {
        if #available(iOS 16.4, *) { isInspectable = true }
    }

    // MARK: the bar over the keyboard

    /// WebKit's own text view (WKContentView) is what becomes first responder, so its inputAccessoryView is what shows over the keyboard:
    /// it is given a subclass of its own class that answers with this web view's `accessory`.
    func keepsAccessory() {
        guard let content = scrollView.subviews.first(where: { NSStringFromClass(type(of: $0)).hasPrefix("WKContent") }) else { return }
        let base: AnyClass = type(of: content)
        let name = NSStringFromClass(base) + "_NexusRich"
        if let cls = NSClassFromString(name) { object_setClass(content, cls); return }
        guard let cls = objc_allocateClassPair(base, name, 0) else { return }
        let accessory: @convention(block) (AnyObject) -> UIView? = { me in
            RichWebView.of(me)?.accessory
        }
        class_addMethod(cls, #selector(getter: UIResponder.inputAccessoryView), imp_implementationWithBlock(accessory), "@@:")
        objc_registerClassPair(cls)
        object_setClass(content, cls)
        RichWebView.letFocusShowKeyboard(base)
    }

    /// A page focuses its words without a finger on it only with the keyboard staying down; while `focusing` (the app opening a block a
    /// tap asked for) or on a page that `focusesItself`, WebKit is told the user is interacting, so the keyboard comes up. Left alone when WebKit has no such method.
    private static var swizzled = false
    static func letFocusShowKeyboard(_ content: AnyClass) {
        guard !swizzled else { return }
        swizzled = true
        let names = ["_elementDidFocus:userIsInteracting:blurPreviousNode:activityStateChanges:userObject:"]
        for n in names {
            let sel = NSSelectorFromString(n)
            guard let m = class_getInstanceMethod(content, sel) else { continue }
            typealias Fn = @convention(c) (AnyObject, Selector, UnsafeRawPointer?, Bool, Bool, UInt64, AnyObject?) -> Void
            let old = unsafeBitCast(method_getImplementation(m), to: Fn.self)
            let block: @convention(block) (AnyObject, UnsafeRawPointer?, Bool, Bool, UInt64, AnyObject?) -> Void = { me, info, user, blur, changes, obj in
                old(me, sel, info, user || RichWebView.focusing || RichWebView.of(me)?.focusesItself == true, blur, changes, obj)
            }
            method_setImplementation(m, imp_implementationWithBlock(block))
            return
        }
    }
}
