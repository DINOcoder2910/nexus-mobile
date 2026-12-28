import SwiftUI
import NexusCore

/// Where an opened task shows (his pick, Dec 20 2026; the laptop's nexus `desktop/src/parts/TaskLine/open.ts`): beside the screen
/// (the side panel, the default), in the list under its own row, over the page (a sheet), or full screen. One switch, "Open as", at
/// the top of the opened task changes it, and this device remembers it (UserDefaults `taskOpen`, as the laptop keeps `taskOpen` in
/// its own prefs.json). The iPhone and a narrow iPad window have no room beside the screen: there the side panel opens over the page.
enum TaskOpenAs: String, CaseIterable, Identifiable {
    case inline, side, overlay, page
    var id: String { rawValue }

    static let key = "taskOpen"

    var label: String {
        switch self {
        case .inline: return "In the list"
        case .side: return "Side panel"
        case .overlay: return "Over the page"
        case .page: return "Full screen"
        }
    }
    var icon: String {
        switch self {
        case .inline: return "list.bullet.below.rectangle"
        case .side: return "sidebar.right"
        case .overlay: return "rectangle.on.rectangle"
        case .page: return "arrow.up.left.and.arrow.down.right"
        }
    }

    /// what this device keeps (the side panel until he picks another)
    static var saved: TaskOpenAs { UserDefaults.standard.string(forKey: key).flatMap(TaskOpenAs.init(rawValue:)) ?? .side }
    static var picked: Bool { UserDefaults.standard.string(forKey: key) != nil }
    static func save(_ v: TaskOpenAs) { UserDefaults.standard.set(v.rawValue, forKey: key) }

    /// the choices the switch offers here: no side panel on the iPhone
    static var offered: [TaskOpenAs] { Device.isPhone ? [.inline, .overlay, .page] : allCases }

    /// where `store.open` shows a task in this mode: in the list only a row's own tap can open it there (a toast's Open, a link or
    /// the one box have no row), so those open beside the screen instead
    func shown(roomBeside: Bool) -> TaskOpenAs {
        switch self {
        case .inline, .side: return roomBeside && !Device.isPhone ? .side : .overlay
        default: return self
        }
    }
}

extension NexusStore {
    /// A row was tapped: in the list, the task opens (or folds) under it; elsewhere `open` shows it where he chose.
    func openFromRow(_ t: NexusTask) {
        if taskOpenAs == .inline {
            withAnimation(Kit.spring) { inlineTaskId = inlineTaskId == t.id ? nil : t.id }
        } else {
            open(t)
        }
    }

    /// The opened task's Open as switch: kept, and the task moves there now (a sheet closes first, then the new place opens).
    func setTaskOpen(_ m: TaskOpenAs, keeping id: String) {
        guard m != taskOpenAs else { return }
        TaskOpenAs.save(m)
        let wasShown = openTaskId != nil
        withAnimation(Kit.spring) { taskOpenAs = m }
        if m == .inline {
            openTaskId = nil
            withAnimation(Kit.spring) { inlineTaskId = id }
            return
        }
        inlineTaskId = nil
        if wasShown { openTaskId = nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasShown ? 0.45 : 0.05)) { [weak self] in self?.openTaskId = id }
    }
}

/// A redrawn screen (Panes) shows the opened task in its own side column, not beside the whole page (the laptop's `useTaskColumn`). Of
/// two such screens side by side it is the one he used last.
extension NexusStore {
    /// there is a place at the side for the opened task: beside the page, or a screen's own column
    var sideRoom: Bool { roomBeside || !taskColumns.isEmpty }

    /// the screen takes the opened task (it came up, or he opens a row in it)
    func takeTaskColumn(_ me: UUID) {
        if taskColumns.last != me { taskColumns = taskColumns.filter { $0 != me } + [me] }
    }

    /// It went away: the task shows beside the page again. Where there is no room it closes, or a sheet would come up over the next place.
    func leaveTaskColumn(_ me: UUID) {
        guard taskColumns.contains(me) else { return }
        taskColumns.removeAll { $0 == me }
        if openTaskId != nil, !sideRoom, taskOpenAs.shown(roomBeside: true) == .side { openTaskId = nil }
    }

