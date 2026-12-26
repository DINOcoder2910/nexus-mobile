import SwiftUI
import WebKit
import Security
import UniformTypeIdentifiers
import NexusCore

/// The Browser's ⋯ › Strong password… (Dec 22 2026, the iPad and iPhone half of the laptop's password maker): a password made by
/// the laptop's rules (NexusCore StrongPassword), put in the page's new-password boxes or copied. iOS fills saved passwords by
/// itself but makes none inside another app's page. One he uses or copies is kept 30 days in this device's Keychain
/// (MadePasswords), never in the data folder, the settings, a log or the sync.
struct StrongPasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: BrowserModel

    enum Symbols: Hashable { case dashes, letters, some }

    @State private var password = StrongPassword.make()
    @State private var length = StrongPassword.usual
    @State private var symbols = Symbols.dashes
    /// the page's own limits, read from its boxes as the sheet opens
    @State private var pageMin: Int?
    @State private var pageMax: Int?
    @State private var made: [MadePassword] = []
    /// the ones in Made lately whose password shows
    @State private var shown: Set<String> = []
    @State private var removing: MadePassword?
    @State private var note: String?
    @State private var noteBad = false
    @State private var busy = false

    private var site: String { WebLists.site(model.address) }
    private var lengths: ClosedRange<Int> { StrongPassword.lengths(min: pageMin, max: pageMax) }

    var body: some View {
        NavigationStack {
            Form {
                making
                using
                if !made.isEmpty { lately }
            }
            .navigationTitle("Strong password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("strong-done")
                }
            }
            .task {
                readMade()
                await look()
            }
            .alert("Remove this password?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { m in
                Button("Cancel", role: .cancel) { removing = nil }
                Button("Remove", role: .destructive) { remove(m) }
            } message: { m in
                Text("Nexus can’t bring back the one made for \(m.site).")
            }
        }
        .presentationDetents([.large])
    }

    // MARK: the password and how it is made

    private var making: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(password)
                    .speechSpellsOutCharacters()
                    .font(.system(.title3, design: .monospaced))
                    .foregroundStyle(Kit.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("strong-password")
                Button("Another") { again() }
                    .buttonStyle(.kit)
                    .accessibilityIdentifier("strong-another")
            }
            .padding(.vertical, 4)
            Stepper("Length: \(length)", value: Binding(get: { length }, set: { setLength($0) }), in: lengths)
                .accessibilityIdentifier("strong-length")
            Picker("Symbols", selection: Binding(get: { symbols }, set: { setSymbols($0) })) {
                if lengths.contains(StrongPassword.usual) { Text("Only dashes").tag(Symbols.dashes) }
                Text("None").tag(Symbols.letters)
                Text("Yes").tag(Symbols.some)
            }
            .accessibilityIdentifier("strong-symbols")
        } header: {
            Text("For \(site)")
        } footer: {
            if let most = pageMax, most < StrongPassword.usual { Text("This site takes at most \(most) characters.") }
        }
    }

    // MARK: using it

    private var using: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Button { Task { await putInPage() } } label: { Text("Put it in this page").frame(maxWidth: .infinity) }
                    .buttonStyle(.kitPrimary)
                    .disabled(busy)
                    .accessibilityIdentifier("strong-put")
                Button { copyNew() } label: { Text("Copy").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit)
                    .accessibilityIdentifier("strong-copy")
                // (beside the buttons that caused it, so it is never off screen)
                if let note {
                    Text(note)
                        .font(.nx(.subheadline))
                        .foregroundStyle(noteBad ? Theme.late : Kit.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("strong-note")
                }
            }
            .padding(.vertical, 4)
        } footer: {
            Text("One you use or copy is kept for 30 days in this \(Device.name)’s Keychain and nowhere else. To save it for good, put it in Apple’s Passwords app.")
        }
    }

    // MARK: Made lately

    private var lately: some View {
        Section("Made lately") {
            ForEach(made) { m in madeRow(m) }
        }
    }

    private func madeRow(_ m: MadePassword) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(m.site)
                .font(.nx(.callout, .medium))
                .foregroundStyle(Kit.ink)
                .accessibilityIdentifier("strong-made-site")
            Text(m.at.formatted(date: .abbreviated, time: .shortened))
                .font(.nx(.footnote))
                .foregroundStyle(Kit.muted)
            if shown.contains(m.id) {
                Text(m.password)
                    .speechSpellsOutCharacters()
                    .font(.system(.body, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("strong-made-password")
            }
            // (one under the other where large text leaves no room beside)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { madeButtons(m) }
                VStack(alignment: .leading, spacing: 8) { madeButtons(m) }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func madeButtons(_ m: MadePassword) -> some View {
        Button(shown.contains(m.id) ? "Hide" : "Show") {
            if shown.contains(m.id) { shown.remove(m.id) } else { shown.insert(m.id) }
        }
        .buttonStyle(KitButtonStyle(small: true))
        .accessibilityIdentifier("strong-made-show")
        Button("Copy") {
            MadePasswords.copy(m.password)
            say(Self.copied)
        }
        .buttonStyle(KitButtonStyle(small: true))
        .accessibilityIdentifier("strong-made-copy")
        Button("Remove") { removing = m }
            .buttonStyle(KitButtonStyle(small: true))
            .accessibilityIdentifier("strong-made-remove")
    }

    // MARK: what the buttons do

    private static let copied = "Copied. It leaves the clipboard in \(MadePasswords.clipboardMinutes) minutes."

    private func again() {
        let kinds: Bool?
        switch symbols {
        case .dashes: kinds = nil
        case .letters: kinds = false
        case .some: kinds = true
        }
        password = StrongPassword.make(.init(length: length, symbols: kinds, min: pageMin, max: pageMax))
        note = nil
    }

    /// (the three groups of six are 20 long: another length has no dashes)
    private func setLength(_ n: Int) {
        length = n
        if n != StrongPassword.usual && symbols == .dashes { symbols = .letters }
        again()
    }

    private func setSymbols(_ s: Symbols) {
        symbols = s
        if s == .dashes { length = StrongPassword.usual }
        again()
    }

    private func say(_ words: String, bad: Bool = false) {
        note = words
        noteBad = bad
        UIAccessibility.post(notification: .announcement, argument: words)
    }

    /// The page's limits; the password is made again only when it doesn't fit them.
    private func look() async {
        guard let boxes = await PagePassword.run("", in: model.web), boxes.found > 0 else { return }
        pageMin = boxes.min
        pageMax = boxes.max
        let fits = StrongPassword.length(.init(length: length, min: pageMin, max: pageMax))
        if fits != length { setLength(fits) }
    }

    private func putInPage() async {
        busy = true
        defer { busy = false }
        let putting = password, on = site
        guard let boxes = await PagePassword.run(putting, in: model.web) else {
            say("Nexus couldn’t reach this page. Copy it and paste it in.", bad: true)
            return
        }
        if boxes.found == 0 {
            say("This page has no box for a new password. Copy it and paste it in.", bad: true)
            return
        }
        let kept = MadePasswords.keep(putting, site: on)
        readMade()
        if boxes.filled < boxes.found {
            say("The page didn’t take it as it is. Check its boxes, or copy it and paste it in.", bad: true)
        } else if !kept {
            say("It’s in the page, but the Keychain didn’t keep it. Copy it somewhere safe now.", bad: true)
        } else {
            say(boxes.filled == 1 ? "It’s in the page’s new-password box." : "It’s in the page’s \(boxes.filled) new-password boxes.")
        }
    }

    private func copyNew() {
        MadePasswords.copy(password)
        let kept = MadePasswords.keep(password, site: site)
        readMade()
        if kept { say(Self.copied) } else { say(Self.copied + " The Keychain didn’t keep it, so paste it somewhere safe now.", bad: true) }
    }

    private func remove(_ m: MadePassword) {
        removing = nil
        if !MadePasswords.remove(m.id) { say("The Keychain didn’t remove it. Try again.", bad: true) }
        shown.remove(m.id)
        readMade()
    }

    private func readMade() {
        if let all = MadePasswords.list() { made = all } else { say("Nexus couldn’t read the ones made lately from the Keychain.", bad: true) }
    }
}

extension View {
    /// The Browser's Strong password sheet; what is past its 30 days goes when the Browser opens, sheet or no sheet.
    func strongPassword(isPresented: Binding<Bool>, model: BrowserModel) -> some View {
        sheet(isPresented: isPresented) { StrongPasswordSheet(model: model) }
            .onAppear { MadePasswords.tidy() }
    }
}

// MARK: - Made lately (this device's Keychain)

struct MadePassword: Codable, Identifiable {
    var id: String
    var site: String
    var password: String
    var at: Date
}

/// The passwords made here and used or copied, 30 days each: one Keychain item a password, on this device only (never iCloud
/// Keychain, never a backup restored elsewhere), readable only while it is unlocked. UI tests have a list of their own, emptied at
/// each launch.
@MainActor
enum MadePasswords {
    static let service = BrowserModel.test ? "app.nexus.mobile.made.test" : "app.nexus.mobile.made"
    static let days = 30
    static let clipboardMinutes = 3
    private static var emptied = false

    private static func query(_ id: String? = nil) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: false,
        ]
        if let id { q[kSecAttrAccount as String] = id }
        return q
    }

    /// Newest first; nil when the Keychain can't be read. Ones past their 30 days are removed.
    static func list() -> [MadePassword]? {
        if BrowserModel.test && !emptied {
            emptied = true
            SecItemDelete(query() as CFDictionary)
        }
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let items = out as? [[String: Any]] else { return nil }
        let oldest = Date().addingTimeInterval(-Double(days) * 86_400)
        var all: [MadePassword] = []
        for item in items {
            guard let data = item[kSecValueData as String] as? Data, let m = try? JSONDecoder().decode(MadePassword.self, from: data) else { continue }
            if m.at < oldest { remove(m.id) } else { all.append(m) }
        }
        return all.sorted { $0.at > $1.at }
    }

    static func tidy() { _ = list() }

    /// Keeps one, or brings the one already kept for this site up to now.
    static func keep(_ password: String, site: String) -> Bool {
        let before = (list() ?? []).first { $0.password == password && $0.site == site }
        let m = MadePassword(id: before?.id ?? UUID().uuidString, site: site, password: password, at: Date())
        guard let data = try? JSONEncoder().encode(m) else { return false }
        if before != nil {
            let change: [String: Any] = [kSecValueData as String: data]
            return SecItemUpdate(query(m.id) as CFDictionary, change as CFDictionary) == errSecSuccess
        }
        var add = query(m.id)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func remove(_ id: String) -> Bool {
        let status = SecItemDelete(query(id) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// On this device's clipboard only (not his other devices'), gone after a few minutes.
    static func copy(_ password: String) {
        let gone = Date().addingTimeInterval(Double(clipboardMinutes) * 60)
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: password]], options: [.localOnly: true, .expirationDate: gone])
    }
}

