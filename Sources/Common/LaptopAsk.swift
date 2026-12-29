import Foundation
import NexusCore

/// One ask to Nexus on the laptop through the hub (POST /v2/ask), with this device's hub token: Speakers and Apps on the laptop.
/// What the code and the text mean is each one's own to say.
@MainActor
enum LaptopAsk {
    struct Answer { let code: Int; let text: String }

    static func send(_ body: JSONValue) async -> Result<Answer, SpeakersError> {
        let d = UserDefaults.standard
        let token = (Keychain.get("hub-token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hub = HTTPSyncTransport.hubURL(d.string(forKey: "sync.hubAddress") ?? ""), !token.isEmpty else {
            return .failure(SpeakersError(words: "Set up sync with the hub first (Settings › Sync)."))
        }
        var r = URLRequest(url: hub.appendingPathComponent("v2/ask"))
        r.httpMethod = "POST"
        r.timeoutInterval = 30
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        r.setValue(d.string(forKey: "sync.deviceName") ?? "iPad", forHTTPHeaderField: "X-Nexus-Device")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(body.text.utf8)
        do {
            let (data, resp) = try await URLSession.shared.data(for: r)
            return .success(Answer(code: (resp as? HTTPURLResponse)?.statusCode ?? 0, text: String(decoding: data, as: UTF8.self)))
        } catch {
            return .failure(SpeakersError(words: error.localizedDescription))
        }
    }
}
