import SwiftUI
import NexusCore

/// One box of the form: its label over what is typed or picked. A secret the item has already stands as dots with Change.
struct WalletBox: View {
    let draft: WalletDraft
    let field: WalletField
    @State private var shown = false

    private var id: String { "wallet-add-\(field.id)" }
    private var secret: WalletForm.Secret? { draft.form.secrets[field.id] }
    private var type: String { draft.form.type }
    private static let dotted: Set<String> = ["cvv", "pin", "password", "otp"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(field.label).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityHidden(true)
            if secret == .kept { kept }
            else if secret == .emptied { emptied }
            else if field.secret, WalletCover.shared.watched {
                Text("Covered while the screen is recorded or mirrored").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(minHeight: 44)
            } else {
                input
                if secret == .changed { changing }
            }
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 0, trailing: 16))
    }

    // MARK: a secret he has

    private var kept: some View {
        HStack {
            Text("••••••").foregroundStyle(Kit.ink).accessibilityLabel("\(field.label), hidden").accessibilityIdentifier("\(id)-dots")
            Spacer(minLength: 0)
            small("Change", "change") { draft.form.change(field.id) }
        }
        .frame(minHeight: 44)
    }
    private var emptied: some View {
        HStack {
            Text("Goes when you save").foregroundStyle(Kit.muted)
            Spacer(minLength: 0)
            small("Keep it", "keep") { draft.form.keep(field.id) }
        }
        .frame(minHeight: 44)
    }
    private var changing: some View {
        HStack(spacing: 18) {
            small("Keep the old one", "keep") { draft.form.keep(field.id) }
            small("Remove it", "remove") { draft.form.empty(field.id) }
        }
    }
    private func small(_ words: String, _ what: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Text(words).font(.nx(.subheadline, .medium)).frame(minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(words): \(field.label)")
            .accessibilityIdentifier("\(id)-\(what)")
    }

    // MARK: typing and picking

    @ViewBuilder private var input: some View {
        switch field.input {
        case .long: long
        case .choice: choice
        case .zone: zone
        case .day: WalletDayBox(text: draft.box(field.id), label: field.label, id: id, clock: false, first: { firstDay })
        case .moment: WalletDayBox(text: draft.box(field.id), label: field.label, id: id, clock: type != "hotel", first: { firstMoment })
        case .time: WalletTimeBox(text: draft.box(field.id), label: field.label, id: id, first: { firstTime })
        case .number, .month: typed
        case .line: if field.secret { typed } else { line }
        }
    }

    private var line: some View {
        TextField(LocalizedStringKey(field.label), text: draft.box(field.id), prompt: prompt)
            .textInputAutocapitalization(["site", "user"].contains(field.id) ? .never : ["from", "to", "carrier"].contains(field.id) ? .characters : .words)
            .autocorrectionDisabled()
            .textContentType(nil)
            .keyboardType(field.id == "site" ? .URL : field.id == "user" ? .emailAddress : field.id == "lost" ? .phonePad : .default)
            .frame(minHeight: 44)
            .accessibilityIdentifier(id)
    }
    private var prompt: Text? {
        switch field.id {
        case "title": return Text(draft.form.autoTitle)
        case "from": return Text("DEL or Delhi")
        case "to": return Text("HND or Tokyo")
        case "site": return Text("shop.example")
        default: return Text("")
        }
    }

    private var long: some View {
        TextField(LocalizedStringKey(field.label), text: draft.box(field.id), prompt: Text(""), axis: .vertical)
            .lineLimit(field.secret || field.id == "text" ? 2...10 : 1...6)
            .textInputAutocapitalization(field.secret ? .never : .sentences)
            .autocorrectionDisabled(field.secret)
            .keyboardType(field.id == "key" || field.id == "secret" ? .asciiCapable : .default)
            .font(field.secret ? .system(.body, design: .monospaced) : nil)
            .privacySensitive(field.secret)
            .frame(minHeight: 44)
            .accessibilityIdentifier(id)
    }

    @ViewBuilder private var typed: some View {
        let dots = Self.dotted.contains(field.id)
        HStack(spacing: 8) {
            WalletTypeBox(text: draft.box(field.id), draft: draft, field: field.id, label: field.label, id: id,
                          digits: field.input == .number || field.input == .month || field.id == "number" && type == "Aadhaar", dots: dots && !shown)
                .frame(minHeight: 44)
                .privacySensitive()
            if field.id == "number", draft.kind == "card", !draft.form["network"].isEmpty {
                Text(draft.form["network"]).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).fixedSize().accessibilityIdentifier("wallet-add-network-seen")
            }
            if dots {
                Button { shown.toggle() } label: { Image(systemName: shown ? "eye.slash" : "eye").foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(shown ? "Hide \(field.label)" : "Show \(field.label)")
                    .accessibilityIdentifier("\(id)-eye")
            }
        }
        if field.id == "password" {
            small("Make a strong one", "strong") {
                draft.form["password"] = StrongPassword.make()
                shown = true
            }
        }
    }

    private var choice: some View {
        var all = WalletForm.choices(draft.kind, field.id)
        let now = draft.form[field.id]
        if draft.kind == "card" { all.insert(WalletForm.Choice(id: "", label: "Not said"), at: 0) }
        // (written on another device in words of its own)
        if !all.contains(where: { $0.id == now }) { all.append(WalletForm.Choice(id: now, label: now)) }
        return Picker(field.label, selection: draft.box(field.id)) { ForEach(all) { Text($0.label).tag($0.id) } }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(minHeight: 44)
            .padding(.leading, -12)
            .accessibilityLabel(field.label)
            .accessibilityIdentifier(id)
    }

    private var zone: some View {
        let on = draft.form[field.id == "zone_end" && !draft.form["end"].isEmpty ? "end" : "start"]
        return Picker(field.label, selection: draft.box(field.id)) {
            Text("The one this \(Device.name) is in").tag("")
            ForEach(WalletTimes.zones(on: on, keep: draft.form[field.id])) { Text($0.label).tag($0.id) }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .frame(minHeight: 44)
        .padding(.leading, -12)
        .accessibilityLabel(field.label)
        .accessibilityIdentifier(id)
    }

    // MARK: where a picker begins

    private var firstDay: String { field.id == "born" ? "2000-01-01" : Days.iso(Date()) }
    private var firstMoment: String {
        let start = draft.form["start"]
        guard field.id == "end", let day = WalletTimes.day(start) else { return Days.iso(Date()) }
        if type == "hotel" { return Days.add(day, 1) }
        guard WalletTimes.clock(start) != nil, let d = WalletTimes.date(start)?.addingTimeInterval(7200) else { return day }
        return WalletTimes.day(of: d) + "T" + WalletTimes.clock(of: d)
    }
    private var firstTime: String {
        guard field.id == "boards" else { return "15:00" }
        guard WalletTimes.clock(draft.form["start"]) != nil, let d = WalletTimes.date(draft.form["start"]) else { return "12:00" }
        return WalletTimes.clock(of: d.addingTimeInterval(-2700))
    }
}

/// A date, with a time where one belongs: nothing until he adds it. The clock on the wall there, so the picker runs in UTC and no zone
/// moves it.
private struct WalletDayBox: View {
    @Binding var text: String
    let label: String
    let id: String
    let clock: Bool
    let first: () -> String

    var body: some View {
        HStack(spacing: 8) {
            if let day = WalletTimes.day(text) {
                picker(.date) { d in
                    let t = WalletTimes.clock(text)
                    text = WalletTimes.day(of: d) + (t.map { "T" + $0 } ?? "")
                }
                .accessibilityIdentifier("\(id)-day")
                if clock {
                    if WalletTimes.clock(text) != nil {
                        picker(.hourAndMinute) { text = day + "T" + WalletTimes.clock(of: $0) }.accessibilityIdentifier("\(id)-time")
                    } else {
                        WalletBoxButton(words: "Add the time", label: "\(label), add the time", id: "\(id)-time-add") { text = day + "T12:00" }
                    }
                }
                Spacer(minLength: 0)
                WalletBoxClear(label: label, id: "\(id)-clear") { text = "" }
            } else {
                WalletBoxButton(words: "Add the date", label: "\(label), add the date", id: "\(id)-add") { text = first() }
                Spacer(minLength: 0)
            }
        }
        .frame(minHeight: 44)
        .walletWallClock()
    }
    private func picker(_ parts: DatePickerComponents, _ set: @escaping (Date) -> Void) -> some View {
        DatePicker(label, selection: Binding(get: { WalletTimes.date(text) ?? Date() }, set: set), displayedComponents: parts).labelsHidden()
    }
}

private struct WalletTimeBox: View {
    @Binding var text: String
    let label: String
    let id: String
    let first: () -> String

    var body: some View {
        HStack(spacing: 8) {
            if WalletTimes.clock(text) != nil {
                DatePicker(label, selection: Binding(get: { WalletTimes.date(text) ?? Date() }, set: { text = WalletTimes.clock(of: $0) }), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .accessibilityIdentifier("\(id)-time")
                Spacer(minLength: 0)
                WalletBoxClear(label: label, id: "\(id)-clear") { text = "" }
            } else {
                WalletBoxButton(words: "Add the time", label: "\(label), add the time", id: "\(id)-add") { text = first() }
                Spacer(minLength: 0)
            }
        }
        .frame(minHeight: 44)
        .walletWallClock()
    }
}

private struct WalletBoxButton: View {
    let words: String
    let label: String
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(words).frame(minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(.borderless)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }
}
private struct WalletBoxClear: View {
    let label: String
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.borderless)
            .accessibilityLabel("Clear \(label)")
            .accessibilityIdentifier(id)
    }
}

