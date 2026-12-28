import AppKit

/// Live mode: ending a task without another turn of Claude. No window, no permission, nothing leaves the Mac.
extension SelfTest {
    private static let el = AXUIElementCreateSystemWide()
    static func snap(_ lines: [String], title: String = "Notes", dialogs: [pid_t] = [], from: Int = 1) -> Snapshot {
        var s = Snapshot(); s.title = title; s.at = nowMs(); s.dialogs = dialogs.map { ElKey(el: AXUIElementCreateApplication($0)) }
        s.nodes = lines.enumerated().map { i, l in Node(id: i + from, el: el, role: l.hasPrefix("progressindicator") ? "AXProgressIndicator" : "AXButton", label: l, secure: false, depth: 0, line: "\(i + from) \(l)") }
        return s
    }
    static let base = ["button \"Save\"", "button \"Greet\"", "text \"Hello\"", "field \"Name\" = \"Ada\"", "text \"12:01\""]
    static func trace(_ after: [String], title: String = "Notes", dialogs: [pid_t] = [], had: [pid_t] = [], from: Int = 1, _ f: (inout Trace) -> Void = { _ in }) -> Trace { trace("click", after, title: title, dialogs: dialogs, had: had, from: from, f) }
    static func trace(_ kind: String, _ after: [String], title: String = "Notes", dialogs: [pid_t] = [], had: [pid_t] = [], from: Int = 1, _ f: (inout Trace) -> Void = { _ in }) -> Trace {
        var t = Trace(); t.start = snap(base, dialogs: had); t.before = t.start; t.after = snap(after, title: title, dialogs: dialogs, from: from); t.kind = kind; f(&t); return t
    }

