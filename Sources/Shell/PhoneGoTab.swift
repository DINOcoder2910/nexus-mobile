import SwiftUI

/// The iPhone's Go tab (Dec 10 2026, "the iPhone app is in shambles, so many menus"): in place of More's long sidebar list, what is
/// going on (where the phone stands with the hub, a practice still running, What's new after an update) over the launch grid
/// (Sources/Screens/PhoneLauncher.swift), whose big buttons capture, add, say and find, and whose tiles open every place.
/// Subjects and notebooks are on the Subjects tab. `open` shows a screen (RootView picks the tab or pushes it on Go).
struct PhoneGoTab: View {
    let open: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if sync.chip.tone != .hidden || !RunningNow.shared.runs.isEmpty || !WhatsNew.shared.unseen.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        // a tap opens Settings › Sync (a link on this tab's stack)
                        SyncChipView()
                        RunningNowRows(selection: Binding(get: { nil }, set: { if let s = $0 { open(s) } }))
                            .buttonStyle(.plain)
                        WhatsNewRow()
                    }
                }
                // Today and the Calendar are tabs of their own: no tile repeats them (Study's tile stays: it opens the Study tab,
                // and the phone tests reach Study through it)
                PhoneLauncherGrid(open: open, skip: ["today", "calendar"])
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .background(Kit.page)
        .navigationTitle("Go")
        .refreshable { store.reload() }
        // what More's list read with the folder: the decks (Study's count), the Spanish and English workstreams (Study's links)
        .task(id: store.snapshot.loadedAt) { await StudyLibrary.shared.refreshSoon(store) }
        .task(id: store.snapshot.loadedAt) { SpanishLibrary.shared.refreshIfChanged(store) }
        .task(id: store.snapshot.loadedAt) { EnglishLibrary.shared.refreshIfChanged(store) }
        // the Claude tile's count: what today's brief says needs you
        .task(id: store.snapshot.loadedAt) { await ClaudeNow.shared.ensure(store) }
    }
}
