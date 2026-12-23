import SwiftUI
import NexusCore

/// The pages he was on, kept on this device only (Dec 23 2026): one small file in the app's own support folder, never in the data
/// folder, so it doesn't sync and isn't backed up. The newest 1500 pages stay (NexusCore WebHistory.most). The Browser has no private
/// tabs; if it gets them, their pages must not reach `saw`.
@MainActor @Observable
final class BrowserHistory {
    static let shared = BrowserHistory()
    private(set) var visits: [WebHistory.Visit] = []
    /// the page each tab was last seen on: showing a tab again is not a new visit
    @ObservationIgnored private var lastSeen: [ObjectIdentifier: String] = [:]
    /// the pages whose space he picked himself (a space the app chose by the timetable says nothing about the page)
    @ObservationIgnored private var chosen: [PickedSpace] = []
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var writing: Task<Void, Never>?

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("browser", isDirectory: true)
        file = dir.appendingPathComponent(BrowserModel.test ? "history-test.json" : "history.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if BrowserModel.test {
            visits = ProcessInfo.processInfo.arguments.contains("-NexusTestWebHistory") ? TestHooks.webHistory() : []
        } else if let d = try? Data(contentsOf: file) {
            visits = (try? JSONDecoder().decode([WebHistory.Visit].self, from: d)) ?? []
        }
    }

    func saw(_ model: BrowserModel) {
        let id = ObjectIdentifier(model), key = WebCarry.pageKey(model.address)
        let again = lastSeen[id] == key
        // (a page that names itself late, or changes its title, is still the visit it was)
        if again, visits.first(where: { WebCarry.pageKey($0.url) == key })?.title != "" { return }
        lastSeen[id] = key
        set(WebHistory.saw(visits, url: model.address, title: model.title, at: Int64(Date().timeIntervalSince1970 * 1000)))
    }

    /// Takes pages out and gives them back, for Undo.
    func remove(_ gone: [WebHistory.Visit]) {
        let ids = Set(gone.map(\.id))
        set(visits.filter { !ids.contains($0.id) })
    }
    func putBack(_ gone: [WebHistory.Visit]) { set(WebHistory.restored(visits, gone)) }

    private func set(_ v: [WebHistory.Visit]) {
        guard v != visits else { return }
        visits = v
        let to = file, before = writing
        writing = Task.detached(priority: .utility) {
            // (one after the other, so an older list never lands last)
            await before?.value
            guard let d = try? JSONEncoder().encode(v) else { return }
            try? d.write(to: to, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var u = to
            var r = URLResourceValues()
            r.isExcludedFromBackup = true
            try? u.setResourceValues(r)
        }
    }

    // MARK: the pages open in a space he picked

    private struct PickedSpace {
        weak var model: BrowserModel?
        /// the space the tab's page was opened from; nil until one is
        var space: String?
    }
    /// he tapped a space on this tab's start page
    func pick(_ model: BrowserModel) {
        if picked(model) { return }
        chosen.removeAll { $0.model == nil }
        chosen.append(PickedSpace(model: model))
    }
    func picked(_ model: BrowserModel) -> Bool { chosen.contains { $0.model === model } }
    /// a page opened from the start page: it is in the space shown there, if he picked it
    func opened(_ model: BrowserModel) {
        if let i = chosen.firstIndex(where: { $0.model === model }) { chosen[i].space = model.space }
    }
    var openTabs: [WebCarry.Tab] {
        chosen.compactMap { p in
            guard let m = p.model, !m.address.isEmpty, let sp = p.space, !sp.isEmpty else { return nil }
            return WebCarry.Tab(url: m.address, title: m.title, space: sp)
        }
    }
}

/// Keeps the page in view once it has loaded: a page that failed, or was left at once, isn't one he was on.
struct RecordsVisits: ViewModifier {
    let model: BrowserModel
    /// the page behind the start page when that was shown
    @State private var behind: String?

    func body(content: Content) -> some View {
        let settled = !model.showStart && model.progress >= 1
        content.task(id: "\(settled)|\(model.address)|\(model.title)") {
            guard settled, !model.address.isEmpty else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, model.web.url?.absoluteString == model.address else { return }
            BrowserHistory.shared.saw(model)
        }
        .onChange(of: model.showStart, initial: true) { _, start in
            if start { behind = model.address } else if let b = behind, b != model.address { BrowserHistory.shared.opened(model) }
        }
    }
}
