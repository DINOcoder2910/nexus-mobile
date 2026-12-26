import NexusCore
import SwiftUI
import UIKit

/// When he last looked at a form's answers on this device, by its folder. The laptop keeps its own look in share.json, beside the key its
/// answers open with, so the app never writes there.
enum StudioFormSeen {
    private static let key = "studio-form-seen"

    static func at(_ id: String) -> Double {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: Double])?[id] ?? 0
    }

    static func look(_ e: StudioFormEntry) {
        guard let last = e.came.max(), last > at(e.id) else { return }
        var all: [String: Double] = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        all[e.id] = last
        UserDefaults.standard.set(all, forKey: key)
    }

    static func forget() { UserDefaults.standard.removeObject(forKey: key) }
}

/// "Forms" on Studio's page: each form and quiz with its picture, how many answered, and how many from its link are new.
struct StudioFormsPart: View {
    let forms: [StudioFormEntry]
    /// his last looks, read again each time the page comes back: a form he has just opened has nothing new
    @State private var seen: [String: Double] = [:]

    var body: some View {
        if !forms.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                StudioHead(title: "Forms")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Device.isPhone ? 300 : 250, maximum: 420), spacing: 16, alignment: .top)], alignment: .leading, spacing: 20) {
                    ForEach(forms) { f in
                        NavigationLink(value: Screen.studio(f.id)) { StudioFormTile(entry: f, fresh: f.fresh(seenHere: seen[f.id] ?? StudioFormSeen.at(f.id))) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("studio-form-\(f.id)")
                    }
                }
            }
            .onAppear { seen = Dictionary(forms.map { ($0.id, StudioFormSeen.at($0.id)) }, uniquingKeysWith: { a, _ in a }) }
        }
    }
}

private struct StudioFormTile: View {
    let entry: StudioFormEntry
    let fresh: Int
    @State private var picture: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle().fill(Kit.hover).aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay {
                    if let picture {
                        Image(uiImage: picture).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "list.bullet.clipboard").font(.system(size: 28)).foregroundStyle(Kit.faint)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(answered).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                if fresh > 0 {
                    Text(fresh == 1 ? "1 new answer" : "\(fresh) new answers").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        // (thumb.jpg keeps its name when it changes, so it is read again with the form)
        .task(id: entry.changed) {
            guard let url = entry.picture else { picture = nil; return }
            picture = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let whole = UIImage(contentsOfFile: url.path) else { return nil }
                return whole.preparingThumbnail(of: CGSize(width: 900, height: 900 * whole.size.height / max(1, whole.size.width)))
            }.value
        }
    }

    private var answered: String {
        guard let n = entry.count else { return "Its answers can’t be read here" }
        if n == 0 { return "No answers yet" }
        return n == 1 ? "1 answer" : "\(n) answers"
    }
}
