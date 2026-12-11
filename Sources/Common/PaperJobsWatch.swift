import SwiftUI
import NexusCore

/// Papers from photos in Running now (the laptop's Running now row, nexus desktop/src/shell/RunningRow.tsx): the photos sent to
/// the question bank (Drop's Question bank…, or Capture when Claude says they are a paper) wait for the computer that reads on its
/// own; every job's job.json comes here through sync, and its row says how far it got ("2 of 3 papers sorted"), then what it
/// filed until you tap it. Looked at every 5 seconds while one is going, every 30 otherwise.
@MainActor
enum PaperJobsWatch {
    private static let seenKey = "nexus.paperJobsSeen"
    static var seen: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: seenKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue.suffix(200)), forKey: seenKey) }
    }

    static func rowId(_ job: String) -> String { "papers:" + job }

    /// A tap on its row: an ended job goes off the list.
    static func opened(_ rowId: String) {
        guard rowId.hasPrefix("papers:") else { return }
        seen.insert(String(rowId.dropFirst("papers:".count)))
    }

    /// Where its row goes: the subject's question bank (on the first paper filed), else Drop.
    static func screen(_ j: PaperJob) -> Screen {
        j.subject.isEmpty ? .drop : .bank(j.subject, j.firstPath)
    }

    /// Puts each job shown into RunningNow and takes off the rest; true when one is still going.
    @discardableResult
    static func refresh(_ folder: URL, now: Date = Date()) async -> Bool {
        let all = await Task.detached(priority: .utility) { PaperJob.list(folder, now: now) }.value
        let shown = PaperJob.shown(all, seen: seen, now: now)
        let ids = Set(shown.map { rowId($0.id) })
        for r in RunningNow.shared.runs where r.id.hasPrefix("papers:") && !ids.contains(r.id) { RunningNow.shared.clear(r.id) }
        for j in shown {
            RunningNow.shared.put(.init(id: rowId(j.id), label: j.label, detail: j.detail, until: nil,
                                        since: j.going ? j.added : nil, screen: screen(j), done: j.status == "done"))
        }
        return shown.contains { $0.going }
    }

    /// The loop RootView keeps while the app is open.
    static func run(_ store: NexusStore) async {
        while !Task.isCancelled {
            let going = await refresh(store.folder)
            try? await Task.sleep(for: .seconds(going ? 5 : 30))
        }
    }
}
