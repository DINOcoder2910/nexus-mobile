import SwiftUI
import NexusCore

/// Adding to the Wallet and changing what is there: first what it is, then that kind's few fields, the rest under More, and its photos.
/// It works while the Wallet is locked too: what isn't a pass is sealed until it is opened. An edit goes when the Wallet closes.
struct WalletAddSheet: View {
    /// `found`: what another app shared, filled in to check
    enum Start { case new, edit(String), found(WalletPasses) }
    let start: Start

    @Environment(\.dismiss) private var dismiss
    @State private var draft: WalletDraft?
    @State private var gone = false
    /// (what was found fills the first form only, not the one after "something else instead")
    @State private var began = false
    @State private var asking = false
    /// after the question: another kind, not away
    @State private var another = false
    @State private var saving = false
    @State private var sealed: [WalletModel.Added] = []

    private var model: WalletModel { WalletModel.shared }
    private var editing: Bool { if case .edit = start { return true } else { return false } }

    var body: some View {
        ZStack {
            // apart from the form, not inside its stack: taking the form, its keyboard and both its buttons away at once froze the app
            if sealed.isEmpty { filling } else { WalletSealed(added: sealed) { dismiss() } another: { sealed = [] } }
        }
        .interactiveDismissDisabled(saving || draft?.isTouched == true)
        .alert(editing ? "Close without saving?" : "Close without adding it?", isPresented: $asking) {
            Button("Keep typing", role: .cancel) {}
            Button("Close", role: .destructive) { away() }
        } message: {
            Text("Nothing of what you typed is kept.")
        }
        .task { await begin() }
        .onChange(of: model.state) { was, now in
            // (what is new may stay: it goes in sealed)
            if editing, was == .open, now != .open { WalletTypeBox.empty(); draft = nil; dismiss() }
        }
        .onAppear { WalletCover.shared.appeared() }
        .onDisappear { WalletCover.shared.disappeared() }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
    }

    private var filling: some View {
        NavigationStack {
            page
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { leave(another: false) }.disabled(saving).accessibilityIdentifier("wallet-add-close")
                    }
                    if let draft {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") { save(draft) }.disabled(saving || !draft.canSave).accessibilityIdentifier("wallet-add-save")
                        }
                    }
                }
        }
    }

    private var title: String {
        guard let draft else { return editing ? "Edit" : "Add to the Wallet" }
        return (editing ? "Edit " : "Add ") + Self.named(draft.kind)
    }
    static func named(_ kind: String) -> String {
        switch kind {
        case "pass": return "a travel pass"
        case "id": return "an ID"
        default: return "a " + (WalletKinds.kind(kind)?.label.lowercased() ?? "thing")
        }
    }

    @ViewBuilder private var page: some View {
        if let draft {
            WalletAddForm(draft: draft, another: editing ? nil : { leave(another: true) }).disabled(saving)
        }
        else if editing {
            if gone { ContentUnavailableView("It isn’t open", systemImage: "lock", description: Text("Open the Wallet, then edit it.")).accessibilityIdentifier("wallet-add-gone") }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        else { choices }
    }

    // MARK: what it is

    private static let order = ["pass", "card", "id", "login", "key", "note", "document"]
    private static let words: [String: (icon: String, line: String)] = [
        "pass": ("airplane", "A flight, train, bus, stay or ticket"), "card": ("creditcard", "Number, PIN and both sides"),
        "id": ("person.text.rectangle", "Passport, Aadhaar, driving licence"), "login": ("lock", "For a website or an app"),
        "key": ("key", "For a service or a server"), "note": ("note.text", "Words to keep locked"), "document": ("doc.text", "Insurance, visa, certificate"),
    ]
    private var choices: some View {
        List {
            Section {
                ForEach(Self.order.compactMap { WalletKinds.kind($0) }) { k in
                    Button { draft = WalletDraft(kind: k.id) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: Self.words[k.id]?.icon ?? "plus").font(.system(size: 19)).foregroundStyle(Theme.accent).frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(k.label).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                                Text(Self.words[k.id]?.line ?? "").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("wallet-add-kind-\(k.id)")
                }
            } footer: {
                if !model.isOpen {
                    Text("The Wallet is locked. You can add to it all the same: all but a travel pass is sealed, and shows once you open the Wallet.")
                        .accessibilityIdentifier("wallet-add-locked")
                }
            }
        }
    }

    // MARK: doing

    private func begin() async {
        if case .found(let f) = start, !began { began = true; draft = WalletDraft(found: f); return }
        guard case .edit(let id) = start, draft == nil else { return }
        guard let row = await model.item(id) else { gone = true; return }
        draft = WalletDraft(row)
    }
    private func leave(another: Bool) {
        self.another = another
        if draft?.isTouched == true { asking = true } else { away() }
    }
    private func away() {
        WalletTypeBox.empty()
        draft = nil
        if !another { dismiss() }
    }
    private func save(_ d: WalletDraft) {
        saving = true
        // the keyboard goes first, not together with the form it types into
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task {
            let r = await d.save()
            saving = false
            guard r != .failed else { return }
            WalletTypeBox.empty()
            draft = nil
            if case .sealed(let a) = r { sealed = a } else { dismiss() }
        }
    }
}

