import NexusCore
import UIKit

/// `-NexusTestStudio <folder>` (UITests/StudioTests): sample data, then Studio/ as the laptop would have sent it: a film of four clips
/// with music under it and a comment from the laptop, a vertical one, and one whose picture isn't here yet. The films themselves are in
/// the UI tests' own bundle (UITests/StudioFilm), never in the app: the test hands over where that is, which the simulator's app can
/// read. `-NexusTestStudio none`: Studio with no films.
extension TestHooks {
    nonisolated static var studio: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestStudio") }

    static func studioFilms(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        let fm = FileManager.default
        let root: URL = store.folder.appendingPathComponent(Studio.folder, isDirectory: true)
        // (what an earlier test cut or said goes)
        try? fm.removeItem(at: root)
        let args: [String] = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestStudio"), i + 1 < args.count, args[i + 1] != "none" else { return }
        let from = URL(fileURLWithPath: args[i + 1], isDirectory: true)

        func put(_ rel: String, _ text: String) { try? FolderAccess.write(root.appendingPathComponent(rel), text) }
        func film(_ name: String, _ rel: String) {
            do {
                try fm.createDirectory(at: root.appendingPathComponent(rel).deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: from.appendingPathComponent(name), to: root.appendingPathComponent(rel))
            } catch {
                store.problem = "The test's film isn't readable: \(error.localizedDescription)"
            }
        }
        func sent(_ hours: Double) -> String { DropFolder.stamp(Date().addingTimeInterval(-hours * 3600)) }

        film("studio-harbour.mp4", "harbour/film-h1.mp4")
        film("studio-harbour-under.m4a", "harbour/under-h1.m4a")
        put("harbour/film.json", #"{"v":1,"id":"harbour","project":"harbour","name":"One day on the water","device":"Duo","rev":"h1","at":"\#(sent(2))","w":1280,"h":720,"fps":30,"frames":360,"size":443249,"clips":[{"id":"c1","kind":"video","track":"v1","main":true,"start":0,"dur":90,"name":"Morning harbour"},{"id":"c2","kind":"video","track":"v1","main":true,"start":90,"dur":90,"name":"Out past the light"},{"id":"c3","kind":"video","track":"v1","main":true,"start":180,"dur":90,"name":"Home by dusk"},{"id":"c4","kind":"video","track":"v1","main":true,"start":270,"dur":90,"name":"Goodnight"},{"id":"m1","kind":"audio","track":"a1","start":0,"dur":360,"name":"Slow tide","runs":true}],"markers":[]}"#)
        put("harbour/notes/duo.jsonl", #"{"id":"duo1","t":"note","at":"\#(sent(1.5))","device":"Duo","rev":"h1","f":220,"clip":"c3","off":40,"text":"The sun is nearly gone here. Start a little earlier?","by":"me"}"# + "\n")

        film("studio-story.mp4", "story/film-s1.mp4")
        put("story/film.json", #"{"v":1,"id":"story","project":"harbour","cut":"story","name":"Sail with us","device":"Duo","rev":"s1","at":"\#(sent(26))","w":720,"h":1280,"fps":30,"frames":150,"size":175405,"clips":[{"id":"s1","kind":"video","track":"v1","main":true,"start":0,"dur":75,"name":"Sail with us"},{"id":"s2","kind":"video","track":"v1","main":true,"start":75,"dur":75,"name":"Saturday"}],"markers":[]}"#)

        put("rehearsal/film.json", #"{"v":1,"id":"rehearsal","project":"play","name":"Rehearsal, act two","device":"Duo","rev":"r1","at":"\#(sent(50))","w":1280,"h":720,"fps":25,"frames":4100,"size":90000000,"clips":[],"markers":[]}"#)
        store.reload()
    }
}