// MARK: - The page's boxes

/// Finds and fills the page's new-password boxes: a sign-up's, or a change's new one and its repeat, never the current one and
/// never a sign-in's. The same tests as the laptop's page script (nexus desktop/src-tauri/src/fill.js newBox and isOld).
@MainActor
enum PagePassword {
    struct Boxes {
        var found: Int
        /// how many hold the password as it was given
        var filled: Int
        var min: Int?
        var max: Int?
    }

    /// Puts `password` in the boxes ("" only looks); nil when the page can't be asked. The password goes as an argument, never as
    /// part of the script, and the script runs in the app's own world, where the page's scripts can't see it run.
    static func run(_ password: String, in web: WKWebView) async -> Boxes? {
        let args: [String: Any] = ["password": password]
        guard let r = try? await web.callAsyncJavaScript(js, arguments: args, in: nil, contentWorld: .defaultClient) as? [String: Any] else { return nil }
        let min = r["min"] as? Int ?? 0
        let max = r["max"] as? Int ?? 0
        return Boxes(found: r["found"] as? Int ?? 0, filled: r["filled"] as? Int ?? 0, min: min > 0 ? min : nil, max: max > 0 ? max : nil)
    }

    static let js = #"""
    const ac = (el) => (el.getAttribute('autocomplete') || '').toLowerCase();
    // (a "Show password" makes a password box a plain one; its new-password mark stays)
    const isPass = (el) => el instanceof HTMLInputElement && (el.type === 'password' || /new-password/.test(ac(el)));
    const seen = (el) => { const r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0 && getComputedStyle(el).visibility !== 'hidden'; };
    const passes = (g) => [...g.querySelectorAll('input')].filter((x) => isPass(x) && seen(x) && !x.disabled && !x.readOnly && !/one-time-code/.test(ac(x)));
    const UP = /sign\s*-?\s*up|regist|creat|new\s*account|\bjoin\b/i;
    const IN = /log\s*-?\s*in|sign\s*-?\s*in/i;
    const NOT_SENT = /\b(show|hide|reveal|view|copy|generate|another|different|cancel|back|close|resend|forgot|google|apple|facebook|microsoft|sso)\b/i;
    const SENT = /sign\s*-?\s*up|sign\s*-?\s*in|log\s*-?\s*in|regist|creat|continue|next|submit|save|change|update|reset|confirm|finish|done|\b(join|start|set)\b/i;
    const REPEAT = /\b(confirm\w*|repeat|retype|re ?enter|again|verify)\b/i;
    const PRESS = 'button, input[type=submit], [role=button]';
    const plain = (t) => String(t || '').replace(/([a-z])([A-Z])/g, '$1 $2').replace(/[_\-.[\]]+/g, ' ');
    const pressWords = (b) => (b.textContent || '').trim() || b.value || plain([b.getAttribute('aria-label'), b.title, b.id].join(' '));
    // the form a box is in; on a page without forms, the nearest part around it with a button that sends
    const group = (el) => {
      const f = el.form || el.closest('form');
      if (f) return f;
      for (let p = el.parentElement; p && p !== document.body; p = p.parentElement) if ([...p.querySelectorAll(PRESS)].some((b) => SENT.test(pressWords(b)) && !NOT_SENT.test(pressWords(b)))) return p;
      return document;
    };
    // 'up' or 'in' by its sending button; a "Continue" by the form's own name and its heading
    const formSays = (g) => {
      const said = (w) => (UP.test(w) ? (IN.test(w) ? '' : 'up') : IN.test(w) ? 'in' : '');
      const b = [...g.querySelectorAll(PRESS)].find((x) => (g === document || !g.matches('form') || x.type === 'submit') && seen(x) && !NOT_SENT.test(pressWords(x)));
      const by = b ? said(pressWords(b)) : '';
      if (by || g === document) return by;
      return said(plain([g.id, g.getAttribute('name'), (g.getAttribute('action') || '').split('?')[0], g.className, ...[...g.querySelectorAll('h1, h2, h3, legend')].map((h) => h.textContent)].join(' ')));
    };
    // (a site that marks its only sign-in box new-password)
    const formWords = (f) => [f.id, f.getAttribute('name'), f.getAttribute('action'), f.className, ...[...f.querySelectorAll('button, input[type=submit]')].map((b) => b.textContent || b.value)].join(' ');
    const isNew = (el) => {
      const f = el.form || el.closest('form');
      if (!f || passes(f).length > 1) return true;
      const w = formWords(f);
      return !IN.test(w) || /sign\s*-?\s*up|regist|creat|new\s*account|reset|change/i.test(w);
    };
    const labelled = (el) => [...(el.labels || [])].map((l) => l.textContent).join(' ') || (el.getAttribute('aria-labelledby') || '').split(/\s+/).map((i) => (i && document.getElementById(i)?.textContent) || '').join(' ');
    // 'old', 'new' or '' by the box's own words, the first of them that says one and not the other
    const tells = (el) => {
      if (/current-password/.test(ac(el))) return 'old';
      for (const w of [el.name, el.id, el.placeholder, el.getAttribute('aria-label'), labelled(el)].map(plain)) {
        const o = /\b(old|current|existing)\b/i.test(w), n = /\bnew\b/i.test(w) || REPEAT.test(w);
        if (o !== n) return o ? 'old' : 'new';
      }
      return '';
    };
    const isOld = (el) => {
      if (/new-password/.test(ac(el))) return false;
      const t = tells(el);
      if (t) return t === 'old';
      const ps = passes(group(el));
      if (ps[0] !== el) return false;
      if (ps.length === 3) return !ps.some((x) => tells(x) === 'old');
      // (two: a password and a new one, but not a password and its repeat)
      return ps.length === 2 && tells(ps[1]) === 'new' && !REPEAT.test(plain([ps[1].name, ps[1].id, ps[1].placeholder, labelled(ps[1])].join(' ')));
    };
    const newBox = (el) => {
      if (isOld(el)) return false;
      if (/new-password/.test(ac(el))) return isNew(el);
      const g = group(el), says = formSays(g), ps = passes(g);
      if (says === 'up') return true;
      const some = ps.some((x) => tells(x) === 'new' || /new-password/.test(ac(x)));
      return says === 'in' ? ps.length > 1 && some : ps.length > 1 || tells(el) === 'new';
    };
    const fresh = passes(document).filter(newBox);
    // the box he was in, else the page's first
    const first = fresh.find((x) => x === document.activeElement) || fresh[0];
    if (!first) return { found: 0, filled: 0, min: 0, max: 0 };
    const boxes = passes(group(first)).filter(newBox);
    const most = boxes.map((x) => x.maxLength).filter((n) => n > 0);
    const least = boxes.map((x) => x.minLength).filter((n) => n > 0);
    if (password) {
      const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      for (const x of boxes) {
        set.call(x, password);
        x.dispatchEvent(new Event('input', { bubbles: true }));
        x.dispatchEvent(new Event('change', { bubbles: true }));
      }
    }
    return { found: boxes.length, filled: password ? boxes.filter((x) => x.value === password).length : 0, min: least.length ? Math.max(...least) : 0, max: most.length ? Math.min(...most) : 0 };
    """#

    /// The UI tests' pretend sign-up page (`-NexusTestBrowser`, any address on signup.example): a sign-in beside it whose box must
    /// stay empty, and a line that counts what the page's own input events brought.
    static let testHost = "signup.example"
    static let testPage = """
    <html><head><title>Create an account</title><meta name=viewport content='width=device-width'></head>
    <body style='font:18px -apple-system;padding:24px'><h1>Create an account</h1>
    <form id=join onsubmit='return false'><p><label>Email <input type=email name=email></label></p>
    <p><label>Password <input type=password name=password id=p1 maxlength=40></label></p>
    <p><label>Repeat password <input type=password name=confirm id=p2 maxlength=40></label></p><button>Create account</button></form>
    <h2>Already with us?</h2><form id=login onsubmit='return false'><p><label>Your password <input type=password name=pass id=p0></label></p><button>Sign in</button></form>
    <p id=count>Boxes hold 0, 0 and 0</p>
    <script>const n = (i) => document.getElementById(i).value.length;
    document.addEventListener('input', () => { document.getElementById('count').textContent = 'Boxes hold ' + n('p1') + ', ' + n('p2') + ' and ' + n('p0'); });</script></body></html>
    """
}
