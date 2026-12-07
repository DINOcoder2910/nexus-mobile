import Foundation
import NexusRust

/// The planning rules as the laptop runs them (nexus core `dayorder.rs` through `PlanIndex`): Today's list, a day's planned tasks,
/// the Planner's days, what slipped and key dates come from the same code on both apps, made from the files this snapshot read.
/// The Swift rules beside them in Planning.swift and TodayPlan.swift plan only when there is no core index: a snapshot made in code,
/// or a folder with a task that has no id yet (the core names it `path#line`, which the iPad's own ids can't match; the laptop gives
/// it an id the next time it reads the file).
extension Planning {
    var core: PlanIndex? { s.idless ? nil : s.planIndex }

    /// `nexus-day-order.yaml` as the core reads it: `{day: [ids]}`.
    var orderJSON: String {
        JSONValue.object(s.dayOrder.sorted { $0.key < $1.key }.map { ($0.key, JSONValue.array($0.value.map { JSONValue.string($0) })) }).text
    }

    var coreDayStart: UInt32 { UInt32(max(0, dayStart)) }

    /// The core's rows (`[{key, ...}]`) as the iPad's tasks, in the core's order; a key the snapshot doesn't have is left out.
    func coreTasks(_ rows: JSONValue?) -> [NexusTask] {
        (rows?.array ?? []).compactMap { r in r["key"]?.string.flatMap { s.tasks[$0] } }
    }

    func coreTasks(_ text: String) -> [NexusTask]? { RustCore.json(text).map { coreTasks($0) } }
}

extension Snapshot {
    /// The folder's files for the core's index (`PlanIndex(files:)`): `[[path, text]]`.
    static func planIndex(_ files: [(String, String)]) -> PlanIndex {
        PlanIndex(files: JSONValue.array(files.map { JSONValue.array([.string($0.0), .string($0.1)]) }).text)
    }
}
