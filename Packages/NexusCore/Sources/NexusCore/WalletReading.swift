import Foundation

/// One line or run of text on a page, in parts of the page (0…1) from its top left. Printed by accident, none of these says what it holds.
public struct WalletWord: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var text: String
    public var x, y, width, height: Double
    public init(text: String, x: Double, y: Double, width: Double, height: Double) {
        self.text = text; self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var description: String { "WalletWord" }
    public var debugDescription: String { "WalletWord" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }
}

/// A barcode found on a page. `format`: one of `WalletBarcode.formats`.
public struct WalletCodeSeen: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var text: String
    public var format: String
    public init(text: String, format: String) { self.text = text; self.format = format }
    public var description: String { "WalletCodeSeen" }
    public var debugDescription: String { "WalletCodeSeen" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }
}

/// One page or picture: what the device's own readers found on it.
public struct WalletSheet: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var words: [WalletWord]
    public var codes: [WalletCodeSeen]
    public init(words: [WalletWord], codes: [WalletCodeSeen] = []) { self.words = words; self.codes = codes }
    public var description: String { "WalletSheet" }
    public var debugDescription: String { "WalletSheet" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }
}

/// A pass read from a page, for him to check and save. `sheet`: which page it came from.
public struct WalletReading: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var form: WalletForm
    public var sheet: Int
    public init(form: WalletForm, sheet: Int) { self.form = form; self.sheet = sheet }
    public var description: String { "WalletReading" }
    public var debugDescription: String { "WalletReading" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }
}

extension WalletReading {
    /// The passes on these pages; empty when none of them is one.
    public static func passes(_ sheets: [WalletSheet], today: String = Days.today()) -> [WalletReading] { [] }
    /// What was filled in and what to look at, never a value from the pass.
    public static func note(_ forms: [WalletForm]) -> String { "" }
    /// The pass he has already
    public static func same(_ form: WalletForm, in rows: [WalletRow]) -> WalletRow? { nil }
    /// The trip it belongs to, while it names none
    public static func trip(_ form: WalletForm, in rows: [WalletRow]) -> String? { nil }
}
