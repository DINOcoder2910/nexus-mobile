import SwiftUI
import NexusCore

/// Study walk's page (Jan 2 2027, the drawing "2 Study walk"): what is asked, what he said with the words that earned a point in green,
/// what he had and what he missed, and three buttons at the foot. Before a walk: which class, and Start; after it: what to go back over.
/// `StudyWalkSession.shared` is the walk, so leaving the page doesn't stop it (StudyWalkPill is the way back). `workstreamId`: the class
/// it was opened from.
struct StudyWalkView: View {
    var workstreamId: String?

    @Environment(NexusStore.self) private var store
    @Environment(\.scenePhase) private var scene
    @Environment(\.verticalSizeClass) private var tall
    @Environment(\.dynamicTypeSize) private var type
    @State private var chosen: String?
    @State private var read = false
    @State private var voice = false
    /// the walk was paused for the Voice page, and goes on after it
    @State private var pausedForVoice = false

    private var walk: StudyWalkSession { StudyWalkSession.shared }
    private var place: StudyWalkPlace { StudyWalkPlace.shared }
    /// The foot would leave too little for the question: the iPhone on its side, or very large text.
    private var tight: Bool { tall == .compact || type.isAccessibilitySize }

    var body: some View {
        Group {
            switch walk.phase {
            case .before: StudyWalkStart(chosen: $chosen, asked: workstreamId, read: read, start: { start(chosen) })
            case .done: StudyWalkEnd(start: { start(walk.subject) }, choose: { walk.close() })
            default: walking
            }
        }
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
        .navigationTitle("Study walk")
        .navigationBarTitleDisplayMode(.inline)
        .phoneName("Study walk", taken: 60)
        .toolNamed(!Device.isPhone && workstreamId != nil, "Study walk", id: workstreamId ?? "", here: "walk")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { menu } }
        .toolbar(Device.isPhone ? .hidden : .automatic, for: .tabBar)
        .ownFoot()
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .onAppear { place.open += 1 }
        .onDisappear { place.open = max(0, place.open - 1) }
        .task {
            if chosen == nil { chosen = workstreamId }
            await walk.load()
            read = true
            // (a class with nothing to ask aloud: every class instead, and the page says why)
            if let c = chosen, walk.total > 0, !walk.subjects.contains(where: { $0.id == c }) { chosen = nil }
        }
        // Siri, Shortcuts or the Action button: only once Nexus is in front, or iOS refuses the microphone
        .onChange(of: place.startAsked && scene == .active, initial: true) { _, go in
            guard go else { return }
            place.startAsked = false
            if !walk.on { start(nil) }
        }
        .sheet(isPresented: $voice, onDismiss: voiceDone) { StudyWalkVoice() }
    }

    private func start(_ subject: String?) {
        if walk.on { walk.end() }
        walk.close()
        chosen = subject
        walk.start(subject: subject)
    }

    private func openVoice() {
        // (a voice tried there would be taken for his answer, or cut the question off)
        if walk.on && walk.phase != .paused { walk.togglePause(); pausedForVoice = true }
        voice = true
    }

    private func voiceDone() {
        if pausedForVoice && walk.phase == .paused { walk.togglePause() }
        pausedForVoice = false
    }

    // MARK: ⋯

    private var menu: some View {
        Menu {
            if walk.phase != .before {
                Menu {
                    subject("All", nil)
                    ForEach(walk.subjects) { s in subject(s.name, s.id) }
                } label: { Label("Walk on another subject", systemImage: "books.vertical") }
            }
            Button { openVoice() } label: { Label("Voice", systemImage: "speaker.wave.2") }.accessibilityIdentifier("walk-voice")
            if walk.on {
                Button(role: .destructive) { walk.end() } label: { Label("End the walk", systemImage: "stop.circle") }.accessibilityIdentifier("walk-end")
            }
        } label: {
            Image(systemName: "ellipsis").frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel("Study walk options")
        .accessibilityIdentifier("walk-menu")
    }

    private func subject(_ name: String, _ id: String?) -> some View {
        Button { if walk.subject != id || !walk.on { start(id) } } label: {
            if walk.subject == id { Label(name, systemImage: "checkmark") } else { Text(name) }
        }
    }

    // MARK: the walk

    private var walking: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    topLine.padding(.bottom, 26).id("walk-top")
                    if let item = walk.item { question(item) }
                    if !walk.said.isEmpty { answer.padding(.top, 24).id("walk-answer") }
                    if let r = walk.result { StudyWalkPoints(result: r, comesBack: !walk.isComeback).padding(.top, 20).id("walk-card") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            // (a question of sixty words fills the page: what comes after it is brought into sight)
            .onChange(of: walk.item?.key) { _, _ in proxy.scrollTo("walk-top", anchor: .top) }
            .onChange(of: walk.said.isEmpty) { _, none in if !none { show("walk-answer", proxy) } }
            .onChange(of: walk.result != nil, initial: true) { _, yes in if yes { show("walk-card", proxy) } }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StudyWalkFoot(tight: tight).frame(maxWidth: .infinity).background(Kit.page)
        }
    }

    private func show(_ id: String, _ proxy: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(Kit.spring) { proxy.scrollTo(id, anchor: .bottom) }
        }
    }

    private var topLine: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { about.lineLimit(1); Spacer(minLength: 0); saved.lineLimit(1) }
            VStack(alignment: .leading, spacing: 6) { about; saved }
        }
        .font(.nx(.subheadline))
        .foregroundStyle(Kit.muted)
    }

    @ViewBuilder private var about: some View {
        if let item = walk.item {
            HStack(spacing: 8) {
                SubjectDot(color: store.color(workstream: item.ws), size: 9).accessibilityHidden(true)
                Text(item.topic.isEmpty ? item.name : "\(item.name), \(item.topic)").accessibilityIdentifier("walk-topic")
            }
        }
    }

    private var saved: some View {
        HStack(spacing: 6) {
            Image(systemName: walk.online ? "arrow.down.to.line" : "wifi.slash").font(.nx(.footnote)).accessibilityHidden(true)
            Text(walk.online ? "Works offline" : "Offline, and it still works").accessibilityIdentifier("walk-offline")
        }
    }

    private func question(_ item: StudyWalk.Item) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(walk.isComeback ? "Nexus asked again" : item.reason.isEmpty ? "Nexus asked" : "Nexus asked · \(item.reason)")
                .font(.nx(.footnote)).foregroundStyle(Kit.faint).accessibilityIdentifier("walk-asked")
            // (a formula written for the laptop's maths is shown in words)
            Text(StudyWalkText.marked(item.q.contains("$") && !item.say.isEmpty ? item.say : item.q))
                .font(.nx(size: 24, .bold, display: true, relativeTo: .title2)).foregroundStyle(Kit.ink)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("walk-question")
        }
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("You said").font(.nx(.footnote)).foregroundStyle(Kit.faint)
            Text(words)
                .font(.nx(.body)).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("walk-said")
        }
    }

    /// His words, with those that earned a point in green once it is checked.
    private var words: AttributedString {
        var out = AttributedString()
        let pieces = walk.pieces.isEmpty ? [StudyWalkWords.Piece(walk.said, hit: false)] : walk.pieces
        for p in pieces {
            var a = AttributedString(p.text)
            a.foregroundColor = p.hit ? Theme.accent : Kit.ink.opacity(0.82)
            out += a
        }
        return out
    }
}

