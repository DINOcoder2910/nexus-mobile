import SwiftUI
import NexusCore

/// The bar that says what just changed, with Undo (and "Tick it" when the last subtask of a task was ticked). It goes after a few seconds.
struct UndoBar: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        if let toast = store.toast {
            HStack(spacing: 14) {
                Text(toast.offerParent.flatMap { store.task($0) }.map { "All subtasks done. Tick “\($0.text)” too?" } ?? toast.message)
                    .lineLimit(2)
                    .accessibilityIdentifier("undo-bar-words")
                Spacer(minLength: 8)
                if toast.offerParent != nil {
                    Button("Tick it") { store.tickOfferedParent() }.fontWeight(.semibold)
                }
                if let a = toast.action {
                    Button(a.label) { store.toast = nil; a.run() }.fontWeight(.semibold).accessibilityIdentifier(a.testId)
                }
                if let a = toast.also {
                    Button(a.label) { store.toast = nil; a.run() }.fontWeight(.semibold).accessibilityIdentifier(a.testId)
                }
                if toast.change != nil {
                    Button("Undo") { store.undo() }.fontWeight(.semibold)
                }
                Button { store.toast = nil } label: { Image(systemName: "xmark").imageScale(.small) }.accessibilityLabel("Dismiss")
                    .foregroundStyle(.secondary)
            }
            .font(.nx(.callout))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
            .glassLayer(RoundedRectangle(cornerRadius: 14), solid: Material.regularMaterial)
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .padding(.bottom, 18)
            .padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: toast.id) {
                // UI checks (-NexusTestSlowToast) keep it 12 s: a simulator on CI can take longer than 5 s to reach Undo (train 3);
                // a toast with something to press stays longer (the laptop's Log it: 9 s)
                let waits: Bool = toast.offerParent != nil || toast.action != nil
                // `-NexusTestLongToast` 30 s, for a step that looks at more than Undo first (EconTests, train 19)
                let asked = ProcessInfo.processInfo.arguments
                let secs = asked.contains("-NexusTestLongToast") ? 30 : asked.contains("-NexusTestSlowToast") ? 12 : (waits ? 9 : 5)
                // a bar that goes away leaves the toast to the others: the task panel's bar, as the panel closes, is cancelled, and
                // `try?` let it clear at once what had just been put up (train 4 run 11: a school mail From's words never showed;
                // an edit's Undo went with the panel too)
                do { try await Task.sleep(for: .seconds(secs)) } catch { return }
                if store.toast?.id == toast.id { withAnimation { store.toast = nil } }
            }
        }
    }
}

/// The Undo bar as the window shows it. It and AboveUndoBar read the toast themselves: read in the window's own body, every bar that
/// came or went made the whole window again, and a ⋯ menu's open submenu closed under his finger (Colour, PR 168 run 9).
struct SlidingUndoBar: View {
    @Environment(NexusStore.self) private var store
    var body: some View {
        // (on the iPad it stands over a page's own foot: in the Inbox it lay on File it after every task filed)
        ZStack(alignment: .bottom) { if store.sheetBars == 0 { UndoBar().padding(.bottom, !Device.isPhone && KeyboardWatch.shared.ownFoot ? 56 : 0) } }
            .animation(.snappy, value: store.toast)
    }
}

/// The Undo bar at a sheet's foot, in place of the window's: on the iPad a sheet leaves the window's foot in view, so the same words
/// showed on the sheet and again behind it. `covered`: another sheet, with a bar of its own, is over this one.
struct SheetUndoBar: ViewModifier {
    var covered = false
    /// not a sheet but a column beside the page (an opened task): the window's bar is in view there and stays
    var beside = false
    @Environment(NexusStore.self) private var store
    @ViewBuilder func body(content: Content) -> some View {
        if beside { content } else {
            content
                .safeAreaInset(edge: .bottom) { ZStack(alignment: .bottom) { if !covered { UndoBar() } }.animation(.snappy, value: store.toast) }
                .modifier(OwnsUndoBar())
        }
    }
}

/// A sheet that draws its own Undo bar says so here, so the window's doesn't show the same words behind it.
struct OwnsUndoBar: ViewModifier {
    @Environment(NexusStore.self) private var store
    func body(content: Content) -> some View {
        content.onAppear { store.sheetBars += 1 }.onDisappear { store.sheetBars = max(0, store.sheetBars - 1) }
    }
}

/// What stands at the window's foot (feedback, the running timer, the iPhone's +) moves up while the Undo bar shows.
struct AboveUndoBar: ViewModifier {
    let rest: CGFloat
    let lifted: CGFloat
    @Environment(NexusStore.self) private var store
    func body(content: Content) -> some View {
        content.padding(.bottom, store.toast == nil ? rest : lifted).animation(.snappy, value: store.toast == nil)
    }
}
