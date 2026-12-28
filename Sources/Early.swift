import Foundation

/// Live mode: act while Claude is still writing. Reads the input of an act call as it streams in and hands out each step once its object is closed.
/// Nothing unfinished ever leaves it, and what it does not understand ends it.
struct ActParser {
    private enum At { case open, key, name, colon, value, skip, next, items, item, after, end }
    private(set) var app: String?, broken = false
    /// Steps may start early only when the app was named before them.
    private(set) var sure = false
    /// Claude said before the steps that they are the last ones.
    private(set) var last = false
    var complete: Bool { at == .end && !broken }
    private var at = At.open, buf: [UInt8] = [], first = true, depth = 0, quoted = false, escaped = false, key = "", hasSteps = false, hasApp = false

    /// The steps that this piece completes.
    mutating func feed(_ s: String) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for b in s.utf8 { if broken { break }; if let step = take(b) { out.append(step) } }
        return out
    }
    private static func value(_ b: [UInt8]) -> Any? { (try? JSONSerialization.jsonObject(with: Data(b), options: .fragmentsAllowed)) }
    private mutating func begin(_ b: UInt8) { buf = []; depth = 0; quoted = false; escaped = false; _ = add(b) }
    /// Adds a byte to the string, object or list being read; true when that closes it.
    private mutating func add(_ b: UInt8) -> Bool {
        buf.append(b)
        if quoted {
            if escaped { escaped = false } else if b == 0x5C { escaped = true } else if b == 0x22 { quoted = false; return depth == 0 }
            return false
        }
        switch b {
        case 0x22: quoted = true
        case 0x7B, 0x5B: depth += 1
        case 0x7D, 0x5D: depth -= 1; return depth == 0
        default: break
        }
        return false
    }
    private mutating func close() {        // the value of a key other than steps
        at = .next
        guard let v = Self.value(buf) else { broken = true; return }
        if key == "app" {
            if hasApp || hasSteps { broken = hasApp; return }
            hasApp = true; app = v as? String
        } else if key == "last", !hasSteps { last = v as? Bool == true }
    }
    private mutating func take(_ b: UInt8) -> [String: Any]? {
        let blank = b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09
        switch at {
        case .name:
            if add(b) { guard let k = Self.value(buf) as? String else { broken = true; return nil }; key = k; at = .colon }
        case .item:
            if add(b) { at = .after; guard let s = Self.value(buf) as? [String: Any] else { broken = true; return nil }; return s }
        case .skip:
            if quoted || depth > 0 { if add(b) { close() }; return nil }
            // A number, true, false or null ends at whatever follows it.
            if blank || b == 0x2C || b == 0x7D { close(); return broken ? nil : take(b) }
            buf.append(b)
        case _ where blank: break
        case .open: if b == 0x7B { at = .key; first = true } else { broken = true }
        case .key:
            if b == 0x22 { begin(b); at = .name } else if b == 0x7D && first { at = .end } else { broken = true }
        case .colon: if b == 0x3A { at = .value } else { broken = true }
        case .value:
            if key == "steps" {
                if b != 0x5B || hasSteps { broken = true; return nil }
                hasSteps = true; sure = app?.trimmingCharacters(in: .whitespaces).isEmpty == false; at = .items; first = true
            } else { begin(b); at = .skip }
        case .items:
            if b == 0x7B { begin(b); at = .item } else if b == 0x5D && first { at = .next } else { broken = true }
        case .after: if b == 0x2C { at = .items; first = false } else if b == 0x5D { at = .next } else { broken = true }
        case .next: if b == 0x2C { at = .key; first = false } else if b == 0x7D { at = .end } else { broken = true }
        case .end: broken = true
        }
        return nil
    }
}

/// The steps of one act call, given to the engine one after the other as they become known.
/// A step leaves it at most once, and none leaves after it was cut.
final class Feed: Sequence, IteratorProtocol {
    static let most = 40
    static var patience = 15_000.0
    private let c = NSCondition()
    private var steps: [[String: Any]] = [], given = 0, fine = 0, ended = false, made = false, cutFor: String?, beat = nowMs()
    /// Said to be the last steps of the task, and whether nothing but waiting is known to come after the step just handed out.
    var last = false
    var newest: Bool { c.lock(); defer { c.unlock() }; return steps[given...].allSatisfy { Finish.idle.contains($0["do"] as? String ?? "") } }
    /// Set by the engine: whether the person has pressed Stop.
    var halted: () -> Bool = { false }

    func push(_ s: [String: Any]) {
        c.lock(); defer { c.unlock() }
        beat = nowMs()
        if ended || cutFor != nil { return }
        if steps.count == Self.most { stop("At most \(Self.most) steps per call"); return }
        steps.append(s); c.broadcast()
    }
    func touch() { c.lock(); beat = nowMs(); c.unlock() }
    func end() { c.lock(); ended = true; c.broadcast(); c.unlock() }
    func cut(_ why: String) { c.lock(); if !(ended && fine == steps.count) { stop(why) }; c.unlock() }
    private func stop(_ why: String) { if cutFor == nil { cutFor = why }; c.broadcast() }

