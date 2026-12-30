import SwiftUI
import NexusCore

/// What is being typed into Add or Edit: in memory only, and gone with the sheet. Nothing of it is a draft anywhere else.
@MainActor
@Observable
final class WalletDraft {
    let kind: String
    /// the item being changed
    let row: WalletRow?
    /// one, or one for each pass that was read
    private(set) var forms: [WalletForm]
    /// beside `forms`: he wants another one, though he has this pass already
    private var another: [Bool] = [false]
    /// a pass was read into the forms
    private var isRead = false
    var at = 0
    private(set) var shots: [WalletShot] = []
    /// what became of the last photo, in words
    var note: String?
    private(set) var fromPhotos = false
    private(set) var reading = false
    var problem: String?

    init(kind: String) {
        self.kind = kind
        row = nil
        forms = [WalletForm(kind)]
    }
    init(_ row: WalletRow) {
        kind = row.kind
        self.row = row
        forms = [WalletForm(row)]
    }
    /// Read somewhere else: shared to Nexus, or caught in Capture.
    init(found: WalletPasses) {
        kind = found.kind
        row = nil
        forms = found.forms.isEmpty ? [WalletForm(found.kind)] : found.forms
        another = forms.map { _ in false }
        note = found.note
        isRead = !found.forms.isEmpty
        shots = found.shots
        for i in shots.indices {
            shots[i].form = min(max(0, shots[i].form), forms.count - 1)
            shots[i].field = ""
            shots[i].field = free(shots[i].isFile ? "file" : "photo")
        }
        join()
    }

    var form: WalletForm {
        get { forms[min(at, forms.count - 1)] }
        set {
            forms[min(at, forms.count - 1)] = newValue
            problem = nil
            // (the keyboard is a window of its own, so typing isn't a touch the Wallet sees)
            WalletModel.shared.touched()
        }
    }
    func box(_ field: String) -> Binding<String> {
        Binding(get: { self.form[field] }, set: { if self.form[field] != $0 { self.form[field] = $0 } })
    }

    var isTouched: Bool { !shots.isEmpty || forms.contains(where: \.isTouched) }
    var canSave: Bool { !reading && (row == nil ? !shots.isEmpty || forms.contains { !$0.isBlank } : isTouched) }
    /// The first form that can't be saved comes to the front.
    var wrong: String? {
        for (i, f) in forms.enumerated() { if let p = f.problem { at = i; return p } }
        return nil
    }

    // MARK: photos

    func shot(_ field: String) -> WalletShot? { shots.first { $0.field == field } }
    func has(_ field: String) -> Bool { row?.photos.contains { $0.field == field } ?? false }

    /// `side`: "photo" or "photo2", where he chose one: the first picture goes there, the next ones where there is room.
    func take(_ new: [WalletShot], side: String? = nil, fromPhotos: Bool = false, seen: WalletCodeSeen? = nil) async {
        WalletModel.shared.touched()
        problem = nil
        guard !new.isEmpty else { return }
        if fromPhotos { self.fromPhotos = true }
        var side = side
        for var s in new {
            s.form = at
            if s.isFile { s.field = free("file") }
            else if let chosen = side { s.field = chosen; side = nil }
            else { s.field = free("photo") }
            shots.removeAll { $0.field == s.field }
            shots.append(s)
        }
        shots.sort { ($0.form, $0.field) < ($1.form, $1.field) }
        if kind == "pass" { await read(shots.filter { s in new.contains { $0.id == s.id } }, seen: seen) }
    }
    func drop(_ s: WalletShot) {
        shots.removeAll { $0.id == s.id }
        if shots.isEmpty { fromPhotos = false; note = nil }
        WalletModel.shared.touched()
    }
    private func free(_ stem: String) -> String {
        func taken(_ n: String) -> Bool { shot(n) != nil || has(n) }
        if !taken(stem) { return stem }
        var n = 2
        while taken(stem + String(n)) { n += 1 }
        return stem + String(n)
    }

    /// The shots of the pass in front
    var here: [WalletShot] { shots.filter { $0.form == at } }

