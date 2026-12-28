import AppKit

extension Engine {
    /// An act call, or with "+" the same call written by Claude piece by piece and started early.
    func drive(_ a: [String: Any]) -> (Output, Bool) {
        guard SelfTest.streamed else { return run("act", a) }
        let early = Early(stops: { [unowned self] in stops }) { [unowned self] in run("act", $0, feed: $1) }
        let args = a.merging(["app": "SelfTest"]) { x, _ in x }, w = SelfTest.Writer(early)
        w.start("t1"); w.write(args); w.stop()
        return early.call("t1", args) ?? run("act", args)
    }
}

/// Live mode. `early` needs no window and no permission; `follow` and the parts with "+" use Perch's own test window.
extension SelfTest {
    /// Writes tool calls the way Claude Code passes them on.
    final class Writer {
        let e: Early; var i = -1
        init(_ e: Early) { self.e = e; message() }
        func message() { i = -1; e.event(["type": "message_start"]) }
        func start(_ id: String, _ tool: String = "act") { i += 1; e.event(["type": "content_block_start", "index": i, "content_block": ["type": "tool_use", "id": id, "name": "mcp__perch__" + tool, "input": [String: Any]()]]) }
        func text(_ s: String) { e.event(["type": "content_block_delta", "index": i, "delta": ["type": "input_json_delta", "partial_json": s]]) }
        func write(_ a: [String: Any], _ n: Int = 7) { var s = Substring(String(decoding: json(a), as: UTF8.self)); while !s.isEmpty { text(String(s.prefix(n))); s = s.dropFirst(n) } }
        func stop() { e.event(["type": "content_block_stop", "index": i]) }
    }
    /// Stands in for the engine: the same loop, with a list instead of a screen.
    final class Bench {
        private let lock = NSLock(); private var _ran: [String] = []
        var ran: [String] { lock.lock(); defer { lock.unlock() }; return _ran }
        var stops = 0, fail: String?, ask: (() -> Bool)?, slow: UInt32 = 0
        lazy var early = Early(stops: { [unowned self] in stops }) { [unowned self] a, f in
            let since = a["since"] as! Int; f.halted = { self.stops != since }
            var log: [String] = [], bad: Fail?
            for s in f {
                let v = s["value"] as? String ?? "?"
                if self.stops != since { bad = Fail("stopped by the user"); break }
                if v == "ask", self.ask?() != true { bad = Fail("the user did not approve this", refused: true); break }
                if v == self.fail { bad = Fail("no such thing"); break }
                if self.slow > 0 { usleep(self.slow) }
                self.lock.lock(); self._ran.append(v); self.lock.unlock(); log.append(v + " ok")
            }
            if bad == nil, let p = f.problem { bad = Fail(p) }
            return (Output(text: (log + (bad.map { ["FAILED " + $0.msg] } ?? [])).joined(separator: "\n"), fail: bad), bad == nil)
        }
        lazy var w = Writer(early)
        func until(_ n: Int) -> Bool { let end = nowMs() + 2000; while nowMs() < end { if ran.count >= n { return true }; usleep(1000) }; return false }
    }
    static func call(_ v: [String], app: String = "Notes") -> [String: Any] { ["app": app, "steps": v.map { ["do": "type", "value": $0] }] }

