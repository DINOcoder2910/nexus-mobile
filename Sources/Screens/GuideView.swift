import SwiftUI

/// How Nexus works: the laptop's guide (its F1, `docs/guide.md`) in the iPhone's and the iPad's words, one section at a time. Each
/// device's own way in (the tab bar, the sidebar) is told first; the rest is the same app on both. Keep it true when a feature changes.
struct GuideView: View {
    struct Part: Identifiable {
        let id: String
        let title: String
        let icon: String
        let text: String
    }

    static var parts: [Part] {
        let phone = Device.isPhone
        return [
            Part(id: "files", title: "Your files", icon: "folder", text: """
            Nexus works on plain files you own: one data folder, the same on the laptop, the iPad and the iPhone. Tasks are YAML, notes are markdown, a board is a folder of ink, text and pictures, and any PDF or document can sit beside them. Sync through the hub on the G14 keeps every device's copy the same; it works offline and catches up when it can reach the hub.

            Hold a picture, a video or a PDF in Files › **Make smaller**, for WhatsApp, email and the portals that take only so much: **Keep the quality** makes the smallest file that looks the same, a size makes the best that fits. The new file goes beside it, with Share and Undo; the file itself isn't touched. Something shared into Nexus can be made smaller and shared straight on.
            """),
            Part(id: "around", title: "Getting around", icon: phone ? "rectangle.split.1x2" : "sidebar.left", text: phone ? """
            The tab bar holds what you use most: **Today**, **Calendar**, **Study**, **Subjects** and **Go**, which has every other place in Nexus as a tile (Home, the Planner, Tasks, the Inbox, Notifications, Ideas, Claude, Files, Settings, this guide). The round **+** adds a task wherever you are. **Find**, at the top of Go, finds any place, subject, school, board, task or day (\"fri\" opens the Calendar on it), the words inside your notes and recordings, and commands such as Shut down the day, and captures the words or asks Claude with them. Less-used things sit in **⋯** menus and in what you get by holding a row.
            """ : """
            The sidebar lists every place: Home, Today, the Planner, the Calendar, Tasks, Study, Ideas, Claude, your workstreams by group, the Inbox and Someday, your notebooks, Files and Settings. **⌘K** (or the magnifier over the sidebar) goes anywhere: type a place, a subject, a school, a board, a task or a day (\"fri\" opens the Calendar on it); its foot captures the words or asks Claude, and a line starting with + only captures, ? only asks. With a keyboard, hold **⌘** to see the keys (⌘1 to ⌘6 for the main places, ⌘N for a new task). New windows come from holding the app's icon; a board's menu has **Open in a new window**.
            """),
            Part(id: "home", title: "Home and Today", icon: "house", text: """
            **Home** says where the day stands: what is planned and due, the day brief with **Plan with Claude**, key dates ★ with their countdown, the Inbox while something is in it (with **File my Inbox**), and the figures for what slipped, what you're waiting on and your workstreams (tap one to go there). **Today** is the plan itself: timed things first, repeats, deadlines that need you, what slipped (move it to today in one go) and tomorrow.
            """),
            Part(id: "tasks", title: "Tasks", icon: "checklist", text: """
            Add a task with **+**, typed the way the laptop reads it: `physics sheet by fri 45m #physics !` gives it a deadline, an estimate, a workstream and a ★. Tap a task for its panel, where everything can be changed: the title, ★, the deadline, the days and times it is planned, the estimate, subtasks, waiting on, repeats, tags, the note and Someday. Hold a task for its menu. Tick it with its ring; **Undo** is on the bar that shows after every change.
            """),
            Part(id: "plan", title: "Planner and Calendar", icon: "calendar", text: """
            The **Planner** shows 2 days, 3 days, a week or a month with the task bank below: drag a task onto a day\(phone ? " (hold it first)" : "")\(phone ? "; in the month, tap a day for its cards" : ""). **Show** hides planned work, deadlines, events, a subject or a calendar until you tap it again. The **Calendar** shows your calendars (whatever accounts are added in the iOS Settings app) with the tasks planned at a time and the deadlines, as Day, 3 days, Week, Month or List. Double-tap an empty time for a new event; drag a task's block to move it; **Place tasks** lists what still needs a time.
            """),
            Part(id: "workstreams", title: "Workstreams", icon: "folder", text: """
            A subject's **⋯** (or holding it in the \(phone ? "Subjects list" : "sidebar")) renames it, adds a decision, parks it (its tasks leave Today, the Planner and the counts until you un-park it), changes its colour, moves it to another group or makes a new workstream beside it\(phone ? "; **+** on Subjects makes one in any group" : "; holding a group's name makes one there"). Decisions are dated lines in its notes, listed on its page. A person's page lists your sessions with them, newest first; **New session** makes a dated note (and a task for it, if you like). It all writes the same files as the laptop, with **Undo**.
            """),
            Part(id: "boards", title: "Notebooks and boards", icon: "scribble.variable", text: phone ? """
            A board is an endless page: your finger draws, two fingers scroll and zoom, the hand scrolls with one finger. The bar's **⋯** holds the Tools panel, the tutor, recording, read aloud, links, the background and zoom. In the tutor, **Check my maths** reads the question and your working off the board (Claude copies them out, handwriting included; or a text block, or typed lines) and marks the first line that doesn't follow from the one before. Tap the board's name for **Split screen**: Today, the Calendar, another board or a PDF under the board, with a divider to drag. Hold a board in its notebook to rename, move, duplicate or share it as a PDF.
            """ : """
            A board is an endless page: the Pencil writes, fingers scroll and pick things (or turn on **Fingers draw too**). Hold the Pencil still at the end of a stroke to snap it to a shape. PDFs, pictures, typed blocks and the Study tools go on it from **+** and **Tools**. Tap the board's name for **Side by side**: Today, the Calendar, another board or a PDF beside it. **Search boards** finds handwriting and typed words.
            """),
            Part(id: "claude", title: "Claude", icon: "sparkles", text: phone ? """
            **Claude** in Go, or ✦ on Today, **Ask Claude** on a task and a workstream's **⋯**, opens the conversation. Claude reads your data folder and proposes each change as a card to **Accept** or **Reject**; nothing is written without your Accept. The model, New conversation and Earlier conversations are behind **⋯**, the commands behind **/**. The Plan / API chip says which Claude answers.
            """ : """
            **✦** in any screen's toolbar opens the conversation beside it; the sidebar's **Claude** row shows it full width. Claude reads your data folder and proposes each change as a card to **Accept** or **Reject**; nothing is written without your Accept. The model menu, the commands and the Plan / API chip are in view.
            """),
            Part(id: "study", title: "Study", icon: "rectangle.on.rectangle.angled", text: """
            Decks from every workstream's `study/decks` folder, reviewed with the laptop's scheduling: flip and grade, type the answer, or multiple choice. Every grade is saved at once and counts on every device.
            """),
            Part(id: "fileslist", title: "Files", icon: "doc.on.doc", text: """
            **Files** is the data folder as it is on disk. Open any PDF, picture, Word, Excel or PowerPoint file, text or YAML; a folder opens in place and a board opens as a board. Hold a file to share, rename or delete it (it goes to the bin, `.trash`); **+** makes a folder or brings files in from the Files app. The files Nexus is built on, and boards, are renamed and deleted from their own screens, so they show a lock here.
            """),
            Part(id: "share", title: "From other apps", icon: "square.and.arrow.down", text: """
            Say **“Add to Nexus”** to Siri, or put **Add to Nexus** on the Action button, and the line lands as if typed. **Share into Nexus** from Safari, Photos, Files or Mail through a Shortcut (Settings › Share into Nexus shows how to make it, once): a PDF or a photo becomes a board in the notebook Shared, a link or words a task in the Inbox. Tasks, workstreams and boards show up in Spotlight. **Reminders** come for what is due, before a task planned at a time and before events. **Settings › Home screen icons** puts Mail, Calendar, Study and other places on the Home Screen as icons of their own, each opening Nexus there.
            """),
            Part(id: "laptop", title: "Only on the laptop", icon: "laptopcomputer", text: """
            Customize (changing Nexus itself), the terminal, the backup of the data folder and calendar accounts stay on the laptop: they need its files, its git and its sign-ins.
            """),
        ]
    }

