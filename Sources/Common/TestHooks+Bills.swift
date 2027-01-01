import Foundation
import NexusCore

extension TestHooks {
    static var billsSample: Bool { ProcessInfo.processInfo.arguments.contains("-NexusTestBills") }

    /// `-NexusTestBills`: sample data with one bill of each standing in Money › Invoices: an invoice six days late, one partly paid, a
    /// quote sent, a draft, one paid and one void (UITests/BillsTests). Money ideas is left as it is: MoneyTests share the folder.
    static func bills(_ store: NexusStore) {
        if !store.snapshot.isDataFolder { store.makeSample() }
        func d(_ n: Int) -> String { Days.add(store.today, n) }
        let yaml = """
            from: { name: Asha Example, trading: Small Studio, address: "12 Garden Road, Pune", email: asha@example.com }
            pay:
              - { id: upi, kind: upi, label: UPI, upi: asha@examplebank, payee: Asha Example }
            usual: { currency: INR, days: 14, validDays: 30 }
            bills:
              - { id: b1, kind: invoice, number: INV-001, state: sent, to: { name: Mira, company: Corner Bakery }, currency: INR, title: Menu cards, items: [{ what: Menu cards, qty: 20, price: 150 }], date: \(d(-60)), due: \(d(-46)), payments: [{ id: p1, day: \(d(-50)), amount: 3000 }] }
              - { id: b2, kind: invoice, number: INV-002, state: sent, to: { name: Ravi, company: Bean & Co, email: ravi@example.com }, currency: INR, title: Website, items: [{ what: Website, qty: 1, price: 4000 }], date: \(d(-20)), due: \(d(-6)) }
              - { id: b3, kind: invoice, number: INV-003, state: sent, to: { company: Hill School }, currency: INR, title: Two short films, items: [{ what: Short film, qty: 2, price: 5000 }], date: \(d(-5)), due: \(d(9)), payments: [{ id: p2, day: \(d(-1)), amount: 2000 }] }
              - { id: b4, kind: quote, number: QUO-001, state: sent, to: { company: Lake Cafe }, currency: INR, title: Ad remake, items: [{ what: Ad remake, qty: 1, price: 6000 }], date: \(d(-2)), due: \(d(28)) }
              - { id: b5, kind: invoice, number: INV-004, state: void, to: { company: Old Shop }, currency: INR, items: [{ what: Poster, qty: 1, price: 900 }], date: \(d(-70)), due: \(d(-56)) }

            """
        try? FolderAccess.write(store.folder.appendingPathComponent(BillsDesk.file), yaml)
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent("income/bills", isDirectory: true))
        SharedBackend.shared.changed(nil)
        store.reload()
    }
}