private extension View {
    func walletWallClock() -> some View { environment(\.timeZone, WalletTimes.utc) }
}

/// The box for numbers and secrets, from UIKit: it puts the spaces in as he types with the cursor where it was, and the keyboard neither
/// learns nor suggests anything, nor offers to save it.
struct WalletTypeBox: UIViewRepresentable {
    @Binding var text: String
    let draft: WalletDraft
    let field: String
    let label: String
    let id: String
    let digits: Bool
    let dots: Bool

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: WalletTypeBox
        init(_ p: WalletTypeBox) { parent = p }
        @objc func changed(_ f: UITextField) { parent.text = f.text ?? "" }
        func textFieldShouldReturn(_ f: UITextField) -> Bool { f.resignFirstResponder(); return false }

        func textField(_ f: UITextField, shouldChangeCharactersIn range: NSRange, replacementString new: String) -> Bool {
            let now = f.text ?? ""
            guard let r = Range(range, in: now) else { return true }
            let whole = now.replacingCharacters(in: r, with: new)
            let cursor = now.distance(from: now.startIndex, to: r.lowerBound) + new.count
            let out = parent.draft.form.typed(parent.field, whole, cursor: cursor)
            // (as the system would have it: let it)
            if out.text == whole { return true }
            f.text = out.text
            parent.text = out.text
            if let p = f.position(from: f.beginningOfDocument, offset: out.cursor) { f.selectedTextRange = f.textRange(from: p, to: p) }
            return false
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        f.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedDigitSystemFont(ofSize: 17, weight: .regular))
        f.adjustsFontForContentSizeCategory = true
        f.textColor = Kit.ui.ink
        f.keyboardType = digits ? .numberPad : .asciiCapable
        f.autocorrectionType = .no
        f.autocapitalizationType = field == "number" ? .allCharacters : .none
        f.spellCheckingType = .no
        f.smartQuotesType = .no
        f.smartDashesType = .no
        f.inlinePredictionType = .no
        f.returnKeyType = .done
        // (a code sent once is the one kind the system never offers to keep; with none it guesses a password)
        f.textContentType = Self.unkept
        f.delegate = context.coordinator
        f.accessibilityIdentifier = id
        f.accessibilityLabel = label
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        Self.live.add(f)
        return f
    }
    private static let unkept = UITextContentType.oneTimeCode

    /// The boxes on the screen, for `empty`
    private static let live = NSHashTable<UITextField>.weakObjects()
    /// Before the form goes: the system asks "Save Password?" when a box that was dots leaves with words in it, and would keep a copy
    /// in its own keychain. An empty box asks nothing.
    static func empty() {
        for f in live.allObjects {
            f.delegate = nil
            f.removeTarget(nil, action: nil, for: .allEvents)
            f.text = ""
            f.isSecureTextEntry = false
        }
        live.removeAllObjects()
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.parent = self
        // (emptied on its way out: it stays empty)
        guard f.delegate != nil else { return }
        if f.isSecureTextEntry != dots { f.isSecureTextEntry = dots }
        let board: UIKeyboardType = digits ? .numberPad : .asciiCapable
        if f.keyboardType != board {
            f.keyboardType = board
            f.reloadInputViews()
        }
        if (f.text ?? "") != text { f.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 160, height: 44)
    }
}