    /// Go anywhere's What's new opens it here
    @State private var whatsNew = false
    /// and a feature found there opens its card here
    @State private var asked = FeatureAsked.shared
    @State private var feature: String?

    var body: some View {
        List {
            Section {
                NavigationLink { WhatsNewView() } label: { Self.way("What's new", "What changed this week", "sparkles") }
                    .accessibilityIdentifier("guide-whatsnew")
                NavigationLink { FeaturesView() } label: { Self.way("Everything Nexus can do", "Each feature, where it is and one thing to try", "sparkles.rectangle.stack") }
                    .accessibilityIdentifier("guide-features")
                NavigationLink { ViewMapView() } label: { Self.way("View map", "Every screen and the way to it", "map") }
                    .accessibilityIdentifier("guide-viewmap")
                NavigationLink { FlowMapView() } label: { Self.way("Flow map", "How things get into Nexus and where they land", "arrow.triangle.branch") }
                    .accessibilityIdentifier("guide-flowmap")
                NavigationLink { GuideAtlas() } label: { Self.way("Feature map", "The Atlas: how the parts of Nexus connect", "point.3.connected.trianglepath.dotted") }
                    .accessibilityIdentifier("guide-atlas")
            }
            Section("The guide") {
                ForEach(Self.parts) { p in
                    Fold(title: p.title, icon: p.icon, id: "guide-part-\(p.id)") {
                        Text(.init(p.text)).font(.nx(.callout)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 4)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationDestination(isPresented: $whatsNew) { WhatsNewView() }
        .onAppear { if WhatsNew.shared.pending { WhatsNew.shared.pending = false; whatsNew = true } }
        .onChange(of: WhatsNew.shared.pending) { _, p in if p { WhatsNew.shared.pending = false; whatsNew = true } }
        .navigationDestination(item: $feature) { FeaturesView(find: $0) }
        .onAppear { openAsked() }
        .onChange(of: asked.name) { _, _ in openAsked() }
        .navigationTitle("How Nexus works")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func openAsked() {
        guard let name = asked.name else { return }
        asked.name = nil
        feature = name
    }

    private static func way(_ title: String, _ about: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Text(about).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }
}

/// The feature Go anywhere was asked for, until How Nexus works opens on its card.
@MainActor @Observable final class FeatureAsked {
    static let shared = FeatureAsked()
    var name: String?
}

/// How Nexus works › Feature map: the Atlas (Ideas › Atlas) beside Features and the View map, so the three maps of Nexus are in one
/// place (Dec 10, the View map's suggestion he OK'd). Its own IdeasModel for Add to Ideas.
private struct GuideAtlas: View {
    @State private var model = IdeasModel()
    var body: some View { AtlasView(model: model).navigationTitle("Feature map") }
}
