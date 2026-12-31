import NexusCore
import SwiftUI

/// What `Screen.studio(<id>)` opens: a launch film or an ad set when its folder has a set.json, a form when it has a
/// form.json, else a film.
struct StudioOpen: View {
    let id: String
    @Environment(NexusStore.self) private var store

    var body: some View {
        if isSet { StudioSetView(id: id) } else if StudioForms.isForm(id, store.folder) { StudioFormView(id: id) } else { StudioFilmView(id: id) }
    }

    private var isSet: Bool {
        guard StudioSetView.plain(id) else { return false }
        return FileManager.default.fileExists(atPath: store.folder.appendingPathComponent("\(Studio.folder)/\(id)/set.json").path)
    }
}

/// A launch film (its storyboard, then the film in every size, store pictures and words) or an ad set, as Studio on the laptop sent it.
/// What he picks, writes and says yes to is kept here at once and taken by the laptop when the project is next open there.
struct StudioSetView: View {
    let id: String
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @State private var model: StudioSetModel

    init(id: String) {
        self.id = id
        _model = State(initialValue: StudioSetModel(id: id))
    }

    /// An id is a part of a path: nothing in it may lead out of the folder.
    static func plain(_ id: String) -> Bool { !id.isEmpty && !id.contains("/") && !id.contains("..") && !id.contains("\\") }

    var body: some View {
        GeometryReader { g in
            content(wide: g.size.width >= 700 && !Device.isPhone && !type.isAccessibilitySize, g.size)
        }
        .background(Kit.page)
        .navigationTitle(model.shown?.name ?? "Studio")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(store) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.readAgain)) { n in changed(n) }
        .onReceive(NotificationCenter.default.publisher(for: NexusStore.wrote)) { n in changed(n) }
        .onDisappear { if model.large == nil && !model.full { model.stop() } }
        .fullScreenCover(item: $model.large) { l in
            StudioLargeView(model: model, large: l, close: { model.large = nil })
        }
        .sensoryFeedback(.selection, trigger: model.picks)
        .ownFoot()
    }

    private func changed(_ n: Notification) {
        if let paths = n.userInfo?["touched"] as? [String], !Studio.touches(paths, film: id) { return }
        // (its own line, just added)
        if (n.object as AnyObject?) === store && n.name == NexusStore.wrote { return }
        Task { await model.load(store) }
    }

    @ViewBuilder private func content(wide: Bool, _ size: CGSize) -> some View {
        if let set = model.shown {
            switch set.kind {
            case .launch: StudioLaunchPage(model: model, set: set, wide: wide, size: size)
            case .ads: StudioAdsPage(model: model, set: set, wide: wide, size: size)
            }
        } else if !model.looked {
            LoadingNote(what: "Opening it", page: true)
        } else {
            EmptyNote(title: "This isn’t here any more", detail: "It was taken off your devices in Studio on the laptop.", icon: "film.stack").frame(maxHeight: .infinity)
        }
    }
}

/// The top of either page: Claude's last answer to a yes or a pick, and what he says about the whole of it.
struct StudioWhole: View {
    let model: StudioSetModel
    let prompt: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let said = model.entry?.notes.answer?.said {
                StudioAnswer(words: said)
                    .padding(12)
                    .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            }
            StudioSay(model: model, on: "all", prompt: prompt)
        }
    }
}
