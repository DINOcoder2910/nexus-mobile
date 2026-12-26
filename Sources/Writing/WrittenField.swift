import NexusCore
import SwiftUI

/// The box for words he writes (a note, a reply, a caption, an ask), in the app's text editor: bold, links, and the / menu's dates,
/// tasks and places. It takes a TextField's place wherever the words are a sentence and not a name, a number, a code or a search.
/// At rest it draws the words (WrittenLine), which costs nothing in a long list; a tap makes the editor and gives it the caret and the
/// keyboard. One is open at a time: opening another puts this one back to rest.
///
///     WrittenField(text: $note, placeholder: "One line on it", id: "exam-note") { save() }
///
/// `oneLine: false` for longer words (Return is a new line). `focus` is the caret as a Bool the screen can read and set. In UI tests the
/// box at rest is a button with `id`, and open it is `app.webViews[id]`: `writeWords(_:in:)` (UITests/WrittenWordsUITests.swift) does both.
struct WrittenField: View {
    @Binding var text: String
    var placeholder: String = ""
    var oneLine: Bool = true
    var minHeight: CGFloat = 44
    var size: CGFloat = 16
    /// the kit's box around it, as `.textFieldStyle(.kit)`
    var boxed: Bool = false
    var id: String?
    /// the Return key's word: send, done, go
    var hint: String?
    var staysOpen: Bool = false
    var focus: Binding<Bool>?
    var onSubmit: (() -> Void)?

    @Environment(\.isEnabled) private var enabled
    @State private var me = UUID()
    @State private var typing = false

    init(text: Binding<String>, placeholder: String = "", oneLine: Bool = true, minHeight: CGFloat = 44, size: CGFloat = 16, boxed: Bool = false,
         id: String? = nil, hint: String? = nil, staysOpen: Bool = false, focus: Binding<Bool>? = nil,
         onSubmit: (() -> Void)? = nil) {
        _text = text
        self.placeholder = placeholder; self.oneLine = oneLine; self.minHeight = minHeight; self.size = size; self.boxed = boxed
        self.id = id; self.hint = hint; self.staysOpen = staysOpen; self.focus = focus; self.onSubmit = onSubmit
    }

    private var isOpen: Bool { enabled && WrittenOpenBox.shared.id == me }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isOpen { editor } else { rest }
        }
        .modifier(WrittenBox(on: boxed))
        .onAppear {
            RichEditor.prewarm()
            if focus?.wrappedValue == true { open() }
        }
        .onChange(of: focus?.wrappedValue ?? false) { _, on in
            if on == typing { return }
            if on { open() } else { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        }
        .onDisappear { if WrittenOpenBox.shared.id == me { WrittenOpenBox.shared.id = nil } }
    }

    private func open() {
        guard enabled else { return }
        me = UUID() // (an editor already here that lost the caret is made again with it)
        WrittenOpenBox.shared.id = me
    }

    private var editor: some View {
        // (it stays after the typing ends: the / menu's task box takes the keyboard while it is open and gives its chip back here)
        RichTextField(text: $text, placeholder: placeholder, minHeight: minHeight, size: size, id: id, onFocus: { on in
            typing = on
            if let focus, focus.wrappedValue != on { focus.wrappedValue = on }
        }, oneLine: oneLine, takesFocus: true, hint: hint, staysOpen: staysOpen, onSubmit: onSubmit)
            .id(me)
    }

    private var rest: some View {
        Group {
            if text.isEmpty { Text(placeholder).foregroundStyle(Kit.faint) }
            else if oneLine { WrittenLine(text) }
            else { NoteText(text: text) }
        }
        .font(.system(size: size))
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: oneLine ? size * 1.5 : minHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { open() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(placeholder.isEmpty ? "Write here" : placeholder)
        .accessibilityValue(WrittenLine.plain(text))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityIdentifier(id ?? "")
    }
}

/// Which WrittenField has the editor.
@MainActor @Observable
final class WrittenOpenBox {
    static let shared = WrittenOpenBox()
    var id: UUID?
}

private struct WrittenBox: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            // (KitFieldStyle's look)
            content.padding(.horizontal, 12).padding(.vertical, 8)
                .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line).allowsHitTesting(false) }
        } else { content }
    }
}

extension View {
    /// Asks for a line of his words in a small sheet: what an `.alert` with a TextField is for a name (an alert can't hold the editor).
    /// Return or the button saves; the sheet closes itself.
    func writtenAsk(_ title: String, isPresented: Binding<Bool>, text: Binding<String>, placeholder: String, id: String, message: String = "",
                    save: String, saveId: String, onSave: @escaping () -> Void) -> some View {
        sheet(isPresented: isPresented) {
            WrittenAskSheet(title: title, text: text, placeholder: placeholder, id: id, message: message, save: save, saveId: saveId) {
                onSave()
                isPresented.wrappedValue = false
            } cancel: { isPresented.wrappedValue = false }
        }
    }
}

private struct WrittenAskSheet: View {
    let title: String
    @Binding var text: String
    let placeholder: String
    let id: String
    let message: String
    let save: String
    let saveId: String
    let done: () -> Void
    let cancel: () -> Void
    @State private var focused = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    WrittenField(text: $text, placeholder: placeholder, boxed: true, id: id, focus: $focused, onSubmit: done)
                    if !message.isEmpty { Text(message).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                .padding(16)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
                ToolbarItem(placement: .confirmationAction) { Button(save, action: done).accessibilityIdentifier(saveId) }
            }
        }
        .presentationDetents([.medium])
    }
}
