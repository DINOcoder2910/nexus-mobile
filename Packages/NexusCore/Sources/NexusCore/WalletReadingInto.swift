import Foundation

/// What was read, put where it belongs: into the forms of Add, into an item he changes, or into a pass he has already.
extension WalletReading {
    /// `typed`: nothing was read into these yet, so what stands there is his own and stays. `at`: which form each of `found` went to.
    public static func put(_ found: [WalletForm], into forms: [WalletForm], typed: Bool) -> (forms: [WalletForm], at: [Int]) {
        var out = forms, at: [Int] = [], free = typed && forms.count == 1
        for f in found {
            if !free, let i = out.firstIndex(where: { isOne($0, f) }) {
                out[i] = joined(out[i], f)
                at.append(i)
            } else if free {
                out[0] = filled(out[0], f)
                at.append(0)
                free = false
            } else {
                out.append(f)
                at.append(out.count - 1)
            }
        }
        return (out, at)
    }

    /// Into the item he changes; nil: these are other passes than this one.
    public static func put(_ found: [WalletForm], intoEdited form: WalletForm) -> WalletForm? {
        if let f = found.first(where: { isOne(form, $0) }) { return newer(form, f) }
        guard found.count == 1, form["barcode"].isEmpty else { return nil }
        return filled(form, found[0])
    }

    /// What saving `f` changes in the pass he has: a new seat, gate, time or code. His own name for it, its trip and its note stay.
    public static func changes(_ row: WalletRow, to f: WalletForm) -> [String: String?] { newer(WalletForm(row), f).changes }

    /// His words first; only a code always comes along whole.
    private static func filled(_ his: WalletForm, _ f: WalletForm) -> WalletForm {
        if his.isNew && his.isBlank { return f }
        var out = his
        // (the kind stands at Flight until he says another, so what was read says it better)
        if his.isNew, out["type"] != f["type"], !f["type"].isEmpty { out["type"] = f["type"] }
        for (n, t) in f.values where n != "type" && !t.isEmpty && out[n].isEmpty { set(&out, n, t, of: f) }
        return out
    }
    private static let his: Set<String> = ["title", "trip", "note", "name", "place"]
    private static func newer(_ old: WalletForm, _ f: WalletForm) -> WalletForm {
        var out = old
        for (n, t) in f.values where n != "type" && !t.isEmpty {
            if !out[n].isEmpty {
                if his.contains(n) || f.unsure.contains(n) { continue }
                // a day alone says less than the day and time he has
                if WalletTimes.day(t) != nil, WalletTimes.clock(t) == nil, WalletTimes.day(out[n]) == WalletTimes.day(t) { continue }
            }
            set(&out, n, t, of: f)
        }
        return out
    }
    private static func set(_ out: inout WalletForm, _ n: String, _ t: String, of f: WalletForm) {
        if n == "barcode_format" { return }
        if n == "barcode" { out.keep(code: t, format: f["barcode_format"]); return }
        out[n] = t
        if f.unsure.contains(n) { out.unsure.insert(n) }
    }
}

extension WalletSheet {
    /// Single words, as a PDF gives them, joined into the runs a person sees: words of one line with no more than a space between them.
    /// Two columns of a pass stay two. `aspect`: the page's width over its height.
    public static func runs(_ words: [WalletWord], aspect: Double) -> [WalletWord] {
        var out: [WalletWord] = []
        for w in words {
            guard let l = out.last else { out.append(w); continue }
            let tall = max(min(l.height, w.height), 0.0001)
            let shared = min(l.y + l.height, w.y + w.height) - max(l.y, w.y)
            let gap = (w.x - l.x - l.width) * aspect
            guard shared > tall * 0.5, gap > -tall * 0.5, gap < tall * 0.6 else { out.append(w); continue }
            let top = min(l.y, w.y), end = max(l.x + l.width, w.x + w.width)
            out[out.count - 1] = WalletWord(text: l.text + " " + w.text, x: l.x, y: top, width: end - l.x, height: max(l.y + l.height, w.y + w.height) - top)
        }
        return out
    }
}
