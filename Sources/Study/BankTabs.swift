import SwiftUI
import NexusCore

/// The question bank's five places, as the laptop's Bank.tsx has them: practise a set, look through the questions, the papers they
/// come from, the tests made of them, and the ones that went wrong.
enum BankTab: String, CaseIterable, Hashable {
    case practise, questions, papers, tests, mistakes

    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// The bank's tabs at the top of the page: all five on one line on the iPhone too, so none is out of sight. Beside them on the iPad,
/// under them on the iPhone, what the bank holds.
struct BankTabBar: View {
    @Binding var tab: BankTab
    /// "4,085 questions from 61 papers"
    let holds: String
    @Namespace private var lift

    var body: some View {
        let phone = Device.isPhone
        Group {
            if phone {
                VStack(alignment: .leading, spacing: 6) { tabs(phone: true); lede(phone: true).padding(.leading, 4) }
            } else {
                // (beside an open paper the tabs keep their whole words and the count goes: with both they said "Prac…", "Que…", "Pap…")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { tabs(phone: false); Spacer(minLength: 0); lede(phone: false) }
                    HStack(spacing: 0) {
                        tabs(phone: false)
                        // (still said by VoiceOver)
                        Color.clear.frame(width: 1, height: 1).accessibilityElement().accessibilityLabel(holds).accessibilityIdentifier("bank-lede")
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(.horizontal, phone ? 12 : 20)
        .padding(.top, 8).padding(.bottom, 10)
        .background(Kit.page)
    }

    private func tabs(phone: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(BankTab.allCases, id: \.self) { t in button(t, phone: phone) }
        }
        .padding(3)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }

    private func lede(phone: Bool) -> some View {
        Text(holds)
            .font(.nx(phone ? .caption : .footnote)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1)
            .accessibilityIdentifier("bank-lede")
    }

    private func button(_ t: BankTab, phone: Bool) -> some View {
        let on = t == tab
        return Button {
            withAnimation(Kit.spring) { tab = t }
        } label: {
            Text(t.title)
                .font(.nx(phone ? .footnote : .subheadline, on ? .semibold : .regular))
                .foregroundStyle(on ? Kit.ink : Kit.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, phone ? 2 : 14)
                .frame(maxWidth: phone ? .infinity : nil)
                .frame(height: 32)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Kit.page)
                            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                            .matchedGeometryEffect(id: "bank-tab", in: lift)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("bank-tab-" + t.rawValue)
    }
}

/// Claude as a tutor on one question (the laptop's `askClaude` in BankCard.tsx): one hint at a time before it is marked, the
/// markscheme point by point after. The words wait in the chat, not sent.
struct BankAsk: View {
    let paper: String
    let title: String
    let q: String
    let unit: String?
    let marks: Int
    let marked: Bool

    static func words(paper: String, title: String, q: String, unit: String?, marks: Int, marked: Bool) -> String {
        let facts: [String] = [unit ?? "", marks > 0 ? BankView.plural(marks, "mark") : ""].filter { !$0.isEmpty }
        let about = facts.isEmpty ? "" : " (" + facts.joined(separator: ", ") + ")"
        let name = title + " " + BankRow.qName(q) + about
        if marked {
            return "Explain \(name), in \(paper). I've answered and marked it. Go through the markscheme point by point: why each mark is given, where my working lost any, and the one thing to remember for the next one like it."
        }
        return "Help me with \(name), in \(paper). Don't give me the answer: ask what I've tried, give one hint at a time, then check my working against the markscheme's marking points and say where marks would be lost."
    }

    var body: some View {
        Button {
            ClaudeChatSession.open(looking: "Question bank", draft: Self.words(paper: paper, title: title, q: q, unit: unit, marks: marks, marked: marked))
        } label: {
            Label(marked ? "Explain this" : "Give me a hint", systemImage: "sparkles").foregroundStyle(Theme.claude)
        }
        .accessibilityIdentifier("bank-ask")
    }
}