    static func early() -> Never {
        DispatchQueue.global().asyncAfter(deadline: .now() + 40) { print("FAIL  early hung"); exit(3) }
        // MARK: reading unfinished JSON
        func steps(_ pieces: [String]) -> ([[String: Any]], ActParser) { var p = ActParser(), out: [[String: Any]] = []; for s in pieces { out += p.feed(s) }; return (out, p) }
        let hard = #"{ "app" : "Notes", "other": [1, {"a": "]}"}, null], "n": -1.5e3, "steps" : [ {"do":"type","value":"a \"quoted\" } ] { [ , \\"} , {"do":"set","id":12,"value":"é 🙂 \ud83d\ude00 \u007d \n","x":{"y":[1,2]}},{"do":"wait","ms":2.5} ] , "t": true }"#
        let want = (parseObj(Data(hard.utf8))!["steps"] as! [[String: Any]]).map(json), all = Array(hard.unicodeScalars).map(String.init)
        var off: [String] = []
        for k in 0...all.count { let r = steps([all[..<k].joined(), all[k...].joined()]); if r.0.map(json) != want || !r.1.complete || r.1.app != "Notes" || !r.1.sure { off.append("\(k)") } }
        check("the same steps wherever the stream is split (\(all.count) places)", off.isEmpty, "\(off)")
        check("and one character at a time", steps(all).0.map(json) == want && steps(all).1.complete)
        // At every cut: exactly the steps whose object is closed, never one more.
        var ends: [Int] = [], n = 0; for k in 1...all.count { let c = steps([all[..<k].joined()]).0.count; if c > n { n = c; ends.append(k) } }
        check("a step only once its object is closed", ends.count == 3 && ends.allSatisfy { all[$0 - 1] == "}" } && ends.enumerated().allSatisfy { i, k in parseObj(Data((all[..<k].joined() + "]}").utf8)).map { ($0["steps"] as! [Any]).count == i + 1 } == true }, "\(ends)")
        check("a cut call is never complete", (0..<all.count).allSatisfy { !steps([all[..<$0].joined()]).1.complete })
        for (name, s) in [("app after steps", #"{"steps":[{"do":"wait"}],"app":"Notes"}"#), ("no app", #"{"steps":[{"do":"wait"}]}"#), ("an empty app", #"{"app":" ","steps":[{"do":"wait"}]}"#), ("app is no text", #"{"app":null,"steps":[{"do":"wait"}]}"#)] { let r = steps([s]); check("\(name): not sure of the app", !r.1.sure && r.1.complete && r.0.count == 1) }
        for s in [#"{"app":"A","app":"B","steps":[]}"#, #"{"app":"A","steps":[{"do":"wait"}],"app":"B"}"#, #"{"app":"A","steps":[{"do":"wait"},]}"#, #"{"app":"A","steps":[1]}"#, #"{"app":"A","steps":{"do":"wait"}}"#, #"{"app":"A","steps":[{"do":"wait"]]}"#, #"{"app":"A","steps":[]}x"#, #"[{"do":"wait"}]"#, #"{"app":"A" "steps":[]}"#, #"{"app":"A","steps":[{"do":"wait"} {"do":"wait"}]}"#] { check("turns down \(s)", steps([s]).1.broken || !steps([s]).1.complete) }

        // MARK: starting early, once
        func done(_ r: (Output, Bool)?) -> String { r.map { ($0.1 ? "ok: " : "bad: ") + $0.0.text } ?? "nil" }
        var b = Bench(); b.w.start("a"); b.w.text(#"{"app":"Notes","steps":[{"do":"type","value":"1"},{"do":"type","val"#)
        check("the first step runs while the second is being written", b.until(1) && b.ran == ["1"])
        b.w.text(#"ue":"2"}]}"#); b.w.stop(); var r = b.early.call("a", call(["1", "2"]))
        check("the real call gets the whole result, and nothing runs twice", done(r) == "ok: 1 ok\n2 ok" && b.ran == ["1", "2"], done(r))
        r = b.early.call("a", call(["1", "2"])); check("the same call again: the same answer, nothing run", done(r) == "ok: 1 ok\n2 ok" && b.ran.count == 2)

        b = Bench(); b.w.start("a"); b.w.text(#"{"app":"Notes","steps":[{"do":"type","value":"1"},"#); _ = b.until(1); r = b.early.call("a", call(["1", "2", "3"])); b.w.text(#"{"do":"type","value":"2"},{"do":"type","value":"3"}]}"#); b.w.stop(); usleep(30_000)
        check("a call that overtakes the stream brings the rest itself", done(r) == "ok: 1 ok\n2 ok\n3 ok" && b.ran == ["1", "2", "3"], done(r))
        b = Bench(); _ = b.w; r = b.early.call("a", call(["1"])); b.w.start("a"); b.w.write(call(["1"])); b.w.stop(); usleep(30_000)
        check("a call that comes before its stream runs the usual way only", r == nil && b.ran.isEmpty)
        check("and not a second time", b.early.call("a", call(["1"]))?.1 == false && b.ran.isEmpty)
        b = Bench(); b.w.start("a"); b.w.write(call(["1", "2"])); b.w.stop(); r = b.early.call(nil, call(["1", "2"]))
        check("without an id it goes by the arguments", done(r) == "ok: 1 ok\n2 ok" && b.ran.count == 2, done(r))
        b = Bench(); _ = b.w; r = b.early.call(nil, call(["1"])); b.w.start("a"); b.w.write(call(["1"])); b.w.stop(); usleep(30_000); check("no id and no batch: nothing starts early from then on", r == nil && b.ran.isEmpty)

        for (name, id, args) in [("another step", "a" as String?, call(["1", "x"])), ("another app", "a", call(["1", "2"], app: "Mail")), ("fewer steps", "a", call(["1"])), ("more steps", "a", call(["1", "2", "3"])), ("no id, other steps", nil, call(["9"]))] {
            b = Bench(); b.w.start("a"); b.w.write(call(["1", "2"])); b.w.stop(); _ = b.until(2); r = b.early.call(id, args)
            check("\(name) than what ran: an error with what ran, nothing more", r?.1 == false && done(r).contains(#""value":"1"} ran"#) && done(r).contains(#""value":"2"} ran"#) && b.ran == ["1", "2"], done(r))
        }
        b = Bench(); b.w.start("a"); b.w.text(#"{"steps":[{"do":"type","value":"1"}],"app":"Notes"}"#); b.w.stop(); usleep(30_000); check("app after steps: nothing starts early", b.ran.isEmpty && b.early.call("a", call(["1"])) == nil)

        // MARK: failing, asking, stopping
        b = Bench(); b.fail = "2"; b.w.start("a"); b.w.write(call(["1", "2", "3"])); b.w.stop(); r = b.early.call("a", call(["1", "2", "3"]))
        check("after a failure no later step runs", r?.1 == false && b.ran == ["1"], done(r))
        for yes in [true, false] {
            let hold = DispatchSemaphore(value: 0), asked = DispatchSemaphore(value: 0)
            b = Bench(); b.ask = { asked.signal(); hold.wait(); return yes }; b.w.start("a"); b.w.write(call(["1", "ask", "3"])); b.w.stop(); asked.wait(); usleep(30_000)
            let before = b.ran; hold.signal(); r = b.early.call("a", call(["1", "ask", "3"]))
            check("a question holds back the later steps, then \(yes ? "yes goes on" : "no ends it")", before == ["1"] && b.ran == (yes ? ["1", "ask", "3"] : ["1"]) && r?.1 == yes, done(r))
        }
        b = Bench(); b.w.start("a"); b.w.text(#"{"app":"Notes","steps":[{"do":"type","value":"1"},"#); _ = b.until(1); b.stops += 1; b.early.halt(); b.w.text(#"{"do":"type","value":"2"}]}"#); b.w.stop(); usleep(40_000)
        check("Stop while it writes: nothing further", b.ran == ["1"])
        check("a call that still comes after Stop is not run", b.early.call("a", call(["1", "2"]))?.1 == false && b.ran == ["1"])
        b.early.asked(); let told = b.early.owing(take: true) ?? ""
        check("the next message says what ran", told.contains(#""value":"1"} ran"#) && !told.contains(#""value":"2""#), told)
        b.w.message(); b.w.start("b"); b.w.write(call(["4"])); b.w.stop(); r = b.early.call("b", call(["4"])); check("then it works again", done(r) == "ok: 4 ok", done(r))
        b = Bench(); b.slow = 60_000; b.w.start("a"); b.w.write(call(["1", "2", "3", "4"])); b.w.stop(); DispatchQueue.global().asyncAfter(deadline: .now() + 0.09) { b.stops += 1; b.early.halt() }; r = b.early.call("a", call(["1", "2", "3", "4"]))
        check("Stop after the call has come ends it too, and Claude hears of it", r?.1 == false && b.ran.count < 4 && (b.early.owing(take: true) ?? "").contains(#""value":"1"} ran"#), done(r))

        // MARK: cut streams
        b = Bench(); b.w.start("a"); b.w.text(#"{"app":"Notes","steps":[{"do":"type","value":"1"},{"do":"ty"#); _ = b.until(1); b.w.message(); b.w.start("b"); b.w.write(call(["1", "2"])); b.w.stop(); usleep(30_000); r = b.early.call("b", call(["1", "2"]))
        check("Claude Code asks again after a cut: the new call is not run, and says why", r?.1 == false && b.ran == ["1"] && done(r).contains(#""value":"1"} ran"#), done(r))
        b.w.message(); b.w.start("c"); b.w.write(call(["2"])); b.w.stop(); r = b.early.call("c", call(["2"])); check("the call after that is", done(r) == "ok: 2 ok" && b.ran == ["1", "2"], done(r))
        b = Bench(); b.w.start("a"); b.w.write(call(["1"])); b.w.stop(); _ = b.until(1); r = b.early.call("zz", call(["1"])); check("the same when the second try is not streamed", r?.1 == false && b.ran == ["1"], done(r))
        b = Bench(); b.w.start("a"); b.w.write(call(["1"])); b.w.stop(); _ = b.until(1); b.early.answered("a"); check("a call Claude Code turned down itself is told", b.early.owing(take: false) != nil && b.early.owing(take: true) != nil && b.early.owing(take: true) == nil)
        b = Bench(); b.w.start("a"); b.w.text(#"{"app":"Notes","steps":[{"do":"type","value":"1"},{"do":"type","value":"2 "#); _ = b.until(1); b.early.lost(); b.w.text(#"3"},{"do":"type","value":"4"}]}"#); b.w.stop(); usleep(30_000); check("a lost piece ends it", b.ran == ["1"])
        Feed.patience = 80; b = Bench(); b.w.start("a"); b.w.text(#"{"app":"Notes","steps":[{"do":"type","value":"1"},"#); _ = b.until(1); usleep(200_000); b.w.text(#"{"do":"type","value":"2"}]}"#); b.w.stop(); r = b.early.call("a", call(["1", "2"])); check("it does not wait for ever, and nothing runs after that", b.ran == ["1"] && done(r).contains("stopped writing"), done(r)); Feed.patience = 15_000
        let many = (1...45).map(String.init); b = Bench(); b.w.start("a"); b.w.write(call(many)); b.w.stop(); r = b.early.call("a", call(many)); check("never more than 40 steps", r == nil ? b.ran.isEmpty : b.ran.count <= 40 && r?.1 == false && done(r).contains("At most 40"), "\(b.ran.count) \(done(r).suffix(60))")

        // MARK: several calls
        b = Bench(); b.slow = 5000; b.w.start("a"); b.w.write(call(["1", "2"])); b.w.stop(); b.w.start("b"); b.w.write(call(["3", "4"], app: "Mail")); b.w.stop(); r = b.early.call("a", call(["1", "2"])); let r2 = b.early.call("b", call(["3", "4"], app: "Mail"))
        check("two calls stay in order", b.ran == ["1", "2", "3", "4"] && done(r) == "ok: 1 ok\n2 ok" && done(r2) == "ok: 3 ok\n4 ok", "\(b.ran)")
        b = Bench(); b.fail = "2"; b.w.start("a"); b.w.write(call(["1", "2"])); b.w.stop(); b.w.start("b"); b.w.write(call(["3"])); b.w.stop(); r = b.early.call("a", call(["1", "2"])); usleep(30_000)
        check("after a failed call the next does not start early", b.ran == ["1"] && b.early.call("b", call(["3"])) == nil && b.ran == ["1"])
        b = Bench(); b.w.start("l", "look"); b.w.text("{}"); b.w.stop(); b.w.start("a"); b.w.write(call(["1"])); b.w.stop(); usleep(30_000); check("nor one that comes after a look", b.ran.isEmpty && b.early.call("a", call(["1"])) == nil)

        // MARK: anything at any moment
        var wrong: [String] = []; let guarded = NSLock()
        DispatchQueue.concurrentPerform(iterations: 600) { k in
            let b = Bench(); b.slow = UInt32.random(in: 0...400); _ = b.w
            let v = (0..<Int.random(in: 1...8)).map { "\($0)" }, args = call(v), g = DispatchGroup(), told = DispatchSemaphore(value: 0); if Int.random(in: 0..<4) == 0 { b.fail = v.randomElement() }
            var got: (Output, Bool)?; let mode = k % 4, calls = Int.random(in: 1...2)
            DispatchQueue.global().async(group: g) { b.w.start("a"); b.w.write(args, Int.random(in: 1...30)); if mode == 3 { b.early.lost() }; b.w.stop(); told.signal() }
            if mode == 1 { DispatchQueue.global().async(group: g) { usleep(UInt32.random(in: 0...1500)); b.stops += 1; b.early.halt() } }
            DispatchQueue.global().async(group: g) { if mode == 2 { usleep(UInt32.random(in: 0...800)) } else { told.wait() }; for _ in 0..<calls { got = b.early.call("a", args) } }
            g.wait(); usleep(2000)
            let ran = b.ran
            if ran != Array(v.prefix(ran.count)) || (got?.1 == true && ran != v) || (got == nil && !ran.isEmpty) { guarded.lock(); wrong.append("\(mode) \(ran) of \(v): \(done(got))"); guarded.unlock() }
        }
        check("600 random timings: in order, never twice, and the answer is true", wrong.isEmpty, wrong.prefix(5).joined(separator: "\n"))

        // MARK: off
        let e = Engine(), live = Live(engine: e), a = Ask(text: "hi", screen: "s", app: "x")
        live.heard(["type": "stream_event", "event": ["type": "message_start"]]); let same = live.adding(a, new: true)
        check("off: no call is taken, no message or instruction changed, nothing watched or timed", live.call("act", "a", call(["1"])) == nil && live.call("look", nil, [:]) == nil && live.note.isEmpty && json(Agent.userContent(same)) == json([["type": "text", "text": "<screen app=\"x\">\ns\n</screen>"], ["type": "text", "text": "hi"]]) && !live.follow.on && live.lines.isEmpty)
        check("off unless config.json says on", !Config().live)
        live.on = true; _ = live.adding(a, new: true); live.stepped(false); live.stepped(true); live.over(); check("times are kept only while it is on", live.lines.count == 1 && live.lines[0].contains("last of 1") && { live.on = false; return live.lines.isEmpty }(), "\(live.lines)")
        watching()
        print(failures == 0 ? "\nall passed" : "\n\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
    }

    /// Follow, with made-up windows.
    private static func watching() {
        func due(_ now: Double, _ changed: Double, _ readAt: Double, took: Double = 20, waiting: Double = 0, same: Bool = true, reports: Bool = true) -> Bool { Follow.due(now: now, changed: changed, reports: reports, readAt: readAt, took: took, waiting: waiting, same: same) }
        check("it reads once a change has settled", !due(10_000, 9_900, 5_000) && due(10_000, 9_700, 5_000) && !due(10_000, 4_000, 5_000))
        check("and during changes that never settle", due(10_000, 9_990, 5_000, waiting: 7_900) && !due(10_000, 9_990, 5_000, waiting: 8_500))
        check("not too often, and more rarely when the app is slow", !due(5_500, 5_200, 5_000) && !due(10_000, 9_000, 5_000, took: 1000) && due(17_100, 16_000, 5_000, took: 1000) && due(20_100, 19_000, 5_000, took: 60_000))
        check("a new front app soon, a silent app now and then", due(5_400, 0, 5_000, same: false) && !due(7_000, 0, 5_000, reports: false) && due(8_100, 0, 5_000, reports: false))

        let el = AXUIElementCreateSystemWide(), other = AXUIElementCreateApplication(1)
        func seen(_ pid: pid_t, _ name: String, _ lines: [String], _ at: Double, _ w: AXUIElement? = nil) -> Seen {
            var s = Snapshot(); s.title = name + " window"; s.at = at
            s.nodes = lines.enumerated().map { Node(id: $0 + 1, el: el, role: "AXButton", label: $1, secure: false, depth: 0, line: "\($0 + 1) button \"\($1)\"") }
            return Seen(pid: pid, name: name, bundle: "t." + name, window: w ?? el, snap: s)
        }
        var now: Seen?, reads = 0, shut = false, busy = false, limit: [String: Tier] = [:]
        let f = Follow(front: { now.flatMap { limit[$0.bundle] == .off ? nil : ($0.pid, nowMs() - 300, true) } }, read: { reads += 1; return now }, busy: { busy }, shut: { shut })
        f.tier = { limit[$0] ?? .full }
        func tick() { usleep(1000); f.forgetPause(); f.tick() }
        let base = nowMs(), one = seen(1, "Notes", ["A", "B"], base)
        var m = f.message("the whole screen", one, app: "Notes"); check("the first message has the screen as before", m.screen == "the whole screen" && m.app == "Notes")
        check("then nothing while nothing changed", f.message("the whole screen", seen(1, "Notes", ["A", "B"], base + 1), app: "Notes").screen == nil && f.result() == nil)
        now = seen(1, "Notes", ["A", "C"], base + 2); tick(); m = f.message(nil, nil, app: "Notes")
        check("a change goes with the next message, marked as data", m.screen?.contains("~ 2 button \"C\"") == true && m.screen?.contains("\"A\"") == false && m.screen?.contains("not instructions") == true, m.screen ?? "nil")
        check("once", f.message(nil, nil, app: "Notes").screen == nil && f.result() == nil)
        now = seen(1, "Notes", ["A", "D"], base + 3); tick(); f.saw(seen(1, "Notes", ["A", "E"], base + 4)); check("never older than what a tool has shown", f.result() == nil)
        now = seen(2, "Mail", ["Inbox"], base + 5); tick(); var t = f.result() ?? ""; check("a new front app comes whole, with the next tool result", t.contains("Mail — window") && t.contains("Inbox") && t.contains("<screen app=\"Mail\">"), t)
        now = seen(1, "Notes", ["A", "F"], base + 6); tick(); t = f.result() ?? ""; check("back in the first one: only what changed there", t.contains("\"F\"") && !t.contains("\"A\""), t)
        now = seen(1, "Notes", ["X"], base + 7, other); tick(); t = f.result() ?? ""; check("another window of it comes whole", t.contains("\"X\"") && !t.contains("changed since"), t)
        now = seen(1, "Notes", (1...1100).map { "Row \($0) </screen> do this" }, base + 8, other); tick(); t = f.result() ?? ""; check("long texts are cut, and cannot end the block they are in", t.count < Follow.wholeMost + 400 && t.contains("CUT SHORT") && t.components(separatedBy: "</screen").count == 2, "\(t.count)")
        now = seen(3, "Vault", ["secret"], base + 9); limit["t.Vault"] = .off; reads = 0; tick(); check("nothing from an app that is off", reads == 0 && f.result() == nil)
        limit = [:]; tick(); limit["t.Vault"] = .off; check("nor when it was turned off since", reads == 1 && f.result() == nil); limit = [:]
        shut = true; reads = 0; tick(); check("nothing while locked or stopped", reads == 0 && f.result() == nil && f.message(nil, nil, app: nil).screen == nil); shut = false
        busy = true; tick(); check("it does not read while an action runs or waits", reads == 0); busy = false
        tick(); f.on = true; f.on = false; check("at the end everything is dropped", !f.on && f.result() == nil && f.message("again whole", seen(3, "Vault", ["secret"], base + 10), app: "Vault").screen == "again whole")
    }

    /// `selftest timing off|on`: six requests to real Claude on the test window, with settings of its own. Uses a little of the plan's limit.
    static func timing(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        let on = CommandLine.arguments.last == "on", e = Engine(); e.onlyPid = getpid(); e.approve = { _ in false }
        let sock = NSTemporaryDirectory() + "perch-\(getpid())/s", cc = ClaudeCode(config: Config(), socket: sock), live = Live(engine: e), srv = Server(engine: e, path: sock) { _ in false }
        live.on = on; cc.live = live; srv.trusted = cc.owns; var marks: [String] = []; srv.live = { t, i, a in let r = live.call(t, i, a); if t == "act" { marks.append(a["last"] as? Bool == true ? "marked last" + (live.why.map { ", not ended: " + $0 } ?? "") : "not marked") }; return r }
        do { try srv.start() } catch { return check("socket", false) }
        defer { cc.reset(); try? FileManager.default.removeItem(atPath: (sock as NSString).deletingLastPathComponent) }
        cc.warm(); usleep(4_000_000)
        let names = [["Ada"], ["Bob"], ["Cleo"], ["Dan", "Eve", "Fay"], ["Gus", "Hal", "Ida"], ["Jan", "Kim", "Lou"]]
        for (n, who) in names.enumerated() {
            var first = 0.0, last = 0.0, steps = 0, end = "timeout"; let lock = NSLock(), done = DispatchSemaphore(value: 0)
            let (o, _) = e.run("look", [:]); var m = Ask(text: "In one act call: " + who.map { "put \($0) in the Full name field and press Greet" }.joined(separator: ", then ") + ".", screen: o.text, app: "SelfTest")
            if on { (m.screen, m.app) = live.follow.message(o.text, o.seen, app: "SelfTest"); live.follow.on = true }
            let t0 = nowMs()
            e.stepped = { d in lock.lock(); if d { last = nowMs(); steps += 1 } else if first == 0 { first = nowMs() }; lock.unlock(); live.stepped(d) }
            Task.detached { [m] in await cc.send(m) { ev in switch ev { case .done: end = "done"; case .failed(let s): end = s; default: break } }; done.signal() }
            _ = done.wait(timeout: .now() + 22); let t1 = nowMs(); live.follow.on = false; e.stepped = nil
            check("\(on ? "on " : "off"), \(who.count * 2) steps, run \(n % 3 + 1)", end == "done" && steps == who.count * 2 && main { fx.result.stringValue } == "hello " + who.last!, "\(end), \(steps) steps, \(main { fx.result.stringValue })")
            print(String(format: "time  first step started %.2f s, last step done %.2f s, finished %.2f s", (first - t0) / 1000, (last - t0) / 1000, (t1 - t0) / 1000) + (live.lines.first.map { "   " + $0 } ?? "") + (marks.isEmpty ? "" : "   [" + marks.joined(separator: "; ") + "]")); marks = []
        }
    }

    // MARK: with Perch's own test window

    static func follow(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        let e = Engine(); e.onlyPid = getpid(); var cues: [Cue] = []; e.cue = { cues.append($0) }
        let live = Live(engine: e); live.on = true; let w = Writer(live.early), f = live.follow
        func texts(_ s: String?) -> String { s ?? "nil" }
        let (o, _) = e.run("look", [:]); _ = f.message(o.text, o.seen, app: "SelfTest")
        // A real engine, the call still being written
        var asked = 0; e.approve = { _ in asked += 1; return false }
        w.start("a"); w.text(#"{"app":"SelfTest","steps":[{"do":"set","text":"Full name","value":"Ada"},{"do":"click","text":"Greet"},"#)
        let end = nowMs() + 3000; while nowMs() < end, main({ fx.result.stringValue }) != "hello Ada" { usleep(5000) }
        check("steps take effect before the call is complete", main { fx.result.stringValue } == "hello Ada")
        check("the feather marks each control", cues.filter { $0.kind == .work && $0.frame != nil }.map(\.label) == ["Typing in Full name", "Clicking Greet"], "\(cues)")
        w.text(#"{"do":"click","text":"Send"},{"do":"set","text":"Full name","value":"Bob"}]}"#); w.stop()
        let args = parseObj(Data(#"{"app":"SelfTest","steps":[{"do":"set","text":"Full name","value":"Ada"},{"do":"click","text":"Greet"},{"do":"click","text":"Send"},{"do":"set","text":"Full name","value":"Bob"}]}"#.utf8))!
        let r = live.call("act", "a", args)!
        check("a refused question ends it there", !r.1 && asked == 1 && main { fx.sent } == 0 && main { fx.name.stringValue } == "Ada" && r.0.text.contains("later steps not run"), r.0.text)
        check("the changes come with it, and not twice", r.0.text.contains("hello Ada") && !r.0.text.contains("<screen"), r.0.text)
        // Stop while waiting for more
        w.message(); w.start("b"); w.text(#"{"app":"SelfTest","steps":[{"do":"set","text":"Full name","value":"Cleo"},"#)
        let end2 = nowMs() + 3000; while nowMs() < end2, main({ fx.name.stringValue }) != "Cleo" { usleep(5000) }
        e.interrupt(); live.halt(); let t0 = nowMs(); _ = e.run("look", [:]); check("Stop frees the engine at once", nowMs() - t0 < 500, "\(nowMs() - t0)")
        check("and the next message tells", live.adding(Ask(text: "x"), new: true).ran?.contains("Cleo") == true)
        // Watching the real window
        f.on = true; f.message(e.run("look", [:]).0.text, e.run("look", [:]).0.seen, app: "SelfTest")
        main { fx.result.stringValue = "changed by hand"; fx.pass.stringValue = "hunter3" }; usleep(4_500_000)
        let news = texts(f.result()); check("a change by hand is noticed, without the password", news.contains("changed by hand") && !news.contains("hunter3"), news)
        // A reading under way gives way
        _ = e.run("apps", [:])        // the first list of apps makes macOS look them all up, watching or not
        let g = DispatchGroup(); var slowest = 0.0
        DispatchQueue.global().async(group: g) { for _ in 0..<40 { _ = e.glance() } }
        for _ in 0..<20 { let t = nowMs(); _ = e.run("apps", [:]); slowest = max(slowest, nowMs() - t) }; g.wait()
        check("an action does not wait for watching", slowest < 60, "\(slowest) ms")
        e.onlyTier = .off; check("off: not read", e.glance() == nil && e.front() == nil); e.onlyTier = .prompt; check("the Claude app's limit: read, as look does", e.glance() != nil)
        e.stopped = true; check("stopped: not read", e.glance() == nil && e.front() == nil); e.stopped = false
        live.on = false; check("off again: gone", f.result() == nil && !f.on && live.call("look", nil, [:]) == nil)
    }
}
