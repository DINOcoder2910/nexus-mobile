import Foundation
import NexusCore

/// Reading his mail for What I pay for: `payingRead` runs where his Gmail is (the G14, through the hub's Mail door, as Applications'
/// admissions mail does), a batch of conversations at a time, and is asked again while it says there is more. What it finds is a
/// line of income/subscriptions.yaml there; sync brings it here, so the page never waits for it.
@MainActor
@Observable
final class PayingMail {
    static let shared = PayingMail()
    private(set) var reading = false
    /// one plain line when it can't be read from here
    private(set) var problem: String?
    /// a first reading goes through a year of mail; past this many batches it goes on by itself on the computer
    private static let most = 40

    /// `force`: he pulled the page down (else the computer reads at most every 15 minutes).
    func read(force: Bool) async {
        guard !reading else { return }
        reading = true
        defer { reading = false }
        var force = force
        for _ in 0..<Self.most {
            do {
                let r = try await MailService.shared.call("payingRead", force ? [("force", .bool(true))] : [])
                force = false
                problem = nil
                switch r["skipped"]?.string {
                case "nomail":
                    problem = "Your mail isn’t connected on your computer, so this is what was found before and what you added."
                    return
                // the computer is at it already: its answer comes with the next ask
                case "running": try? await Task.sleep(for: .seconds(4))
                case .some: return
                case nil:
                    if let e = r["error"]?.string, !e.isEmpty {
                        problem = "Your mail couldn’t be read: \(e)"
                        return
                    }
                    if (r["changed"]?.number ?? 0) > 0 || r["changed"]?.bool == true { AppServices.sync.syncNow() }
                    guard r["waiting"]?.bool == true else { return }
                }
            } catch let e as URLError where e.code == .timedOut {
                // a big batch goes on there after this device stopped waiting
                try? await Task.sleep(for: .seconds(4))
            } catch is CancellationError { return } catch let e as URLError where e.code == .cancelled { return } catch {
                problem = "Your mail can’t be read from here now, so this is the list as it was last read. " + ((error as? MailError)?.words ?? "The hub didn’t answer.")
                return
            }
            if Task.isCancelled { return }
        }
    }
}
