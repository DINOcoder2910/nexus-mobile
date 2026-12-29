import Foundation

/// What a captured thing is, worked out here on the device: his words, and the lines read off a picture.
///
/// The one rule before all others: a title, a name, a site or a note is shown without a press and is searchable, so nothing that may be
/// secret goes there. What can't be placed makes the whole of it a note with all his words hidden. The rules are shared with the laptop:
/// Fixtures/shared/wallet-catch.json.
public enum WalletGuess {
    /// said: his words without the ask; seen: a picture's lines, top to bottom
    public static func form(said: String, seen: [String] = [], today: String = Days.today()) -> WalletForm {
        let words = said.trimmed
        let lines = seen.map(\.trimmed).filter { !$0.isEmpty }
        guard !words.isEmpty else { return picture(lines, today) ?? WalletForm("note") }
        for kind in [key, login, card, id, pass] {
            switch kind(WalletScan(words, today), lines) {
            case .no: continue
            case .unsure: return hidden(words)
            case .form(let f): return isSafe(f) ? f : hidden(words)
            }
        }
        let left = WalletScan(words, today).left
        guard left.isClean else { return hidden(words) }
        if var f = picture(lines, today) {
            if f["title"].isEmpty { f["title"] = left.phrase(6) }
            return isSafe(f) ? f : hidden(words)
        }
        // (words that say nothing we know may be a password of plain words)
        guard left.words.contains(where: WalletVocabulary.knows) else { return hidden(words) }
        var f = WalletForm("note")
        if left.words.count <= 6, !words.contains(where: \.isNewline) { f["title"] = capital(words) } else { f["text"] = words }
        return f
    }

    enum Try { case no, unsure, form(WalletForm) }

    // MARK: a note that shows nothing

