import SwiftUI
import NexusCore

/// The strip under a web page while voice listens (WebVoice): his words as he says them (the ones that stand in full ink, the ones that
/// may still change lighter), the last steps, Claude's answer, a question before a step that sends, and Stop. In the page's
/// `safeAreaInset`, so it takes room from the page and never covers it.
struct WebVoiceStrip: View {
    let model: BrowserModel
    private var v: WebVoice { WebVoice.shared }

    var body: some View {
        if v.on && v.page === model {
            strip
        } else if !v.on && !v.problem.isEmpty {
            HStack(spacing: 8) {
                Text(v.problem).font(.nx(.footnote)).foregroundStyle(Theme.late).accessibilityIdentifier("web-voice-problem")
                Spacer(minLength: 4)
                Button { v.clearProblem() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).accessibilityLabel("Close").accessibilityIdentifier("web-voice-problem-close")
            }
            .modifier(Under())
        }
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: v.reading ? "speaker.wave.2.fill" : "mic.fill")
                    .foregroundStyle(v.reading ? Theme.claude : Color.red)
                    .symbolEffect(.pulse, isActive: !v.reading)
                    .accessibilityHidden(true)
                words.font(.nx(.body)).lineLimit(2).truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("web-voice-words")
                if v.working || v.reading {
                    Button("Stop") { v.stopWork() }.font(.nx(.subheadline, .semibold)).accessibilityIdentifier("web-voice-stop")
                }
                Button { v.stop() } label: { Image(systemName: "mic.slash") }
                    .accessibilityLabel("Stop listening").accessibilityIdentifier("web-voice-off")
            }
            if !v.question.isEmpty { question }
            if !v.answer.isEmpty {
                Text(v.answer).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(5)
                    .accessibilityIdentifier("web-voice-answer")
            }
            if !v.problem.isEmpty {
                Text(v.problem).font(.nx(.caption)).foregroundStyle(Theme.late).lineLimit(2).accessibilityIdentifier("web-voice-problem")
            } else if !v.steps.isEmpty {
                Text(v.steps.joined(separator: "  ·  ")).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1).truncationMode(.head)
                    .accessibilityIdentifier("web-voice-steps")
            }
        }
        .buttonStyle(.borderless)
        .modifier(Under())
        .ownFoot() // (the iPhone's + and the iPad's feedback button covered Stop listening)
    }

    private var words: Text {
        let h = v.hearing
        if v.reading { return Text("Reading the answer").foregroundStyle(Kit.muted) }
        if h.settled.isEmpty && h.loose.isEmpty { return Text("Say what to do: “open Drive, scroll down…”").foregroundStyle(Kit.muted) }
        let sure = Text(h.settled).foregroundStyle(Kit.ink)
        if h.loose.isEmpty { return sure }
        return sure + Text((h.settled.isEmpty ? "" : " ") + h.loose).foregroundStyle(Kit.faint)
    }

    private var question: some View {
        HStack(spacing: 10) {
            Text(v.question + "?").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("web-voice-question")
            Button("Don’t") { v.reply(allow: false) }.buttonStyle(.bordered).accessibilityIdentifier("web-voice-dont")
            Button("Allow") { v.reply(allow: true) }.buttonStyle(.borderedProminent).tint(Theme.accent).accessibilityIdentifier("web-voice-allow")
        }
        .font(.nx(.subheadline, .semibold))
    }

    private struct Under: ViewModifier {
        func body(content: Content) -> some View {
            content
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Kit.page)
                .overlay(alignment: .top) { Divider() }
        }
    }
}
