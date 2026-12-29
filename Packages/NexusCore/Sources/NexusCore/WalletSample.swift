import Foundation

/// A made-up Wallet, for the tests and the UI tests (Sources/Common/TestHooks+Wallet.swift). Nothing in it is anyone's: no real number,
/// bank, site or airline. Days are relative to `now`.
public enum WalletSample {
    /// The UI checks' key after a change of the locks on another device.
    public static let newKey = "11111-11111-11111-11111-11119"

    public struct Item: Sendable {
        public var kind: String
        public var fields: [String: String]
        /// the words on a drawn placeholder photo; nil: no photo
        public var photo: String?
    }

    public static func items(now: Date = Date(), zone: TimeZone = .current) -> [Item] {
        let today = WalletWords.iso(now, zone)
        func on(_ days: Int, _ time: String = "") -> String { Days.add(today, days) + (time.isEmpty ? "" : "T" + time) }
        func pass(_ f: [String: String]) -> Item { Item(kind: "pass", fields: f, photo: nil) }
        func login(_ site: String, _ title: String) -> Item {
            Item(kind: "login", fields: ["title": title, "site": site, "user": "someone@example.com", "password": "SAMPLE-password-0000"], photo: nil)
        }
        func key(_ title: String, _ service: String) -> Item {
            Item(kind: "key", fields: ["title": title, "service": service, "user": "someone", "key": "SAMPLE-key-0000-0000"], photo: nil)
        }
        let bank: [String: String] = ["title": "Sample Bank", "bank": "Sample Bank", "network": "Visa", "number": "0000 0000 0000 0000", "expiry": "2031-03",
                                      "cvv": "000", "pin": "0000", "name": "Someone Sample", "type": "debit", "lost": "0000 000 000"]
        return [
            pass(["type": "flight", "title": "DEL to HND", "carrier": "NX", "line": "412", "from": "DEL", "to": "HND", "place": "Tokyo", "seat": "24A", "gate": "11", "boards": on(0, "20:55"), "boarding_group": "2",
                  "terminal": "3", "cabin": "Y", "start": on(0, "21:40"), "end": on(1, "08:55"), "booking": "SAMPLE", "name": "Someone Sample", "trip": "Tokyo",
                  "barcode": barcode(day: today), "barcode_format": "aztec"]),
            pass(["type": "hotel", "title": "Hotel Sample", "place": "Tokyo", "address": "1 Sample Street, Tokyo", "start": on(1), "end": on(5), "checkin": "15:00",
                  "booking": "SAMPLE", "name": "Someone Sample", "trip": "Tokyo"]),
            pass(["type": "event", "title": "Garden tickets", "place": "Tokyo", "start": on(4, "10:00"), "trip": "Tokyo", "barcode": "SAMPLE-GARDEN-0000", "barcode_format": "qr"]),
            pass(["type": "flight", "title": "DEL to BOM", "carrier": "NX", "line": "88", "from": "DEL", "to": "BOM", "place": "Mumbai", "seat": "7C", "start": on(-40, "09:15"),
                  "end": on(-40, "11:30"), "trip": "Mumbai"]),
            pass(["type": "hotel", "title": "Harbour Sample Inn", "place": "Mumbai", "start": on(-40), "end": on(-37), "trip": "Mumbai"]),
            pass(["type": "train", "title": "Sample Rail open ticket", "carrier": "Sample Rail", "ticket": "SAMPLE"]),
            Item(kind: "card", fields: bank, photo: nil),
            Item(kind: "id", fields: ["title": "Passport", "type": "Passport", "country": "Sampleland", "number": "SAMPLE0000", "expires": "2031-03-14", "born": "2000-01-01", "name": "Someone Sample"], photo: "SAMPLE PASSPORT"),
            Item(kind: "id", fields: ["title": "Aadhaar", "type": "Aadhaar", "number": "0000 0000 0000", "name": "Someone Sample"], photo: "SAMPLE AADHAAR"),
            login("tokyo-rail.example", "tokyo-rail.example"), login("shop.example", "shop.example"), login("mail.example", "mail.example"),
            login("library.example", "library.example"), login("films.example", "films.example"),
            key("Sample weather key", "weather.example"), key("Sample maps key", "maps.example"), key("Sample server", "server.example"),
            Item(kind: "note", fields: ["title": "Travel insurance", "text": "Phone number in Tokyo is on the back of the paper", "hidden": "SAMPLE-policy-0000"], photo: nil),
            Item(kind: "note", fields: ["title": "Bike lock", "text": "The blue one", "hidden": "SAMPLE-0000"], photo: nil),
        ]
    }

    /// An airline's barcode (IATA BCBP, one flight) with a made-up name and booking code.
    public static func barcode(day iso: String) -> String {
        func wide(_ t: String, _ n: Int) -> String { t.padding(toLength: n, withPad: " ", startingAt: 0) }
        let year = String(iso.prefix(4))
        var n = 1
        while n < 366 && Days.add(year + "-01-01", n - 1) != iso { n += 1 }
        let flight = wide("SAMPLE", 7) + "DELHND" + wide("NX", 3) + wide("0412", 5) + String(format: "%03d", n)
        return "M1" + wide("SAMPLE/SOMEONE", 20) + "E" + flight + "Y024A" + "0007 " + "1" + "00"
    }
}
