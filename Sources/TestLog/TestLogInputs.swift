import SwiftUI
import PhotosUI
import NexusCore

/// One field of a try to fill in: its options as buttons (large for a result), or a number with its unit.
struct TestLogInput: View {
    let field: TestLog.Field
    @Binding var value: TestLog.Value?
    /// numbers used before, as chips (settings only)
    var used: [Double] = []
    /// told while what is typed isn't a number
    var bad: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(field.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
            if field.isNumber {
                TestLogNumber(field: field, value: $value, bad: bad)
                if !used.isEmpty {
                    FlowRow(spacing: 8) {
                        ForEach(used, id: \.self) { n in
                            TestLogChoice(text: TestLog.withUnit(n, field.unit), on: value == .number(n)) { value = .number(n) }
                                .accessibilityIdentifier("trial-used-\(field.id)")
                        }
                    }
                }
            } else if field.isResult {
                TestLogResults(options: field.options, picked: value) { value = value == .text($0) ? nil : .text($0) }
            } else {
                FlowRow(spacing: 8) {
                    ForEach(field.options, id: \.self) { o in
                        TestLogChoice(text: o, on: value == .text(o)) { value = value == .text(o) ? nil : .text(o) }
                            .accessibilityIdentifier("trial-set-\(o)")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A setting's choice: a chip big enough for a thumb.
struct TestLogChoice: View {
    let text: String
    let on: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            Text(text).font(.nx(.callout, on ? .semibold : .regular)).foregroundStyle(on ? Theme.accent : Kit.ink)
                .lineLimit(2)
                .padding(.horizontal, 14)
                .frame(minWidth: 48, maxWidth: 300, minHeight: 44)
                .background(on ? Kit.accentWash : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A result's options as large buttons, two beside each other.
struct TestLogResults: View {
    let options: [String]
    var picked: TestLog.Value?
    let tap: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(options, id: \.self) { o in
                let on = picked == .text(o)
                Button { tap(o) } label: {
                    Text(o).font(.nx(.headline)).foregroundStyle(on ? Theme.accent : Kit.ink)
                        .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 68)
                        .background(on ? Kit.accentWash : Kit.selected, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(TestLogPress())
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("trial-result-\(o)")
            }
        }
    }
}

/// A large button that gives a little under the finger.
struct TestLogPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(Kit.snap, value: configuration.isPressed)
    }
}

/// A number's box: the decimal keypad, a button for the minus it lacks, the unit.
private struct TestLogNumber: View {
    let field: TestLog.Field
    @Binding var value: TestLog.Value?
    let bad: (Bool) -> Void
    @State private var typed = ""

    private var unread: Bool { !typed.trimmingCharacters(in: .whitespaces).isEmpty && TestLog.number(typed) == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button { typed = TestLog.flipped(typed) } label: {
                    Image(systemName: "plus.forwardslash.minus").frame(width: 44, height: 44)
                        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Minus")
                TextField(field.name, text: $typed)
                    .keyboardType(.decimalPad)
                    .font(.nx(.title3)).monospacedDigit()
                    .padding(.horizontal, 12)
                    .frame(maxWidth: 200, minHeight: 44)
                    .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .accessibilityIdentifier("trial-number-\(field.id)")
                if !field.unit.isEmpty { Text(field.unit).font(.nx(.callout)).foregroundStyle(Kit.muted) }
                Spacer(minLength: 0)
            }
            if unread { Text("This isn't a number yet").font(.nx(.caption)).foregroundStyle(Theme.soon) }
        }
        .onAppear { show() }
        .onChange(of: typed) { _, t in
            let n = TestLog.number(t)
            let new: TestLog.Value? = n.map { .number($0) }
            if new != value { value = new }
            bad(unread)
        }
        .onChange(of: value) { _, _ in show() }
    }

    /// a chip's number, or a box emptied after a try; what he is typing is left as he types it ("2." is 2)
    private func show() {
        if value == nil && unread { return }
        if TestLog.number(typed) != value?.number { typed = value?.words ?? "" }
    }
}

/// Take a photo, or choose some: each comes back as a JPEG ready to send.
struct TestLogPhotoButtons: View {
    /// how many the library may give at once
    var most = TestLog.photosMax
    let got: ([Data]) -> Void
    @State private var picks: [PhotosPickerItem] = []
    @State private var camera = false

    var body: some View {
        HStack(spacing: 10) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { camera = true } label: { Label("Photo", systemImage: "camera").frame(minHeight: 44) }
                    .buttonStyle(.kit)
                    .accessibilityIdentifier("trial-camera")
            }
            PhotosPicker(selection: $picks, maxSelectionCount: most, matching: .images) {
                Label("Library", systemImage: "photo.on.rectangle").frame(minHeight: 44)
            }
            .buttonStyle(.kit)
            .accessibilityIdentifier("trial-library")
        }
        .onChange(of: picks) { _, items in
            guard !items.isEmpty else { return }
            picks = []
            Task { @MainActor in
                var out: [Data] = []
                for it in items {
                    guard let raw = try? await it.loadTransferable(type: Data.self) else { continue }
                    let jpeg = await Task.detached(priority: .userInitiated) { UIImage(data: raw).flatMap { TestLogPhotos.jpeg($0) } }.value
                    if let jpeg { out.append(jpeg) }
                }
                if !out.isEmpty { got(out) }
            }
        }
        .fullScreenCover(isPresented: $camera) {
            SnapCamera { img in
                camera = false
                if let d = img.flatMap({ TestLogPhotos.jpeg($0) }) { got([d]) }
            }
            .ignoresSafeArea()
        }
    }
}

/// Photos just taken, before (or as) they are sent.
struct TestLogNewPhotos: View {
    let photos: [Data]
    var remove: ((Int) -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(photos.indices, id: \.self) { i in
                    if let img = UIImage(data: photos[i]) {
                        Image(uiImage: img).resizable().scaledToFill().frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                if let remove { TestLogRemoveBadge { remove(i) } }
                            }
                    }
                }
            }
        }
    }
}

/// The cross on a photo's corner.
struct TestLogRemoveBadge: View {
    let tap: () -> Void
    var body: some View {
        Button(action: tap) {
            Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6))
                .font(.system(size: 20)).padding(4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Take this photo off")
    }
}

/// A photo in the data folder, small.
struct TestLogPhoto: View {
    @Environment(NexusStore.self) private var store
    let path: String
    var side: CGFloat = 72
    @State private var img: UIImage?

    var body: some View {
        ZStack {
            Kit.hover
            if let img { Image(uiImage: img).resizable().scaledToFill() } else { Image(systemName: "photo").foregroundStyle(Kit.faint) }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
        .task(id: path) {
            let url = store.folder.appendingPathComponent(path), px = side * 3
            img = await Task.detached(priority: .utility) { TestLogPhotos.thumbnail(url, side: px) }.value
        }
    }
}

extension View {
    /// Done over a keypad that has no return key, in a sheet's fields.
    func testLogKeyboardDone() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            }
        }
    }
}