    private static func hidden(_ words: String) -> WalletForm {
        var f = WalletForm("note")
        f["hidden"] = words
        f["title"] = harmless(words)
        return f
    }
    /// A name made only of words from our own list, and only of those before the value: "Door code", "Gym locker".
    private static func harmless(_ words: String) -> String {
        let t = WalletRx.plain(words)
        var part = words, tail = ""
        if let m = WalletRx.first(reversed, t) {
            part = (words as NSString).substring(with: m.range(at: 1))
        } else if let m = WalletRx.first("(?i)\(edge)(\(secretWord))\(stop)\(meant)", t) {
            let at = m.range(at: 1)
            let about = m.range(at: 2)
            part = (words as NSString).substring(to: at.location) + " " + (about.location == NSNotFound ? "" : (words as NSString).substring(with: about))
            tail = (words as NSString).substring(with: at).lowercased()
        }
        var out: [String] = []
        for w in part.split(whereSeparator: \.isWhitespace).map({ WalletLeft.bare(String($0)) }) where WalletVocabulary.knows(w) && !out.contains(w) && out.count < 4 { out.append(w) }
        if !tail.isEmpty, out.last?.lowercased() != tail { out.append(tail) }
        return capital(out.joined(separator: " "))
    }
    static func capital(_ t: String) -> String {
        guard let first = t.split(separator: " ").first, first.lowercased() == String(first) else { return t }
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// The last look: no secret of the form stands in a field that is shown.
    private static func isSafe(_ f: WalletForm) -> Bool {
        func bare(_ t: String) -> String { t.lowercased().filter { $0.isLetter || $0.isNumber } }
        let shown = ["title", "name", "note", "text", "site", "user", "bank", "service", "issuer", "country", "carrier", "from", "to", "place"].map { f[$0] }.filter { !$0.isEmpty }
        for s in ["number", "cvv", "pin", "password", "otp", "key", "secret", "hidden", "born"] {
            let v = f[s].lowercased(), b = bare(v)
            guard v.count >= 3 else { continue }
            if shown.contains(where: { $0.lowercased().contains(v) || b.count >= 3 && bare($0).contains(b) }) { return false }
        }
        return true
    }

    // MARK: how a value is told

    static let edge = #"(?<![\p{L}\p{N}_])"#
    static let stop = #"(?![\p{L}\p{N}_])"#
    static let secretWord = #"(?:pins?|cvv2?|cvc2?|passwords?|passcodes?|pass ?phrase|passwd|pwd|pw|codes?|otp|keys?|secrets?|tokens?|mnemonic|seed|combination|combo|credentials|ssn)"#
    private static let passWord = #"(?:passwords?|passcodes?|pass ?phrase|passwd|pwd|pw)"#
    /// "for the gym is": what it belongs to, before the value
    private static let meant = #"(?:\s+(?:for|to|of|on|at)\s+((?:[\p{L}'&.-]+\s+){1,4}?)(?=is\s|=|:))?"#
    private static let says = #"(?:\s*(?:is\s*:|is(?=\s)|are(?=\s)|was(?=\s)|=|:|[–—-](?=\s)))?\s*"#
    /// "Hunter2 is my netflix password": the value came first
    private static let reversed = "(?i)\\s(?:is|are|=)\\s+(?:(?:my|the|our)\\s+)?([^\\n]{0,40}?\(edge)\(secretWord))[\\s.!]*$"
    private static let numbered = #"(?:\s*(?:number|no\.?|num|#)(?![\p{L}\p{N}]))?"#
    /// where a name or a few words end
    private static let label = "(?:pin|cvv2?|cvc2?|\(passWord)|pass|user|username|email|login|exp|expiry|expires?|valid|name|number|no|codes?|otp|key|secret|token|dob|born|date|issued|from|to|on|at|seat|gate|and|card|is)"
    private static let until = "(?=\\s*(?:$|[\\n,;:()\\u0001\\d]|\\s\(label)\(stop)))"
    private static let name = #"([\p{L}][\p{L}.']*(?:\s+[\p{L}][\p{L}.']*){0,3}?)"#

    // MARK: a password

    private static func login(_ scan: WalletScan, _ seen: [String]) -> Try {
        var s = scan, f = WalletForm("login")
        let setup = s.value("(?i)otpauth://[^\\s?]*\\?\\S*?secret=([A-Z2-7]{16,})\\S*") ?? s.value("(?i)\(edge)(?:(?:2fa|totp|otp|authenticator|two[- ]factor|sign[- ]in code|set-?up)\\s+)+(?:key|secret|code)\(says)([A-Z2-7]{16,}|[A-Z2-7]{4}(?: [A-Z2-7]{4}){3,})\(stop)")
        if let setup { f["otp"] = setup.filter { !$0.isWhitespace } }
        let mail = #"[\p{L}\p{N}._%+-]+@[\p{L}\p{N}-]+(?:\.[\p{L}\p{N}-]+)+"#
        // ("pass" alone is a bus pass, unless a name to sign in with is there too)
        let named = s.has("(?i)\(edge)user(?:\\s?name)?\(stop)|\(mail)") || s.has("(?i)\(edge)pass\\s*[:=]")
        let word = "(?i)\(edge)(?<!boarding )(?<!bus )\(named ? "(?:\(passWord)|pass)" : passWord)\(stop)"
        var pressed = false
        if let m = s.match(word + meant + says) {
            // the value first: which words are it can't be told
            if s.has(reversed) { return .unsure }
            let (about, from) = s.belongs(m, 1)
            guard let v = s.secret(from) else {
                guard !seen.isEmpty, setup == nil else { return setup == nil ? .unsure : .no }
                s.take(m.range)
                guard s.left.words.allSatisfy(WalletVocabulary.knows) else { return .unsure }
                f["site"] = s.left.phrase(4)
                return .form(read(seen, into: f))
            }
            // "password netflix": the name of a site, or a word that only leads to the value
            if !v.quoted, WalletVocabulary.isLink(v.text) || WalletVocabulary.knows(v.text) { return .unsure }
            let after = s.rest(v.end, "(?i)[\\n]|\\s(?:and\\s+)?(?:\(label)|user\\s?name|site|website|for)\(stop)|\(mail)|https?://")
            guard after.words.allSatisfy({ WalletVocabulary.knows($0) || WalletRx.first("^\(host)$", $0 as NSString) != nil }) else { return .unsure }
            f["password"] = v.text
            s.take(NSRange(location: from, length: v.end - from))
            s.take(NSRange(location: m.range.location, length: from - m.range.location))
            if about.location != NSNotFound {
                let what = WalletLeft(s.text(about))
                guard what.isClean else { return .unsure }
                f["site"] = what.phrase(4)
            }
            pressed = true
        }
        let first = s.taken.map(\.location).min() ?? Int.max
        var user = s.value("(?i)\(edge)(?:user\\s*-?(?:\\s?name|\\s?id)?|e-?mail(?: address| id)?|(?:customer|login|client) id)\(stop)\(says)(\\S+)")
        if user == nil { user = s.value("(?i)\(edge)(?:login|account|id)\(stop)\\s*[:=]?\\s*(\(mail))") ?? s.value("(\(mail))") }
        if let u = user.map(WalletLeft.bare) {
            let isMail = WalletRx.first("^\(mail)$", u as NSString) != nil
            if !isMail, WalletVocabulary.isLink(u) || WalletCard.digits(u).count >= 12 || WalletRx.first(#"[^\p{L}\p{N}._+-]"#, u as NSString) != nil || WalletRx.first("(?i)^\(label)$", u as NSString) != nil { return .unsure }
            f["user"] = u
            if !pressed, setup == nil {
                // "netflix a@example.com Hunter2!"
                guard isMail, let m = s.match(#"\x{0001}+[\s,:/]+(\S+)\s*$"#), WalletLeft.isRandom(s.text(m.range(at: 1))) else { return .unsure }
                f["password"] = s.text(m.range(at: 1))
                s.take(m.range(at: 1))
                pressed = true
            }
        }
        guard pressed || setup != nil else { return .no }
        if let at = s.match("(?i)\(edge)((?:https?://)?\(host)(/[\\p{L}/_-]*)?)(?=[\\s,;]|$)") {
            f["site"] = WalletForm.host(s.text(at.range(at: 1)))
            s.take(at.range)
        }
        let left = s.left
        guard left.isClean, left.places.allSatisfy({ $0.at < first || WalletVocabulary.knows($0.word) }), left.words.count <= 4 else { return .unsure }
        let said = left.without(["site", "website", "app", "account", "login", "url", "sign", "log"])
        if !f["site"].contains(".") { f["site"] = [said, f["site"]].filter { !$0.isEmpty }.joined(separator: " ") } else if !said.isEmpty { f["title"] = capital(said) }
        guard WalletLeft(f["site"]).isClean || f["site"].contains(".") else { return .unsure }
        return .form(read(seen, into: f))
    }
    private static let host = #"(?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,12}"#

    /// "Password: x" on a picture, for a login that has none yet
    private static func read(_ seen: [String], into form: WalletForm) -> WalletForm {
        var f = form
        for l in seen {
            if f["password"].isEmpty, let v = WalletScan(l).peek("(?i)^\(passWord)\\s*[:=]\\s*(\\S+)$") { f["password"] = v }
            if f["user"].isEmpty, let v = WalletScan(l).peek(#"(?i)^(?:user\s?(?:name|id)?|e-?mail)\s*[:=]\s*([\p{L}\p{N}._%+@-]+)$"#), !WalletVocabulary.isLink(v) { f["user"] = v }
        }
        return f
    }

    // MARK: a key

    private static func key(_ scan: WalletScan, _ seen: [String]) -> Try {
        var s = scan, f = WalletForm("key")
        let known = #"(?<![\p{L}\p{N}_-])((?:sk-|sk_|pk_|rk_|ghp_|gho_|ghs_|github_pat_|glpat-|xox[abps]-|hf_|npm_|AKIA|ASIA|AIza|eyJ)[A-Za-z0-9_.-]{8,})(?=[\s,;"']|$)"#
        let codes = #"(?:recovery|back-?up|reset)\s+(?:codes?|phrase|key)|seed\s+phrase"#
        let named = #"(?:(?:api|access|licen[cs]e|product|activation|encryption|private|ssh|serial|secret|auth|bot|personal)\s+)+(?:keys?|tokens?|numbers?)|tokens?"#
        var title = ""
        if let v = s.value(known) {
            f["key"] = v
            s.drop("(?i)\(edge)(?:\(named)|key)\(stop)")
        } else if let m = s.match("(?i)\(edge)(\(codes))\(stop)" + meant + says) {
            // all that follows is theirs
            let (about, from) = s.belongs(m, 2)
            let r = NSRange(location: from, length: s.t.length - from)
            let v = s.text(r).trimmed, words = WalletLeft(v).places.map(\.word)
            let seed = s.text(m.range(at: 1)).lowercased().hasSuffix("phrase")
            guard !words.isEmpty, !s.has(reversed), seed ? words.count >= 3 : words.allSatisfy({ WalletLeft.isRandom($0) || WalletCard.digits($0).count >= 3 }) else { return .unsure }
            f["key"] = v
            title = s.text(m.range(at: 1)).lowercased()
            s.take(r)
            s.takeKeeping(NSRange(location: m.range.location, length: from - m.range.location), about)
        } else if let m = s.match("(?i)\(edge)(\(named))\(stop)" + meant + says) {
            let (about, from) = s.belongs(m, 2)
            guard !s.has(reversed), let v = s.secret(from), v.quoted || WalletLeft.isRandom(v.text) || WalletCard.digits(v.text).count >= 4 else { return .unsure }
            f["key"] = v.text
            let kind = s.text(m.range(at: 1)).lowercased()
            if !kind.hasPrefix("api"), !kind.contains("token") { title = kind }
            s.take(NSRange(location: from, length: v.end - from))
            s.takeKeeping(NSRange(location: m.range.location, length: from - m.range.location), about)
        } else { return .no }
        let first = s.taken.map(\.location).min() ?? 0
        if let m = s.match("(?i)\(edge)(?:its\\s+)?secret(?:\\s+(?:access\\s+)?key)?\(stop)\(says)"), let v = s.secret(m.range.location + m.range.length) {
            guard v.quoted || WalletLeft.isRandom(v.text) else { return .unsure }
            f["secret"] = v.text
            s.take(NSRange(location: m.range.location, length: v.end - m.range.location))
        }
        if let d = s.date("(?:expires?|expiry|valid (?:till|until))") { f["expires"] = d }
        let left = s.left
        guard left.isClean, left.words.count <= 4, left.places.allSatisfy({ $0.at < first || WalletVocabulary.knows($0.word) }) else { return .unsure }
        f["service"] = left.phrase(4)
        if !title.isEmpty { f["title"] = capital([left.phrase(4), title].filter { !$0.isEmpty }.joined(separator: " ")) }
        return .form(f)
    }

    // MARK: a card

    private static let networks: [(String, String)] = [("american express", "American Express"), ("amex", "American Express"), ("master ?card", "Mastercard"), ("visa", "Visa"), ("rupay", "RuPay"), ("maestro", "Maestro"), ("diners(?: club)?", "Diners Club"), ("discover", "Discover")]
    private static let otherCards = "(?i)\(edge)(?:id|sim|library|membership|gift|metro|sd|business|pan|aadhaa?r|loyalty|health|insurance|boarding|report|green|graphics)\\s+cards?\(stop)"

    /// A number whose check digit fits, out of a run that may go on with the month and the CVV
    private static func number(_ s: inout WalletScan) -> String? {
        for m in WalletRx.all(#"(?<![\p{L}\p{N}])\d(?:[ -]?\d){14,}"#, s.t) {
            var d = "", end = 0
            let run = s.t.substring(with: m.range) as NSString
            for i in 0..<run.length {
                let c = run.substring(with: NSRange(location: i, length: 1))
                guard c != " ", c != "-" else { continue }
                d += c
                let whole = i + 1 == run.length || [" ", "-"].contains(run.substring(with: NSRange(location: i + 1, length: 1)))
                if whole, passes(d) { end = i + 1; break }
            }
            guard end > 0 else { continue }
            s.take(NSRange(location: m.range.location, length: end))
            return d
        }
        return nil
    }
    private static func passes(_ d: String) -> Bool {
        guard let n = WalletCard.network(d), d.count == (n == "American Express" ? 15 : 16) else { return false }
        return !WalletCard.looksWrong(d)
    }

    private static func card(_ scan: WalletScan, _ seen: [String]) -> Try {
        var s = scan, f = WalletForm("card")
        // (these have a PIN of their own)
        let other = s.has(otherCards) || s.has("(?i)\(edge)(?:upi|phone|sim|locker|door|gate|safe|laptop|tablet|passport)\(stop)")
        let whole = number(&s)
        if whole == nil, other { return .no }
        let bank = WalletVocabulary.bank(s.t)
        let visa = s.has("(?i)\(edge)visa\(stop)")
        let isCard = s.has("(?i)\(edge)(?:cards?|debit|credit|atm)\(stop)") || networks.contains { $0.0 != "visa" && $0.0 != "discover" && s.has("(?i)\(edge)\($0.0)\(stop)") }
        guard whole != nil || isCard || bank != nil || visa else { return .no }
        if let whole { f["number"] = whole }

        let about = #"(?:\s+(?:for|of|to)\s+((?:[\p{L}'&]+\s+){1,4}?)(?=is\s|=|:|\d))?"#
        if let v = s.labelled("(?:atm\\s+)?pin(?:\\s*(?:code|number|no))?", about, #"(\d{4,12}|\d(?: \d){3,5})(?![ ]?\d)"#) { f["pin"] = v }
        if let v = s.labelled("(?:cvv2?|cvc2?|csc|security code)", about, #"(\d{3,4})(?!\d)"#) { f["cvv"] = v }
        if let e = s.expiry(whole != nil || !f["cvv"].isEmpty) { f["expiry"] = e }
        if whole != nil, f["cvv"].isEmpty, let v = s.value(#"(?<![\p{L}\p{N}/.-])(\d{3})(?![\p{L}\p{N}/.-])"#) { f["cvv"] = v }
        // part of a number, or one with a digit wrong: the field is secret, and says so itself
        if whole == nil, isCard || visa && !f["pin"].isEmpty, !s.has("(?i)\(edge)(?:ending|ends|last)\(stop)"),
           let v = s.value(#"(?<![\p{L}\p{N}/.-])(\d(?:[ -]?\d){3,18})(?![\p{L}\p{N}/.-])"#) { f["number"] = v }
        let filled = ["number", "pin", "cvv", "expiry"].contains { !f[$0].isEmpty }
        guard filled || isCard else { return .no }
        if whole == nil, !isCard, f["pin"].isEmpty, f["cvv"].isEmpty { return .no }

        for (w, n) in networks where s.has("(?i)\(edge)\(w)\(stop)") {
            if w == "discover", !isCard { continue }
            s.drop("(?i)\(edge)\(w)\(stop)")
            f["network"] = n
        }
        for t in ["debit", "credit"] where s.has("(?i)\(edge)\(t)\(stop)") {
            f["type"] = f["type"].isEmpty ? t : ""
            s.drop("(?i)\(edge)\(t)\(stop)")
        }
        if let bank { f["bank"] = bank.name; s.take(bank.range) }
        if let v = s.labelled("(?:card ?holder(?:'s)?(?: name)?|name(?: on (?:it|the card|card))?)", "", name + until) {
            guard WalletLeft(v).isClean else { return .unsure }
            f["name"] = v
        }
        let left = s.left
        guard left.isClean else { return .unsure }
        f["note"] = capital(left.without(["card", "cards", "atm", "bank"]))
        return .form(fill(f, card: seen, scan.today))
    }

    private static func fill(_ form: WalletForm, card seen: [String], _ today: String) -> WalletForm {
        var f = form, at: Int?
        for (i, l) in seen.enumerated() {
            var s = WalletScan(digits(l), today)
            if let n = number(&s) {
                // (another card's picture must not mix with the number he typed)
                if !f["number"].isEmpty, WalletCard.digits(f["number"]) != n { return form }
                f["number"] = n
                at = i
                break
            }
        }
        guard let at else { return f }
        let all = seen.joined(separator: "\n") as NSString
        if f["bank"].isEmpty, let b = WalletVocabulary.bank(all) { f["bank"] = b.name }
        let types = ["debit", "credit"].filter { WalletRx.first("(?i)\(edge)\($0)\(stop)", all) != nil }
        if f["type"].isEmpty, types.count == 1 { f["type"] = types[0] }
        if f["expiry"].isEmpty {
            // "valid from" and "valid thru" stand side by side: the later one
            let dates = seen.flatMap { l in WalletRx.all(#"(?<![\d/])(\d{2})\s?/\s?(\d{2}|20\d{2})(?![\d/])"#, l as NSString).compactMap { m in WalletScan.expiry((l as NSString).substring(with: m.range), today) } }
            if let last = dates.max(by: { WalletCard.expiryStored($0) ?? "" < WalletCard.expiryStored($1) ?? "" }) { f["expiry"] = last }
        }
        if f["cvv"].isEmpty {
            f["cvv"] = seen.compactMap { WalletScan($0).peek(#"(?i)^(?:cvv2?|cvc2?)\s*[:.]?\s*(\d{3,4})$"#) }.first ?? seen.first { WalletRx.first(#"^\d{3}$"#, $0 as NSString) != nil } ?? ""
        }
        if f["name"].isEmpty {
            // in capitals, under the number, and none of a card's own words
            let own = seen.dropFirst(at + 1).first { l in
                WalletRx.first(#"^[A-Z][A-Z.']*(?: [A-Z][A-Z.']*){1,3}$"#, l as NSString) != nil
                    && !l.lowercased().split(separator: " ").contains { WalletVocabulary.knows(String($0)) || WalletVocabulary.onCards.contains(String($0)) }
                    && WalletVocabulary.bank(l as NSString) == nil
            }
            if let own { f["name"] = own.capitalized }
        }
        return f
    }
    /// A line that is all but digits, with the letters a camera takes for them put right
    private static func digits(_ l: String) -> String {
        let n = l.filter { $0.isASCII && $0.isNumber }.count
        guard n >= 11 else { return l }
        return String(l.map { ["O": "0", "o": "0", "I": "1", "l": "1", "S": "5", "B": "8"][$0] ?? $0 })
    }

    // MARK: an ID

    private static let ids: [(String, String, String)] = [
        ("passport", "Passport", ""), ("a(?:a)?dh?aa?r(?: card)?|uidai", "Aadhaar", ""),
        ("(?:driving|driver'?s?) licen[cs]e|dl(?= (?:no|number|[a-z]{2}))", "Driving licence", ""),
        ("pan card|pan(?= (?:no|number|is|[a-z]{5}\\d))", "Other", "PAN card"), ("voter(?:'?s)? id(?: card)?", "Other", "Voter ID"),
        ("(?:school|student) id(?: card)?", "Other", "School ID"), ("(?:college|university) id(?: card)?", "Other", "College ID"),
        ("(?:work|office|employee|staff) id(?: card)?", "Other", "Work ID"), ("(?:national|emirates) id(?: card)?|(?:id|identity) card", "Other", "ID card"), ("visa", "Other", "Visa"),
    ]
    private static let pan = #"(?<![\p{L}\p{N}])([A-Z]{5}\d{4}[A-Z])(?![\p{L}\p{N}])"#

    private static func id(_ scan: WalletScan, _ seen: [String]) -> Try {
        var s = scan, f = WalletForm("id")
        var kind = ids.first { s.has("(?i)\(edge)(?:\($0.0))\(stop)") }
        let zone = machine(scan.words.split(whereSeparator: \.isNewline).map(String.init), scan.today)
        if var z = zone {
            // (the two lines say it all; more words beside them are his own)
            for m in WalletRx.all(#"(?m)^.*<<.*$"#, s.t) { s.take(m.range) }
            s.drop("(?i)\(edge)passport\(stop)")
            guard s.left.isClean else { return .unsure }
            z["note"] = capital(s.left.phrase(6))
            return .form(z)
        }
        if kind == nil, s.has(pan) { kind = ids.first { $0.2 == "PAN card" } }
        if kind == nil, let m = s.match(#"(?<![\p{L}\p{N}] ?)([2-9]\d{3}[ -]?\d{4}[ -]?\d{4})(?![ -]?[\p{N}])(?!\p{L})"#), verhoeff(s.text(m.range(at: 1))) { kind = ids.first { $0.1 == "Aadhaar" } }
        guard let kind else { return .no }
        if let v = s.labelled("name(?: on it)?", "", name + until) {
            guard WalletLeft(v).isClean else { return .unsure }
            f["name"] = v
        }
        if let c = WalletVocabulary.country(s.t) { f["country"] = c.name; s.take(c.range) }
        s.drop("(?i)\(edge)(?:\(kind.0))\(stop)")
        f["type"] = kind.1
        f["title"] = kind.2
        if let d = s.date("(?:date of birth|dob|born(?: on)?|birthday)", past: true) { f["born"] = d }
        if let d = s.date("(?:date of issue|issued(?: on)?|issue date)", past: true) { f["issued"] = d }
        if let d = s.date("(?:date of expiry|expires?(?: on)?|expiry(?: date)?|exp|valid (?:till|until|thru|upto|up to)|runs out(?: on)?)") { f["expires"] = d }
        let shape: String
        switch kind.2.isEmpty ? kind.1 : kind.2 {
        case "Aadhaar": shape = #"(\d{4}[ -]?\d{4}[ -]?\d{4})"#
        case "PAN card": shape = #"([A-Z]{5}\d{4}[A-Z])"#
        case "Passport": shape = #"([A-Z]{1,2}\s?\d{6,8}|\d{8,9}|(?=[A-Z0-9]*\d[A-Z0-9]*\d[A-Z0-9]*\d)[A-Z0-9]{8,9})"#
        case "Driving licence": shape = #"([A-Z]{2}[- ]?\d{2}[- ]?\d{4}[- ]?\d{7}|(?=[A-Z-]*\d[A-Z-]*\d[A-Z-]*\d)[A-Z0-9-]{6,20})"#
        default: shape = #"((?=[A-Z/-]*\d[A-Z/-]*\d[A-Z/-]*\d)[A-Z0-9/-]{3,20})"#
        }
        if let v = s.value("(?i)\(edge)(?:(?:number|no\\.?|num)\(says))?\(shape)(?![\\p{L}\\p{N}-])") { f["number"] = v }
        let left = s.left
        guard left.isClean else { return .unsure }
        f["note"] = capital(left.without(["id", "card", "holder"]))
        guard !seen.isEmpty, let p = picture(seen, scan.today), p.kind == "id", p.type == f.type else { return .form(f) }
        if !f["number"].isEmpty, f["number"].filter({ $0 != " " }) != p["number"].filter({ $0 != " " }) { return .form(f) }
        for (n, v) in p.values where f[n].isEmpty { f[n] = v }
        return .form(f)
    }

    /// The two lines at the foot of a passport's page. Each part goes in only when its own check digit fits.
    private static func machine(_ lines: [String], _ today: String) -> WalletForm? {
        let l = lines.map { $0.uppercased().replacingOccurrences(of: "«", with: "<<").filter { !$0.isWhitespace } }
        guard let i = l.firstIndex(where: { WalletRx.first(#"^P[A-Z<][A-Z<]{3}[A-Z<]{30,}$"#, $0 as NSString) != nil }), i + 1 < l.count else { return nil }
        let two = Array(l[i + 1])
        guard two.count == 44 else { return nil }
        func part(_ a: Int, _ n: Int) -> String { String(two[a..<a + n]) }
        func numeric(_ t: String) -> String { String(t.map { ["O": "0", "I": "1", "S": "5", "B": "8"][$0] ?? $0 }) }
        func fits(_ t: String, _ c: String) -> Bool {
            var sum = 0
            for (k, ch) in t.enumerated() {
                guard let a = ch.asciiValue else { return false }
                let v = ch == "<" ? 0 : ch.isNumber ? Int(a) - 48 : Int(a) - 55
                sum += v * [7, 3, 1][k % 3]
            }
            return "\(sum % 10)" == numeric(c)
        }
        func day(_ t: String, past: Bool) -> String? {
            let d = numeric(t)
            guard d.count == 6, let y = Int(d.prefix(2)), let now = Int(today.prefix(4)) else { return nil }
            let year = past && 2000 + y > now ? 1900 + y : 2000 + y
            return WalletScan.iso(year, Int(d.dropFirst(2).prefix(2)) ?? 0, Int(d.suffix(2)) ?? 0)
        }
        var f = WalletForm("id")
        f["type"] = "Passport"
        let number = part(0, 9)
        if fits(number, part(9, 1)) { f["number"] = number.replacingOccurrences(of: "<", with: "") }
        if fits(numeric(part(13, 6)), part(19, 1)), let d = day(part(13, 6), past: true) { f["born"] = d }
        if fits(numeric(part(21, 6)), part(27, 1)), let d = day(part(21, 6), past: false) { f["expires"] = d }
        // (nothing fits: it isn't those two lines, or was read too badly to use)
        guard !f["number"].isEmpty || !f["born"].isEmpty && !f["expires"].isEmpty else { return nil }
        let names = String(l[i].dropFirst(5)).components(separatedBy: "<<").map { $0.split(separator: "<").joined(separator: " ") }.filter { !$0.isEmpty }
        if names.count >= 2 { f["name"] = (names[1] + " " + names[0]).capitalized }
        if let c = WalletVocabulary.codes[String(l[i].dropFirst(2).prefix(3))] { f["country"] = c }
        return f
    }

    /// Aadhaar's own check digit
    private static func verhoeff(_ t: String) -> Bool {
        let d: [[Int]] = [[0,1,2,3,4,5,6,7,8,9],[1,2,3,4,0,6,7,8,9,5],[2,3,4,0,1,7,8,9,5,6],[3,4,0,1,2,8,9,5,6,7],[4,0,1,2,3,9,5,6,7,8],[5,9,8,7,6,0,4,3,2,1],[6,5,9,8,7,1,0,4,3,2],[7,6,5,9,8,2,1,0,4,3],[8,7,6,5,9,3,2,1,0,4],[9,8,7,6,5,4,3,2,1,0]]
        let p: [[Int]] = [[0,1,2,3,4,5,6,7,8,9],[1,5,7,6,2,8,3,0,9,4],[5,8,0,3,7,9,6,1,4,2],[8,9,1,6,0,4,3,5,2,7],[9,4,5,3,1,2,6,8,7,0],[4,2,8,6,5,7,3,9,0,1],[2,7,9,3,8,0,6,4,1,5],[7,0,4,6,9,1,3,2,5,8]]
        let n = WalletCard.digits(t).compactMap(\.wholeNumberValue)
        guard n.count == 12 else { return false }
        var c = 0
        for (i, x) in n.reversed().enumerated() { c = d[c][p[i % 8][x]] }
        return c == 0
    }

    // MARK: a pass he typed

    private static func pass(_ scan: WalletScan, _ seen: [String]) -> Try {
        var s = scan, f = WalletForm("pass")
        // (nothing but a booking has a code here)
        if s.has("(?i)\(edge)(?:pin|\(passWord)|otp|key|secret)\(stop)") { return .no }
        let word = ["flight", "train", "bus"].first { s.has("(?i)\(edge)\($0)s?\(stop)") }
        f["type"] = word ?? "flight"
        if word == "train" || word == "bus" {
            if let v = s.value("(?i)\(edge)\(word!)\(numbered)\\s*(\\d{3,5})\(stop)") { f["line"] = v }
        } else {
            let line = #"([A-Z]{2}|[A-Z]\d|\d[A-Z])[\s-]?(\d{1,4})(?![\p{L}\p{N}/:-])"#
            if let m = s.match("\(edge)\(line)") ?? s.match("(?i)(?<=flight )\(line)") {
                f["carrier"] = s.text(m.range(at: 1)).uppercased()
                f["line"] = s.text(m.range(at: 2))
                s.take(m.range)
            }
        }
        if let m = s.match(#"(?<![\p{L}\p{N}])([A-Z]{3})\s*(?:to|-|–|→|>)\s*([A-Z]{3})(?![\p{L}\p{N}])"#) ?? s.match("(?i)\(edge)from\\s+(\\p{L}+(?:\\s\\p{L}+)??)\\s+to\\s+(\\p{L}+(?:\\s\\p{L}+)??)" + #"(?=\s*(?:$|[\n,;.\d\x{0001}]|\s(?:on|at|seat|gate|booking|pnr|today|tomorrow|tonight|jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|flight|train|bus|confirmation)))"#) {
            f["from"] = s.text(m.range(at: 1))
            f["to"] = s.text(m.range(at: 2))
            s.take(m.range)
        }
        guard !f["from"].isEmpty, word != nil || !f["line"].isEmpty, let d = s.date("(?:on)?", bare: true) else { return .no }
        var clock: String?
        if let m = s.match("(?i)\(edge)(?:at\\s+)?([01]?\\d|2[0-3])[:.]([0-5]\\d)\\s?(am|pm)?\(stop)|\(edge)(?:at\\s+)?(1[0-2]|[1-9])\\s?(am|pm)\(stop)") {
            func g(_ i: Int) -> String { m.range(at: i).location == NSNotFound ? "" : s.text(m.range(at: i)).lowercased() }
            var h = Int(g(1) + g(4)) ?? 0
            let half = g(3) + g(5)
            if !half.isEmpty { h = h % 12 + (half == "pm" ? 12 : 0) }
            clock = String(format: "%02d:%@", h, g(2).isEmpty ? "00" : g(2))
            s.take(m.range)
        }
        f["start"] = WalletTimes.joined(d, clock)
        if let v = s.labelled("(?:pnr|booking(?: (?:code|ref|reference|number|id))?|confirmation(?: (?:code|number))?)", "", #"([A-Z0-9]{5,10})(?![\p{L}\p{N}])"#) { f["booking"] = v }
        if let v = s.labelled("seat", "", #"(\d{1,2}[A-Z]?|[A-Z]\d{1,2})(?![\p{L}\p{N}])"#) { f["seat"] = v }
        if let v = s.labelled("gate", "", #"([A-Z]?\d{1,3}[A-Z]?)(?![\p{L}\p{N}])"#) { f["gate"] = v }
        let left = s.left
        guard left.isClean else { return .unsure }
        f["note"] = capital(left.without(["flight", "flights", "train", "bus", "ticket", "booking"]))
        return .form(f)
    }

    // MARK: only a picture

    private static func picture(_ seen: [String], _ today: String) -> WalletForm? {
        guard !seen.isEmpty else { return nil }
        if let p = machine(seen, today) { return p }
        let c = fill(WalletForm("card"), card: seen, today)
        if !c["number"].isEmpty { return c }
        let all = seen.joined(separator: "\n") as NSString
        func says(_ p: String) -> Bool { WalletRx.first("(?i)" + p, all) != nil }
        var f = WalletForm("id")
        if says("income tax|permanent account"), let v = seen.compactMap({ WalletScan($0).peek(pan) }).first {
            f["type"] = "Other"
            f["title"] = "PAN card"
            f["number"] = v
        } else if says("driving licen[cs]e|driver'?s? licen[cs]e") {
            f["type"] = "Driving licence"
            f["number"] = seen.compactMap { WalletScan($0).peek(#"(?<![\p{L}\p{N}])([A-Z]{2}[- ]?\d{2}[- ]?\d{4}[- ]?\d{7})(?!\d)"#) }.first ?? ""
        } else if let v = seen.compactMap({ WalletScan($0).peek(#"(?<![\d ])\s?([2-9]\d{3} \d{4} \d{4})(?! ?\d)"#) }).first(where: verhoeff) {
            f["type"] = "Aadhaar"
            f["number"] = v
        } else if says(#"^\s*(?:passport|republic of [a-z ]+ passport)\s*$"#) || seen.contains(where: { $0.uppercased() == "PASSPORT" }) {
            f["type"] = "Passport"
        } else {
            let l = read(seen, into: WalletForm("login"))
            return l["password"].isEmpty ? nil : l
        }
        for l in seen {
            var s = WalletScan(l, today)
            if f["born"].isEmpty, let d = s.date("(?:date of birth|dob)", past: true) { f["born"] = d }
        }
        return f
    }
}