    /// The whole call has arrived. True when it begins with exactly the steps known so far; the rest is then added. False: nothing more runs.
    func finish(with all: [[String: Any]]) -> Bool {
        c.lock(); defer { c.unlock() }
        guard all.count >= steps.count, !(ended && cutFor == nil && all.count > steps.count), zip(steps, all).allSatisfy({ json($0) == json($1) }) else { stop("the call changed while it was written"); return false }
        if cutFor == nil { if all.count > Self.most { stop("At most \(Self.most) steps per call") } else { steps = all } }
        ended = true; made = true; c.broadcast(); return true
    }

    /// Waits for the next step. Nil at the end, or when nothing more may run; `problem` then says why.
    func next() -> [String: Any]? {
        c.lock(); defer { c.unlock() }
        fine = given
        while true {
            if cutFor == nil && halted() { cutFor = "stopped by the user" }
            if cutFor != nil { return nil }
            // The mouse waits until Claude has made the call, not only written it.
            let wait = given < steps.count && !made && Engine.whole.contains(steps[given]["do"] as? String ?? "")
            if given < steps.count && !wait { given += 1; return steps[given - 1] }
            if ended && !wait { return nil }
            if nowMs() - beat > Self.patience { cutFor = "Claude stopped writing"; return nil }
            c.wait(until: Date() + 0.01)
        }
    }
    var problem: String? { c.lock(); defer { c.unlock() }; return cutFor }
    var started: Int { c.lock(); defer { c.unlock() }; return given }
    /// What ran, for Claude, who wrote these steps.
    func ran(_ failure: String?) -> [String] {
        c.lock(); defer { c.unlock() }
        return steps.prefix(given).enumerated().map { i, s in
            let short = s.mapValues { v in (v as? String).map { $0.count > 60 ? $0.prefix(60) + "…" : $0 } ?? v }
            return "\(i + 1) \(String(decoding: json(short), as: UTF8.self)) " + (i < fine ? "ran" : failure.map { "FAILED: " + $0 } ?? "was under way; it may have taken effect")
        }
    }
}

/// Starts act calls before they are complete, and joins the real call to what already runs. Every step goes through Engine.run, like any other.
final class Early {
    final class Batch {
        let id: String, app: String, feed = Feed(), done = DispatchGroup(), at = nowMs()
        var taken = false, dropped = false, result: (Output, Bool)?
        init(_ id: String, _ app: String) { self.id = id; self.app = app; done.enter() }
    }
    private let run: ([String: Any], Feed) -> (Output, Bool), stops: () -> Int
    private let lock = NSLock()
    private var batches: [Batch] = [], open: (index: Int, id: String, parser: ActParser, batch: Batch?)?
    // `blind`: calls come without an id, so a call already made could not be told from one still being written.
    // `chain`: nothing in this message has to come first. `halted`: Stop was pressed. `came`: calls that ran the usual way. `owed`: ran, and Claude does not know.
    private var chain = false, halted = false, blind = false, since = 0, came: Set<String> = [], owed: [Batch] = []

    init(stops: @escaping () -> Int, run: @escaping ([String: Any], Feed) -> (Output, Bool)) { self.stops = stops; self.run = run }
    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

    // MARK: what Claude writes

