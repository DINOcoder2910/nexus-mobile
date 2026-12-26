import Foundation
import Network
import UIKit
import NexusCore

/// Hands the Home Screen icons' profile to Safari, the only app iOS takes a profile from. It listens on this device alone
/// (127.0.0.1), on a port the system picks and a path nobody can guess, and stops soon after the profile was fetched, or after two
/// minutes, or when iOS ends the app's time in the background (Nexus goes behind Safari as the address opens). What it answers is
/// NexusCore HomeIcons.answer and reply.
@MainActor
final class HomeIconServer {
    static let shared = HomeIconServer()

    private var listener: NWListener?
    private var profile = Data()
    private var path = ""
    private var starting: CheckedContinuation<UInt16?, Never>?
    private var stopping: Task<Void, Never>?
    private var background: UIBackgroundTaskIdentifier = .invalid

    /// Starts serving this profile; the address to open, nil when it couldn't listen.
    func serve(_ data: Data) async -> URL? {
        stop()
        profile = data
        path = "/" + UUID().uuidString.lowercased() + "/nexus.mobileconfig"
        let how = NWParameters.tcp
        how.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        guard let made = try? NWListener(using: how) else { return nil }
        listener = made
        background = UIApplication.shared.beginBackgroundTask(withName: "Nexus icons") {
            MainActor.assumeIsolated { HomeIconServer.shared.stop() }
        }
        // the handlers run on the main queue, which is the main actor's
        made.newConnectionHandler = { connection in
            MainActor.assumeIsolated { HomeIconServer.shared.take(connection) }
        }
        made.stateUpdateHandler = { [weak made] state in
            MainActor.assumeIsolated {
                let me = HomeIconServer.shared
                guard let made, me.listener === made else { return }
                switch state {
                case .ready: me.started(made.port?.rawValue)
                case .waiting, .failed: me.stop()
                default: break
                }
            }
        }
        let port: UInt16? = await withCheckedContinuation { (c: CheckedContinuation<UInt16?, Never>) in
            starting = c
            made.start(queue: .main)
        }
        guard let port else { return nil }
        stop(after: 120)
        return URL(string: "http://127.0.0.1:\(port)\(path)")
    }

    func stop() {
        stopping?.cancel()
        stopping = nil
        started(nil)
        listener?.cancel()
        listener = nil
        profile = Data()
        path = ""
        if background != .invalid {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
    }

    private func started(_ port: UInt16?) {
        let c = starting
        starting = nil
        c?.resume(returning: port)
    }

    private func stop(after seconds: Double) {
        stopping?.cancel()
        stopping = Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            stop()
        }
    }

    private func take(_ connection: NWConnection) {
        connection.start(queue: .main)
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ before: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, done, error in
            MainActor.assumeIsolated {
                let sent: Data = before + (data ?? Data())
                let me = HomeIconServer.shared
                let answer = HomeIcons.answer(sent, path: me.path)
                if answer == .wait {
                    if done || error != nil { connection.cancel() } else { me.read(connection, sent) }
                    return
                }
                me.send(answer, connection)
            }
        }
    }

    private func send(_ answer: HomeIcons.Answer, _ connection: NWConnection) {
        let out = HomeIcons.reply(answer, profile: profile)
        connection.send(content: out, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { error in
            MainActor.assumeIsolated {
                connection.cancel()
                // a few seconds more, in case Safari asks again once Allow is pressed
                if answer == .profile, error == nil { HomeIconServer.shared.stop(after: 10) }
            }
        })
    }
}
