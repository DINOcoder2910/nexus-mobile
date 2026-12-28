import NexusCore
import SwiftUI

/// What the Habits page shows and does, through the laptop's backend (`habits`, `habitLog`, `habitSkip`, `habitSave`, `habitRemove`,
/// `sleepLog`, `sleepImport`). A ring answers a press at once and the file follows; a read asked for before a press never puts the
/// old value back. Every change has Undo on the bar.
@MainActor
@Observable
final class HabitsModel {
    var board: HabitBoard.Board?
    /// why the page has nothing to show
    var problem: String?
    var healthWords: String?
    var reading = false
    /// the logs on their way, and the last read asked for
    private var busy = 0
    private var turn = 0

    private static var device: String { Device.isPhone ? "iphone" : "ipad" }
    private static let listFile = "habits/habits.yaml"
    private func logFile(_ store: NexusStore) -> String { "habits/\(Self.device)/\(String(store.today.prefix(7))).yaml" }

    static func words(_ error: Error) -> String { (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }

    func load(_ store: NexusStore) async {
        turn += 1
        let mine = turn
        let folder = store.folder
        let touched: [String] = TodayHabitsLibrary.habitFiles(folder)
        do {
            let v: JSONValue = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                SharedBackend.shared.changed(touched)
                return try SharedBackend.shared.call("habits", [("days", .number(Double(HabitWeeks.count * 7)))], folder: folder)
            }.value
            guard mine == turn, busy == 0 else { return }
            board = HabitBoard.read(v)
            problem = nil
        } catch {
            if mine == turn { problem = Self.words(error) }
        }
    }

    /// One command on this device's line; false, with the reason on the bar, when it didn't work. `touched`: the files it wrote,
    /// nil when it may be others too.
    private func send(_ cmd: String, _ args: [(String, JSONValue)], touched: [String]?, _ store: NexusStore) async -> Bool {
        let folder = store.folder
        var all: [(String, JSONValue)] = args
        all.append(("device", .string(Self.device)))
        let sent: [(String, JSONValue)] = all
        do {
            _ = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                try SharedBackend.shared.call(cmd, sent, folder: folder)
            }.value
            store.reload()
            store.didWrite(touched: touched)
            return true
        } catch {
            store.toast = .init(message: "Couldn't save that: \(Self.words(error))")
            return false
        }
    }

    private func say(_ words: String, _ store: NexusStore, undo: @escaping @MainActor () -> Void) {
        store.toast = NexusStore.Toast(message: words, action: NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action", run: undo))
    }

    // MARK: a habit's day

    /// Log a habit: `set` it to a value, or `add` to it. `quiet` is Undo's own.
    func log(_ h: HabitBoard.Habit, set: Double? = nil, add: Double = 0, quiet: Bool = false, _ store: NexusStore) {
        let was: Double = h.value
        busy += 1
        board = board.map { HabitBoard.pressed($0, id: h.id, set: set, add: add) }
        var args: [(String, JSONValue)] = [("id", .string(h.id))]
        if let set { args.append(("set", .number(set))) } else { args.append(("add", .number(add))) }
        let sent = args
        Task {
            let ok = await send("habitLog", sent, touched: [logFile(store)], store)
            busy -= 1
            if ok && !quiet {
                say(HabitBoard.logged(h, set: set, add: add), store) { [weak self] in self?.log(h, set: was, quiet: true, store) }
            }
            if busy == 0 { await load(store) }
        }
    }

    func rest(_ h: HabitBoard.Habit, _ on: Bool, quiet: Bool = false, _ store: NexusStore) {
        Task {
            let ok = await send("habitSkip", [("id", .string(h.id)), ("skip", .bool(on))], touched: nil, store)
            await load(store)
            guard ok, !quiet else { return }
            say(on ? "\(h.name): rest day, the streak holds" : "\(h.name): back on today", store) { [weak self] in self?.rest(h, !on, quiet: true, store) }
        }
    }

    // MARK: the list

    func putAway(_ h: HabitBoard.Habit, _ store: NexusStore) {
        Task {
            let ok = await send("habitRemove", [("id", .string(h.id))], touched: [Self.listFile], store)
            await load(store)
            guard ok else { return }
            say("Put away \(h.name)", store) { [weak self] in self?.bringBack(h.id, store) }
        }
    }

    func bringBack(_ id: String, _ store: NexusStore) { save([[("id", .string(id)), ("off", .string(""))]], nil, store) }

    /// Add or change habits, one after another; `words` on the bar when it is done.
    func save(_ habits: [[(String, JSONValue)]], _ words: String?, _ store: NexusStore) {
        Task { _ = await saved(habits, words, store) }
    }

    /// The same, for a form that closes only once it worked.
    func saved(_ habits: [[(String, JSONValue)]], _ words: String?, _ store: NexusStore) async -> Bool {
        var ok = true
        for h in habits where ok {
            ok = await send("habitSave", [("habit", .object(h))], touched: [Self.listFile], store)
        }
        await load(store)
        if ok, let words { store.toast = .init(message: words) }
        return ok
    }

    // MARK: sleep

    /// The night that ended this morning, typed in; Undo puts back the one typed before it, or none.
    func logSleep(bed: String, wake: String, _ store: NexusStore) {
        guard let args = HabitBoard.sleepArgs(bed: bed, wake: wake) else {
            store.toast = .init(message: "Going to bed and waking up need two different times.")
            return
        }
        var was: [(String, JSONValue)] = [("min", .number(0))]
        if let n = board?.nights.last, let min = n.sleepMin, !n.fromHealth {
            was = [("min", .number(min))]
            if let b = n.bed { was.append(("bed", .string(b))) }
            if let w = n.wake { was.append(("wake", .string(w))) }
        }
        let back = was
        Task {
            let ok = await send("sleepLog", args, touched: [logFile(store)], store)
            await load(store)
            guard ok else { return }
            say("Last night logged", store) { [weak self] in
                Task {
                    guard let self else { return }
                    _ = await self.send("sleepLog", back, touched: [self.logFile(store)], store)
                    await self.load(store)
                }
            }
        }
    }

    /// The Apple Watch's nights, from Apple Health; `quiet` when the page asks by itself.
    func readHealth(quiet: Bool, _ store: NexusStore) async {
        reading = true
        defer { reading = false }
        do {
            let got = try await HealthSleep.read(days: 14)
            if got.isEmpty {
                if !quiet { healthWords = "No sleep in Apple Health for the last two weeks. In the Health app, check that Nexus may read Sleep (your profile › Apps › Nexus)." }
                return
            }
            let rows: [JSONValue] = got.map { n in
                .object([("day", .string(n.day)), ("bed", .string(n.bed)), ("wake", .string(n.wake)), ("min", .number(Double(n.minutes))), ("from", .string("health"))])
            }
            let ok = await send("sleepImport", [("nights", .array(rows))], touched: nil, store)
            if ok { healthWords = "\(got.count) night\(got.count == 1 ? "" : "s") from Apple Health." }
            await load(store)
        } catch {
            if !quiet { healthWords = HealthSleep.words(error) }
        }
    }
}
