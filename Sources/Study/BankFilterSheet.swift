import SwiftUI
import NexusCore

/// A quick pick at the top of the sheet: a few filters at once in one tap (Not done yet, My hard ones, Ran over time, ...).
struct BankFilterPreset: Identifiable {
    var id: String
    var label: String
    var icon: String
    var isOn: Bool
    var toggle: () -> Void
}

/// Added's spans, as the laptop's (bankfilters.tsx ADDED): days back from today (today counts), or days you pick.
enum BankAdded {
    static let spans: BankView.Options = [(id: "1", label: "Today"), (id: "3", label: "Last 3 days"), (id: "7", label: "Last week"),
                                          (id: "14", label: "Last 2 weeks"), (id: "30", label: "Last month"), (id: "custom", label: "Pick the days…")]
    /// the first day a span keeps
    static func from(_ pick: String, today: String) -> String { Int(pick).map { Days.add(today, 1 - $0) } ?? "" }
    /// the filter in words: "Last week", "Dec 1 – Dec 7", "any"
    static func words(_ pick: String, from: String, to: String) -> String {
        if let s = spans.first(where: { $0.id == pick && $0.id != "custom" }) { return s.label }
        if from.isEmpty && to.isEmpty { return "any" }
        if to.isEmpty { return "since " + Days.label(from) }
        if from.isEmpty { return "by " + Days.label(to) }
        return Days.label(from) + " – " + Days.label(to)
    }
}

/// A filter chip's look: tinted with a check when on, plain when off.
struct BankChipLook: ViewModifier {
    var on: Bool
    /// the filter bar's size (a little tighter than a sheet's)
    var small = false
    /// joined on its right to an Any / All button
    var joined = false
    /// joined on its left to an And / Or button
    var joinedLeft = false
    func body(content: Content) -> some View {
        let l: CGFloat = joinedLeft ? 0 : 16, r: CGFloat = joined ? 0 : 16
        let shape = UnevenRoundedRectangle(topLeadingRadius: l, bottomLeadingRadius: l, bottomTrailingRadius: r, topTrailingRadius: r)
        return content
            .font(.nx(small ? .subheadline : .callout, on ? .semibold : .regular))
            .foregroundStyle(on ? Theme.accent : .primary)
            .padding(.horizontal, small ? 11 : 12).padding(.vertical, 7)
            .background(on ? Theme.accent.opacity(0.15) : Kit.hover, in: shape)
            .overlay(shape.strokeBorder(on ? Theme.accent.opacity(0.45) : .clear, lineWidth: 1))
            .contentShape(shape)
    }
}

/// Peek: a paper's first two pages, big enough to read, without opening it.
struct PaperPeek: View {
    var root: URL
    var path: String
    var title: String
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                        .padding(14)
                        .accessibilityIdentifier("bank-paper-peek-pages")
                } else if failed {
                    Text("Couldn't read this PDF.").foregroundStyle(.secondary).padding()
                } else {
                    ProgressView().padding(40)
                }
            }
            .background(Kit.rests)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(minWidth: 420, idealWidth: 560, minHeight: 520, idealHeight: 760)
        .task(id: path) {
            image = await BankClip.rememberedPDF("peek|" + path, root: root, path: path, from: (0, 0), to: (1, 1), width: 540)
            failed = image == nil
        }
    }
}
