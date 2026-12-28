import Foundation

/// The prototype behind "Act while I speak": cuts what is being said into phrases, and finds the ones that can be done before the sentence is over.
/// Only harmless commands of `Instant` run early, in the order they are said. Everything else waits for the whole sentence and goes the usual way.
enum Phrases {
    struct Piece { let text: String, closed: Bool }       // closed: something else has been said after it

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static let gap = re("[,;…]+(?=\\s|$)|[.!?]+(?=\\s|$)|(?<=\\s)[-–—]+(?=\\s|$)|(?:^|(?<=\\s))(?:and then|after that|then|and|et puis|et ensuite|puis|ensuite|et|après ça)(?=[\\s,;.!?…]|$)")
    // Said around a request without changing it.
    private static let filler = re("^(?:ok(?:ay)?|all right|please|thanks|thank you|so|now|also|um+|uh+|euh+|hum+|hmm+|alors|bon|maintenant|aussi|merci|s['’]il (?:te|vous) pla[iî]t)(?=[\\s,]|$)[\\s,]*")
    // On folded text. After these words the phrase before may be meant otherwise, or not at all.
    private static let sorry = re("^(?:no|nope|non|sorry|wait|actually|i mean|i meant|or rather|rather|oops|pardon|plutot|ou plutot|en fait|attends|je veux dire|not that|pas ca)(?= |$) *")
    private static let turn = re("^(?:but|not|don't|do not|never mind|forget|cancel|stop|if|unless|except|only|when|once|after|before|until|or|instead|mais|pas|ne|n'|laisse|oublie|annule|arrete|si|sauf|seulement|quand|apres|avant|jusqu|ou)(?=[ ']|$)")

    static func cut(_ said: String) -> [Piece] {
        let s = (Wake.strip(said) ?? said).precomposedStringWithCanonicalMapping
        var out: [(String, Bool)] = [], from = s.startIndex
        func add(_ to: String.Index, _ sep: String) {
            var p = String(s[from..<to]).trimmingCharacters(in: .whitespacesAndNewlines)
            while let m = filler.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)), let r = Range(m.range, in: p) { p.removeSubrange(r) }
            if !p.isEmpty { out.append((p + (sep.contains("?") ? "?" : ""), sep.first?.isLetter == true)) }       // "undo?" is not "undo"
        }
        for m in gap.matches(in: s, range: NSRange(s.startIndex..., in: s)) { guard let r = Range(m.range, in: s) else { continue }; add(r.lowerBound, String(s[r])); from = r.upperBound }
        add(s.endIndex, "")
        // "Can you open Notes and scroll down?" is a request, so its question mark means nothing.
        if let first = out.first?.0, Instant.plain(first.hasSuffix("?") ? first : first + "?") != nil { out = out.map { ($0.0.hasSuffix("?") ? String($0.0.dropLast()) : $0.0, $0.1) } }
        return out.enumerated().map { Piece(text: $1.0, closed: $1.1 || $0 + 1 < out.count) }
    }

    private static func starts(_ r: NSRegularExpression, _ s: String) -> Range<String.Index>? { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)).flatMap { Range($0.range, in: s) } }
    /// Takes back or limits what was said before it.
    static func turns(_ s: String) -> Bool { let f = Instant.fold(s); return starts(sorry, f) != nil || starts(turn, f) != nil }

    /// "Open Safari… no, Brave": once the sentence is over, the second name takes the place of the first. What already ran (`keep` phrases) stays in the list.
    static func mend(_ p: [String], keep: Int, opens: (String) -> Bool) -> [String] {
        var out: [String] = [], i = 0
        while i < p.count {
            var j = i, name = "", sorryFirst = false
            if let last = out.last, opens(last) {
                while j < p.count {
                    var f = Instant.fold(p[j]); while let r = starts(sorry, f), !f.isEmpty { f.removeSubrange(r); sorryFirst = true }
                    j += 1; if !sorryFirst { break }; if !f.isEmpty { name = f; break }
                }
            }
            for end in [" instead", " plutot"] where name.hasSuffix(end) { name.removeLast(end.count) }
            if !name.isEmpty, let new = [name, "open " + name].first(where: opens) {
                if out.count > keep { out.removeLast() }
                out.append(new); i = j
            } else { out.append(p[i]); i += 1 }
        }
        return out
    }
}

/// One sentence while it is being said, and after. Main thread only.
final class Flow {
    struct Done { let text: String, said: String, at: Double }
    enum Due { case nothing, wait(Double), run(Instant.Command, String) }
    enum Next { case run(Instant.Command, String), finished, failed(String), ask }

    /// How long a phrase has to read the same, in ms: when more was said after it, when it is the last one so far, and when it may well go on ("scroll down… a bit").
    /// The speech model hands out words about once a second, a few at a time. Waiting a little longer than one lot takes (0.05 s) therefore tells nothing new until the next lot, which `unsure` waits for.
    static var settled = 150.0, paused = 200.0, unsure = 1200.0

