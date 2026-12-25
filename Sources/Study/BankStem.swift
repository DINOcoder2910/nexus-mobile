import SwiftUI
import NexusCore

/// What a later part of a question shares with the parts before it (the words, the table or the graph at the top), as a picture of the
/// paper there above the part's own place, as the laptop's `Stem` in BankCard.tsx: 3(c) on its own used to say "using your answer above"
/// with nothing above it. The backend finds it as it reads the bank (banktidy.rs), so papers sorted long ago have it too.
struct BankStem: View {
    /// from a place on one page to a place on the same or a later one
    struct Place: Equatable {
        var from: PracticeSet.Spot
        var to: PracticeSet.Spot
        init?(_ v: JSONValue?) {
            guard let from = PracticeSet.Spot(v?["from"]), let to = PracticeSet.Spot(v?["to"]) else { return nil }
            self.from = from
            self.to = to
        }
    }

    let root: URL
    let paper: String
    let place: Place

    var body: some View {
        BankPart(root: root, path: paper, from: place.from, to: place.to, height: 60, near: false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("The start of the question, which this part goes on from")
            .accessibilityIdentifier("bank-stem")
    }
}

/// Part of a PDF as a picture, drawn off the main thread and kept (BankClip.rememberedPDF): a question where it is in its paper, or its
/// answer in the markscheme.
struct BankPart: View {
    let root: URL
    let path: String
    let from: PracticeSet.Spot
    let to: PracticeSet.Spot
    /// how tall the resting shape is while it is drawn
    var height: CGFloat = 120
    /// without the paper's blank side margins, so the words are bigger: on the iPhone and in a narrow column; never where it stands above
    /// another picture of the same page, whose words it should match
    var near = Device.isPhone
    @State private var picture: UIImage?
    @State private var looked = false

    static func key(_ path: String, _ from: PracticeSet.Spot, _ to: PracticeSet.Spot, near: Bool) -> String {
        "part|\(path)|\(from.page) \(from.y)|\(to.page) \(to.y)|\(near)"
    }

    /// Drawn before it is needed (the next question of a set), so it is there at once.
    @MainActor
    static func draw(root: URL, path: String, from: PracticeSet.Spot, to: PracticeSet.Spot, near: Bool = Device.isPhone) async -> UIImage? {
        await BankClip.rememberedPDF(key(path, from, to, near: near), root: root, path: path, from: (page: from.page, y: from.y),
                                     to: (page: to.page, y: to.y), width: 900, sides: near)
    }

    var body: some View {
        BankPicture(image: picture, looked: looked, height: height)
            .task(id: Self.key(path, from, to, near: near)) {
                picture = BankClip.picture(Self.key(path, from, to, near: near))
                if picture == nil {
                    let drawn = await Self.draw(root: root, path: path, from: from, to: to, near: near)
                    guard !Task.isCancelled else { return }
                    picture = drawn
                }
                looked = true
            }
    }
}

/// A picture of a paper on its white sheet, a resting shape until it is there, or a line when it can't be drawn.
struct BankPicture: View {
    let image: UIImage?
    let looked: Bool
    var height: CGFloat = 120

    var body: some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFit()
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).stroke(Kit.line, lineWidth: 1))
        } else if looked {
            Text("It could not be drawn here.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        } else {
            RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(Kit.hover)
                .frame(maxWidth: .infinity).frame(height: height)
        }
    }
}
