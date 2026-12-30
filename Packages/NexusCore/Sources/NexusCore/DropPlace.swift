import Foundation

/// Where a file in Drop could go (nexus `desktop/src/screens/DropDetail.tsx` saysClass).
public enum DropPlace {
    /// Which class or project a file's name says ("Chem redox.pdf": Chemistry HL), as its place in `names`: one of its words of four
    /// letters or more stands in the file's name, whole or by its start. nil when none does; the first one when several do.
    public static func says(_ file: String, _ names: [String]) -> Int? {
        let said: [String] = words(stem(file))
        return names.firstIndex { name in
            words(name).contains { n in said.contains { w in n == w || (n.hasPrefix(w) && w.count < n.count) } }
        }
    }

    /// (as the laptop's pattern: a name that ends in a dot keeps it)
    private static func stem(_ file: String) -> String {
        guard let dot = file.lastIndex(of: "."), file.index(after: dot) < file.endIndex else { return file }
        return String(file[..<dot])
    }

    /// Its words of four letters or more, small and without accents.
    private static func words(_ s: String) -> [String] {
        var out: [String] = []
        var word = ""
        for u in s.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            if (0x300...0x36F).contains(u.value) { continue }
            if (0x61...0x7A).contains(u.value) || (0x30...0x39).contains(u.value) {
                word.unicodeScalars.append(u)
            } else {
                if word.count >= 4 { out.append(word) }
                word = ""
            }
        }
        if word.count >= 4 { out.append(word) }
        return out
    }
}
