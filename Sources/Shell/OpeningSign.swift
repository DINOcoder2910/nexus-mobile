import SwiftUI
import Observation

// "Opening…" while a board opens (Dec 14 2026). Murtaza: "when i press a question it doesnt show me that its like opening or smt so
// if i press it a few times it lke reopens the board a bunch when they finally load. so no screen takoder loading but js add like a
// thing that shows its opening somewhere on screen". The laptop's opening.ts is the same: a board on its way is marked here (the
// store's openBoard and Write on it), its controller says when it is in, and a second press meanwhile opens nothing more.

/// What is opening now (one at a time): a key ("board:<path>", "pdf:<path>") and the words the sign shows.
@Observable
final class BoardOpening {
    static let shared = BoardOpening()
    private(set) var key: String?
    private(set) var label: String?
    @ObservationIgnored private var since = Date.distantPast
    @ObservationIgnored private var turn = 0
    /// A mark nobody clears goes by itself, so the sign never sticks.
    static let most: TimeInterval = 15

    /// Marks it as opening; false (nothing marked) when that very thing is already on its way.
    @discardableResult
    func start(_ key: String, _ label: String) -> Bool {
        if isOpening(key) { return false }
        self.key = key
        self.label = label
        since = Date()
        turn += 1
        let mine = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.most) { [weak self] in
            guard let self, self.turn == mine else { return }
            self.done(key)
        }
        return true
    }

    /// It is in (or it failed): the sign for it goes.
    func done(_ key: String) {
        guard self.key == key else { return }
        self.key = nil
        label = nil
    }

    /// Write on it found or made its board: what it marked goes (the board marks itself if it still has to be read).
    func pdfFound() {
        if let k = key, k.hasPrefix("pdf:") { done(k) }
    }

    func isOpening(_ key: String) -> Bool {
        self.key == key && Date().timeIntervalSince(since) < Self.most
    }

    static func boardKey(_ path: String) -> String { "board:" + path }
    static func pdfKey(_ path: String) -> String { "pdf:" + path }
    static func questionKey(_ paper: String, _ q: String) -> String { "bankq:" + paper + "#" + q }
    /// A file's name as the sign says it: "a/Kinetics MCQ.pdf" -> "Kinetics MCQ".
    static func name(_ path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }
}

/// The small sign at the top: never over the page, takes no taps, gone the moment the board is in.
struct OpeningSign: View {
    @State private var opening = BoardOpening.shared

    var body: some View {
        VStack {
            if let label = opening.label {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Opening \(label)…")
                        .font(.footnote)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                .frame(maxWidth: 420)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Opening \(label)")
                .accessibilityIdentifier("opening")
                .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 6)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.15), value: opening.label)
    }
}
