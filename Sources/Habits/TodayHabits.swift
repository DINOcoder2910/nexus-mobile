import SwiftUI
import NexusCore

/// Today's habits (the laptop's TodayHabits.tsx, round 6): the habits due today as small rings on Today, each with its name under
/// it, "Habits 2 of 3 today", and Habits › to open the page. One press logs one (a yes/no flips, a count goes up one, a minutes
/// habit is done or not); sleep and study fill by themselves and open Habits. Nothing shows with no habit due today, or on a core
/// too old for the `habits` command. What is ticked is this device's line (`habits/<device>/…`), with Undo on the bar.
@MainActor
@Observable
final class TodayHabitsLibrary {
    static let shared = TodayHabitsLibrary()
    var board: HabitBoard.Board?
    var problem: String?

    private static func device() -> String { Device.isPhone ? "iphone" : "ipad" }

    /// Every file under habits/ and time/ (relative), told to the backend before it reads them: sync, the Habits page or this
    /// app's timers may have written them since.
    static func habitFiles(_ root: URL) -> [String] {
        var out: [String] = ["habits/habits.yaml"]
        let fm = FileManager.default
        for top in ["habits", "time"] {
            let base = root.appendingPathComponent(top, isDirectory: true)
            for d in (try? fm.contentsOfDirectory(atPath: base.path)) ?? [] {
                let dir = base.appendingPathComponent(d, isDirectory: true)
                for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasSuffix(".yaml") {
                    out.append("\(top)/\(d)/\(f)")
                }
            }
        }
        return out
    }

    /// Read the board (a week of days is plenty for today), off the main thread. An old core (no `habits`) leaves it nil.
    func load(_ store: NexusStore) async {
        guard store.snapshot.isDataFolder else { board = nil; return }
        let folder = store.folder
        let touched: [String] = Self.habitFiles(folder)
        do {
            let v: JSONValue = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                SharedBackend.shared.changed(touched)
                return try SharedBackend.shared.call("habits", [("days", .number(7))], folder: folder)
            }.value
            board = HabitBoard.read(v)
        } catch {
            board = nil
        }
    }

    /// One `habitLog` on this device's line; Undo on the bar puts the month's file back.
    func log(_ h: HabitBoard.Habit, _ args: [(String, JSONValue)], words: String, store: NexusStore) {
        let folder = store.folder
        let device: String = Self.device()
        let rel = "habits/\(device)/\(String(store.today.prefix(7))).yaml"
        let url = folder.appendingPathComponent(rel)
        var all: [(String, JSONValue)] = [("id", .string(h.id))]
        all.append(contentsOf: args)
        all.append(("device", .string(device)))
        let sent: [(String, JSONValue)] = all
        Task {
            let before: String? = try? FolderAccess.read(url)
            do {
                _ = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    try SharedBackend.shared.call("habitLog", sent, folder: folder)
                }.value
                let after: String = (try? FolderAccess.read(url)) ?? ""
                store.reload()
                store.didWrite(touched: [rel])
                var change = Change(file: rel, before: before ?? "", after: after, message: words)
                change.created = before == nil
                let same: Bool = after == (before ?? "")
                store.toast = .init(message: words, change: same ? nil : change)
            } catch {
                store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
            }
            await load(store)
        }
    }
}

/// The strip itself, on Today under the shutdown strip.
struct TodayHabitsStrip: View {
    @Environment(NexusStore.self) private var store
    var go: (Screen) -> Void = { _ in }

    var body: some View {
        let due: [HabitBoard.Habit] = TodayHabitsLibrary.shared.board.map { HabitBoard.dueToday($0) } ?? []
        if !due.isEmpty {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "leaf").foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Habits").font(.nx(.headline)).foregroundStyle(Kit.ink)
                    Text(HabitBoard.todayWords(due)).font(.nx(.subheadline)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("today-habits-sum")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(due) { h in one(h) }
                    }
                    .padding(.horizontal, 2)
                }
                Button { go(.habits) } label: {
                    HStack(spacing: 2) {
                        Text("Habits")
                        Image(systemName: "chevron.right").font(.nx(.caption))
                    }
                }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .accessibilityIdentifier("today-habits-open")
            }
            .padding(12)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .contain)
        }
    }

    /// one habit: its ring (a press logs it) and its name under it
    private func one(_ h: HabitBoard.Habit) -> some View {
        VStack(spacing: 4) {
            Button { press(h) } label: { TodayHabitRing(h: h) }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.label(h))
                .accessibilityIdentifier("today-habit-\(h.id)")
            Text(h.avoid ? "Not: \(h.name)" : h.name)
                .font(.nx(.caption2))
                .foregroundStyle(Kit.muted)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: 76)
                .accessibilityIdentifier("today-habit-name-\(h.id)")
        }
    }

    static func label(_ h: HabitBoard.Habit) -> String {
        let words: String = HabitBoard.valueWords(h)
        let opens: String = h.auto ? " (opens Habits)" : ""
        return words.isEmpty ? "\(h.name)\(opens)" : "\(h.name): \(words)\(opens)"
    }

    private func press(_ h: HabitBoard.Habit) {
        switch HabitBoard.todayPress(h) {
        case .setTo(let v):
            let words: String = v == 0 ? "\(h.name): not yet" : "\(h.name): logged"
            TodayHabitsLibrary.shared.log(h, [("set", .number(v))], words: words, store: store)
        case .add(let v):
            TodayHabitsLibrary.shared.log(h, [("add", .number(v))], words: "\(h.name): logged", store: store)
        case .minutes, .sleep, .timers:
            go(.habits)
        }
    }
}

/// A small ring: how full today is, with the count, a tick when kept, or a cross when a habit to stay off slipped.
struct TodayHabitRing: View {
    var h: HabitBoard.Habit

    var body: some View {
        let f: Double = HabitBoard.fraction(h)
        let count: Bool = h.kind == "count" && !h.avoid
        let slipped: Bool = h.avoid && h.value > 0
        // kept is a full green ring, as on Habits (one to avoid is not filled in: the day isn't over)
        let done: Bool = h.kept && !h.avoid
        let mark: String? = h.avoid ? (slipped ? "xmark" : "checkmark") : (h.met ? "checkmark" : nil)
        ZStack {
            Circle().stroke(Kit.line, lineWidth: 3)
            Circle().trim(from: 0, to: CGFloat(f))
                .stroke(slipped ? Theme.late : Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle().fill(Theme.accent).opacity(done ? 1 : 0)
            if count {
                Text("\(Int(h.value.rounded()))").font(.nx(.caption2, .semibold)).foregroundStyle(done ? Kit.onAccent : Kit.ink)
            } else if let mark {
                Image(systemName: mark).font(.nx(.caption2, .bold)).foregroundStyle(done ? Kit.onAccent : slipped ? Theme.late : Theme.accent)
            }
        }
        .frame(width: 30, height: 30)
        .contentShape(Circle())
    }
}
