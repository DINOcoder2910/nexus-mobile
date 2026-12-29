import NexusCore
import SwiftUI

/// The words Builds says.
enum BuildWords {
    static func first(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }

    /// "change", "changes"
    static func word(_ n: Int, _ one: String) -> String { n == 1 ? one : one + "s" }
    /// "3 changes"
    static func many(_ n: Int, _ one: String) -> String { "\(n) \(word(n, one))" }

    /// First names, each once.
    static func names(_ all: [String]) -> String {
        var out: [String] = []
        for n in all.map(first) where !out.contains(n) { out.append(n) }
        return ClientWords.names(out)
    }

    /// Their words with no stop at the end, so a sentence can go on or close.
    static func open(_ s: String) -> String {
        var t = Substring(s.trimmingCharacters(in: .whitespacesAndNewlines))
        while t.last == "." { t = t.dropLast() }
        return String(t)
    }

    /// The same inside a sentence: "One tap" and "A page" lose their capital, "PDF" and "I" keep it.
    static func inside(_ s: String) -> String {
        let t = open(s)
        let start = Array(t.prefix(2))
        guard start.count == 2, start[0].isUppercase, start[1].isLowercase || (start[0] == "A" && start[1] == " ") else { return t }
        return t.prefix(1).lowercased() + t.dropFirst()
    }

    /// The day in a line of words: "today", "yesterday", "21 Dec"
    static func day(_ d: Date?) -> String {
        guard let d else { return "" }
        if Calendar.current.isDateInToday(d) { return "today" }
        if Calendar.current.isDateInYesterday(d) { return "yesterday" }
        return d.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// One change's code, to open by.
struct ClientCodeAt: Hashable {
    var person: String
    var key: String
    var change: String
}

/// What a client's co-developers built, read for one page and the pages it opens. What was new when it was read keeps its mark until he
/// leaves the page, though it counts as looked at.
@MainActor
@Observable
final class ClientBuildsModel {
    let client: String
    /// only theirs
    let person: String?
    private(set) var builds: ClientBuilds?
    /// the client is no longer there
    private(set) var gone = false
    /// starting notices he said OK to, away at once
    private(set) var told: Set<String> = []
    private var fresh: Set<String> = []

    @ObservationIgnored private var version: Int?
    @ObservationIgnored private var round = 0

    init(client: String, person: String?) {
        self.client = client
        self.person = person
    }

    /// Reads every round, away from the main thread. Each open page asks; one version of the library is read once.
    func load(_ store: NexusStore, version now: Int) async {
        guard version != now else { return }
        version = now
        round += 1
        let mine = round
        let data = store.folder
        let c = client
        let got = await Task.detached(priority: .userInitiated) { Clients.builds(of: c, in: data) }.value
        // a later read has begun: that one's answer counts
        guard mine == round else { return }
        // the folder can't be read just now: what he has open stays
        if got == nil, ClientsLibrary.shared.problem != nil { return }
        for b in got?.features.flatMap(\.builds) ?? [] where b.unread && !b.unasked && !b.starting { fresh.insert(Self.mark(b)) }
        builds = got
        gone = got == nil
    }

    private static func mark(_ b: ClientBuild) -> String { "\(b.id)@\(b.newest)" }

    func isNew(_ b: ClientBuild) -> Bool { fresh.contains(Self.mark(b)) }

    /// The features, those with something new first.
    var features: [ClientBuildFeature] {
        var new: [ClientBuildFeature] = []
        var rest: [ClientBuildFeature] = []
        for var f in builds?.features ?? [] {
            if let person { f.builds = f.builds.filter { $0.person == person } }
            guard !f.builds.isEmpty else { continue }
            if f.builds.contains(where: { isNew($0) }) { new.append(f) } else { rest.append(f) }
        }
        return new + rest
    }

    /// A feature by its own id, the feature list's, or the key of a build in it.
    func feature(_ id: String?) -> ClientBuildFeature? {
        guard let id else { return nil }
        return features.first { f in f.id == id || f.feature == id || f.builds.contains { $0.key == id } }
    }

    func build(_ at: ClientCodeAt) -> ClientBuild? { builds?[at.person, at.key] }

    /// What someone has just said they are starting.
    var starting: [ClientBuild] {
        let all = builds?.features.flatMap(\.builds) ?? []
        return all.filter { b in b.starting && b.unread && !b.unasked && (person == nil || b.person == person) && !told.contains(b.id + b.newest) }
    }

    /// What there is to mark once this feature is on his screen (what someone starts has its own OK).
    func toLook(_ f: ClientBuildFeature) -> [ClientBuild] { f.builds.filter { $0.unread && !$0.unasked && !$0.starting } }

    func ok(_ b: ClientBuild, _ store: NexusStore) async {
        told.insert(b.id + b.newest)
        do {
            try await ClientsLibrary.shared.markBuildsRead([b], store)
        } catch {
            told.remove(b.id + b.newest)
            store.toast = .init(message: "That couldn't be kept: \(error.localizedDescription)")
        }
    }
}

/// Reads the builds when the page shows, and again when the clients were read again. On every page of Builds: a page under another
/// one doesn't hear it.
struct ReadsBuilds: ViewModifier {
    let model: ClientBuildsModel
    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared

    func body(content: Content) -> some View {
        content.task(id: lib.version) { await model.load(store, version: lib.version) }
    }
}
