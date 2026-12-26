import Foundation

/// Everything the planner screens read from a data folder, built fresh from the files (the files are the truth).
public struct Snapshot {
    public var root: URL
    public var groups: [WorkGroup] = [] { didSet { plan = nil } }
    public var workstreams: [String: Workstream] = [:] { didSet { plan = nil } }
    /// Every task by id, at every depth.
    public var tasks: [String: NexusTask] = [:] { didSet { plan = nil } }
    /// Every task id in reading order (groups in order, then the Inbox), depth first.
    public var order: [String] = [] { didSet { plan = nil } }
    /// The top-level task ids of each task file.
    public var top: [String: [String]] = [:]
    public var problems: [Problem] = []
    /// Files that did not parse: shown as they last were, never written.
    public var brokenFiles: Set<String> = []
    /// Why nothing may be written to this folder (an old or newer format), or nil.
    public var readOnlyReason: String?
    public var isDataFolder = false
    /// The 10-hour intro to physics is in use here (IntroCourse.swift).
    public var introCourse = false
    public var loadedAt = Date()
    /// Your own order of each day's tasks with no time (`nexus-day-order.yaml`, DayOrder.swift): day -> task ids.
    public var dayOrder: [String: [String]] = [:]
    /// The days he took off (nexus.yaml `days_off`, the laptop's moon): Even out leaves them free.
    public var daysOff: Set<String> = []

    /// The planning rules over the files this was read from (PlanCore.swift); nil once its tasks or places are set by hand, and Planning
    /// then makes one of the tasks as they are.
    var plan: PlanCore?

    public init(root: URL) { self.root = root }

    public func workstream(of t: NexusTask) -> Workstream? { t.workstream.flatMap { workstreams[$0] } }
    public func children(of t: NexusTask) -> [NexusTask] { t.children.compactMap { tasks[$0] } }
    public func ancestors(of t: NexusTask) -> [NexusTask] {
        var out: [NexusTask] = [], p = t.parent
        while let id = p, let a = tasks[id] { out.insert(a, at: 0); p = a.parent }
        return out
    }
    public func descendants(of t: NexusTask) -> [NexusTask] {
        children(of: t).flatMap { [$0] + descendants(of: $0) }
    }
    /// The workstreams of a group, in name order like the sidebar.
    public func workstreams(in g: WorkGroup) -> [Workstream] { g.workstreams.compactMap { workstreams[$0] } }
    public var inboxTop: [NexusTask] { (top["inbox.yaml"] ?? []).compactMap { tasks[$0] } }
    /// A task counts in Today, the Planner and the lenses unless it is Someday or its workstream isn't active (parked or done), as on
    /// the laptop.
    public func counts(_ t: NexusTask) -> Bool {
        if t.someday { return false }
        if let w = workstream(of: t), w.status != "active" { return false }
        return true
    }
    public func canEdit(_ file: String) -> Bool { readOnlyReason == nil && !brokenFiles.contains(file) }
}

public enum DataFolder {
    static let skip: Set<String> = [".git", ".import", ".nexus", ".obsidian", "node_modules", ".Trash", "files"]
    /// Where each device keeps its shortcuts (`shortcuts/<device>.yaml`, Shortcuts.swift).
    public static let shortcutsFolder = "shortcuts"

    /// A device's shortcuts file, relative to the data folder.
    public static func shortcutsFile(_ device: String) -> String { shortcutsFolder + "/" + device + ".yaml" }

    /// What the small settings files say, and each task file's tasks, kept while the files stay the same (KeptFiles).
    private struct GroupFile { var label, color, kind, defaultWorkstream: String?; var order: Double? }
    private struct NexusFile { var version: Int; var daysOff: Set<String> = [] }
    private static let nexusFiles = KeptFiles<NexusFile>()
    private static let groupFiles = KeptFiles<GroupFile>()
    private static let workstreamFiles = KeptFiles<Workstream>()
    private static let taskFiles = KeptFiles<TaskFile.Parsed>()
    private static let plans = PlanKeeper()