/// Added while the Wallet is locked: it can't be shown, so this says where it is, and takes it back.
private struct WalletSealed: View {
    let added: [WalletModel.Added]
    let done: () -> Void
    let another: () -> Void
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock").font(.system(size: 40)).foregroundStyle(Theme.accent)
            Text("It is sealed now and shows once you open the Wallet.")
                .font(.nx(.title3, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.center)
                .accessibilityIdentifier("wallet-add-sealed")
            if let problem { Text(problem).font(.nx(.subheadline)).foregroundStyle(Theme.late).multilineTextAlignment(.center).accessibilityIdentifier("wallet-add-problem") }
            Button { done() } label: { Text("Done").frame(minWidth: 160) }.mainButton().controlSize(.large).accessibilityIdentifier("wallet-add-done")
            HStack(spacing: 12) {
                Button("Add another", action: another).accessibilityIdentifier("wallet-add-another")
                Button("Take it back") { takeBack() }.accessibilityIdentifier("wallet-add-undo")
            }
            .softButton()
            .controlSize(.large)
        }
        .disabled(busy)
        .padding(28)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
    }

    private func takeBack() {
        busy = true
        Task {
            var all = true
            for a in added { all = await WalletModel.shared.undo(a) && all }
            busy = false
            if all { done(); return }
            problem = WalletModel.shared.problem ?? "It couldn’t be taken back. It is in the Wallet once you open it."
            WalletModel.shared.problem = nil
        }
    }
}

/// One kind's form.
private struct WalletAddForm: View {
    @Bindable var draft: WalletDraft
    /// Something else instead; nil while editing
    let another: (() -> Void)?
    @State private var more = false

    private var legs: some View {
        Picker("Pass", selection: $draft.at) {
            ForEach(draft.forms.indices, id: \.self) { i in Text(draft.name(i)).tag(i) }
        }
        .accessibilityIdentifier("wallet-add-legs")
    }

    var body: some View {
        Form {
            if draft.forms.count > 1 {
                Section {
                    if draft.forms.count < 4 { legs.pickerStyle(.segmented).labelsHidden() } else { legs.pickerStyle(.menu) }
                    Button("Leave this one out", role: .destructive) { draft.leaveOut() }.frame(minHeight: 44).accessibilityIdentifier("wallet-add-leave-out")
                } footer: {
                    Text("Each becomes a pass of its own.").accessibilityIdentifier("wallet-add-several")
                }
            }
            if let had = draft.already {
                Section {
                    Button("Add it as another one") { draft.addAnother() }.frame(minHeight: 44).accessibilityIdentifier("wallet-add-as-another")
                } header: {
                    Text("You have this pass already")
                } footer: {
                    Text("Saving puts what is new into “\(had.title)”.").accessibilityIdentifier("wallet-add-already")
                }
            }
            // (a pass fills itself in from its photo, so that comes first)
            if draft.kind == "pass" { WalletAddPhotos(draft: draft) }
            Section {
                ForEach(draft.form.first) { WalletBox(draft: draft, field: $0) }
            } footer: {
                if let h = draft.form.hint { Text(h).foregroundStyle(Theme.soon).accessibilityIdentifier("wallet-add-hint") }
            }
            if draft.kind != "pass" { WalletAddPhotos(draft: draft) }
            Section {
                Button { more.toggle() } label: {
                    HStack {
                        Text("More").foregroundStyle(Kit.ink)
                        Spacer(minLength: 0)
                        if !more, draft.form.moreFilled > 0 { Text("\(draft.form.moreFilled) filled in").foregroundStyle(Kit.muted) }
                        Image(systemName: more ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Kit.muted)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityValue(more ? "Open" : "Closed")
                .accessibilityIdentifier("wallet-add-more")
                if more { ForEach(draft.form.more) { WalletBox(draft: draft, field: $0) } }
            }
            if let another {
                Section { Button("Add something else instead", action: another).frame(minHeight: 44).accessibilityIdentifier("wallet-add-other") }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        // beside Save's effect whatever the page shows, and above the keyboard
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let p = draft.problem {
                Text(p)
                    .font(.nx(.subheadline)).foregroundStyle(Theme.late).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(12).background(Kit.page)
                    .accessibilityIdentifier("wallet-add-problem")
            }
        }
    }
}
