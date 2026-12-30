import SwiftUI
import UIKit
import NexusCore

/// A translation standing over the words it is for, on a photo and in the live camera: a solid box, its letters as large as fit.
final class TravelLabel: UIView {
    static let least: CGFloat = 11
    private static let edge = CGSize(width: 4, height: 1)

    private let words = UILabel()
    var onPress: (() -> Void)?

    init(id: String) {
        super.init(frame: .zero)
        // (touches go to what is under it: the photo's own tap, the live scanner)
        isUserInteractionEnabled = false
        backgroundColor = UIColor(Kit.page)
        layer.cornerRadius = 5
        layer.cornerCurve = .continuous
        clipsToBounds = true
        words.textColor = UIColor(Kit.ink)
        words.numberOfLines = 0
        words.lineBreakMode = .byTruncatingTail
        words.adjustsFontSizeToFitWidth = true
        words.minimumScaleFactor = 0.6
        addSubview(words)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = id
    }

    required init?(coder: NSCoder) { fatalError("made in code") }

    func say(_ text: String, font: CGFloat, turned: Bool = false) {
        words.text = text
        words.font = Self.font(font)
        words.transform = turned ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
        self.turned = turned
        accessibilityLabel = text
        setNeedsLayout()
    }

    private var turned = false

    /// Sharp at this many times its size.
    func sharp(_ times: CGFloat) { words.contentScaleFactor = max(1, traitCollection.displayScale) * times }

    override func layoutSubviews() {
        super.layoutSubviews()
        let r = bounds.insetBy(dx: turned ? Self.edge.height : Self.edge.width, dy: turned ? Self.edge.width : Self.edge.height)
        words.bounds = CGRect(origin: .zero, size: turned ? CGSize(width: r.height, height: r.width) : r.size)
        words.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func accessibilityActivate() -> Bool {
        guard let onPress else { return false }
        onPress()
        return true
    }

    private static func font(_ size: CGFloat) -> UIFont { UIFont.systemFont(ofSize: size, weight: .semibold) }

    /// The largest letters, up to `top`, with which `text` fits in `size` and no word is broken.
    static func fits(_ text: String, _ size: CGSize, top: CGFloat) -> CGFloat {
        let w = size.width - edge.width * 2, h = size.height - edge.height * 2
        guard w > 0, h > 0 else { return 1 }
        // (Japanese and Chinese turn to a new line anywhere)
        let longest = text.split(whereSeparator: \.isWhitespace).filter { ($0.unicodeScalars.first?.value ?? 0) < 0x2E80 }.max { $0.count < $1.count }
        func good(_ s: CGFloat) -> Bool {
            let a: [NSAttributedString.Key: Any] = [.font: font(s)]
            if let longest, (String(longest) as NSString).size(withAttributes: a).width > w { return false }
            let r = (text as NSString).boundingRect(with: CGSize(width: w, height: 10_000), options: [.usesLineFragmentOrigin], attributes: a, context: nil)
            return r.height <= h
        }
        var low: CGFloat = 3, high = max(low, top)
        if good(high) { return high }
        for _ in 0..<6 {
            let mid = (low + high) / 2
            if good(mid) { low = mid } else { high = mid }
        }
        return low
    }
}

/// A block that was tapped: what stands there, what it means, and hearing or copying it.
struct TravelBlockCard: View {
    let original: String
    let text: String?
    var engine: TravelWords.Turn.Engine?
    let mine: String
    let theirs: String
    let close: () -> Void
    @State private var voiceless: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .vertical) {
                words
                ScrollView { words }
            }
            .frame(maxHeight: 240)
            HStack(spacing: 8) {
                TravelButton(title: "Say", icon: "speaker.wave.2", id: "travel-block-say") { voiceless = TravelSpeaker.shared.say(original, theirs) }
                TravelButton(title: "Copy", icon: "doc.on.doc", id: "travel-block-copy") { UIPasteboard.general.string = text ?? original }
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark").font(.nx(.callout, .medium)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close these words")
                .accessibilityIdentifier("travel-block-close")
            }
            if let voiceless { Text(voiceless).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("travel-block")
        .onChange(of: original) { voiceless = nil }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(original).font(.nx(.body)).foregroundStyle(Kit.muted).travelTongue(theirs)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("travel-block-original")
            if let text {
                Text(text).font(.nx(size: 22, .semibold)).foregroundStyle(Kit.ink).travelTongue(mine)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("travel-block-text")
            }
            if let engine {
                Text(engine == .google ? "Google" : Device.isPhone ? "On this iPhone" : "On this iPad").font(.nx(.footnote)).foregroundStyle(Kit.faint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