    func event(_ e: [String: Any]) { locked {
        let index = e["index"] as? Int ?? -1
        switch e["type"] as? String {
        case "message_start":
            // Every call of the message before has been made by now. One that was not never will be: Claude Code asked again.
            settle("Claude's answer was cut off"); batches = []; open = nil; chain = true; since = stops()
        case "content_block_start":
            if open != nil { closed(false) }
            guard let b = e["content_block"] as? [String: Any], (b["type"] as? String)?.hasSuffix("tool_use") == true else { return }
            guard b["name"] as? String == "mcp__perch__act", let id = b["id"] as? String, chain, !halted, !blind, owed.isEmpty, !came.contains(id) else { chain = false; return }
            open = (index, id, ActParser(), nil)
        case "content_block_delta":
            guard open?.index == index, let t = (e["delta"] as? [String: Any])?["partial_json"] as? String else { return }
            open?.batch?.feed.touch()
            for s in open!.parser.feed(t) { offer(s) }
            if open!.parser.broken { closed(false) }
        case "content_block_stop": if open?.index == index { closed(open!.parser.complete) }
        case "error": settle("Claude's answer was cut off"); open = nil; chain = false
        default: break
        }
    } }
    private func offer(_ step: [String: Any]) {
        guard let o = open, o.parser.sure, let app = o.parser.app, !halted, !blind, !came.contains(o.id) else { return }
        if let b = o.batch { b.feed.push(step); return }
        let b = Batch(o.id, app), before = batches.last, since = since
        b.feed.last = o.parser.last; b.feed.push(step); batches.append(b); open!.batch = b
        Thread.detachNewThread { [self] in
            // In order, and after a failure nothing starts before its time.
            before?.done.wait()
            let go = locked { () -> Bool in b.dropped = before.map { $0.dropped || $0.result?.1 != true } ?? false || b.feed.problem != nil; return !b.dropped }
            if go { let r = run(["app": app, "steps": [step], "since": since], b.feed); locked { b.result = r } }
            b.done.leave()
        }
    }
    private func closed(_ whole: Bool) {
        if let b = open?.batch { if whole { b.feed.end() } else { b.feed.cut("Claude's call was cut off"); chain = false } } else { chain = false }
        open = nil
    }
    /// Calls that never came: nothing more of them runs, and Claude has to hear what did.
    private func settle(_ why: String, _ which: (Batch) -> Bool = { _ in true }) {
        for b in batches where !b.taken && which(b) { b.feed.cut(why); b.taken = true; if b.feed.started > 0 { owed.append(b) } }
    }
    /// A piece of the stream could not be read, so what follows cannot be trusted.
    func lost() { locked { if open != nil { closed(false) } } }
    /// The result of a call that never reached Perch, such as one Claude Code itself turned down.
    func answered(_ id: String) { locked { settle("Claude Code did not make the call") { $0.id == id } } }
    func asked() { locked { halted = false } }
    func over() { locked { settle("Claude's answer was cut off"); open = nil; chain = false; halted = false } }
    /// Stop, or the end of the process. The step under way ends; nothing follows it.
    func halt() { locked {
        halted = true; open = nil; chain = false
        for b in batches where b.taken && b.result == nil && b.feed.started > 0 && !owed.contains(where: { $0 === b }) { owed.append(b) }
        batches.forEach { $0.feed.cut("stopped by the user") }; settle("stopped by the user")
    } }

    // MARK: the call itself

    private func fail(_ s: String) -> (Output, Bool) { (Output(text: s, fail: Fail(s)), false) }
    /// The answer to an act call, or nil when nothing of it has run and it goes the usual way.
    func call(_ id: String?, _ args: [String: Any]) -> (Output, Bool)? {
        lock.lock()
        let i = batches.firstIndex { id == nil ? !$0.taken : $0.id == id }, b = i.map { batches[$0] }
        if let b, b.taken, !owed.contains(where: { $0 === b }) { lock.unlock(); b.done.wait(); return b.dropped ? nil : b.result }      // asked twice, run once
        if halted { lock.unlock(); return fail("The user pressed Stop, so nothing of this call was run from here on. Do not retry; wait for the user.") }
        for x in batches[..<(i ?? batches.count)] where !x.taken { settle("the call never came") { $0 === x } }
        if !owed.isEmpty {
            if b?.taken == false { settle("the call was turned down") { $0 === b } }
            let s = "Nothing of this call was run now. " + list(); owed = []; if let id { came.insert(id) }
            lock.unlock(); return fail(s)
        }
        guard let b else {
            let again = id.map { !came.insert($0).inserted } ?? false; if id == nil { blind = true }
            lock.unlock(); return again ? fail("This very call was already made once, so it was not run again. Look before you go on.") : nil
        }
        b.taken = true
        let same = args["app"] as? String == b.app && b.feed.finish(with: args["steps"] as? [[String: Any]] ?? [])
        if !same { b.feed.cut("the call changed while it was written") }
        lock.unlock()
        b.done.wait()
        if b.dropped || (b.feed.started == 0 && b.feed.problem != nil && !locked { halted }) { return nil }
        if !same { return fail("This call is not the one Perch had begun to run, so nothing more was run. Already done in \(b.app):\n" + b.feed.ran(b.result?.0.fail?.msg).joined(separator: "\n") + "\nLook, then do only what is missing.") }
        return b.result
    }
    private func list() -> String {
        owed.removeAll { nowMs() - $0.at > 600_000 }
        return owed.isEmpty ? "" : "An earlier act call of yours was cut off after Perch had begun it. These steps of it already ran, so do not repeat them:\n"
            + owed.map { "in \($0.app):\n" + $0.feed.ran($0.feed.problem == $0.result?.0.fail?.msg ? nil : $0.result?.0.fail?.msg).joined(separator: "\n") }.joined(separator: "\n") + "\nLook before you go on, then do only what is missing."
    }
    /// What Claude does not know yet. `take`: it is being told now.
    func owing(take: Bool) -> String? { locked { let s = list(); if take { owed = [] }; return s.isEmpty ? nil : s } }
}
