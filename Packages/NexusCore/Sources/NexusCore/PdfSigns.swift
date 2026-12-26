import Foundation

/// A digital signature in a PDF as the laptop's checker reports it (nexus desktop/src/pdf/digital.ts `Sign`, run on the iPad in
/// PdfEngine's page), and the words for it: the bar over a signed PDF and its details say what the laptop's say (IdSign.tsx).
public struct PdfSign: Decodable, Equatable, Sendable {
    public enum Status: String, Decodable, Sendable { case good, changed, invalid, unknown }
    public enum Tone: Sendable { case good, warn, bad }

    public var status: Status
    /// the status in a sentence, and more worth knowing
    public var why: String
    public var notes: [String]
    public var who, email, org, issuer: String
    /// made by the signer, nobody else vouches for the name
    public var selfMade: Bool
    public var from, to, when: String?
    public var stamped: Bool
    public var expired: String?
    public var reason, place: String
    /// 1: no changes at all, 2: filling in the form and signing, 3: that and comments
    public var certifies: Int?
    public var whole: Bool
    public var how, field: String
    /// from 1
    public var page: Int?
    /// a time stamp over the file, by a service, not a person
    public var stamp: Bool

    enum CodingKeys: String, CodingKey {
        case status, why, notes, who, email, org, issuer, selfMade = "self", from, to, when, stamped, expired, reason, place, certifies, whole, how, field, page, stamp
    }

    public static func read(_ json: Data) -> [PdfSign]? { try? JSONDecoder().decode([PdfSign].self, from: json) }

    public var name: String { who.isEmpty ? (stamp ? "A time-stamp service" : "Someone") : who }
    public var title: String {
        switch status {
        case .good: return "Not changed since"
        case .changed: return "Changed after it was signed"
        case .invalid: return "Not a valid signature"
        case .unknown: return "Can’t be checked"
        }
    }
    public var tone: Tone {
        switch status {
        case .good: return expired == "then" ? .warn : .good
        case .unknown: return .warn
        case .changed, .invalid: return .bad
        }
    }

    /// what there is to tell of it, line by line
    public func rows() -> [(String, String)] {
        var out: [(String, String)] = []
        if let when { out.append(("Signed", Self.at(when) + (stamped ? ", confirmed by a time stamp" : ", by the signer’s own clock"))) }
        for (k, v) in [("Reason", reason), ("Place", place), ("Email", email), ("Works for", org)] where !v.isEmpty { out.append((k, v)) }
        if !who.isEmpty {
            var s = selfMade ? "Made by the signer; nobody else vouches for the name" : "Issued by " + (issuer.isEmpty ? "an issuer it doesn’t name" : issuer)
            if let to {
                switch expired {
                case "then": s += ". Not in date when signed (\(Self.day(from ?? "")) to \(Self.day(to)))"
                case nil: s += ", until \(Self.day(to))"
                default: s += ". Ran out on \(Self.day(to)), after signing"
                }
            }
            out.append(("Certificate", s))
        }
        if let certifies {
            out.append(("Certifies", "Allowed after: " + (certifies == 1 ? "no changes at all" : certifies == 3 ? "filling in the form, signing and comments" : "filling in the form and signing")))
        }
        if !how.isEmpty { out.append(("Made with", how)) }
        return out
    }

    /// said under every list of signatures
    public static let honest = "Nexus proves whether the file was changed and which certificate signed it. It doesn’t check the issuer against a list of trusted ones, or whether the certificate was taken back since, so be sure of who it is another way when it matters."

    // MARK: all of a PDF's together

    /// one of them still holds, or can't be judged: a change would break it
    public static func standing(_ signs: [PdfSign]) -> Bool { signs.contains { $0.status == .good || $0.status == .unknown } }
    /// whoever certified it allowed no changes, and signing is one
    public static func closed(_ signs: [PdfSign]) -> Bool { signs.contains { $0.certifies == 1 && $0.status == .good } }

    public static func people(_ signs: [PdfSign]) -> String {
        var names: [String] = []
        for s in signs where !s.who.isEmpty && !s.stamp && !names.contains(s.who) { names.append(s.who) }
        guard let last = names.last else { return signs.first?.name ?? "someone" }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// the bar over a signed PDF. `touched`: changed here since, and not saved yet
    public static func bar(_ signs: [PdfSign], touched: Bool) -> (tone: Tone, words: String) {
        let who = people(signs), many = signs.count > 1
        if touched { return (.warn, "Signed by \(who), and you have changed it since: once saved, the signature no longer holds") }
        if signs.contains(where: { $0.status == .invalid }) { return (.bad, "Not a valid signature" + (many ? " among those in this PDF" : ": don’t trust what it says")) }
        if signs.contains(where: { $0.status == .changed }) { return (.bad, "Changed after it was signed by \(who)") }
        if signs.contains(where: { $0.status == .unknown }) { return (.warn, "Can’t be checked: \(many ? "one of its signatures is" : "its signature is") one Nexus can’t confirm") }
        let late = signs.contains { $0.expired == "then" }
        return (late ? .warn : .good, "Signed by \(who), not changed since" + (late ? "; the certificate wasn’t in date when it was signed" : ""))
    }

    /// a quick look: every digital signature has a /ByteRange written plainly
    public static func hasOne(_ d: Data) -> Bool { d.range(of: Data("/ByteRange".utf8)) != nil }

    // MARK: days

    public static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }
    public static func day(_ iso: String) -> String { date(iso).map { $0.formatted(date: .long, time: .omitted) } ?? "" }
    static func at(_ iso: String) -> String { date(iso).map { $0.formatted(date: .long, time: .shortened) } ?? "" }
}