    /// Reads the folder. Missing files are fine; a file that does not parse is listed in `problems` and left out. Every file is read,
    /// but only one whose words changed since the last read is parsed again.
    public static func load(_ root: URL) -> Snapshot {
        var s = Snapshot(root: root)
        let base = root.path + "/"
        func bytes(_ rel: String) -> Data? { try? Data(contentsOf: root.appendingPathComponent(rel)) }
        guard let nexus = bytes("nexus.yaml") else { return s }
        s.isDataFolder = true
        s.introCourse = IntroCourse.inUse(root)
        // what the core plans from: each file that was read and parses, as it is
        var planned: [String: Data] = [:]
        s.dayOrder = DayOrder.parse(text(root, DayOrder.file))
        if let kept = try? nexusFiles.get(base, nexus, make: { text -> NexusFile in
            let cfg = try TaskFile.settings(text)
            var f = NexusFile(version: TaskFile.string(cfg["nexus"]).flatMap { Int($0) } ?? 0)
            for n in cfg["days_off"]?.sequence ?? [] {
                let day: String = (TaskFile.string(n) ?? "").trimmingCharacters(in: CharacterSet.whitespaces)
                if Days.isIso(day) { f.daysOff.insert(day) }
            }
            return f
        }) {
            planned["nexus.yaml"] = nexus
            s.daysOff = kept.daysOff
            let v = kept.version
            if v < 2 { s.readOnlyReason = "This folder is in the old layout; open it in Nexus on the laptop first." }
            else if v > 2 { s.readOnlyReason = "This folder was made by a newer Nexus; update the app to change it." }
        } else {
            s.problems.append(Problem(file: "nexus.yaml", message: "does not parse"))
            s.readOnlyReason = "nexus.yaml does not parse"
        }

        func dirs(_ rel: String) -> [String] {
            FolderScan.folders(rel.isEmpty ? root.path : base + rel)
                .filter { !skip.contains($0) && !$0.hasSuffix(".board") }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }

        var groups: [WorkGroup] = []
        for g in dirs("") {
            let groupYaml = bytes(g + "/group.yaml").flatMap { d in
                try? groupFiles.get(base + g, d) { text -> GroupFile in
                    let c = try TaskFile.settings(text)
                    return GroupFile(label: TaskFile.string(c["label"]), color: TaskFile.string(c["color"]), kind: TaskFile.string(c["kind"]),
                                     defaultWorkstream: TaskFile.string(c["default"]), order: TaskFile.string(c["order"]).flatMap(Double.init))
                }
            }
            if groupYaml != nil { planned[g + "/group.yaml"] = bytes(g + "/group.yaml") }
            var wsIds: [String] = []
            for w in dirs(g) {
                let folder = g + "/" + w
                guard let text = bytes(folder + "/workstream.yaml") else { continue }
                // as its own file has it; what the group gives is laid under it below
                guard var ws = try? workstreamFiles.get(base + folder, text, make: { text -> Workstream in
                    let cfg = try TaskFile.settings(text)
                    var ws = Workstream(id: TaskFile.string(cfg["id"]) ?? w, name: TaskFile.string(cfg["name"]) ?? w, kind: TaskFile.string(cfg["kind"]),
                                        color: TaskFile.string(cfg["color"]), status: TaskFile.string(cfg["status"]) ?? "active",
                                        aliases: TaskFile.list(cfg["aliases"]), folder: folder, group: g)
                    ws.weekGoal = TaskFile.string(cfg["week_goal"]).flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
                    return ws
                }) else {
                    s.problems.append(Problem(file: folder + "/workstream.yaml", message: "does not parse")); continue
                }
                ws.kind = ws.kind ?? groupYaml?.kind
                ws.color = ws.color ?? groupYaml?.color
                let id = ws.id
                if s.workstreams[id] != nil { s.problems.append(Problem(file: folder + "/workstream.yaml", message: "id \(id) is used twice")); continue }
                s.workstreams[id] = ws
                planned[folder + "/workstream.yaml"] = text
                wsIds.append(id)
            }
            guard groupYaml != nil || !wsIds.isEmpty else { continue }
            let label = groupYaml?.label ?? g.prefix(1).uppercased() + g.dropFirst()
            wsIds.sort { (s.workstreams[$0]?.name ?? $0).localizedStandardCompare(s.workstreams[$1]?.name ?? $1) == .orderedAscending }
            groups.append(WorkGroup(id: g, label: label, order: groupYaml?.order ?? 1000, color: groupYaml?.color, kind: groupYaml?.kind,
                                defaultWorkstream: groupYaml?.defaultWorkstream, workstreams: wsIds))
        }
        s.groups = groups.sorted { $0.order != $1.order ? $0.order < $1.order : $0.label < $1.label }

        var read = Set<String>()
        func addFile(_ rel: String, workstream: String?) {
            guard let text = bytes(rel) else { return }
            // (a task carries its workstream's id, so the id is part of what its file was read as)
            let key = base + rel + "|" + (workstream ?? "")
            read.insert(key)
            do {
                let p = try taskFiles.get(key, text) { try TaskFile.parse($0, file: rel, workstream: workstream) }
                for var t in p.tasks {
                    if s.tasks[t.id] != nil { s.problems.append(Problem(file: rel, message: "id \(t.id) is used twice")); continue }
                    t.order = s.order.count
                    s.tasks[t.id] = t
                    s.order.append(t.id)
                }
                s.top[rel] = p.top
                planned[rel] = text
            } catch {
                s.problems.append(Problem(file: rel, message: "\(error)"))
                s.brokenFiles.insert(rel)
            }
        }
        for g in s.groups { for w in s.workstreams(in: g) { addFile(w.tasksFile, workstream: w.id) } }
        addFile("inbox.yaml", workstream: nil)
        taskFiles.keep(only: read, under: base)
        s.loadedAt = Date()
        s.plan = PlanCore(plans.index(base, planned))
        return s
    }