    static func finish() -> Never {
        DispatchQueue.global().asyncAfter(deadline: .now() + 40) { print("FAIL  finish hung"); exit(3) }
        let more = base + ["text \"Saved in Documents\""]
        func ends(_ n: String, _ t: Trace) { let d = Finish.doubt(t); check("ends: \(n)", d == nil, d ?? "") }
        func looks(_ n: String, _ t: Trace) { check("Claude looks: \(n)", Finish.doubt(t) != nil) }

        // MARK: did it visibly work
        ends("something new appeared", trace(more)); ends("something went away", trace(Array(base.dropLast(2)) + ["text \"12:01\""]))
        ends("another window title", trace(base, title: "Groceries")); ends("a value was written", trace("set", base.map { $0.replacingOccurrences(of: "Ada", with: "Bob") }))
        ends("a number was written", trace("type", base.map { $0.replacingOccurrences(of: "Ada", with: "Ada 7") }))
        looks("nothing changed", trace(base)); looks("the same page made anew", trace(base, from: 50))
        looks("only the keyboard moved", trace(base.map { $0 + ($0.contains("Greet") ? " focused" : "") }))
        looks("only a clock went on", trace(base.map { $0.replacingOccurrences(of: "12:01", with: "12:02") }))
        looks("the title only counts", trace(base, title: "Notes") { $0.before!.title = "Inbox (3)"; $0.start = $0.before; $0.after.title = "Inbox (4)" })
        ends("scrolled to other rows", trace("scroll", ["button \"Save\""] + (5...9).map { "text \"Row \($0)\"" })); looks("scrolling moved nothing", trace("scroll", base)); looks("scrolling, and one line changed", trace("scroll", base.map { $0.replacingOccurrences(of: "12:01", with: "12:02") }))
        looks("the last step not watched by itself", trace(more) { $0.before = nil }); looks("an earlier step changed it, the last one nothing", trace(more) { $0.before = $0.after })
        ends("an app opened", trace("open", base) { $0.start = nil; $0.before = nil; $0.opened = true }); looks("an app that was in front already", trace("open", base) { $0.start = nil; $0.before = nil })
        for k in ["wait", "focus", "right_click", "click_at", "", "x"] { looks("the last step is “\(k)”", trace(k, more)) }

        // MARK: what speaks against it
        looks("a new dialog, though it has no name", trace(more, dialogs: [77])); looks("one dialog went, another came", trace(more, dialogs: [78], had: [77]))
        ends("the dialog went away", trace(more, had: [77])); ends("a dialog that was open before", trace(more, dialogs: [77], had: [77])); looks("opened, with a dialog", trace("open", base, dialogs: [77]) { $0.start = nil; $0.opened = true })
        for e in ["text \"Couldn’t save the file\"", "text \"Error 404\"", "text \"This field is required\"", "text \"Échec de l’enregistrement\"", "text \"Page introuvable\"", "text \"No results\"", "text \"Mot de passe incorrect\"", "text \"Nicht gefunden\""] { looks("new text \(e)", trace(base + [e])) }
        looks("an error in the title", trace(base, title: "Page not found")); ends("an error that was there before", trace(more + ["text \"Error 1\""]) { $0.start = snap(base + ["text \"Error 1\""]); $0.before = $0.start })
        for e in ["progressindicator", "text \"Loading…\"", "text \"Chargement…\"", "text \"Please wait\""] { looks("still at work: \(e)", trace(base + [e])) }
        looks("a step needed approval", trace(more) { $0.asked = true }); looks("the Claude app or claude.ai", trace(more) { $0.claude = true }); looks("a step left something open", trace(more) { $0.note = "sent, app has not answered yet" })
        looks("another app came to the front", trace(more) { $0.strayed = true }); looks("still changing", trace(more) { $0.settled = false }); looks("too large to read", trace(more) { $0.after.truncated = true }); looks("hardly anything to read", trace(["button \"A\"", "button \"B\""]))

        // MARK: questions
        let q = ["What is this page about?", "what's on my screen", "Open Notes. How many are there?", "can you tell me what this says?", "Could you check whether it saved?", "Is it raining", "summarize this", "make sure it is saved", "Open the page and read it to me", "De quoi parle cette page ?", "dis-moi l'heure", "Peux-tu vérifier le total ?", "qu’est-ce que c’est", "combien il y en a", "Quel est le titre", "Can you open Notes? What does it say?"]
        let r = ["Open Notes", "can you open Notes?", "Could you please scroll down?", "Put Ada in the name field and press Greet", "Peux-tu ouvrir Notes ?", "ouvre Safari", "Est-ce que tu peux fermer cet onglet ?", "Go back", "Would you rename this to Groceries?", "scroll down a bit"]
        check("questions get their answer", q.allSatisfy(Finish.wantsAnswer), "\(q.filter { !Finish.wantsAnswer($0) })"); check("requests are not questions, however polite", !r.contains(where: Finish.wantsAnswer), "\(r.filter(Finish.wantsAnswer))")

        // MARK: honest words
        let steps: [[String: Any]] = [["do": "set", "text": "Full name", "value": "Ada 7"], ["do": "click", "text": "Greet"]]
        for d in ["Opened Downloads", "Typed Ada 7 and pressed Greet", "Ouvert le dossier", "J’ai cliqué sur Greet"] { check("Claude's words: \(d)", Finish.said(d, steps) == d) }
        for d in ["Email sent", "Saved the file", "Everything is fixed", "Message envoyé", "C’est enregistré", "Tout est prêt", "Found 3 results", "Renamed 12 files", "It works now", "Delete done", "", "Line one\nline two", String(repeating: "a", count: 91), "Hidden\u{202E}text", "Shall I go on?", "Alles erledigt"] { check("plain words instead of “\(d.prefix(20).replacingOccurrences(of: "\n", with: " "))”", Finish.said(d, steps) == "Done: filled in “Full name”, clicked “Greet”", Finish.said(d, steps)) }
        check("no words given, many steps", Finish.said(nil, steps + [["do": "wait", "text": "x"], ["do": "menu", "path": "File > Close"], ["do": "open", "app": "Notes"]]) == "Done: filled in “Full name”, clicked “Greet”, 2 more steps")

        // MARK: the call, its two orders, and the question of Claude Code
        func parsed(_ s: String) -> (ActParser, Int) { var p = ActParser(); let n = p.feed(s).count; return (p, n) }
        let a = parsed(#"{"app":"N","done":"x","last":true,"steps":[{"do":"wait"}]}"#), b = parsed(#"{"app":"N","steps":[{"do":"wait"}],"last":true,"done":"x"}"#)
        check("known before the steps, or only after them", a.0.last && a.0.complete && !b.0.last && b.0.complete && a.1 == 1 && b.1 == 1); check("only a real yes", !parsed(#"{"app":"N","last":"true","steps":[]}"#).0.last && !parsed(#"{"app":"N","last":false,"steps":[]}"#).0.last)
        var good = trace(more), okay = true, ran: [String] = [], hints: [Bool] = [], claude = false, during: (() -> Void)?
        func made(_ on: Bool = true) -> (Engine, Live, Writer) {
            let e = Engine(), l = Live(engine: e); l.on = on; l.showsClaude = { _ in claude }
            l.run = { tool, args, feed in
                hints.append(feed?.last ?? false); let all = (feed.map { AnySequence($0) } ?? AnySequence(args["steps"] as? [[String: Any]] ?? []))
                for s in all { ran.append(s["value"] as? String ?? "?") }; during?(); during = nil
                let bad = feed?.problem ?? (okay ? nil : "no such thing")
                return (Output(text: "done", fail: bad.map { Fail($0) }, seen: Seen(pid: 9, name: "Notes", bundle: "t.notes", window: el, snap: good.after), trace: bad == nil ? good : nil), bad == nil)
            }
            return (e, l, Writer(l.early))
        }
        func args(_ v: [String], last: Bool = true, done: String? = "Greeted Ada") -> [String: Any] { var x: [String: Any] = ["app": "Notes", "steps": v.map { ["do": "type", "value": $0] }]; if last { x["last"] = true }; if let done, last { x["done"] = done }; return x }
        func hook(_ l: Live, _ id: String = "a", _ other: String = "") -> Bool { parseObj(Data(l.call(Finish.tool, nil, ["id": id, "other": other])!.0.text.utf8))?["continue"] as? Bool == false }
        /// One task: said, one call, the question.
        func task(_ say: String = "Greet Ada", _ x: [String: Any]? = nil, id: String = "a", other: String = "", _ f: (Engine, Live) -> Void = { _, _ in }) -> (Bool, Live) {
            let (e, l, w) = made(), x = x ?? args(["1", "2"]); _ = l.adding(Ask(text: say), new: true); w.start("a"); w.write(x); w.stop()
            _ = l.call("act", "a", x); f(e, l); return (hook(l, id, other), l)
        }
        ran = []; hints = []; var (yes, l) = task(); check("it ends", yes && ran == ["1", "2"] && hints == [true], "\(l.why ?? "") \(ran)")
        check("only once", !hook(l)); check("the words to show, once", l.closed(told: true) == "Greeted Ada" && l.closed(told: true) == nil)
        var m = l.adding(Ask(text: "And Bob"), new: true); check("the next message says so", m.ended?.contains("“Greeted Ada”") == true && m.ended?.contains("Do not do it again") == true && String(decoding: json(Agent.userContent(m)), as: UTF8.self).contains("<ended_early>")); check("and not the one after", l.adding(Ask(text: "x"), new: true).ended == nil)
        // The other order, piece by piece
        do { let (_, l, w) = made(); good = trace(more); _ = l.adding(Ask(text: "Greet Ada"), new: true); ran = []; hints = []; w.start("a"); w.text(#"{"app":"Notes","steps":[{"do":"type","value":"1"}]"#); let end = nowMs() + 2000; while ran.isEmpty && nowMs() < end { usleep(1000) }
            check("“last” after the steps: they ran, and it does not end before the call is complete", ran == ["1"] && !hook(l)); w.text(#","last":true,"done":"Greeted Ada"}"#); w.stop(); check("nor before it has come", !hook(l))
            _ = l.call("act", "a", args(["1"])); check("then it does", hook(l) && hints == [false], l.why ?? "") }
        do { let (_, l, w) = made(); _ = l.adding(Ask(text: "Greet Ada"), new: true); w.start("a"); ran = []; w.write(args(["1", "2"])); w.stop(); let end = nowMs() + 2000; while ran.count < 2 && nowMs() < end { usleep(1000) }; _ = l.call("act", "a", args(["1", "3"])); check("not when the call differs from what ran", !hook(l) && l.why == "a step failed", l.why ?? "nil") }
        check("not without “last”", !task("Greet", args(["1"], last: false)).0); check("nor with last: false", !task("Greet", args(["1"], last: false).merging(["last": false]) { $1 }).0)
        okay = false; (yes, l) = task(); check("not when the last step failed", !yes && l.why == "a step failed"); okay = true
        for (n, t) in [("nothing changed", trace(base)), ("a dialog opened after the last step", trace(more, dialogs: [77])), ("an approval was asked for", trace(more) { $0.asked = true })] { good = t; check("not when \(n)", !task().0) }; good = trace(more)
        claude = true; check("not when claude.ai is on screen", !task().0); claude = false
        check("not for a question, though Claude marked it", !task("What is this page about?").0)
        do { let about = ["What's this?", "Check this", "Look at this", "Can you check it?", "Does this look right?", "What colour is the header?", "C'est quoi ça ?", "Regarde ça", "Tu peux regarder ce graphique ?", "Décris cette image", "Vérifie ça"], quick = about.filter { task($0).0 }; check("a question about the screen never ends early", quick.isEmpty, "\(quick)") }
        for (n, k) in [("with a picture", Ask(text: "Greet Ada", sight: "The Notes window", picture: Data([1]))), ("with the reason why there is none", Ask(text: "Greet Ada", sight: "none: off limits"))] {
            for joined in [false, true] { let (_, l, w) = made(); if joined { _ = l.adding(Ask(text: "Greet Ada"), new: true) }; _ = l.adding(k, new: !joined); w.start("a"); w.write(args(["1"])); w.stop(); _ = l.call("act", "a", args(["1"])); check("nor any request \(n)" + (joined ? ", said during the task" : ""), !hook(l) && l.why == "the user expects an answer", l.why ?? "nil")
                if !joined { _ = l.adding(Ask(text: "Greet Bob"), new: true); w.message(); w.start("b"); w.write(args(["2"])); w.stop(); _ = l.call("act", "b", args(["2"])); check("the request after it may", hook(l, "b"), l.why ?? "nil") } }
        }
        check("not when two calls were made at once", !task(other: "b").0); check("not for another call", !task(id: "b").0); check("a missing second call may stay unfilled", task(other: "${tool_calls.1.tool_use_id}").0)
        check("not when something was said meanwhile", !task { _, l in l.pending = { true } }.0); check("nor when a question was added to the task", !task { _, l in _ = l.adding(Ask(text: "x"), new: false); l.pending = { true } }.0)
        do { let (_, l, w) = made(); _ = l.adding(Ask(text: "Greet Ada"), new: true); _ = l.adding(Ask(text: "and tell me what it says"), new: false); w.start("a"); w.write(args(["1"])); w.stop(); _ = l.call("act", "a", args(["1"])); check("a question asked during the task counts too", !hook(l)) }
        check("not after Stop", !task { e, _ in e.interrupt() }.0 && !task { e, _ in e.stopped = true }.0); during = nil
        do { let (e, l, w) = made(); _ = l.adding(Ask(text: "Greet Ada"), new: true); during = { e.interrupt() }; w.start("a"); w.write(args(["1"])); w.stop(); _ = l.call("act", "a", args(["1"])); check("nor when Stop came during the last step", !hook(l)) }
        do { let (e, l, w) = made(); _ = l.adding(Ask(text: "Greet Ada"), new: true); ran = []; w.start("a"); w.write(args(["1"])); w.stop(); let end = nowMs() + 2000; while ran.isEmpty && nowMs() < end { usleep(1000) }; usleep(20_000); e.interrupt(); _ = l.call("act", "a", args(["1"])); check("nor when it came after the steps, before the call", !hook(l)) }
        do { let f = Feed(); f.push(["do": "click"]); f.push(["do": "wait"]); _ = f.next(); let one = f.newest; f.push(["do": "key"]); check("a wait after the last step does not hide it", one && !f.newest) }
        check("not when Claude looked at something after it", !task { _, l in _ = l.call("look", "b", [:]) }.0)
        do { let (_, l, w) = made(); _ = l.adding(Ask(text: "Greet Ada and Bob"), new: true); ran = []; w.start("a"); w.write(args(["1"], last: false)); w.stop(); _ = l.call("act", "a", args(["1"], last: false)); let first = hook(l); w.message(); w.start("b"); w.write(args(["2"])); w.stop(); _ = l.call("act", "b", args(["2"])); check("several calls: only at the last", !first && hook(l, "b") && ran == ["1", "2"]) }
        do { let (_, l, _) = made(); _ = l.adding(Ask(text: "Greet Ada"), new: true); l.heard(["type": "stream_event", "event": ["type": "message_start"]]); l.heard(["type": "stream_event", "event": ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": String(repeating: "The page says. ", count: 12)]]]); _ = l.call("act", "a", args(["1"])); check("not when Claude was telling something", !hook(l)) }
        (yes, l) = task(); l.ended(); check("Claude Code gone: nothing is claimed", yes && l.closed(told: true) == nil && l.adding(Ask(text: "x"), new: true).ended == nil)
        (yes, l) = task(); _ = l.closed(told: false); check("stopped or gone on: the next message says nothing of an early end", l.adding(Ask(text: "x"), new: true).ended == nil)

        // MARK: off, and who may ask
        let (_, idle, _) = made(false); m = idle.adding(Ask(text: "x"), new: true)
        check("off: no question, no note, the same tools", idle.call(Finish.tool, nil, [:]) == nil && m.ended == nil && idle.note.isEmpty && json(Tools.list(live: false)) == json(Tools.list))
        let act = Tools.list(live: true).first { $0["name"] as? String == "act" }, props = (act?["input_schema"] as? [String: Any])?["properties"] as? [String: Any]
        check("on: act takes the two, and the question is not a tool Claude sees", props?["last"] != nil && props?["done"] != nil && props?.count == 4 && Tools.list(live: true).count == 4)
        let (o, fine) = Engine().run(Finish.tool, ["id": "a"], panel: false); check("other Claudes get nothing from it", !fine && !o.text.contains("continue"))
        print(failures == 0 ? "\nall passed" : "\n\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
    }

    // MARK: with Perch's own test window

    static func ending(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        let e = Engine(), l = Live(engine: e); e.onlyPid = getpid(); l.on = true; var asked = 0; e.approve = { _ in asked += 1; return true }
        var n = 0
        /// One task with one call, written piece by piece or, without `early`, all at once.
        func ends(_ steps: String, early: Bool = true, after: Bool = false) -> Bool {
            n += 1; let id = "t\(n)", w = Writer(l.early), s = "\"steps\":" + steps, k = "\"last\":true", x = "{\"app\":\"SelfTest\"," + (after ? s + "," + k : k + "," + s) + "}"
            _ = l.adding(Ask(text: "Greet Ada"), new: true); if early { w.start(id); w.text(x); w.stop() }
            _ = l.call("act", id, parseObj(Data(x.utf8))!); return parseObj(Data(l.call(Finish.tool, nil, ["id": id, "other": ""])!.0.text.utf8))?["continue"] as? Bool == false
        }
        func set(_ v: String) -> String { "{\"do\":\"set\",\"text\":\"Full name\",\"value\":\"\(v)\"}" }
        /// On a busy Mac a window may still be changing after half a second. Claude then rightly takes its turn, so only that is tried again, and said.
        func patient(_ f: () -> Bool) -> Bool { for _ in 0..<3 { if f() { return true }; if l.why != "the app was still changing" { return false }; print("      busy: Claude would have looked; tried again"); main { fx.result.stringValue = "idle"; fx.name.stringValue = "" }; usleep(300_000) }; return false }
        let greet = #"{"do":"click","text":"Greet"}"#
        for early in [true, false] {
            let v = early ? "Ada" : "Bob", h = early ? "started early" : "all at once"
            check("\(h): ends when it worked", patient { ends("[\(set(v)),\(greet)]", early: early) } && main { fx.result.stringValue } == "hello " + v, l.why ?? "")
            check("\(h): the last press changed nothing", !ends("[\(greet)]", early: early) && l.why == "the screen shows no change", l.why ?? "nil")
            check("\(h): nor does an earlier step hide that", !ends("[\(set(v + "x")),\(greet),\(greet)]", early: early), l.why ?? "nil")
            check("\(h): a missing control", !ends(#"[{"do":"click","text":"Nowhere","ms":50}]"#, early: early) && l.why == "a step failed", l.why ?? "nil")
        }
        check("“last” after one step", patient { ends("[\(set("Cleo"))]", after: true) }, l.why ?? "")
        check("with a wait at the end", ends("[\(greet),{\"do\":\"wait\",\"ms\":20}]"), l.why ?? "")
        let was = asked; check("approved, and still Claude looks", !ends(#"[{"do":"click","text":"Send"}]"#) && asked == was + 1 && main { fx.sent } == 1 && l.why?.contains("approval") == true, l.why ?? "nil")
        check("a control it waited for is no proof of the press", !ends(#"[{"do":"click","text":"Later"},{"do":"click","text":"Arrived"}]"#), l.why ?? "nil")
        // A sheet that opens with the last step, without a name of its own
        let sheet = main { () -> NSWindow in let s = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80), styleMask: [.titled], backing: .buffered, defer: false); s.isReleasedWhenClosed = false; for (i, w) in ["Fine", "Good", "Well", "Nice", "Calm"].enumerated() { let t = NSTextField(labelWithString: w); t.frame = NSRect(x: 10 + i * 36, y: 10, width: 34, height: 20); s.contentView!.addSubview(t) }; return s }
        e.stepped = { done in if done { DispatchQueue.main.sync { if fx.w.attachedSheet == nil { fx.w.beginSheet(sheet) } } } }
        let sheeted = ends("[\(set("Dan"))]"); check("a sheet opened", !sheeted && (l.why?.contains("dialog") == true || l.why == "the app was still changing"), l.why ?? "nil"); e.stepped = nil; main { fx.w.endSheet(sheet) }; usleep(400_000)
        e.onlyTier = .prompt; check("the Claude app", !ends(#"[{"do":"scroll","lines":5}]"#) && l.why?.contains("Claude") == true, l.why ?? "nil"); e.onlyTier = .full
        // Said at the moment the task ends, in the panel
        let d = main { AppDelegate() }, fake = FakeClaude(); main { d.rehearse(fake); d.pretend = "test.one"; fake.lasting = true; d.said("Greet Ada please") }
        func wait(_ ok: @escaping () -> Bool) -> Bool { let end = nowMs() + 3000; while nowMs() < end { if main(ok) { return true }; usleep(4000) }; return false }
        _ = wait { fake.end != nil }; main { fake.over = true; d.said("And then Bob"); fx.result.stringValue = "seen later"; fake.end?(.done) }
        check("said as it ends: a new request with a fresh screen", wait { fake.asks.count == 2 } && fake.added.isEmpty && fake.asks[1].text == "And then Bob" && fake.asks[1].screen?.contains("seen later") == true, "\(fake.asks)"); main { fake.end?(.done) }; _ = wait { d.idle }
        // The same with a question about the screen: it becomes a request of its own, with a picture of its own.
        var taken = 0; main { let p = d.parts.engine; p.canSee = { true }; p.passwordTyped = { _ in false }; p.snap = { taken += 1; return try ownPicture($0, $1) }; d.said("Greet Bob please") }
        _ = wait { fake.asks.count == 3 && fake.end != nil }; let none = taken; main { fake.over = true; d.said("What's this?") }; _ = wait { !fake.over }; main { fake.end?(.done) }
        check("a question about the screen as it ends: asked anew, with a picture", wait { fake.asks.count == 4 } && none == 0 && fake.asks[3].text == "What's this?" && fake.asks[3].picture != nil && fake.added.isEmpty, "\(fake.asks.count) \(taken)"); main { fake.end?(.done) }
    }

    /// Six requests to real Claude in live mode, on Perch's own window: does it end early when it should, and only then?
    static func trying(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        let sheet = main { () -> NSWindow in
            let s = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 90), styleMask: [.titled], backing: .buffered, defer: false); s.isReleasedWhenClosed = false
            let t = NSTextField(labelWithString: "Pick a colour first"); t.frame = NSRect(x: 10, y: 50, width: 200, height: 20); s.contentView!.addSubview(t)
            let b = NSButton(title: "Blue", target: nil, action: nil); b.frame = NSRect(x: 10, y: 10, width: 90, height: 30); s.contentView!.addSubview(b); return s
        }
        let opener = Opener { fx.w.beginSheet(sheet) }
        main { let b = NSButton(title: "Details", target: opener, action: #selector(Opener.go)); b.frame = NSRect(x: 10, y: 480, width: 90, height: 30); fx.w.contentView!.addSubview(b) }
        let e = Engine(); e.onlyPid = getpid(); e.approve = { _ in false }
        let sock = NSTemporaryDirectory() + "perch-\(getpid())/s", cc = ClaudeCode(config: Config(), socket: sock), live = Live(engine: e), srv = Server(engine: e, path: sock) { _ in false }
        live.on = true; cc.live = live; srv.trusted = cc.owns
        let lock = NSLock(); var calls: [String] = [], did: [String] = []
        srv.live = { t, i, a in
            let r = live.call(t, i, a); lock.lock(); defer { lock.unlock() }
            if t == "act" { did += (a["steps"] as? [[String: Any]] ?? []).map { [$0["do"], $0["text"], $0["value"]].compactMap { $0 as? String }.joined(separator: " ") }; calls.append(a["last"] as? Bool == true ? "marked last" + (live.why.map { ", not ended: " + $0 } ?? "") : "not marked") } else if t != Finish.tool { calls.append(t) }
            return r
        }
        do { try srv.start() } catch { return check("socket", false) }
        defer { cc.reset(); try? FileManager.default.removeItem(atPath: (sock as NSString).deletingLastPathComponent); _ = opener }
        cc.warm(); usleep(4_000_000)
        /// `early`: nil when either is right.
        func ask(_ q: String, early: Bool?, _ ok: @escaping (String) -> Bool) {
            lock.lock(); calls = []; did = []; lock.unlock()
            let o = e.run("look", [:]).0; var m = Ask(text: q); (m.screen, m.app) = live.follow.message(o.text, o.seen, app: "SelfTest"); live.follow.on = true
            var said = "", end = "timeout"; let t0 = nowMs(), done = DispatchSemaphore(value: 0)
            Task.detached { [m] in await cc.send(m) { ev in lock.lock(); switch ev { case .text(let t): said += t; case .done: end = "done"; case .failed(let f): end = f; default: break }; lock.unlock() }; done.signal() }
            _ = done.wait(timeout: .now() + 24); let t1 = nowMs(); live.follow.on = false
            lock.lock(); let s = said.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " "), c = calls, d = did, fin = end; lock.unlock()
            let was = live.lines.first?.contains("without a last word") == true
            check("\(q)", fin == "done" && ok(s) && (early == nil || early == was), "\(fin)")
            print(String(format: "time  finished %.2f s, ", (t1 - t0) / 1000) + (was ? "EARLY" : "with Claude's turn") + "   \(c)   \(d)   “\(s)”")
        }
        func shows(_ v: String) -> Bool { main { fx.result.stringValue } == v }
        ask("What is the title of this window?", early: false) { $0.contains("Fixture") }
        ask("Put Nora in the Full name field, press Greet and tell me what it says.", early: false) { $0.lowercased().contains("hello nora") && shows("hello Nora") }
        ask("Press Greet.", early: false) { !$0.isEmpty }
        ask("Press Details.", early: false) { _ in main { fx.w.attachedSheet != nil } }
        main { if fx.w.attachedSheet != nil { fx.w.endSheet(sheet) } }; usleep(500_000)
        ask("Put Omar in the Full name field and press Greet.", early: nil) { _ in shows("hello Omar") }
        ask("Now the same for Pia.", early: nil) { _ in shows("hello Pia") }
        lock.lock(); let d = did; lock.unlock(); check("the follow-up repeats nothing", !d.contains { $0.contains("Omar") } && d.filter { $0.hasPrefix("click") }.count == 1, "\(d)")
    }
    final class Opener: NSObject { let f: () -> Void; init(_ f: @escaping () -> Void) { self.f = f }; @objc func go() { DispatchQueue.main.async { self.f() } } }

    // MARK: with the installed Claude Code

    /// Stands in for the Claude API at an address on this Mac: answers each request as the test says, and keeps what was asked.
    final class Stand {
        let lock = NSLock(); private var fd: Int32 = -1; private(set) var port = 0, asked: [[String: Any]] = []
        var reply: ([[String: Any]]) -> (text: String?, calls: [String]) = { _ in ("ok", []) }
        var requests: [[String: Any]] { lock.lock(); defer { lock.unlock() }; return asked }
        init() {
            fd = socket(AF_INET, SOCK_STREAM, 0); var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1"); var n = socklen_t(MemoryLayout<sockaddr_in>.size)
            withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { p in _ = Darwin.bind(fd, p, n); listen(fd, 16); getsockname(fd, p, &n) } }
            port = Int(UInt16(bigEndian: a.sin_port)); let l = fd
            Thread.detachNewThread { while case let c = accept(l, nil, nil), c >= 0 { Sock.quiet(c); Thread.detachNewThread { self.serve(c) } } }
        }
        private func serve(_ c: Int32) {
            defer { close(c) }
            var d = Data(), b = [UInt8](repeating: 0, count: 65536), size: Int?, head = 0
            while size == nil || d.count < head + size! {
                let n = read(c, &b, b.count); if n <= 0 { return }; d.append(contentsOf: b[0..<n])
                if size == nil, let r = d.range(of: Data("\r\n\r\n".utf8)) { head = r.upperBound; size = String(decoding: d[..<head], as: UTF8.self).lowercased().components(separatedBy: "content-length:").dropFirst().first.flatMap { Int($0.prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)) } ?? 0 }
            }
            let line = String(decoding: d.prefix(200), as: UTF8.self).prefix { !$0.isNewline }
            func send(_ s: String) { let u = Array(s.utf8); var o = 0; while o < u.count { let n = u[o...].withUnsafeBytes { write(c, $0.baseAddress, $0.count) }; if n <= 0 { return }; o += n } }
            guard line.hasPrefix("POST"), line.contains("/messages"), !line.contains("count_tokens"), let q = parseObj(d[head...]), let all = q["messages"] as? [[String: Any]] else { send("HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: 20\r\nconnection: close\r\n\r\n{\"input_tokens\": 10}"); return }
            lock.lock(); asked.append(q); let id = asked.count, r = reply(all.filter { $0["role"] as? String != "system" }); lock.unlock()
            send("HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\nconnection: close\r\n\r\n")
            func ev(_ t: String, _ o: [String: Any]) { send("event: \(t)\ndata: \(String(decoding: json(o.merging(["type": t]) { a, _ in a }), as: UTF8.self))\n\n") }
            ev("message_start", ["message": ["id": "msg_\(id)", "type": "message", "role": "assistant", "model": q["model"]!, "content": [Any](), "stop_reason": NSNull(), "stop_sequence": NSNull(), "usage": ["input_tokens": 10, "output_tokens": 1]]])
            var i = 0
            if let t = r.text { ev("content_block_start", ["index": i, "content_block": ["type": "text", "text": ""]]); ev("content_block_delta", ["index": i, "delta": ["type": "text_delta", "text": t]]); ev("content_block_stop", ["index": i]); i += 1 }
            for s in r.calls {
                ev("content_block_start", ["index": i, "content_block": ["type": "tool_use", "id": "toolu_\(id)_\(i)", "name": "mcp__perch__act", "input": [String: Any]()]])
                var rest = Substring(s); while !rest.isEmpty { ev("content_block_delta", ["index": i, "delta": ["type": "input_json_delta", "partial_json": String(rest.prefix(20))]]); rest = rest.dropFirst(20); usleep(2000) }
                ev("content_block_stop", ["index": i]); i += 1
            }
            ev("message_delta", ["delta": ["stop_reason": r.calls.isEmpty ? "end_turn" : "tool_use", "stop_sequence": NSNull()], "usage": ["output_tokens": 5]]); ev("message_stop", [:])
        }
    }

    /// Checks the installed Claude Code itself, with a made-up key and an empty home: no sign-in, no plan, no request leaves the Mac.
    static func finishCode() -> Never {
        DispatchQueue.global().asyncAfter(deadline: .now() + 75) { print("FAIL  finishcode hung"); exit(3) }
        guard ClaudeCode.binary != nil else { print("NOT RUN  Claude Code is not installed"); exit(4) }
        let tmp = NSTemporaryDirectory() + "perch-finish-\(getpid())", stand = Stand()
        try? FileManager.default.createDirectory(atPath: tmp + "/home", withIntermediateDirectories: true)
        ClaudeCode.stage = ["HOME": tmp + "/home", "CLAUDE_CONFIG_DIR": tmp + "/home/c", "ANTHROPIC_BASE_URL": "http://127.0.0.1:\(stand.port)", "ANTHROPIC_API_KEY": "made-up", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"]
        let changed = base + ["text \"New\""]; var slow: UInt32 = 0, evidence = trace(changed), ran: [String] = [], ranAt = 0.0
        func rig(_ on: Bool, _ n: Int) -> (ClaudeCode, Live, Server, Engine) {
            let e = Engine(), sock = tmp + "/\(n)/s", cc = ClaudeCode(config: Config(), socket: sock), l = Live(engine: e), srv = Server(engine: e, path: sock) { _ in false }
            l.showsClaude = { _ in false }; l.on = on; cc.live = l
            l.run = { _, a, f in
                for s in (f.map { AnySequence($0) } ?? AnySequence(a["steps"] as? [[String: Any]] ?? [])) { ran.append(s["value"] as? String ?? "?"); if slow > 0 { usleep(slow) } }
                ranAt = nowMs(); let bad = f?.problem; return (Output(text: "1 type ok", fail: bad.map { Fail($0) }, seen: Seen(pid: 9, name: "Notes", bundle: "t.notes", window: el, snap: evidence.after), trace: bad == nil ? evidence : nil), bad == nil)
            }
            srv.trusted = cc.owns; srv.live = { t, i, a in l.call(t, i, a) ?? (t == "act" ? l.run(t, a, nil) : nil) }; try? srv.start(); return (cc, l, srv, e)
        }
        func ask(_ cc: ClaudeCode, _ s: String, _ mid: (() -> Void)? = nil) -> (text: String, end: String, at: Double) {
            var text = "", end = "", at = 0.0; let done = DispatchSemaphore(value: 0)
            Task.detached { await cc.send(Ask(text: s)) { ev in switch ev { case .text(let t): text += t; case .done: end = "done"; at = nowMs(); case .failed(let m): end = m; at = nowMs(); default: break } }; done.signal() }
            mid?(); _ = done.wait(timeout: .now() + 15); return (text.trimmingCharacters(in: .whitespacesAndNewlines), end, at)
        }
        func call(_ v: String, last: Bool = true, after: Bool = false) -> String { let l = #""last":true,"done":"Typed \#(v)""#, s = #""steps":[{"do":"type","value":"\#(v)"}]"#; return #"{"app":"Notes","# + (!last ? s : after ? s + "," + l : l + "," + s) + "}" }
        func words(_ m: [String: Any]) -> String { String(decoding: json(m["content"] ?? ""), as: UTF8.self) }
        // What the stand-in does, by the last thing said to it
        stand.reply = { all in
            // After an early end the next message comes joined to the last result, so the last block decides.
            let block = (all.last!["content"] as? [[String: Any]])?.last ?? [:], l = String(decoding: json(block), as: UTF8.self)
            if block["type"] as? String == "tool_result" { return words(all[all.count - 2]).contains("\"first\"") ? (nil, [call("second")]) : ("closing words", []) }
            if l.contains("also Bob") { return (nil, [call("bob")]) }
            if l.contains("SEVERAL") { return (nil, [call("first", last: false)]) }; if l.contains("BOTH") { return (nil, [call("x"), call("y")]) }; if l.contains("AFTER") { return (nil, [call("ada", after: true)]) }
            return l.contains("greet") ? (nil, [call("ada")]) : ("an answer", [])
        }
        let (cc, l, srv, e) = rig(true, 1); _ = srv
        func count(_ f: () -> Void) -> Int { let n = stand.requests.count; f(); return stand.requests.count - n }
        var r = (text: "", end: "", at: 0.0)
        var n = count { r = ask(cc, "greet Ada") }; check("real Claude Code: the task ends without another request", n == 1 && r.end == "done" && r.text == "Typed ada" && ran == ["ada"], "\(n) \(r) \(ran) \(l.why ?? "")")
        print(String(format: "time  last step done to finished: %.0f ms", r.at - ranAt))
        n = count { r = ask(cc, "NEXT thing") }; let q = stand.requests.last!, sent = String(decoding: json(q["messages"]!), as: UTF8.self)
        check("the same conversation goes on, and Claude knows what was done", n == 1 && r.text == "an answer" && sent.contains("1 type ok") && sent.contains("<ended_early>") && sent.contains("Typed ada"), "\(r) \(sent.suffix(900))")
        let act = (q["tools"] as? [[String: Any]])?.first { $0["name"] as? String == "mcp__perch__act" }; check("Claude is offered “last”, and not the question", String(decoding: json(act ?? [:]), as: UTF8.self).contains("\"last\"") && (q["tools"] as? [Any])?.count == 4, "\((q["tools"] as? [[String: Any]])?.compactMap { $0["name"] } ?? [])")
        n = count { r = ask(cc, "greet AFTER") }; check("“last” after the steps ends it too", n == 1 && r.text == "Typed ada" && r.end == "done", "\(n) \(r) \(l.why ?? "")")
        evidence = trace(base); n = count { r = ask(cc, "greet Ada") }; check("nothing changed: Claude takes its turn", n == 2 && r.text == "closing words" && r.end == "done", "\(n) \(r)"); evidence = trace(changed)
        n = count { r = ask(cc, "what does greet do?") }; check("a question gets its answer", n == 2 && r.text == "closing words", "\(n) \(r)")
        n = count { r = ask(cc, "greet BOTH") }; check("two calls at once: Claude takes its turn", n == 2 && r.text == "closing words", "\(n) \(r)")
        ran = []; n = count { r = ask(cc, "greet SEVERAL") }; check("several calls: it ends after the last", n == 2 && ran == ["first", "second"] && r.text == "Typed second", "\(n) \(r) \(ran)")
        // Said while the last step runs
        slow = 700_000; ran = []; n = count { r = ask(cc, "greet Ada") { let end = nowMs() + 4000; while ran.isEmpty && nowMs() < end { usleep(5000) }; cc.say(Ask(text: "also Bob")) } }
        check("said during the last step: it goes on with that", ran == ["ada", "bob"] && n == 2 && r.end == "done" && r.text.hasSuffix("Typed bob"), "\(n) \(r) \(ran)")
        // Stop during the last step
        ran = []; n = count { r = ask(cc, "greet Ada") { let end = nowMs() + 4000; while ran.isEmpty && nowMs() < end { usleep(5000) }; e.interrupt(); cc.interrupt() } }; slow = 0
        check("Stop at the end: stopped, not done", r.end.hasPrefix("Stopped") || r.end.contains("interrupt") || r.end == "done" && !r.text.contains("Typed"), "\(n) \(r)")
        n = count { r = ask(cc, "greet Ada") }; check("and the next request works", r.end == "done" && n >= 1, "\(n) \(r)")
        // Said at the very moment it ends: refused or taken up, never lost
        var lost = 0, turned = 0
        for k in 0..<60 {
            var late: Bool?; let before = stand.requests.count; ranAt = 0
            r = ask(cc, "greet Ada") { let end = nowMs() + 4000; while ranAt == 0 && nowMs() < end { usleep(200) }; usleep(UInt32(k % 30) * 400); late = cc.say(Ask(text: "NEXT \(k)")) }
            if late == false { turned += 1 } else { let end = nowMs() + 1500; while nowMs() < end, !stand.requests.dropFirst(before).contains(where: { words(($0["messages"] as! [[String: Any]]).last!).contains("NEXT \(k)") }) { usleep(5000) }; if !stand.requests.dropFirst(before).contains(where: { String(decoding: json($0["messages"]!), as: UTF8.self).contains("NEXT \(k)") }) || !r.text.contains("an answer") { lost += 1 } }
        }
        check("said at that very moment: a new request or part of this one, never lost (\(turned) of 60 too late)", lost == 0 && turned > 0 && turned < 60, "\(lost) lost, \(turned) turned away")
        cc.reset()
        // Off
        let (c2, _, s2, _) = rig(false, 2); _ = s2; ran = []; n = count { r = ask(c2, "greet Ada") }
        let t2 = String(decoding: json(stand.requests.last!["tools"] ?? []), as: UTF8.self); check("off: Claude takes its turn, and is offered nothing new", n == 2 && r.text == "closing words" && !t2.contains("\"last\"") && !String(decoding: json(stand.requests.last!), as: UTF8.self).contains("ended the task"), "\(n) \(r)"); c2.reset()
        // Claude Code still writes a little while it ends.
        for _ in 0..<20 where FileManager.default.fileExists(atPath: tmp) { usleep(200_000); try? FileManager.default.removeItem(atPath: tmp) }
        usleep(300_000); try? FileManager.default.removeItem(atPath: tmp)
        print(failures == 0 ? "\nall passed" : "\n\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
    }
}
