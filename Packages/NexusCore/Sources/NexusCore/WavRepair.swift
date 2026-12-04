import Foundation

/// A class recording is written as plain WAV while it runs (16 kHz mono, 16-bit), so that if iPadOS ends the app part way the sound
/// is still there: only the header's two sizes are left unwritten (an M4A without its index, what was used before, can't be read at
/// all). `repaired` sets those sizes from the bytes that are there, walking the chunks so a `FLLR` or `LIST` chunk before `data` is
/// kept.
public enum WavRepair {
    /// The WAV with its RIFF and `data` sizes made true to its length; nil when it isn't a WAV or has no sound after the header.
    public static func repaired(_ d: Data) -> Data? {
        let b = [UInt8](d)
        guard b.count >= 12, Array(b[0..<4]) == Array("RIFF".utf8), Array(b[8..<12]) == Array("WAVE".utf8) else { return nil }
        var out = b
        var at = 12
        while at + 8 <= b.count {
            let id = String(bytes: b[at..<at + 4], encoding: .ascii) ?? ""
            let size = Int(b[at + 4]) | Int(b[at + 5]) << 8 | Int(b[at + 6]) << 16 | Int(b[at + 7]) << 24
            if id == "data" {
                let sound = b.count - (at + 8)
                guard sound > 0 else { return nil }
                let whole = sound - sound % 2 // whole 16-bit samples
                put(&out, at + 4, UInt32(whole))
                if whole < sound { out.removeLast(sound - whole) }
                put(&out, 4, UInt32(out.count - 8))
                return Data(out)
            }
            at += 8 + size + size % 2
        }
        return nil
    }

    /// Seconds of sound in a repaired WAV, from its format chunk (bytes per second); nil if unknown.
    public static func seconds(_ d: Data) -> Double? {
        let b = [UInt8](d)
        var at = 12
        var perSecond = 0
        while at + 8 <= b.count {
            let id = String(bytes: b[at..<at + 4], encoding: .ascii) ?? ""
            let size = Int(b[at + 4]) | Int(b[at + 5]) << 8 | Int(b[at + 6]) << 16 | Int(b[at + 7]) << 24
            if id == "fmt ", at + 16 <= b.count - 4 {
                let p = at + 16
                perSecond = Int(b[p]) | Int(b[p + 1]) << 8 | Int(b[p + 2]) << 16 | Int(b[p + 3]) << 24
            }
            if id == "data" { return perSecond > 0 ? Double(size) / Double(perSecond) : nil }
            at += 8 + size + size % 2
        }
        return nil
    }

    private static func put(_ b: inout [UInt8], _ at: Int, _ v: UInt32) {
        b[at] = UInt8(v & 0xff); b[at + 1] = UInt8(v >> 8 & 0xff); b[at + 2] = UInt8(v >> 16 & 0xff); b[at + 3] = UInt8(v >> 24 & 0xff)
    }
}
