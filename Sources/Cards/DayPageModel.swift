import SwiftUI
import NexusCore

/// One day's page open here: his words, saved as he types through `dayPageSave` with what they began from, so another device's words are
/// merged in and the evening check-in above them is never touched. The page and the one beside a board share a day's model.
@MainActor @Observable
final class DayPageModel {
    enum State: Equatable { case reading, open, failed(String) }
    let day: String
    private(set) var state: State = .reading
    private(set) var file: DayPageFile?
    private(set) var words = DayPageWords("")
    /// the caret is in the words
    var writing = false
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private weak var store: NexusStore?
    @ObservationIgnored private var going = Task<Void, Never> {}
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var soon: Task<Void, Never>?

    private struct Weak { weak var model: DayPageModel? }
    private static var open: [String: Weak] = [:]
    /// those with words not written yet, held on to until they are: the page opened again still has them
    private static var unsaved: [String: DayPageModel] = [:]

    static func of(_ day: String, _ store: NexusStore) -> DayPageModel {
        let key = store.folder.path + "|" + day
        open = open.filter { $0.value.model != nil }
        if let m = open[key]?.model { return m }
        let m = DayPageModel(day, store)
        open[key] = Weak(model: m)
        return m
    }
    private init(_ day: String, _ store: NexusStore) {
        self.day = day
        self.store = store
        folder = store.folder
    }
    private var key: String { folder.path + "|" + day }

    private func ask(_ command: String, _ args: [(String, JSONValue)]) async throws -> JSONValue {
        let folder = folder
        return try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(command, args, folder: folder) }.value
    }
    private static func words(_ e: Error) -> String { (e as? SharedBackend.Failure)?.description ?? e.localizedDescription }

    // MARK: reading

    func read() async {
        let asked = words.turn
        do {
            guard let got = DayPageFile(try await ask("dayPage", [("day", .string(day))])) else { throw SharedBackend.Failure(description: "The page could not be read.") }
            if file != got { file = got }
            if state == .open { words.take(got.words, asked: asked) } else { words = DayPageWords(got.words); state = .open }
        } catch {
            if state != .open { state = .failed(Self.words(error)) }
        }
    }

    /// Something was written, here or on another device: read again when it may be this day.
    func heard(_ n: Notification) {
        if let touched = n.userInfo?["touched"] as? [String], !touched.contains(where: { $0 == DayPageFile.path(day) || $0 == "journal" }) { return }
        soon?.cancel()
        soon = Task {
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { await read() }
        }
    }

    // MARK: writing

    var text: String {
        get { words.text }
        set {
            guard newValue != words.text else { return }
            words.text = newValue
            Self.unsaved[key] = self
            pause?.cancel()
            pause = Task {
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled { save() }
            }
        }
    }

    /// What is typed goes to the file now, after a save under way.
    func save() {
        pause?.cancel()
        guard state == .open, words.unsaved else { Self.unsaved[key] = nil; return }
        let before = going, hold = BackgroundHold()
        going = Task {
            await before.value
            defer { hold.end() }
            guard let s = words.begin() else { return }
            do {
                let r = try await ask("dayPageSave", [("day", .string(day)), ("words", .string(s.words)), ("was", .string(s.was))])
                words.landed(sent: s.words, now: r["words"]?.string ?? s.words)
                if !words.unsaved { Self.unsaved[key] = nil }
                store?.didWrite(touched: [DayPageFile.path(day)])
            } catch {
                words.failed()
                store?.toast = .init(message: "Your words are still here, but couldn’t be saved: \(Self.words(error))")
            }
        }
    }
}
