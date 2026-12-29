// A stand-in for Apple's Translation, from its documentation: what Travel uses (Sources/Travel/TravelTranslator.swift).
import Foundation
@_exported import SwiftUI

public class TranslationSession {
    public struct Configuration: Equatable, Sendable {
        public init(source: Locale.Language? = nil, target: Locale.Language? = nil) { fatalError() }
        public var source: Locale.Language?
        public var target: Locale.Language?
        public mutating func invalidate() { fatalError() }
    }
    public struct Response: Sendable {
        public let sourceText: String
        public let targetText: String
    }
    init() { fatalError() }
    public func prepareTranslation() async throws { fatalError() }
    public func translate(_ string: String) async throws -> TranslationSession.Response { fatalError() }
}

public class LanguageAvailability {
    @frozen public enum Status: Sendable { case installed, supported, unsupported }
    public init() { fatalError() }
    public func status(from source: Locale.Language, to target: Locale.Language?) async -> LanguageAvailability.Status { fatalError() }
}

extension View {
    nonisolated public func translationTask(_ configuration: TranslationSession.Configuration?, action: @escaping (TranslationSession) async -> Void) -> some View { self }
}
