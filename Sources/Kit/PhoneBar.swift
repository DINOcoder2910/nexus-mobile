import SwiftUI

// The small parts by which a page that was mostly fine already follows the iPhone's rules (Dec 30 2026, beside PhonePage and PagePart):
// its name in the bar, and a Find that is an icon there until it is pressed.

private struct PhoneName: ViewModifier {
    let title: String
    let dot: Color?
    let id: String?
    let wordsId: String?
    let hint: String?
    let taken: CGFloat
    let press: (() -> Void)?
    @Environment(\.horizontalSizeClass) private var size

    func body(content: Content) -> some View {
        if Device.isPhone && size == .compact {
            content.phoneHead(title, dot: dot, id: id, wordsId: wordsId, hint: hint, taken: taken, press: press)
        } else {
            content
        }
    }
}

extension View {
    /// The page's name in the iPhone's bar (`phoneHead`); nothing anywhere else, so it goes on a page both devices have, beside
    /// `.navigationTitle`. A page also shown inside another says it only where it is a page of its own.
    func phoneName(_ title: String, dot: Color? = nil, id: String? = nil, wordsId: String? = nil, hint: String? = nil, taken: CGFloat = 112,
                   press: (() -> Void)? = nil) -> some View {
        modifier(PhoneName(title: title, dot: dot, id: id, wordsId: wordsId, hint: hint, taken: taken, press: press))
    }
}

private struct PhoneMenuName<Choices: View>: ViewModifier {
    let title: String
    let id: String?
    let hint: String?
    let taken: CGFloat
    let choices: Choices
    @Environment(\.horizontalSizeClass) private var size

    func body(content: Content) -> some View {
        if Device.isPhone && size == .compact {
            content.phoneHead(title, id: id, hint: hint, taken: taken) { choices }
        } else {
            content
        }
    }
}

extension View {
    /// The same, opening a menu.
    func phoneName<Choices: View>(_ title: String, id: String? = nil, hint: String? = nil, taken: CGFloat = 112,
                                  @ViewBuilder menu: () -> Choices) -> some View {
        modifier(PhoneMenuName(title: title, id: id, hint: hint, taken: taken, choices: menu()))
    }
}

/// A page whose name stands on it (a long one, or one he can write): the iPhone's bar doesn't say it a second time.
struct NameOnPage: ViewModifier {
    func body(content: Content) -> some View {
        if Device.isPhone { content.titleOnPage() } else { content }
    }
}

/// The iPhone bar's Find: the field comes under the bar with the keyboard up, and goes again when pressed a second time.
struct PhoneFindButton: View {
    let name: String
    let id: String
    @Binding var open: Bool
    @Binding var text: String

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) {
                if open { text = "" }
                open.toggle()
            }
        } label: { Image(systemName: "magnifyingglass") }
            .accessibilityLabel(open ? "Close Find" : name)
            .accessibilityIdentifier(id)
    }
}

/// The field itself, a row under the bar while Find is open.
struct PhoneFindField: View {
    let prompt: String
    let id: String
    @Binding var open: Bool
    @Binding var text: String
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Kit.faint).accessibilityHidden(true)
            TextField(prompt, text: $text)
                .font(.nx(.body)).focused($typing).submitLabel(.search).autocorrectionDisabled()
                .accessibilityIdentifier(id)
            Button {
                typing = false
                withAnimation(.snappy(duration: 0.25)) { text = ""; open = false }
            } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.muted)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Find")
            .accessibilityIdentifier(id + ".close")
        }
        .padding(.leading, 12)
        .frame(minHeight: 44)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .padding(.horizontal, phoneEdge).padding(.vertical, 4)
        .task { typing = true }
    }
}
