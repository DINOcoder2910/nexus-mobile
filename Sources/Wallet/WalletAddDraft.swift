import SwiftUI
import NexusCore

/// What is being typed into Add or Edit: in memory only, and gone with the sheet. Nothing of it is a draft anywhere else.
@MainActor
@Observable
final class WalletDraft {
    let kind: String
    /// the item being changed
    let row: WalletRow?
    /// one, or one for each flight in a pass's code
    private(set) var forms: [WalletForm]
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
    func take(_ new: [WalletShot], side: String? = nil, fromPhotos: Bool = false) async {
        WalletModel.shared.touched()
        problem = nil
        guard !new.isEmpty else { return }
        if fromPhotos { self.fromPhotos = true }
        var side = side
        for var s in new {
            if s.type == "application/pdf" { s.field = free("file") }
            else if let chosen = side { s.field = chosen; side = nil }
            else { s.field = free("photo") }
            shots.removeAll { $0.field == s.field }
            shots.append(s)
        }
        shots.sort { $0.field < $1.field }
        if kind == "pass" { await read(new) }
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

    /// The code on a pass fills the form in; he checks it and saves.
    private func read(_ new: [WalletShot]) async {
        let pictures = new.filter { $0.type == "image/jpeg" }.map(\.bytes)
        guard !pictures.isEmpty else { return }
        reading = true
        let found = await Task.detached(priority: .userInitiated) { pictures.lazy.compactMap { UIImage(data: $0).flatMap { WalletBarcode.read($0) } }.first }.value
        reading = false
        guard let found else { note = "No barcode was found in it. Fill it in below."; return }
        // (an item he changes is one flight: a code with more doesn't make it several)
        let legs = form.flights(found.text, format: found.format)
        guard !legs.isEmpty, row == nil || legs.count == 1 else {
            form.keep(code: found.text, format: found.format)
            note = "Its barcode is kept with the pass. Fill in the rest below."
            return
        }
        forms = legs
        at = 0
        let more = legs.count > 1 ? "\(legs.count) flights are" : "The flight is"
        note = "\(more) filled in from the barcode. It has no time in it: add when it leaves, check the rest, then save."
    }

    // MARK: saving

    enum Saved { case done, sealed([WalletModel.Added]), failed }

    func save() async -> Saved {
        if let w = wrong { problem = w; return .failed }
        let model = WalletModel.shared
        problem = nil
        if let row {
            let changes = form.changes
            if !changes.isEmpty, await !model.edit(row.id, changes) { return failed() }
            for s in shots {
                guard await model.addPhoto(row.id, s.picture) else { return failed() }
                shots.removeAll { $0.id == s.id }
            }
            return .done
        }
        var sealed: [WalletModel.Added] = []
        while let f = forms.first {
            // the photo goes with the first flight; each has the barcode
            guard let a = await model.add(kind, f.fields, photos: shots.map(\.picture)) else { return failed() }
            if case .drop = a { sealed.append(a) }
            shots = []
            // (what is in already isn't added twice when a later one fails)
            if forms.count == 1 { break }
            forms.removeFirst()
            at = 0
        }
        return sealed.isEmpty ? .done : .sealed(sealed)
    }
    private func failed() -> Saved {
        problem = WalletModel.shared.problem ?? "That couldn’t be saved. Try again."
        WalletModel.shared.problem = nil
        return .failed
    }
}
