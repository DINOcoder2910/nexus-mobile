import Foundation

/// Snips taken while something recorded (Dec 24 2026; nexus core recordings.rs `with_snips`, `docs/data-format.md` "Recordings").
/// Each is only a file, `recordings/<folder>/snips/<seconds>.jpg`, from any device: the recorder alone writes recording.json while it
/// records, so reading a recording is what puts them among its pictures, at the time in their names. The recorder never writes,
/// renames or deletes anything in `snips/`. The laptop can add one until the recording stops and sync can bring it later still, so
/// the folder is read each time the pictures are wanted, never kept from the start.
extension Recordings {
    public static let snipsDir = "snips"

    /// "snips/0754.jpg", "part 2/snips/0020.jpg": a picture he snipped himself.
    public static func isSnip(_ file: String) -> Bool {
        let parts = file.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts[parts.count - 2] == snipsDir
    }

    /// "0754.jpg", "0754-2.jpg" -> 754; nil for any other name (a half-synced or hidden file).
    public static func snipAt(_ name: String) -> Double? {
        guard name.hasSuffix(".jpg") else { return nil }
        let digits = name.dropLast(4).split(separator: "-", omittingEmptySubsequences: false).first ?? ""
        guard !digits.isEmpty, digits.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
        return Double(digits)
    }

    /// The snips in a recording's folder now ("snips/0754.jpg").
    public static func snipFiles(_ folder: URL, fm: FileManager = .default) -> [String] {
        let names = (try? fm.contentsOfDirectory(atPath: folder.appendingPathComponent(snipsDir).path)) ?? []
        return names.filter { snipAt($0) != nil }.map { "\(snipsDir)/\($0)" }
    }

    /// The pictures with the folder's snips among them, in time order; one named whose file is gone is left out. With no snips
    /// anywhere the pictures stay exactly as they are written.
    public static func withSnips(_ pictures: [Picture], _ snips: [String]) -> [Picture] {
        let own = { (p: Picture) in p.file.hasPrefix(snipsDir + "/") }
        if snips.isEmpty && !pictures.contains(where: own) { return pictures }
        let here = Set(snips)
        var out = pictures.filter { !own($0) || here.contains($0.file) }
        let named = Set(out.map(\.file))
        for f in here where !named.contains(f) {
            if let at = snipAt((f as NSString).lastPathComponent) { out.append(Picture(file: f, at: at)) }
        }
        return out.sorted { ($0.at, $0.file) < ($1.at, $1.file) }
    }

    /// The pictures Claude is sent, at most `most`, in time order: what he snipped first, then the recorder's own spread over the rest
    /// (the laptop's calls.rs `pictures_for_claude`).
    public static func picturesForClaude(_ all: [Picture], most: Int = 8) -> [Picture] {
        func spread(_ l: [Picture], _ n: Int) -> [Picture] { l.count > n ? (0..<n).map { l[$0 * l.count / n] } : l }
        let snips = spread(all.filter { isSnip($0.file) }, most)
        let rest = spread(all.filter { !isSnip($0.file) }, most - snips.count)
        return (snips + rest).enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
    }

    /// What the prompt adds about the snips among those pictures (the laptop's words); nil when there are none.
    public static func snipped(_ pictures: [Picture]) -> String? {
        let at = pictures.filter { isSnip($0.file) }.map { clock($0.at) }
        if at.isEmpty { return nil }
        return "The pictures at \(at.joined(separator: ", ")) are what the user snipped off their own screen at that moment: they chose these, so the notes say what each shows, where it was talked about."
    }

    /// The snips that stand before paragraph `i` of the transcript (`i` == the count: after the last): the ones from the paragraph
    /// before it until it starts, as the laptop's page places them.
    public static func snips(_ pictures: [Picture], before i: Int, starts: [Double]) -> [Picture] {
        pictures.filter { p in
            isSnip(p.file) && (i == 0 || p.at >= starts[i - 1]) && (i >= starts.count || p.at < starts[i])
        }
    }
}

extension Recordings.Meta {
    /// This recording with the snips in its folder now among its pictures.
    public func withSnips(in folder: URL) -> Recordings.Meta {
        var m = self
        m.pictures = Recordings.withSnips(pictures, Recordings.snipFiles(folder))
        return m
    }
}
