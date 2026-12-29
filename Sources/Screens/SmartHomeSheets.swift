import SwiftUI
import NexusCore

/// Adding his lights (the laptop's AddLights): the steps, then the Access ID and Secret of his Tuya project, once; or one light by
/// hand with its device id and local key. What went wrong is said here, beside the fields.
struct AddLightsSheet: View {
    @State var hand: Bool
    /// asks the hub: what went wrong in words, or nil (the page then closes this)
    let send: (JSONValue) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var keyID = ""
    @State private var keySecret = ""
    @State private var center = "in"
    @State private var name = ""
    @State private var device = ""
    @State private var key = ""
    @State private var address = ""
    @State private var busy = false
    @State private var wrong: String?

    var body: some View {
        NavigationStack {
            Form {
                if hand { byHand } else { steps; keys }
                Section {
                    Button(hand ? "Get them all from Tuya instead" : "Add one light by hand") {
                        hand.toggle()
                        wrong = nil
                    }
                    .accessibilityIdentifier("smarthome-other-way")
                } footer: {
                    Text("Everything here runs on the G14, so it works with your other devices off.")
                }
            }
            .navigationTitle(hand ? "Add a light" : "Add your lights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("smarthome-add-close") } }
        }
    }

    private var steps: some View {
        Section {
            Text("Once this is done Nexus talks to each light on your home Wi-Fi itself: no cloud, no Wipro app, no Alexa needed. About 10 minutes, once.")
            Text("1. Move the lights to the free **Smart Life** app: remove each in Wipro Next, then add it in Smart Life (switch it off and on 3 times until it blinks).")
            Text("2. Make a free account at iot.tuya.com, then **Cloud › Create Cloud Project**: industry Smart Home, data center **India**.")
            Link("Open iot.tuya.com", destination: URL(string: "https://iot.tuya.com/")!)
            Text("3. In the project: **Devices › Link App Account**, and scan its code with Smart Life (Me › the scan icon).")
            Text("4. Copy the **Access ID** and **Access Secret** from the project's Overview here. The secret isn't kept.")
        }
    }

    private var keys: some View {
        Section {
            Picker("Data center", selection: $center) {
                ForEach(SmartHome.centers) { c in Text(c.label).tag(c.id) }
            }
            TextField("Access ID", text: $keyID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("smarthome-key-id")
            SecureField("Access Secret", text: $keySecret)
                .accessibilityIdentifier("smarthome-key-secret")
            problem
            Button(busy ? "Getting your lights…" : "Get my lights") {
                let body = SmartHome.keysBody(id: keyID, secret: keySecret, center: center)
                keySecret = ""
                run(body)
            }
            .disabled(busy || keyID.isEmpty || keySecret.isEmpty)
            .accessibilityIdentifier("smarthome-keys")
        }
    }

    private var byHand: some View {
        Section {
            TextField("Name", text: $name).accessibilityIdentifier("smarthome-hand-name")
            Group {
                TextField("Device ID", text: $device).accessibilityIdentifier("smarthome-hand-id")
                TextField("Local key (16 characters)", text: $key).accessibilityIdentifier("smarthome-hand-key")
                TextField("IP address (optional)", text: $address).accessibilityIdentifier("smarthome-hand-ip")
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            problem
            Button(busy ? "Adding it…" : "Add it") { run(SmartHome.handBody(name: name, id: device, key: key, ip: address)) }
                .disabled(busy || device.isEmpty || key.isEmpty)
                .accessibilityIdentifier("smarthome-hand-add")
        }
    }

    @ViewBuilder private var problem: some View {
        if let w = wrong { Text(w).foregroundStyle(Theme.soon).accessibilityIdentifier("smarthome-keys-error") }
    }

    private func run(_ body: JSONValue) {
        busy = true
        wrong = nil
        Task {
            wrong = await send(body)
            busy = false
        }
    }
}

/// The Echo (the laptop's Say): ask it anything as if he said it, announce something, or run one of its routines.
struct SayAlexaSheet: View {
    let status: SmartHome.Status
    /// asks the hub: what went wrong in words, or nil
    let send: (JSONValue) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var picked: String?
    @State private var say = ""
    @State private var busy = false
    @State private var wrong: String?

    private var echo: String { picked ?? status.echos.first?.serial ?? "" }
    private var empty: Bool { say.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if status.echos.count > 1 {
                        Picker("Echo", selection: Binding(get: { echo }, set: { picked = $0 })) {
                            ForEach(status.echos) { e in Text(e.name).tag(e.serial) }
                        }
                        .accessibilityIdentifier("smarthome-say-echo")
                    }
                    TextField("Words to announce, or a question for Alexa", text: $say)
                        .accessibilityIdentifier("smarthome-say")
                    if let w = wrong { Text(w).foregroundStyle(Theme.soon).accessibilityIdentifier("smarthome-say-error") }
                    HStack {
                        Button("Announce") { run("announce") }.mainButton().disabled(busy || empty).accessibilityIdentifier("smarthome-announce")
                        Button("Ask Alexa") { run("command") }.softButton().disabled(busy || empty).accessibilityIdentifier("smarthome-command")
                    }
                }
                if !status.routines.isEmpty {
                    Section("Routines") {
                        ForEach(status.routines, id: \.self) { r in Button("Run “\(r)”") { ask("routine", r) }.disabled(busy) }
                    }
                }
            }
            .navigationTitle("Say something")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("smarthome-say-close") } }
        }
        .presentationDetents([.medium, .large])
    }

    private func run(_ kind: String) { ask(kind, say.trimmingCharacters(in: .whitespaces)) { say = "" } }

    private func ask(_ kind: String, _ text: String, done: @escaping () -> Void = {}) {
        busy = true
        Task {
            wrong = await send(SmartHome.echoBody(echo, kind, text))
            busy = false
            if wrong == nil { done() }
        }
    }
}