    /// What is on a pass fills the form in; he checks it and saves. More passes get forms of their own.
    private func read(_ new: [WalletShot], seen: WalletCodeSeen?) async {
        reading = true
        let r = await Task.detached(priority: .userInitiated) { WalletReader.look(new, seen: seen) }.value
        reading = false
        // (one of them may have been taken out while it was read)
        guard shots.contains(where: { s in new.contains { $0.id == s.id } }) else { return }
        guard !r.forms.isEmpty else {
            if r.shut { note = "That PDF has a password on it, so it can’t be read. It is kept as it is: fill in the rest below." }
            else if let c = r.code, form["barcode"].isEmpty {
                form.keep(code: c.text, format: c.format)
                note = "Its barcode is kept with the pass. Fill in the rest below."
            } else if !isRead { note = "No pass could be read in it. It is kept: fill in the rest below." }
            return
        }
        if row != nil {
            guard let f = WalletReading.put(r.forms, intoEdited: form) else {
                note = "That is another pass than this one, so nothing was filled in. Add it as a new one."
                return
            }
            form = f
            note = WalletReading.note([f])
            return
        }
        let put = WalletReading.put(r.forms, into: forms, typed: !isRead)
        forms = put.forms
        another += Array(repeating: false, count: forms.count - another.count)
        isRead = true
        // each original to the pass it is of; a PDF of several is in pieces now
        shots.removeAll { s in new.contains { $0.id == s.id } }
        for var s in r.shots {
            s.form = put.at.indices.contains(s.form) ? put.at[s.form] : at
            s.field = free(s.isFile ? "file" : "photo")
            shots.append(s)
        }
        shots.sort { ($0.form, $0.field) < ($1.form, $1.field) }
        at = put.at.first ?? 0
        join()
        note = WalletReading.note(forms)
    }

    // MARK: beside what he has

    /// The pass he has already, which saving this one updates
    var already: WalletRow? { isRead && row == nil && !another[min(at, another.count - 1)] ? WalletReading.same(form, in: WalletModel.shared.rows) : nil }
    func addAnother() { another[min(at, another.count - 1)] = true }

    /// Under the trip it belongs to
    private func join() {
        guard kind == "pass", row == nil else { return }
        for i in forms.indices where forms[i]["trip"].isEmpty {
            if let t = WalletReading.trip(forms[i], in: WalletModel.shared.rows) { forms[i]["trip"] = t }
        }
    }

    /// The names of the passes side by side: who it is for where two have the same.
    func name(_ i: Int) -> String {
        func title(_ f: WalletForm) -> String { f["title"].isEmpty ? f.autoTitle : f["title"] }
        // (the picker can ask for one that has just been saved and gone: that ended the app)
        guard forms.indices.contains(i) else { return "" }
        let t = title(forms[i])
        let who = forms[i]["name"].isEmpty ? forms[i]["seat"] : forms[i]["name"]
        return forms.filter { title($0) == t }.count > 1 && !who.isEmpty ? who : t
    }
    /// One of several isn't wanted.
    func leaveOut() {
        guard forms.count > 1 else { return }
        away(at)
        WalletModel.shared.touched()
        note = nil
    }
    private func away(_ i: Int) {
        forms.remove(at: i)
        another.remove(at: i)
        shots.removeAll { $0.form == i }
        for k in shots.indices where shots[k].form > i { shots[k].form -= 1 }
        at = min(at, forms.count - 1)
    }

    // MARK: saving

    enum Saved: Equatable { case done, sealed([WalletModel.Added]), failed }

    /// All that `save` made new, for an Undo; a pass it brought up to date isn't in it.
    private(set) var added: [WalletModel.Added] = []

    func save() async -> Saved {
        if let w = wrong { problem = w; return .failed }
        let model = WalletModel.shared
        problem = nil
        if let row {
            let changes = form.changes
            if !changes.isEmpty, await !model.edit(row.id, changes) { return failed() }
            for s in shots {
                guard await model.addPhoto(row.id, WalletPicture(field: s.field, type: s.type, bytes: s.bytes)) else { return failed() }
                shots.removeAll { $0.id == s.id }
            }
            return .done
        }
        var sealed: [WalletModel.Added] = []
        at = 0
        while let f = forms.first {
            let mine = shots.filter { $0.form == 0 }
            if let had = already {
                // (newer than what is there, and what is there stays beside it)
                let changes = WalletReading.changes(had, to: f)
                if !changes.isEmpty, await !model.edit(had.id, changes) { return failed() }
                for p in pictures(mine, in: had) {
                    guard await model.addPhoto(had.id, p) else { return failed() }
                }
            } else {
                guard let a = await model.add(kind, f.fields, photos: pictures(mine, in: nil)) else { return failed() }
                added.append(a)
                if case .drop = a { sealed.append(a) }
            }
            // (what is in already isn't added twice when a later one fails)
            if forms.count == 1 { shots = []; break }
            away(0)
        }
        return sealed.isEmpty ? .done : .sealed(sealed)
    }
    /// A pass's are counted anew, since they were counted over all the passes; a card's front and back stay what they are.
    private func pictures(_ mine: [WalletShot], in had: WalletRow?) -> [WalletPicture] {
        var taken = Set(had?.photos.map(\.field) ?? [])
        return mine.map { s in
            let stem = s.isFile ? "file" : "photo"
            var name = kind == "pass" ? stem : s.field, n = 2
            while kind == "pass", taken.contains(name) { name = stem + String(n); n += 1 }
            taken.insert(name)
            return WalletPicture(field: name, type: s.type, bytes: s.bytes)
        }
    }
    private func failed() -> Saved {
        problem = WalletModel.shared.problem ?? "That couldn’t be saved. Try again."
        WalletModel.shared.problem = nil
        return .failed
    }
}