    /// what this screen's column shows now
    func taskInColumn(_ me: UUID) -> String? {
        taskColumns.last == me && taskOpenAs.shown(roomBeside: true) == .side ? openTaskId : nil
    }
}

/// The screen's part of it: on the iPad, wide enough for more than one column, while it is up.
struct TakesTaskColumn: ViewModifier {
    let me: UUID
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var up = false

    func body(content: Content) -> some View {
        content
            .onAppear { up = true }
            .onDisappear { up = false; store.leaveTaskColumn(me) }
            .onChange(of: up && !Device.isPhone && size != .compact, initial: true) { _, on in
                if on { store.takeTaskColumn(me) } else { store.taskColumns.removeAll { $0 == me } }
            }
    }
}

/// The Open as switch: four small buttons (three on the iPhone) at the top of the opened task.
struct OpenAsSwitch: View {
    @Environment(NexusStore.self) private var store
    let taskId: String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TaskOpenAs.offered) { m in
                let on = store.taskOpenAs == m || (Device.isPhone && m == .overlay && store.taskOpenAs == .side)
                Button { store.setTaskOpen(m, keeping: taskId) } label: {
                    Image(systemName: m.icon).font(.system(size: 13, weight: .medium))
                        .foregroundStyle(on ? Kit.ink : Kit.faint)
                        .frame(width: 30, height: 26)
                        .background(on ? Kit.page : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .shadow(color: on ? .black.opacity(0.08) : .clear, radius: 1, y: 0.5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open as: \(m.label)")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("open-as-\(m.rawValue)")
            }
        }
        .padding(2)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("open-as")
    }
}

/// The window's opened task over the page (a sheet) or full screen, as Open as says (App.swift; its own modifier, so the window's
/// long chain of modifiers doesn't grow).
struct TaskOverPage: ViewModifier {
    @Environment(NexusStore.self) private var store

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: shown(.overlay)) {
                if let id = store.openTaskId { TaskDetailView(taskId: id, place: .overlay).id(id) }
            }
            .fullScreenCover(isPresented: shown(.page)) {
                if let id = store.openTaskId { TaskDetailView(taskId: id, place: .page).id(id) }
            }
    }

    /// the opened task shows as `m` here (beside the screen when there is room, else over the page)
    private func shown(_ m: TaskOpenAs) -> Binding<Bool> {
        Binding(get: { store.openTaskId != nil && store.taskOpenAs.shown(roomBeside: store.sideRoom) == m },
                set: { if !$0, store.taskOpenAs.shown(roomBeside: store.sideRoom) == m { store.openTaskId = nil } })
    }
}

/// The side panel: the opened task beside the screen, on the iPad when there is room (the laptop's TaskPanel as-side). Its own
/// view, so the store is read in a body that is watched (one read in the split view's detail closure woke nothing, Dec 2).
struct TaskBeside: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    /// the room the screen has: under 760 points there is none beside it
    var width: CGFloat

    var body: some View {
        let room = size != .compact && width >= 760
        HStack(spacing: 0) {
            if let id = store.openTaskId, store.taskColumns.isEmpty, store.taskOpenAs.shown(roomBeside: room) == .side { panel(id) }
        }
        .animation(Kit.spring, value: store.openTaskId == nil || !store.taskColumns.isEmpty)
        // the window's sheet opens a task over the page instead when there is no room here (App.swift)
        .onChange(of: room, initial: true) { _, now in if store.roomBeside != now { store.roomBeside = now } }
    }

    private func panel(_ id: String) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(Kit.line).frame(width: 1)
            TaskDetailView(taskId: id, onClose: { store.openTaskId = nil }, place: .side)
                .id(id)
                .frame(width: min(440, max(360, width * 0.36)))
        }
        .transition(.move(edge: .trailing).combined(with: .opacity))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task-side")
    }
}
