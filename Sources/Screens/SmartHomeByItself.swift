import SwiftUI
import NexusCore

/// What Smart home does by itself (the laptop's ByItself in SmartHome.tsx): the wake-up light and every schedule as a row with a switch;
/// a press on the name opens its settings in place, Add makes a new one. The hub does them, so they work with everything else off.
struct SmartHomeByItself: View {
    let status: SmartHome.Status
    /// asks the hub, says it with Undo; false when it couldn't
    let change: (_ body: JSONValue, _ said: String) async -> Bool
    @Environment(\.space) private var space
    /// "wake", "new" or a schedule's id
    @State private var open: String?
    /// a switch just pressed, until the hub has answered
    @State private var pressed: [String: Bool] = [:]

    @Environment(\.horizontalSizeClass) private var across
    private let folds = PhoneFolds("home")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if Device.isPhone && across == .compact {
                PhoneFold("By itself", page: "home", id: "itself", count: status.schedules.isEmpty ? nil : "\(status.schedules.count)", held: folds("itself"), trail: { addButton }) { inside }
            } else {
                HStack {
                    Text("By itself").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    addButton
                }
                .frame(minHeight: 44)
                inside
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smarthome-itself")
    }

    @ViewBuilder private var addButton: some View {
        if !status.lights.isEmpty && open != "new" {
            Button { withAnimation(Kit.snap) { open = "new"; if Device.isPhone { folds("itself").wrappedValue = true } } } label: {
                Label("Add", systemImage: "plus").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a schedule")
            .accessibilityIdentifier("smarthome-add")
        }
    }

    @ViewBuilder private var inside: some View {
            if open == "new" {
                HomeScheduleForm(status: status, was: nil, close: { open = nil }, save: add).padding(.vertical, 8)
            }
            if !status.lights.isEmpty { wake }
            ForEach(status.schedules) { s in row(s) }
            if status.schedules.isEmpty && open != "new" {
                Text("Nothing scheduled. Lights off at bed time, for example.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 10)
                    .accessibilityIdentifier("smarthome-sched-none")
            }
    }

    private func opens(_ id: String) -> Binding<Bool> {
        Binding(get: { open == id }, set: { open = $0 ? id : nil })
    }

    private func flip(_ id: String, _ name: String, _ now: Bool, _ ax: String, _ set: @escaping (Bool) async -> Void) -> some View {
        Toggle(name, isOn: Binding(get: { pressed[id] ?? now }, set: { on in
            pressed[id] = on
            Task {
                await set(on)
                pressed[id] = nil
            }
        }))
        .labelsHidden()
        .tint(Theme.accent)
        .accessibilityIdentifier(ax)
    }

    // ---- the wake-up light

    private var wake: some View {
        HomeItem(icon: "sun.max", name: "Wake-up light", words: SmartHome.wakeWords(status), bad: status.wakeProblem != nil, id: "smarthome-wake", open: opens("wake")) {
            flip("wake", "Wake-up light", status.wakeOn, "smarthome-wake-on") { on in
                let first: [String]? = on && status.wakeLights.isEmpty ? status.lights.prefix(1).map(\.id) : nil
                _ = await change(SmartHome.wakeBody(on: on, lights: first), on ? "Wake-up light on" : "Wake-up light off")
            }
        } fold: {
            VStack(alignment: .leading, spacing: 8) {
                HomeFact("Starts") {
                    Picker("Starts", selection: Binding(get: { status.wakeMinutes }, set: { m in
                        Task { _ = await change(SmartHome.wakeBody(minutes: m), "Starts \(m) minutes before") }
                    })) {
                        ForEach(Set(SmartHome.rampMinutes + [status.wakeMinutes]).sorted(), id: \.self) { m in Text("\(m) min before").tag(m) }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("smarthome-wake-minutes")
                }
                Text("Lights").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                FlowRow(spacing: 8) {
                    ForEach(status.lights) { l in
                        let on = status.wakeLights.contains(l.id)
                        Button {
                            let picked = on ? status.wakeLights.filter { $0 != l.id } : status.wakeLights + [l.id]
                            Task { _ = await change(SmartHome.wakeBody(lights: picked), "Wake-up lights changed") }
                        } label: { Text(l.name).modifier(BankChipLook(on: on)) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityIdentifier("smarthome-wake-light-" + l.id)
                    }
                }
                HomeDays(days: status.wakeDays) { d in Task { _ = await change(SmartHome.wakeBody(days: d), "Wake-up days changed") } }
                Text(why).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }

    private var why: String {
        var first = ""
        if let w = status.wakeTime, let y = status.wakeWhy { first = "You wake at \(AppsResults.clockAp(w)) (\(y)). " }
        return first + "The time is the bed alarm’s; change it on the laptop’s Smart home page."
    }

    // ---- the schedules

    private func row(_ s: SmartHome.Schedule) -> some View {
        let name = SmartHome.scheduleName(s, status)
        return HomeItem(icon: s.echo != nil ? "speaker.wave.2" : s.kind == "off" ? "moon" : "clock", name: name, words: SmartHome.scheduleWhen(s),
                        id: "smarthome-sched-" + s.id, open: opens(s.id)) {
            flip(s.id, name, s.on, "smarthome-sched-on-" + s.id) { on in
                _ = await change(SmartHome.changeBody(s, on: on), "\(name): \(on ? "on" : "off")")
            }
        } fold: {
            HomeScheduleForm(status: status, was: s, close: { open = nil }, save: { d in await put(s, d) }, remove: {
                open = nil
                Task { _ = await change(SmartHome.removeBody(s.id), "Removed the \(AppsResults.clockAp(s.at)) schedule") }
            })
        }
    }

    private func add(_ d: HomeScheduleForm.Draft) async {
        let body = SmartHome.addBody(at: d.at, lights: d.lights ?? [], kind: d.kind ?? "off", value: d.value, days: d.days)
        if await change(body, "Scheduled for \(AppsResults.clockAp(d.at))") { open = nil }
    }

    private func put(_ s: SmartHome.Schedule, _ d: HomeScheduleForm.Draft) async {
        let body = SmartHome.changeBody(s, at: d.at, days: d.days, lights: d.lights, kind: d.kind, value: d.value)
        if await change(body, "Changed to \(AppsResults.clockAp(d.at))") { open = nil }
    }
}

/// A schedule, new or one he opened: at a time on some days, a light (or all of them) does one thing. One for the Echo keeps what it
/// says or runs; its time and days change here, its words on the laptop.
struct HomeScheduleForm: View {
    /// what goes to the hub; nil lights and kind: as they were
    struct Draft {
        var at: String
        var days: [String]
        var lights: [String]?
        var kind: String?
        var value: JSONValue
    }

    let status: SmartHome.Status
    let close: () -> Void
    let save: (Draft) async -> Void
    let remove: (() -> Void)?
    private let was: SmartHome.Schedule?
    @State private var at: Date
    @State private var days: [String]
    /// a light's id, "all", or "several": the lights it already has, when some were picked elsewhere
    @State private var target: String
    @State private var kind: String
    @State private var level: Double
    @State private var shade: String
    @State private var saving = false

    init(status: SmartHome.Status, was: SmartHome.Schedule?, close: @escaping () -> Void, save: @escaping (Draft) async -> Void, remove: (() -> Void)? = nil) {
        self.status = status
        self.was = was
        self.close = close
        self.save = save
        self.remove = remove
        _at = State(initialValue: Self.date(was?.at ?? "22:30"))
        _days = State(initialValue: was?.days ?? SmartHome.days)
        var to = status.lights.last?.id ?? ""
        if let was { to = was.lights.count == 1 ? was.lights[0] : SmartHome.coversAll(was, status) ? "all" : "several" }
        _target = State(initialValue: to)
        _kind = State(initialValue: was?.kind ?? "off")
        _level = State(initialValue: was?.kind == "brightness" ? Double(was?.value ?? "") ?? 50 : 50)
        _shade = State(initialValue: was?.kind == "color" ? was?.value ?? "warm_white" : "warm_white")
    }

    /// (a schedule without lights is the Echo's)
    private var echo: Bool { was.map { $0.lights.isEmpty } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HomeFact("At") {
                DatePicker("At", selection: $at, displayedComponents: .hourAndMinute).labelsHidden().accessibilityIdentifier("smarthome-add-at")
            }
            if echo {
                Text("What the Echo says or runs is changed on the laptop.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else {
                what
            }
            HomeDays(days: days) { days = $0 }
            HStack(spacing: 8) {
                if let remove {
                    Button(role: .destructive, action: remove) { Label("Remove", systemImage: "trash") }
                        .softButton().accessibilityIdentifier("smarthome-sched-remove-" + (was?.id ?? ""))
                }
                Spacer(minLength: 0)
                Button("Cancel") { withAnimation(Kit.snap) { close() } }.softButton().accessibilityIdentifier("smarthome-add-cancel")
                Button(was == nil ? "Add" : "Save") {
                    saving = true
                    Task {
                        await save(draft)
                        saving = false
                    }
                }
                .mainButton()
                .disabled(saving || days.isEmpty || (!echo && target.isEmpty))
                .accessibilityIdentifier("smarthome-add-save")
            }
            .font(.nx(.subheadline))
            .frame(minHeight: 44)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smarthome-add-form")
    }

    @ViewBuilder private var what: some View {
        HomeFact("Light") {
            Picker("Light", selection: $target) {
                ForEach(status.lights) { l in Text(l.name).tag(l.id) }
                if status.lights.count > 1 { Text("All lights").tag("all") }
                if target == "several" { Text("The lights it has").tag("several") }
                // (one light that is gone from the hub: the picker still says what it holds)
                if let gone = was?.lights.first, was?.lights.count == 1, !status.lights.contains(where: { $0.id == gone }) { Text("A light that is gone").tag(gone) }
            }
            .labelsHidden()
            .accessibilityIdentifier("smarthome-add-light")
        }
        HomeFact("Does") {
            Picker("Does", selection: $kind) {
                Text("On").tag("on")
                Text("Off").tag("off")
                Text("Brightness").tag("brightness")
                Text("Shade").tag("color")
            }
            .labelsHidden()
            .accessibilityIdentifier("smarthome-add-kind")
        }
        if kind == "brightness" {
            HStack(spacing: 10) {
                Slider(value: $level, in: 1...100).tint(Theme.accent).accessibilityLabel("Brightness").accessibilityIdentifier("smarthome-add-level")
                Text("\(Int(level.rounded()))%").font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.muted)
            }
            .frame(minHeight: 44)
        }
        if kind == "color" {
            HomeFact("Shade") {
                Picker("Shade", selection: $shade) {
                    ForEach(SmartHome.shades) { s in Text(s.label).tag(s.id) }
                    if !SmartHome.shades.contains(where: { $0.id == shade }) { Text(shade.replacingOccurrences(of: "_", with: " ").capitalized).tag(shade) }
                }
                .labelsHidden()
                .accessibilityIdentifier("smarthome-add-shade")
            }
        }
    }

    private var draft: Draft {
        var d = Draft(at: Self.words(at), days: SmartHome.days.filter(days.contains), lights: nil, kind: nil, value: .bool(true))
        if echo { return d }
        if target == "all" { d.lights = status.lights.map(\.id) } else if target != "several" { d.lights = [target] }
        d.kind = kind
        if kind == "brightness" { d.value = .number(level.rounded()) }
        if kind == "color" { d.value = .string(shade) }
        return d
    }

    private static func date(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 22, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }

    private static func words(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

/// A setting on one line: what it is, then its control.
private struct HomeFact<Control: View>: View {
    let name: String
    let control: Control
    init(_ name: String, @ViewBuilder control: () -> Control) { self.name = name; self.control = control() }

    var body: some View {
        HStack(spacing: 8) {
            Text(name).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityHidden(true)
            Spacer(minLength: 0)
            control
        }
        .frame(minHeight: 44)
    }
}

/// The week as seven letters to press.
private struct HomeDays: View {
    let days: [String]
    let pick: ([String]) -> Void

    private static let names = ["mon": "Monday", "tue": "Tuesday", "wed": "Wednesday", "thu": "Thursday", "fri": "Friday", "sat": "Saturday", "sun": "Sunday"]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SmartHome.days, id: \.self) { d in
                let on = days.contains(d)
                Button { pick(on ? days.filter { $0 != d } : days + [d]) } label: {
                    Text(d.prefix(1).uppercased()).font(.nx(.footnote, .medium)).foregroundStyle(on ? Theme.accent : Kit.muted)
                        .frame(maxWidth: 40, minHeight: 32)
                        .background(on ? Theme.accent.opacity(0.14) : Kit.hover, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.names[d] ?? d)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("smarthome-day-" + d)
            }
        }
    }
}