    private(set) var heard = "", done: [Done] = [], over = false
    var dropped = false                     // the person pressed Stop after some of it had run
    private var pieces: [Phrases.Piece] = [], mark = "", since = 0.0, trouble: (msg: String, unresolved: Bool)?
    private let find: (String) -> String?, longer: (String) -> Bool

    /// The self-test has its own list of apps.
    init(find: @escaping (String) -> String? = Instant.loosely, longer: @escaping (String) -> Bool = Instant.goesOn) { self.find = find; self.longer = longer }

    private func command(_ s: String, _ browser: Bool, _ last: Instant.Command?) -> Instant.Command? { Instant.match(s, browser: browser, last: last, app: find) }
    private func opens(_ s: String) -> Bool { command(s, false, nil)?.opens == true }
    /// The speech model may still change its mind about words it has already given.
    private var stands: Bool { pieces.count >= done.count && zip(done, pieces).allSatisfy { Instant.plain($0.text) == Instant.plain($1.text) } }

    // MARK: while it is being said

    func hear(_ t: String, _ now: Double) {
        guard !over else { return }
        heard = t; pieces = Phrases.cut(t)
        let m = pieces.count > done.count ? Instant.fold(pieces[done.count].text) + (pieces[done.count].closed ? "|" : "") : ""
        if m != mark { mark = m; since = now }
    }
    /// The next phrase, if it may run now. One that may not holds up all that follow it.
    func due(_ now: Double, browser: Bool, last: Instant.Command?) -> Due {
        guard !over, !dropped, trouble == nil, stands, pieces.count > done.count else { return .nothing }
        let p = pieces[done.count]
        guard let c = command(p.text, browser, last), c.harmless else { return .nothing }
        if pieces.count > done.count + 1, Phrases.turns(pieces[done.count + 1].text) { return .nothing }
        let need = p.closed ? Self.settled : c.grows || (c.opens && longer(p.text)) ? Self.unsure : Self.paused
        return now - since >= need ? .run(c, p.text) : .wait(need - (now - since))
    }

    // MARK: what became of a phrase

    func did(_ text: String, _ c: Instant.Command, _ now: Double) { done.append(Done(text: text, said: c.said, at: now)); mark = ""; if !over { hear(heard, now) } }
    func failed(_ msg: String, unresolved: Bool) { trouble = (msg, unresolved) }

    // MARK: once it is over

    /// Is this the end of the sentence that was followed here?
    func fits(_ t: String) -> Bool { let a = Instant.fold(heard).split(separator: " ").first, b = Instant.fold(Wake.strip(t) ?? t).split(separator: " ").first; return a != nil && a == b }
    func close(_ t: String) {
        heard = t; over = true; trouble = nil          // what did not work early gets its ordinary turn now, with a question if it needs one
        pieces = Phrases.cut(t)
        if stands { pieces = Phrases.mend(pieces.map(\.text), keep: done.count, opens: opens).map { Phrases.Piece(text: $0, closed: true) } }
    }
    /// More than one phrase, or something already done.
    var matters: Bool { !done.isEmpty || pieces.count > 1 }

    func next(browser: Bool, last: Instant.Command?) -> Next {
        guard stands else { return .ask }
        let rest = pieces[done.count...].map(\.text)
        if let t = trouble { return t.unresolved || rest.count > 1 ? .ask : .failed(t.msg) }
        guard let p = rest.first else { return .finished }
        if !done.isEmpty && Wake.isStop(rest.joined(separator: " ")) { return .finished }
        guard let c = command(p, browser, last) else { return .ask }
        // The whole rest is simple: do it here. Else only what is harmless, and Claude gets the sentence with a note of what is done.
        let scroll = c.scroll ? c : last
        if rest.allSatisfy({ command($0, true, scroll) != nil }) { return .run(c, p) }
        return c.harmless && !Phrases.turns(rest[1]) ? .run(c, p) : .ask
    }

    /// For Claude, with the whole sentence.
    var told: String? {
        if done.isEmpty && trouble == nil { return nil }
        var s = done.isEmpty ? "" : "Perch itself already did this part of the message below, as it was being said: " + done.map { "“\($0.text)” (\($0.said))" }.joined(separator: ", then ") + ". Do not do it again; do the rest. If the user took it back or corrected it, follow what they want in the end."
        if !stands { s += " The words were understood differently at first; the message below is what counts." }
        if let t = trouble, stands, pieces.count > done.count { s += (s.isEmpty ? "" : " ") + "Perch tried “\(pieces[done.count].text)” and it did not work: \(t.msg)" }
        return s
    }
    var summary: String { done.enumerated().map { $0 == 0 ? $1.said : $1.said.prefix(1).lowercased() + $1.said.dropFirst() }.joined(separator: ", ") }
    /// Beside the icon while the person speaks: what is done, and the words that are still open.
    var line: String {
        guard let d = done.last, stands else { return heard }
        let rest = pieces[done.count...].map(\.text).joined(separator: ", ")
        return "✓ " + d.said + (rest.isEmpty ? "" : "  ·  " + rest)
    }
}
