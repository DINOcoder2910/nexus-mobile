import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// What a form's answers come to, ready to be shown (nexus desktop/src/studio/form/ipad/core.ts `open`).
public struct StudioFormPage: Decodable, Equatable, Sendable {
    public struct Bar: Decodable, Equatable, Sendable {
        public var name: String
        public var n: Double
        /// "40%", or "" for an average place
        public var share: String
        /// how long the bar is, 0 to 1
        public var wide: Double
        public var right: Bool

        public init(name: String, n: Double, share: String, wide: Double, right: Bool) {
            self.name = name
            self.n = n
            self.share = share
            self.wide = wide
            self.right = right
        }
    }
    public struct Grid: Decodable, Equatable, Sendable {
        public struct Row: Decodable, Equatable, Sendable {
            public var name: String
            public var cells: [Int]
        }
        public var columns: [String]
        public var rows: [Row]
    }
    public struct Words: Decodable, Equatable, Sendable {
        /// the answer they are from
        public var id: String
        public var text: String
    }
    public struct Card: Decodable, Equatable, Sendable, Identifiable {
        public var id: String
        /// only a heading between the questions
        public var head: Bool?
        public var ask: String
        public var answered: Int?
        public var facts: String?
        public var bars: [Bar]?
        public var grid: Grid?
        public var words: [Words]?
    }
    public struct Person: Decodable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var said: String
    }
    public var title: String
    public var asks: Int
    /// answers.json is there and can't be read
    public var broken: Bool
    public var count: Int
    /// the files the form names, in its project's folder
    public var files: [String]
    public var usual: String?
    public var average: String?
    public var toMark: Int
    public var cards: [Card]
    /// the newest first
    public var people: [Person]
}

/// Everything one person answered.
public struct StudioFormPerson: Decodable, Equatable, Sendable, Identifiable {
    public struct Said: Decodable, Equatable, Sendable, Identifiable {
        public var id: String
        public var ask: String
        public var text: String
        public var blank: Bool
        public var mark: String?
    }
    public var id: String
    public var name: String
    public var came: String
    public var score: String?
    public var said: [Said]
}

/// The laptop's own rules of a form (which questions show, marks, totals, how an answer is said), bundled into Resources/formcore.js by
/// nexus desktop/tools/formpage.mjs (tools/studio/forms.mjs copies it) and run in JavaScriptCore. It remembers the form it opened last.
public final class StudioFormCore {
    public private(set) var lastError: String?
    #if canImport(JavaScriptCore)
    private var core: JSValue?
    private var context: JSContext?
    #endif

    public init() {}

    /// nil: the form itself can't be read.
    public func open(_ files: StudioFormFiles) -> StudioFormPage? { open(form: files.form, answers: files.answers) }

    public func open(form: String, answers: String?) -> StudioFormPage? {
        guard let t = call("open", [form, answers]) else { return nil }
        return try? JSONDecoder().decode(StudioFormPage.self, from: Data(t.utf8))
    }

    public func person(_ id: String) -> StudioFormPerson? {
        guard let t = call("person", [id]) else { return nil }
        return try? JSONDecoder().decode(StudioFormPerson.self, from: Data(t.utf8))
    }

    private func call(_ name: String, _ args: [String?]) -> String? {
        #if canImport(JavaScriptCore)
        lastError = nil
        guard let core = load(), let fn = core.objectForKeyedSubscript(name) else { return nil }
        let given: [Any] = args.map { (a: String?) -> Any in
            if let a { return a }
            return NSNull()
        }
        guard let r = fn.call(withArguments: given), r.isString else { return nil }
        return r.toString()
        #else
        return nil
        #endif
    }

    #if canImport(JavaScriptCore)
    private func load() -> JSValue? {
        if let core { return core }
        guard let url = Bundle.module.url(forResource: "formcore", withExtension: "js"), let code = try? String(contentsOf: url, encoding: .utf8),
              let ctx = JSContext() else { lastError = "formcore.js is missing"; return nil }
        ctx.exceptionHandler = { [weak self] _, e in self?.lastError = e?.toString() }
        ctx.evaluateScript(code, withSourceURL: url)
        guard let c = ctx.objectForKeyedSubscript("NexusFormCore"), c.isObject else { lastError = lastError ?? "formcore.js did not load"; return nil }
        context = ctx
        core = c
        return c
    }
    #endif
}
