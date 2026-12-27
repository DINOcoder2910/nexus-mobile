import Foundation

/// The 10-hour intro to physics: a course of its own, in no class (the laptop's module `physics10`; nexus
/// desktop/backend/src/learn_own.rs keeps the same id and folder). Whether someone has it is a choice of their laptop's, which
/// doesn't sync; opening the course there makes its folder, which does. So the app shows the course when that folder is here.
public enum IntroCourse {
    /// What Learn's page and the shared backend say for it, where a class says its id.
    public static let id = "physics10"
    public static let name = "10-hour intro to physics"
    public static let folder = "learning/physics-10-hours"

    /// The course is in use in this data folder.
    public static func inUse(_ root: URL) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: root.appendingPathComponent(folder).path, isDirectory: &dir) && dir.boolValue
    }

    /// The course as Learn's page takes a class (it is in no group, so no list of classes has it).
    public static let workstream = Workstream(id: id, name: name, kind: nil, color: "green", status: "active", aliases: [],
                                              folder: folder, group: "learning")

    /// The page's commands that write in the course's folder: sync is told after each.
    public static func writes(_ command: String) -> Bool {
        ["learnLog", "learnCheck", "learnDone", "learnShow", "learnChain", "learnNoteAdd", "learnNoteFlag", "learnNoteDrop", "learnNotesSave", "learnTutor",
         // a lesson done covers its unit in a course started in Nexus, and "Covered in class too?" in a class (study/units.yaml)
         "studyUnitSet"].contains(command)
    }
}