/// What he had and what he missed. A missed point comes back once, so the card says it only the first time.
struct StudyWalkPoints: View {
    let result: StudyWalk.Result
    let comesBack: Bool

    var body: some View {
        let had = result.points.filter(\.got), missed = result.points.filter { !$0.got }
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(had.enumerated()), id: \.offset) { _, p in
                row("checkmark", Theme.accent, "You had: ") { Text(StudyWalkText.marked(p.text)).foregroundStyle(Kit.ink) }
            }
            ForEach(Array(missed.enumerated()), id: \.offset) { i, p in
                row("arrow.triangle.2.circlepath", Theme.key, "") {
                    Text("Missing: ").foregroundStyle(Kit.ink) + Text(StudyWalkText.marked(p.text)).foregroundStyle(Kit.ink)
                        + Text(comesBack && i == missed.count - 1 ? ends(p.text) + "It comes back in about 10 minutes." : "").foregroundStyle(Kit.muted)
                }
            }
            // what Nexus says about it, for reading along; the phone's own quick check only repeats the points above
            if !result.add.isEmpty, !result.rough {
                Text(StudyWalkText.marked(result.add)).font(.nx(.callout)).foregroundStyle(Kit.muted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("walk-why")
            }
            if result.rough {
                Text("A quick check on the phone. Claude looks at it again when you're online.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("walk-rough")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("walk-points")
    }

    private func ends(_ t: String) -> String { t.last.map { ".!?".contains($0) } == true ? " " : ". " }

    private func row<T: View>(_ icon: String, _ color: Color, _ said: String, @ViewBuilder _ words: () -> T) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).font(.nx(.callout, .semibold)).foregroundStyle(color).frame(width: 20)
                .accessibilityHidden(said.isEmpty).accessibilityLabel(said)
            words().font(.nx(.callout)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The wave, what it is doing, the three buttons, and how the walk goes: always in sight, under the thumb.
private struct StudyWalkFoot: View {
    let tight: Bool
    @Environment(\.verticalSizeClass) private var tall
    private var walk: StudyWalkSession { StudyWalkSession.shared }
    private var paused: Bool { walk.phase == .paused }

    var body: some View {
        VStack(spacing: 0) {
            if !tight { StudyWalkWave().padding(.top, 10).padding(.bottom, 14) }
            Text(walk.doing).font(.nx(.headline)).foregroundStyle(Kit.ink).multilineTextAlignment(.center)
                .padding(.top, tight ? 8 : 0)
                .accessibilityIdentifier("walk-doing")
            if !walk.problem.isEmpty {
                Text(walk.problem).font(.nx(.footnote)).foregroundStyle(Theme.late).multilineTextAlignment(.center).padding(.top, 4)
                    .accessibilityIdentifier("walk-problem")
            } else if !tight {
                Text(hint).font(.nx(.footnote)).foregroundStyle(Kit.faint).multilineTextAlignment(.center).padding(.top, 4)
            }
            buttons.padding(.top, tight ? 10 : 20)
            HStack {
                Text("\(walk.minutes) min").accessibilityIdentifier("walk-minutes")
                Spacer(minLength: 12)
                Text("\(walk.asked) asked, \(walk.right) right").accessibilityIdentifier("walk-counts")
            }
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
            .padding(.top, tight ? 6 : 18)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }

    private var hint: String {
        switch walk.phase {
        case .paused: return "The microphone stays on, so you can say it."
        case .listening: return "Say skip, repeat, or I don't know."
        default: return "Just talk to cut in. Works with the phone in your pocket."
        }
    }

    private var buttons: some View {
        HStack(spacing: 26) {
            side("arrow.triangle.2.circlepath", "Say it again", "walk-again") { walk.again() }
            Button { walk.togglePause() } label: {
                Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 28, weight: .semibold)).foregroundStyle(Kit.onAccent)
                    .frame(width: big, height: big)
                    .background(Theme.accent, in: Circle())
                    .contentShape(Circle())
            }
            .accessibilityLabel(paused ? "Carry on" : "Pause")
            .accessibilityIdentifier("walk-pause")
            side("forward.end.fill", "Skip this question", "walk-skip") { walk.skip() }
        }
        .buttonStyle(.plain)
    }

    private var big: CGFloat { tall == .compact ? 56 : 76 }

    private func side(_ icon: String, _ label: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(Kit.ink)
                .frame(width: tall == .compact ? 48 : 56, height: tall == .compact ? 48 : 56)
                .background(Kit.hover, in: Circle())
                .contentShape(Circle())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}