    /// A cheap summary of the files `load` reads (names, sizes, change times), so the app can notice another writer (sync, Files)
    /// and load again only when something changed.
    public static func fingerprint(_ root: URL) -> String {
        let top = root.path
        var parts: [String] = []
        func stamp(_ folder: String, _ name: String) {
            if let s = FolderScan.stamp(folder + "/" + name) { parts.append(name + ":" + s) }
        }
        func yaml(_ name: String) -> Bool { name.hasSuffix(".yaml") }
        for a in FolderScan.items(top) {
            if yaml(a.name) { stamp(top, a.name); continue }
            guard a.isFolder, !skip.contains(a.name) else { continue }
            parts.append("/" + a.name)
            let dir = top + "/" + a.name
            if a.name == shortcutsFolder {
                // each device's shortcuts (the other device may change a `keys:` line)
                for b in FolderScan.items(dir) where yaml(b.name) { stamp(dir, b.name) }
                continue
            }
            // what he is working on over some days, changed here or by the other device
            if a.name == "planner" { stamp(top, Stretches.file) }
            if a.name == TimeLog.dir {
                // time tracked on each device (time/<device>/<month>.yaml): a timer started or stopped elsewhere shows here
                for b in FolderScan.folders(dir) {
                    parts.append("//" + b)
                    for c in FolderScan.items(dir + "/" + b) where yaml(c.name) { stamp(dir + "/" + b, c.name) }
                }
                continue
            }
                // (an IA's two files too, IAs.swift: the laptop reading its Docs again shows here)
            for b in FolderScan.items(dir) {
                if b.name == "group.yaml" { stamp(dir, b.name); continue }
                guard b.isFolder, !b.name.hasSuffix(".board") else { continue }
                parts.append("//" + b.name)
                for name in ["workstream.yaml", "tasks.yaml", IA.file, IA.docsFile] { stamp(dir + "/" + b.name, name) }
            }
        }
        return parts.joined(separator: "|")
    }

    /// Reads a text file of the folder (a workstream's notes.md), or nil.
    public static func text(_ root: URL, _ rel: String) -> String? {
        guard let d = try? Data(contentsOf: root.appendingPathComponent(rel)) else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    /// The files beside a workstream's tasks (its notes, dated notes, files/), for its page: relative paths, newest first.
    public static func files(_ root: URL, in folder: String) -> [(path: String, modified: Date)] {
        // (names and times straight from the file system: a URL and its resource values for each file were most of a sheets folder's
        // time, his iPad's freeze reports, Dec 17-21 2026)
        let out: [(String, Date)] = FolderScan.files(root.path + "/" + folder).compactMap { f in
            let rel = folder + "/" + f.path
            if rel.hasSuffix("/tasks.yaml") || rel.hasSuffix("/workstream.yaml") { return nil }
            if SyncPaths.isPrivate(rel) { return nil }
            return (rel, Date(timeIntervalSince1970: f.changed))
        }
        return out.sorted { $0.1 > $1.1 }
    }
}
