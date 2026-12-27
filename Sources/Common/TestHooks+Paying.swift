import Foundation
import NexusCore

extension TestHooks {
    /// `-NexusTestPaying`: sample data and made-up services on What I pay for, one or two in every state (PayingTests): two trials, five
    /// on (a yearly one, one whose price went up, one with no price, one added by hand), one on someone else's account, one quiet, one
    /// stopped, one hidden, and a payment that failed.
    static func paying(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        let from = "from: mail, first: \(d(-90)), seen: \(d(-4))T09:00"
        let rows = [
            "id: sketchly, name: Sketchly, plan: Pro, amount: 499, currency: INR, every: month, trial: \(d(2)), by: sketchly.example.com, mail: t3, \(from)",
            "id: notewell, name: Notewell, amount: 1200, currency: INR, every: year, trial: \(d(12)), by: notewell.example.com, \(from)",
            "id: cloudbox, name: Cloudbox, plan: 200 GB, amount: 210, currency: INR, every: month, next: \(d(6)), by: cloudbox.example.com, mail: t3, \(from)",
            "id: tunely, name: Tunely, plan: Student, amount: 249, currency: INR, every: month, next: \(d(9)), was: {amount: 200, day: \(d(-10))}, failed: \(d(-1)), \(from)",
            "id: mapmaker, name: Mapmaker, amount: 3600, currency: INR, every: year, next: \(d(5)), by: mapmaker.example.com, \(from)",
            "id: readerly, name: Readerly, every: month, next: \(d(20)), \(from)",
            "id: swim-club, name: Swim club, amount: 1500, currency: INR, every: quarter, next: \(d(40)), from: hand, first: \(d(-30)), hand: [name, amount, currency, every, next]",
            "id: filmhouse--sam@example.com, name: Filmhouse, amount: 649, currency: INR, every: month, next: \(d(11)), to: sam@example.com, \(from)",
            "id: puzzler, name: Puzzler, amount: 99, currency: INR, every: month, next: \(d(-70)), from: mail, first: \(d(-300)), seen: \(d(-100))T09:00",
            "id: gridfit, name: Gridfit, amount: 800, currency: INR, every: month, state: stopped, ended: \(d(-20)), from: mail, first: \(d(-200)), seen: \(d(-50))T09:00, hand: [state, ended]",
            "id: weekly-digest, name: Weekly digest, state: hidden, from: mail, first: \(d(-60)), seen: \(d(-6))T09:00, hand: [state]",
        ]
        try? FolderAccess.write(store.folder.appendingPathComponent(Paying.file), "subscriptions:\n" + rows.map { "  - { \($0) }\n" }.joined())
        SharedBackend.shared.changed(nil)
        store.reload()
    }
}
