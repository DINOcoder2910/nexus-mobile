import Foundation

/// `-NexusTestOneNote` (UITests/OneNoteImportTests, OneNoteImportPhoneTests): the notebook in the UI tests' own bundle
/// (UITests/OneNoteFixture, its path in NEXUS_TEST_ONENOTE) comes back in the picker's place, or its Handwriting section where a file is
/// asked for. `-NexusTestOneNoteSlow`: the importer waits a moment at each of its steps, so a test can see it going and stop it.
extension TestHooks {
    static func oneNotePick(folder: Bool) -> URL? {
        let p = ProcessInfo.processInfo
        guard p.arguments.contains("-NexusTestOneNote"), let at = p.environment["NEXUS_TEST_ONENOTE"], !at.isEmpty else { return nil }
        let dir = URL(fileURLWithPath: at, isDirectory: true)
        return folder ? dir : dir.appendingPathComponent("Handwriting.one")
    }

    static func oneNotePause() async {
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestOneNoteSlow") else { return }
        try? await Task.sleep(for: .milliseconds(700))
    }
}
