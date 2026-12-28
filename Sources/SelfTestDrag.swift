import AppKit
import WebKit

/// Dragging. `drag` and `drag+` use Perch's own window, a small world of windows and a mouse that only writes down what it is told; no permission, and the real pointer stays still.
/// `dragging` takes the real mouse, on a small window of its own, and one real area screenshot of it.
extension SelfTest {
    /// The mouse, written down.
    final class Paper {
        struct Ev { let type: CGEventType, p: CGPoint, key: Int64, flags: CGEventFlags }
        private let lock = NSLock(); private var _all: [Ev] = []
        var at = CGPoint(x: -3900, y: -3900), then: (Ev, Int) -> Void = { _, _ in }
        var all: [Ev] { lock.lock(); defer { lock.unlock() }; return _all }
        func clear() { lock.lock(); _all = []; lock.unlock(); at = CGPoint(x: -3900, y: -3900) }
        func take(_ e: CGEvent) {
            let key = [.keyDown, .keyUp].contains(e.type), ev = Ev(type: e.type, p: key ? .zero : e.location, key: key ? e.getIntegerValueField(.keyboardEventKeycode) : -1, flags: e.flags)
            lock.lock(); _all.append(ev); let n = _all.filter { $0.type == ev.type }.count; if !key { at = e.location }; lock.unlock()
            if e.getIntegerValueField(.eventSourceUserData) != Input.mark { SelfTest.check("every event carries Perch's mark", false) }
            then(ev, n)
        }
        func first(_ t: CGEventType) -> Int? { all.firstIndex { $0.type == t } }
        func count(_ t: CGEventType) -> Int { all.filter { $0.type == t }.count }
        var escape: Int? { all.firstIndex { $0.type == .keyDown && $0.key == 53 } }
        var up: Int? { first(.leftMouseUp) }
    }
    static func foreign(_ t: CGEventType, _ by: Int64 = 20, key: CGKeyCode? = nil) -> CGEvent {
        if let key { return CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)! }
        let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: .zero, mouseButton: .left)!
        e.setIntegerValueField(.mouseEventDeltaX, value: by); return e
    }

    static func drag(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        // MARK: what counts as asking for a screenshot
        let yes = ["Take a screenshot of the chart", "take a screenshot of this part of the screen", "Hey Perch, can you take a quick screenshot of that?", "Screenshot this", "Please screenshot the top right", "capture this image", "Save a picture of this image", "Get me a screenshot of the table", "I want a screenshot of the graph", "another screenshot please", "Open Notes, then take a screenshot of the list", "grab a screen capture of it", "Could you make a screenshot of the header?",
                   "Fais une capture d'écran du graphique", "Prends une capture de cette partie", "Tu peux faire une capture d’écran de ça ?", "Capture le graphique", "Prends une photo de cette image", "Je veux une capture d'écran du tableau", "Enregistre une image de ce graphique", "Encore une capture"]
        let no = ["What's in this screenshot?", "What's this?", "Open the screenshot I took", "Delete the screenshots", "Send the screenshot to Ada", "Don't take a screenshot", "How do I take a screenshot?", "Take a look at this chart", "Save this file", "What do you see in this screenshot?", "I need to find the screenshot from yesterday", "Move the picture to the folder", "Rename this capture", "Take the first one", "scroll down",
                  "Ne fais pas de capture d'écran", "Qu'est-ce qu'il y a sur cette capture ?", "Comment faire une capture d'écran ?", "Ouvre la capture", "Prends le premier", "Fais voir la capture", "Regarde cette image"]
        let missed = yes.filter { !Policy.wantsShot($0) }, wrong = no.filter(Policy.wantsShot)
        check("\(yes.count) ways to ask for a screenshot", missed.isEmpty, "\(missed)"); check("\(no.count) that are none", wrong.isEmpty, "\(wrong)")

        // MARK: the small world
        let slider = main { () -> NSSlider in
            let v = fx.w.contentView!, s = NSSlider(value: 40, minValue: 0, maxValue: 100, target: nil, action: nil); s.frame = NSRect(x: 10, y: 455, width: 200, height: 20); s.setAccessibilityLabel("Volume"); v.addSubview(s)
            for (i, t) in ["Card", "Shelf"].enumerated() { let b = NSButton(title: t, target: nil, action: nil); b.frame = NSRect(x: 220 + i * 45, y: 480, width: 44, height: 24); v.addSubview(b) }
            fx.notes.string = "one two three four five six"; fx.notes.setSelectedRange(NSRange(location: 0, length: 0)); fx.notes.setAccessibilityLabel("Notes"); return s
        }
        _ = slider          // kept alive by the window
        let e = Engine(), paper = Paper(), me = getpid(); e.onlyPid = me
        var asked: [String] = [], answer = true, meanwhile: () -> Void = {}
        e.approve = { asked.append($0); meanwhile(); return answer }
        e.mouse.watches = false; e.mouse.hands = { false }; e.mouse.idle = { 9999 }; e.mouse.place = { paper.at }; e.mouse.send = paper.take
        let window = main { AX.elements(AXUIElementCreateApplication(me), kAXWindowsAttribute).first { AX.string($0, kAXTitleAttribute) == "Fixture" }! }, frame = AX.frame(window)!, number = main { CGWindowID(fx.w.windowNumber) }
        func pane(_ bundle: String, _ name: String, _ f: CGRect, pid: pid_t = 1, id: CGWindowID = 900, layer: Int = 0, alpha: Double = 1) -> Pane { Pane(pid: pid, id: id, owner: name, bundle: bundle, layer: layer, alpha: alpha, frame: f) }
        let mine = pane("local.perch.app", "SelfTest", frame, pid: me, id: number), dock = pane("com.apple.dock", "Dock", CGRect(x: -5000, y: -5000, width: 9000, height: 9000), id: 901, layer: 20)
        var over: [Pane] = [], under: [Pane] = [], own = mine
        e.sense.panes = { over + [dock, own] + under }; e.sense.displays = { [CGRect(x: -5000, y: -5000, width: 9000, height: 9000)] }; e.sense.glass = { [] }
        let rd = Reader()
        e.sense.hit = { p in rd.read(window).nodes.compactMap { n in AX.frame(n.el).map { (n.el, $0) } }.filter { $0.1.contains(p) }.min { $0.1.width * $0.1.height < $1.1.width * $1.1.height }?.0 ?? window }
        func id(_ words: String) -> Int { Int(e.run("look", ["find": words]).0.text.split(separator: "\n").last?.split(separator: " ").first ?? "") ?? -1 }
        let card = id("button card"), shelf = id("button shelf"), notes = id("notes"), volume = id("slider"), pass = id("(hidden)")
        check("the parts of the test window are found", [card, shelf, notes, volume, pass].allSatisfy { $0 >= 0 }, "\([card, shelf, notes, volume, pass])")
        func act(_ s: [String: Any], wish: String? = "Move the card to the shelf") -> (String, Bool) {
            asked = []; paper.clear(); if let wish { e.wished(wish, new: true) } else { e.granted() }
            let (o, ok) = e.drive(["steps": [s]]); paper.then = { _, _ in }; return (o.text, ok)
        }
        func move(_ a: [String: Any], _ b: [String: Any]) -> [String: Any] { ["do": "drag", "from": a, "to": b] }
        let step = move(["text": "Card"], ["text": "Shelf"])
        var still: Bool { paper.count(.leftMouseDown) == 0 && paper.count(.leftMouseDragged) == 0 && !e.mouse.holding }

        // MARK: a drag as it should be
        var r = act(step); let a = main { fx.w.contentView!.subviews.compactMap { $0 as? NSButton }.first { $0.title == "Card" }! }, b = main { fx.w.contentView!.subviews.compactMap { $0 as? NSButton }.first { $0.title == "Shelf" }! }
        func middle(_ v: NSView) -> CGPoint { main { let q = fx.w.convertToScreen(v.convert(v.bounds, to: nil)); return CGPoint(x: q.midX, y: NSScreen.screens[0].frame.height - q.midY) } }
        func close(_ p: CGPoint?, _ q: CGPoint, _ d: CGFloat = 1.5) -> Bool { p.map { abs($0.x - q.x) <= d && abs($0.y - q.y) <= d } == true }
        let ev = paper.all, down = ev.first { $0.type == .leftMouseDown }, up = ev.first { $0.type == .leftMouseUp }
        check("moves, presses, drags and lets go once", r.1 && paper.count(.leftMouseDown) == 1 && paper.count(.leftMouseUp) == 1 && paper.count(.leftMouseDragged) > 10, r.0)
        check("from the middle of one to the middle of the other", close(down?.p, middle(a)) && close(up?.p, middle(b)), "\(String(describing: down?.p)) \(middle(a)) \(String(describing: up?.p)) \(middle(b))")
        check("no Escape, no key held", paper.escape == nil && ev.allSatisfy { $0.flags.intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl]).isEmpty })
        check("then the pointer goes back", close(ev.last?.p, CGPoint(x: -3900, y: -3900)) && ev.last?.type == .mouseMoved, "\(String(describing: ev.last))")
        check("moving something does not ask", asked.isEmpty, "\(asked)")
        for _ in 0..<5 { r = act(step); check("one stroke after another: no question", r.1 && asked.isEmpty, "\(asked) \(r.0)") }
        // Where the end is a place for uploads, it does.
        func upload(_ on: Bool) { main { b.toolTip = on ? "Drop files here to upload" : nil } }
        upload(true); r = act(step); check("where it may upload something it asks first, and says what goes where", asked.count == 1 && asked[0].contains("Card") && asked[0].contains("Shelf") && asked[0].contains("SelfTest") && asked[0].contains("upload"), "\(asked)")
        answer = false; r = act(step); check("no: nothing is touched", !r.1 && still && paper.all.isEmpty && r.0.contains("did not approve"), r.0); answer = true; upload(false)

        // By pixels of the last shot, in the short form
        e.canSee = { true }; e.passwordTyped = { _ in false }; e.snap = { try ownPicture($0, $1) }
        let pic = e.run("shot", [:]).0, k0 = CGFloat(pic.jpeg.flatMap { NSBitmapImageRep(data: $0)?.cgImage?.width } ?? 1) / frame.width, pa = middle(a), pb = middle(b)
        let short: [String: Any] = ["do": "drag", "x": Double((pa.x - frame.minX) * k0), "y": Double((pa.y - frame.minY) * k0), "to_x": Double((pb.x - frame.minX) * k0), "to_y": Double((pb.y - frame.minY) * k0)]
        r = act(short); check("x, y, to_x, to_y: from and to those pixels", r.1 && asked.isEmpty && close(paper.all.first { $0.type == .leftMouseDown }?.p, pa, 2) && close(paper.all.first { $0.type == .leftMouseUp }?.p, pb, 2), "\(asked) \(r.0)")
        own = pane("local.perch.app", "SelfTest", frame, pid: me, id: 78); r = act(short); check("another window in the same place since the shot: nothing", !r.1 && still && asked.isEmpty, r.0); own = mine

        // The unseen window an app keeps over the whole screen while it drags
        over = [pane("local.perch.app", "SelfTest", CGRect(x: -5000, y: -5000, width: 9000, height: 9000), pid: me, id: 905, layer: 500)]; r = act(step); check("an app's own unseen drag window is looked through", r.1 && asked.isEmpty, r.0); over = []

        // MARK: which ones ask
        r = act(move(["id": volume], ["id": volume, "fx": 0.9])); check("a slider does not ask", r.1 && asked.isEmpty && paper.count(.leftMouseUp) == 1, "\(asked) \(r.0)")
        r = act(move(["id": notes, "fx": 0, "fy": 0.1], ["id": notes, "fx": 0.4, "fy": 0.1])); check("selecting text does not ask", r.1 && asked.isEmpty, "\(asked) \(r.0)")
        main { fx.notes.setSelectedRange(NSRange(location: 0, length: 26)) }
        r = act(move(["id": notes, "fx": 0.02, "fy": 0.1], ["id": notes, "fx": 0.9, "fy": 0.9])); check("text that is selected may move without a question", r.1 && asked.isEmpty, "\(asked) \(r.0)"); main { fx.notes.setSelectedRange(NSRange(location: 0, length: 0)) }
        r = act(move(["id": notes], ["text": "Shelf"])); check("from text to something else: no question", r.1 && asked.isEmpty, "\(asked) \(r.0)")
        r = act(move(["text": "Row 3"], ["text": "Row 6"])); check("a row in a list: no question", r.1 && asked.isEmpty, "\(asked) \(r.0)")
        // After the answer
        upload(true)
        meanwhile = { own = pane("local.perch.app", "SelfTest", frame.offsetBy(dx: 30, dy: 0), pid: me, id: number) }
        r = act(step); check("the window moved while the question stood: nothing is dragged", !r.1 && asked.count == 1 && still && r.0.contains("changed in the meantime"), r.0); own = mine
        meanwhile = { over = [pane("com.apple.TextEdit", "TextEdit", frame)] }
        r = act(step); check("something came over it meanwhile: nothing is dragged", !r.1 && still, r.0); over = []; meanwhile = {}; upload(false)

        // MARK: where it may not
        r = act(move(["id": pass], ["text": "Shelf"])); check("not from a password field", !r.1 && still && asked.isEmpty && r.0.contains("password"), r.0)
        r = act(move(["text": "Card"], ["id": pass])); check("nor onto one", !r.1 && still && asked.isEmpty && r.0.contains("password"), r.0)
        let apps = [("com.apple.systempreferences", "System Settings"), ("com.apple.scripteditor2", "Script Editor"), ("com.1password.1password", "1Password"), ("com.apple.Passwords", "Passwords"), ("com.apple.securityagent", "SecurityAgent"), ("com.apple.usernotificationcenter", "UserNotificationCenter"), (ClaudeWindow.bundle, "Claude"), ("", "Something unknown")]
        let shut = apps.filter { $0.0.isEmpty || Policy.tier($0.0) != .full }; check("the kinds of app that are refused by default", apps.dropLast().allSatisfy { Policy.tier($0.0, changes: [:]) != .full })
        for (bundle, name) in shut {
            for (where_, v) in [("start", a), ("end", b)] {
                let p = middle(v); over = [pane(bundle, name, CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10), layer: name == "SecurityAgent" ? 1000 : 0)]
                r = act(step); check("\(name) on top at the \(where_): refused by name", !r.1 && still && asked.isEmpty && r.0.contains(name), r.0)
            }
        }
        over = [pane("com.apple.TextEdit", "TextEdit", CGRect(origin: middle(b), size: CGSize(width: 9, height: 9)))]; r = act(step); check("an ordinary app on top of the end: refused too", !r.1 && still && r.0.contains("TextEdit"), r.0); over = []
        for t in [Tier.view, .click, .prompt, .off] { e.onlyTier = t; r = act(step); check("\(t): no dragging", !r.1 && still && asked.isEmpty, r.0) }; e.onlyTier = .full
        r = act(step, wish: nil); check("not unless the person asked for something", !r.1 && still && r.0.contains("just asked for"), r.0)
        e.wished("Move the card", new: true); let other = e.run("act", ["steps": [step]], panel: false); check("not for other Claudes", !other.1 && still && other.0.text.contains("own panel"), other.0.text)
        let names = { (l: [[String: Any]]) in String(decoding: json(l), as: UTF8.self) }
        check("which are not told of it either", !names(Tools.list(live: false)).contains("area_shot") && !names(Tools.list(live: true)).contains("area_shot") && names(Tools.list(live: false, panel: true)).contains("area_shot") && names(Tools.list(live: true, panel: true)).contains("\"last\""))
        e.shot = nil; r = act(move(["x": 5, "y": 5], ["text": "Shelf"])); check("a point needs a shot", !r.1 && still && r.0.contains("shot"), r.0)
        e.mouse.hands = { true }; r = act(step); check("not while the person holds a button or a key", !r.1 && still && r.0.contains("using the mouse"), r.0); e.mouse.hands = { false }

        // MARK: taking over
        func foreignAt(_ t: CGEventType, _ n: Int, _ f: @escaping () -> Void) { paper.then = { ev, k in if ev.type == t && k == n { DispatchQueue.global(qos: .userInteractive).async(execute: f) } } }
        func cancelled(_ name: String, _ words: String = "took the mouse back", pressed: Bool = true, ours: Bool = true) {
            let ev = paper.all, d = paper.first(.leftMouseDown), u = paper.up
            if !pressed { check("\(name): nothing was pressed", !r.1 && d == nil && u == nil && paper.escape == nil && r.0.contains(words), "\(r.0) \(ev.suffix(4))"); return }
            let last = u.map { ev[..<$0].last { $0.type == .leftMouseDragged }?.p } ?? nil
            check("\(name): Escape first, then the button, once", !r.1 && r.0.contains(words) && u != nil && paper.count(.leftMouseUp) == 1 && paper.count(.leftMouseDown) == 1 && (ours ? paper.escape.map { $0 < u! } == true : paper.escape == nil), "\(r.0) esc \(String(describing: paper.escape)) up \(String(describing: u))")
            check("\(name): let go where it began, nothing dragged after", close(u.map { ev[$0].p }, middle(a)) && close(last, middle(a)) && u.map { i in !ev[(i + 1)...].contains { $0.type == .leftMouseDragged } } == true && !e.mouse.holding, "\(ev.suffix(6))")
        }
        let moved = { e.mouse.noticed(.mouseMoved, foreign(.mouseMoved)) }
        foreignAt(.mouseMoved, 2, moved); r = act(step); cancelled("moved before the press", pressed: false)
        var taken = 0; e.takenOver = { taken += 1 }
        for (name, t, n) in [("moved at the start", CGEventType.leftMouseDown, 1), ("moved on the way", .leftMouseDragged, 12)] { foreignAt(t, n, moved); r = act(step); cancelled(name); check("\(name): the pointer stays with the person", !close(paper.all.last?.p, CGPoint(x: -3900, y: -3900))) }
        let there = middle(b); paper.then = { ev, _ in if ev.type == .leftMouseDragged && close(ev.p, there, 0.5) { DispatchQueue.global(qos: .userInteractive).async(execute: moved) } }
        r = act(step); cancelled("moved at the end, before it was let go"); check("each time the panel is told once", taken == 3, "\(taken)")
        foreignAt(.leftMouseDragged, 8) { e.mouse.noticed(.leftMouseDown, foreign(.leftMouseDown)) }; r = act(step); cancelled("a click")
        foreignAt(.leftMouseDragged, 8) { e.mouse.noticed(.keyDown, foreign(.keyDown, key: 53)) }; r = act(step); cancelled("their own Escape", ours: false)
        foreignAt(.leftMouseDragged, 8) { e.mouse.noticed(.mouseMoved, foreign(.mouseMoved, 1)) }; r = act(step); check("a nudge of one point is no takeover", r.1, r.0)
        foreignAt(.leftMouseDragged, 8) { let x = foreign(.mouseMoved); x.setIntegerValueField(.eventSourceUserData, value: Input.mark); e.mouse.noticed(.mouseMoved, x) }; r = act(step); check("Perch's own movement is no takeover", r.1, r.0)
        foreignAt(.leftMouseDragged, 8) { e.interrupt() }; r = act(step); cancelled("Stop", "stopped")
        foreignAt(.leftMouseDragged, 8) { e.stopped = true }; r = act(step); cancelled("Stop everything", "stopped"); e.stopped = false
        foreignAt(.leftMouseDragged, 8) { over = [dock]; own = pane("local.perch.app", "SelfTest", frame, pid: me, id: 77) }; r = act(step); cancelled("the window is gone", "went away"); over = []; own = mine
        paper.then = { ev, _ in if ev.type == .leftMouseDragged && close(ev.p, there, 0.5) { over = [pane("com.apple.TextEdit", "TextEdit", frame)] } }; r = act(step); cancelled("something came up at the end", "came up"); over = []
        foreignAt(.leftMouseDragged, 8) { e.mouse.letGo() }; r = act(step); cancelled("quitting", "quitting")
        Hand.most = 250; r = act(step); cancelled("too long", "too long"); Hand.most = 4000
        asked = []; paper.clear(); e.wished("Move it", new: true); foreignAt(.leftMouseDragged, 8, moved)
        let two = e.drive(["steps": [step, ["do": "set", "text": "Full name", "value": "Ada"]]]); paper.then = { _, _ in }
        check("after a takeover the next step does not run", !two.1 && main { fx.name.stringValue } != "Ada", two.0.text)
        check("and nothing goes on until the person asks again", e.asked.isEmpty)

        // MARK: live mode: not before the call is whole
        do {
            upload(true); defer { upload(false) }
            let early = Early(stops: { e.stops }) { e.run("act", $0, feed: $1) }, args: [String: Any] = ["app": "SelfTest", "steps": [["do": "set", "text": "Full name", "value": "Bo"], step]], w = Writer(early)
            asked = []; paper.clear(); e.wished("Move the card", new: true); w.start("d1"); w.write(args); usleep(500_000)
            check("written: the step before it ran, the drag did not even ask", main { fx.name.stringValue } == "Bo" && asked.isEmpty && paper.all.isEmpty, "\(asked)")
            w.stop(); usleep(300_000); check("nor when the message is whole", asked.isEmpty && paper.all.isEmpty)
            let r = early.call("d1", args); check("only once the call is made", r?.1 == true && asked.count == 1 && paper.count(.leftMouseUp) == 1, r?.0.text ?? "nil")
            let e2 = Early(stops: { e.stops }) { e.run("act", $0, feed: $1) }, w2 = Writer(e2); paper.clear(); asked = []
            w2.start("d2"); w2.write(["app": "SelfTest", "steps": [step]]); w2.stop(); usleep(100_000); e2.over(); usleep(300_000); check("a call that never comes: no drag", asked.isEmpty && paper.all.isEmpty)
        }

        for kind in Engine.whole { var t = Trace(); t.kind = kind; t.after = Snapshot(); t.after.nodes = rd.read(window).nodes; t.before = Snapshot(); t.start = t.after; check("live mode never takes \(kind) for a finished last step", Finish.doubt(t) != nil) }

        // MARK: the area screenshot
        check("the shortcut: ⌘⇧4, or the person's own", (try? AreaTool.shortcut(nil)).map { $0.0 == 21 && $0.1 == [.maskCommand, .maskShift] } == true
            && (try? AreaTool.shortcut(["enabled": 1, "value": ["parameters": [54, 22, 1_441_792 as Int], "type": "standard"]])).map { $0.0 == 22 && $0.1 == [.maskCommand, .maskShift, .maskControl] } == true)
        check("turned off: it says so", { () -> Bool in do { _ = try AreaTool.shortcut(["enabled": 0]); return false } catch { return (error as? Fail)?.msg.contains("turned off") == true } }())
        let open = [CGRect(x: 0, y: 0, width: 100, height: 100)]
        check("what a window covers", Engine.uncovered(open, by: CGRect(x: -50, y: -50, width: 300, height: 300)).isEmpty && Engine.uncovered(open, by: CGRect(x: 200, y: 0, width: 50, height: 50)) == open && !Engine.uncovered(open, by: CGRect(x: 0, y: 0, width: 100, height: 100)).isEmpty)
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("perch-area-\(me)"); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
        e.sense.area = { AreaTool(code: 21, flags: [.maskCommand, .maskShift], folder: folder) }
        let tool = pane("com.apple.screencaptureui", "Screenshot", dock.frame, id: 902, layer: 1000); var opens = true, saves = true, made = 0
        /// Plays the part of macOS: the tool comes up on the shortcut, and a file once something was selected.
        func macOS(_ more: @escaping (Paper.Ev, Int) -> Void = { _, _ in }) {
            paper.then = { ev, n in
                if ev.type == .keyDown, ev.key == 21, opens { over = [tool] + over }
                if ev.type == .leftMouseUp || (ev.type == .keyDown && ev.key == 53) { over.removeAll { $0.id == 902 } }
                if ev.type == .leftMouseUp, saves, paper.escape == nil { made += 1; let f = folder.appendingPathComponent("Shot \(made).png").path; FileManager.default.createFile(atPath: f, contents: Data([1])); setxattr(f, "com.apple.metadata:kMDItemIsScreenCapture", "1", 1, 0, 0) }
                more(ev, n)
            }
        }
        let area: [String: Any] = ["do": "area_shot", "text": "Card"], ask = "Take a screenshot of the card"
        macOS(); r = act(area, wish: ask); let whole = AX.frame(rd.read(window).nodes.first { $0.label == "Card" }!.el)!
        check("a screenshot of one element, without a question", r.1 && asked.isEmpty && r.0.contains("Shot 1.png") && e.lastShot?.lastPathComponent == "Shot 1.png", "\(asked) \(r.0)")
        let k = paper.all.first { $0.type == .keyDown }, d1 = paper.all.first { $0.type == .leftMouseDown }, u1 = paper.all.first { $0.type == .leftMouseUp }
        check("by the shortcut, then from corner to corner", k?.key == 21 && k?.flags.contains([.maskCommand, .maskShift]) == true && close(d1?.p, whole.origin) && close(u1?.p, CGPoint(x: whole.maxX, y: whole.maxY)) && d1?.flags.contains(.maskCommand) == false, "\(String(describing: d1)) \(String(describing: u1)) \(whole)")
        macOS(); r = act(area, wish: "What's this?"); check("only when the person asks for one", !r.1 && paper.all.isEmpty && r.0.contains("only when the user asks"), r.0)
        e.onlyTier = .view; macOS(); r = act(area, wish: ask); check("view only is enough, as for shot", r.1, r.0)
        for t in [Tier.prompt, .off] { e.onlyTier = t; macOS(); r = act(area, wish: ask); check("\(t): no screenshot", !r.1 && paper.all.isEmpty, r.0) }; e.onlyTier = .full
        // By pixels of a shot
        e.canSee = { true }; e.passwordTyped = { _ in false }; e.snap = { try ownPicture($0, $1) }
        let shot = e.run("shot", [:]).0, px = CGFloat(shot.jpeg.flatMap { NSBitmapImageRep(data: $0)?.cgImage?.width } ?? 1) / frame.width
        func box(_ q: CGRect) -> [String: Any] { ["do": "area_shot", "x": Double((q.minX - frame.minX) * px), "y": Double((q.minY - frame.minY) * px), "width": Double(q.width * px), "height": Double(q.height * px)] }
        macOS(); r = act(box(whole), wish: ask); check("pixels of a shot become points of the screen", r.1 && close(paper.all.first { $0.type == .leftMouseDown }?.p, whole.origin, 2) && close(paper.all.first { $0.type == .leftMouseUp }?.p, CGPoint(x: whole.maxX, y: whole.maxY), 2), "\(r.0) | \(String(describing: e.shot)) \(own) \(over.map(\.name)) \(number)")
        macOS(); r = act(box(CGRect(x: frame.maxX - 60, y: frame.midY, width: 300, height: 40)), wish: ask); check("beyond the window: cut to it, and said", r.1 && r.0.contains("cut to what") && (paper.all.first { $0.type == .leftMouseUp }?.p.x ?? 0) <= frame.maxX + 1, r.0)
        for (name, q) in [("empty", CGRect(x: whole.minX, y: whole.minY, width: 0, height: 0)), ("tiny", CGRect(x: whole.minX, y: whole.minY, width: 3, height: 3))] { macOS(); r = act(box(q), wish: ask); check("\(name): refused", !r.1 && paper.all.isEmpty, r.0) }
        // What is in the area
        let f = whole.insetBy(dx: -4, dy: -4)
        for (bundle, name) in shut where Policy.tier(bundle) == .off || Policy.tier(bundle) == .prompt || bundle.isEmpty { over = [pane(bundle, name, f)]; macOS(); r = act(area, wish: ask); check("\(name) over the area: refused by name", !r.1 && paper.all.isEmpty && r.0.contains(name), r.0) }; over = []
        under = [pane(ClaudeWindow.bundle, "Claude", frame.insetBy(dx: -50, dy: -50))]; macOS(); r = act(area, wish: ask); check("behind the window it does not matter", r.1, r.0); under = []
        over = [pane("com.apple.TextEdit", "TextEdit", f)]; macOS(); r = act(area, wish: ask); check("another app over it: refused", !r.1 && paper.all.isEmpty && r.0.contains("TextEdit"), r.0)
        over = [pane("local.perch.app", "SelfTest", f, pid: me, id: 4_000_000)]; macOS(); r = act(area, wish: ask); check("a pop-up that cannot be checked: refused", !r.1 && paper.all.isEmpty && r.0.contains("cannot be checked"), r.0); over = []
        macOS(); r = act(["do": "area_shot", "id": pass], wish: ask); check("a password field in it: refused", !r.1 && paper.all.isEmpty && r.0.contains("password"), r.0)
        main { fx.pass.isHidden = true }; e.passwordTyped = { _ in true }; macOS(); r = act(area, wish: ask); check("a password being typed out of sight: refused", !r.1 && paper.all.isEmpty && r.0.contains("password"), r.0); e.passwordTyped = { _ in false }; main { fx.pass.isHidden = false }
        // The tool
        opens = false; macOS(); r = act(area, wish: ask); check("the tool does not open: no drag", !r.1 && still && r.0.contains("did not open"), r.0); opens = true
        over = [tool]; macOS(); DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { over = [] }; r = act(area, wish: ask); check("the preview of the last one: Perch waits for it to go", r.1, r.0)
        let hadTool = Engine.toolWait; Engine.toolWait = 300; defer { Engine.toolWait = hadTool }
        over = [tool]; r = act(area, wish: ask); check("it was open already: left to the person", !r.1 && paper.all.isEmpty && r.0.contains("already open"), r.0); over = []
        macOS { ev, n in if ev.type == .leftMouseDragged && n == 8 { DispatchQueue.global(qos: .userInteractive).async(execute: moved) } }; let before = made
        r = act(area, wish: ask); check("taken over while selecting: Escape first, and no file", !r.1 && r.0.contains("took the mouse back") && paper.escape != nil && paper.up != nil && paper.escape! < paper.up! && made == before && !e.mouse.holding && over.isEmpty, r.0)
        // The real tool stays open after an Escape in the middle of a selection.
        var escapes = 0; paper.then = { ev, n in
            if ev.type == .keyDown, ev.key == 21 { over = [tool] + over }
            if ev.type == .keyDown, ev.key == 53 { escapes += 1; if escapes == 2 { over.removeAll { $0.id == 902 } } }
            if ev.type == .leftMouseDragged && n == 8 { DispatchQueue.global(qos: .userInteractive).async(execute: moved) }
        }
        r = act(area, wish: ask); check("the tool is closed for good, with no Escape too many", !r.1 && escapes == 2 && over.isEmpty && paper.count(.leftMouseUp) == 1, "\(escapes) \(r.0)"); over = []
        macOS { ev, _ in if ev.type == .keyDown && ev.key == 21 { DispatchQueue.global().asyncAfter(deadline: .now() + 0.08) { over.insert(pane("com.apple.securityagent", "SecurityAgent", f, id: 903, layer: 2000), at: 0) } } }
        r = act(area, wish: ask); check("a system prompt after the shortcut: the tool is closed, nothing selected", !r.1 && still && paper.escape != nil && r.0.contains("SecurityAgent"), r.0); over = []
        // Screenshots that go to the clipboard, as many people have it. Nothing here touches the real one.
        var clip = Clip(count: 7, picture: true), comes = 1, size: CGSize? = nil; let k2 = Engine.sharpness(whole); e.sense.clip = { Clip(count: clip.count, picture: clip.picture) }; e.sense.measured = { clip }
        e.sense.area = { AreaTool(code: 21, flags: [.maskCommand, .maskShift], folder: nil) }
        func toClip(stays: Bool = false) { paper.then = { ev, _ in
            if ev.type == .keyDown, ev.key == 21 { over = [tool] + over }
            if ev.type == .keyDown, ev.key == 53 { over.removeAll { $0.id == 902 } }
            if ev.type == .leftMouseUp { if !stays { over.removeAll { $0.id == 902 } }; if paper.escape == nil, comes > 0 { DispatchQueue.global().asyncAfter(deadline: .now() + 0.15) { clip = Clip(count: clip.count + 1, picture: comes == 1, size: size) } } }
        } }
        size = CGSize(width: whole.width * k2, height: whole.height * k2); toClip(); e.lastShot = nil; r = act(area, wish: "Press command shift 4 and select the card")
        check("onto the clipboard: a success, and it says so", r.1 && asked.isEmpty && r.0.contains("on their clipboard, ready to paste") && e.lastShot == nil && paper.count(.leftMouseUp) == 1, r.0)
        size = nil; toClip(); r = act(area, wish: ask); check("where macOS keeps the clipboard closed: its change is enough", r.1 && r.0.contains("ready to paste"), r.0)
        toClip(); let filled = paper.then; paper.then = { ev, n in filled(ev, n); if ev.type == .leftMouseUp { clip = Clip(count: clip.count + 1); DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { clip.picture = true } } }; comes = 0
        r = act(area, wish: ask); check("emptied first, the picture a moment later: still a success", r.1 && r.0.contains("ready to paste"), r.0); comes = 1
        size = CGSize(width: 40, height: 40); toClip(); r = act(area, wish: ask); check("a picture of something else: no success", !r.1 && r.0.contains("not of the part"), r.0)
        let hadWait = Engine.fileWait; Engine.fileWait = 700
        comes = 2; toClip(); r = act(area, wish: ask); check("text copied in the meantime is no picture", !r.1 && r.0.contains("no picture was taken"), r.0)
        comes = 0; toClip(); r = act(area, wish: ask); check("only the mouse moved: no success, though an older picture is there", !r.1 && r.0.contains("no picture was taken"), r.0)
        toClip(stays: true); r = act(area, wish: ask); check("and the tool is closed", !r.1 && over.isEmpty && paper.escape != nil, r.0); over = []
        Engine.fileWait = hadWait; comes = 1; let was = clip.count; toClip(); let then = paper.then; paper.then = { ev, n in then(ev, n); if ev.type == .leftMouseDragged && n == 8 { DispatchQueue.global(qos: .userInteractive).async(execute: moved) } }
        r = act(area, wish: ask); check("taken over: nothing goes to the clipboard", !r.1 && r.0.contains("took the mouse back") && clip.count == was && !e.mouse.holding, r.0); over = []
        // The two detours that led nowhere
        for keys in ["cmd+shift+3", "cmd+shift+4", "cmd+shift+5"] { paper.clear(); let n = Input.posted; r = act(["do": "key", "keys": keys], wish: ask); check("\(keys) as a key press: not a silent nothing", AreaTool.isShortcut(Input.parse(keys)!.0, Input.parse(keys)!.1, nil) && (AreaTool.isShortcut(Input.parse(keys)!.0, Input.parse(keys)!.1) ? !r.1 && r.0.contains("area_shot") && Input.posted == n : true), r.0) }
        check("turned off, or another: the app's own", !AreaTool.isShortcut(21, [.maskCommand, .maskShift], ["30": ["enabled": 0]]) && !AreaTool.isShortcut(21, .maskCommand, nil) && AreaTool.isShortcut(22, [.maskCommand, .maskShift, .maskControl], ["30": ["enabled": 1, "value": ["parameters": [54, 22, 1_441_792 as Int]]]]))
        let lone = Engine(); func mayOpen(_ b: String, _ said: String) -> Bool { lone.wished(said, new: true); return (try? lone.toolbar(b)) != nil }
        check("the screenshot toolbar is not opened instead", !mayOpen("com.apple.screenshot.launcher", "Press command shift 4 and select the picture") && !mayOpen("com.apple.screencaptureui", ask) && mayOpen("com.apple.screenshot.launcher", "Open the Screenshot app") && mayOpen("com.apple.TextEdit", "Press command shift 4 and select the picture"))
        // How people ask for it
        let ways = ["Press command shift 4 and select the picture", "press cmd+shift+4 and select the photo of the vest", "Can you do Command Shift 4 on this image?", "Use ⌘⇧4 on the chart", "take the vest with command + shift + 4", "hit shift command four and grab the picture", "Command shift 4", "Appuie sur commande majuscule 4 et sélectionne la photo", "Fais commande maj 4 sur la photo", "fais cmd + maj + 4 et prends l'image", "Utilise Commande-Maj-4 pour le gilet", "command maj + 4 sur la photo", "Fais commande maj quatre"]
        let none = ["Don't press command shift 4", "What does command shift 4 do?", "How do I use command shift 4?", "there is still an issue with command maj + 4", "N'appuie pas sur commande maj 4", "Que fait commande maj 4 ?", "press command shift 5", "press shift 4 times"]
        check("\(ways.count) ways to ask for ⌘⇧4, one picture each", ways.allSatisfy { Policy.shots([$0]) == 1 }, "\(ways.filter { Policy.shots([$0]) != 1 })"); check("\(none.count) that are not", !none.contains(where: Policy.wantsShot), "\(none.filter(Policy.wantsShot))")
        e.sense.area = { AreaTool(code: 21, flags: [.maskCommand, .maskShift], folder: folder) }; clip = Clip(count: 7)
        saves = false; let had = Engine.fileWait; Engine.fileWait = 600; macOS(); r = act(area, wish: ask); check("no file: it says so", !r.1 && r.0.contains("no new file"), r.0); Engine.fileWait = had; saves = true

        // MARK: the panel
        let d = main { AppDelegate() }, fake = FakeClaude(); fake.lasting = true
        func wait(_ ms: Double = 3000, _ ok: @escaping () -> Bool) -> Bool { let end = nowMs() + ms; while nowMs() < end { if main(ok) { return true }; usleep(4000) }; return false }
        main { d.rehearse(fake); d.pretend = "test.one"; d.said("Move the card to the shelf") }
        check("the panel hands on the person's own words", wait { !d.idle } && d.parts.engine.asked == ["Move the card to the shelf"], "\(d.parts.engine.asked)")
        main { d.said("and the other one too") }; check("more words for the same task", wait { d.parts.engine.asked.count == 2 })
        d.parts.engine.usingMouse(CGRect(x: 100, y: 100, width: 50, height: 50)); check("the icon shows a hand", wait { d.parts.badge.handShows })
        d.parts.engine.usingMouse(nil); check("and stops showing it", wait { !d.parts.badge.handShows })
        d.parts.engine.takenOver(); check("a takeover stops Claude, too", wait { fake.stopped == 1 && d.idle } && d.parts.engine.asked.isEmpty, "\(fake.stopped)")
    }

    // MARK: with the real mouse

    /// A box that is dragged by hand, the way drawing apps do it.
    private final class Pad: NSView {
        var say: (String) -> Void = { _ in }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .image }
        override func accessibilityLabel() -> String? { "Pad" }
        private func p(_ e: NSEvent) -> String { let q = convert(e.locationInWindow, from: nil); return "\(Int(q.x.rounded())),\(Int(q.y.rounded()))" }
        override func mouseDown(with e: NSEvent) { say("down \(p(e))") }
        override func mouseUp(with e: NSEvent) { say("up \(p(e))") }
        override func draw(_ r: NSRect) { NSColor.systemTeal.setFill(); bounds.fill() }
    }
    /// The way files and mails are dragged.
    private final class Item: NSView, NSDraggingSource {
        var say: (String) -> Void = { _ in }
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .image }
        override func accessibilityLabel() -> String? { "Letter" }
        func draggingSession(_: NSDraggingSession, sourceOperationMaskFor _: NSDraggingContext) -> NSDragOperation { .copy }
        func draggingSession(_: NSDraggingSession, endedAt _: NSPoint, operation: NSDragOperation) { say(operation == [] ? "not dropped" : "ended") }
        override func mouseDown(with _: NSEvent) {}
        override func mouseDragged(with e: NSEvent) {
            let i = NSDraggingItem(pasteboardWriter: "letter" as NSString); i.setDraggingFrame(bounds, contents: NSImage(size: bounds.size, flipped: false) { r in NSColor.systemOrange.setFill(); r.fill(); return true })
            beginDraggingSession(with: [i], event: e, source: self)
        }
        override func draw(_ r: NSRect) { NSColor.systemOrange.setFill(); bounds.fill() }
    }
    private final class Tray: NSView {
        var say: (String) -> Void = { _ in }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .image }
        override func accessibilityLabel() -> String? { "Tray" }
        override func draggingEntered(_: NSDraggingInfo) -> NSDragOperation { .copy }
        override func performDragOperation(_: NSDraggingInfo) -> Bool { say("dropped"); return true }
        override func draw(_ r: NSRect) { NSColor.systemGray.setFill(); bounds.fill() }
    }
    /// `selftest dragpage`: the window that `dragging` drags in. Only harmless things of its own.
    static func dragPage() -> Never {
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        let w = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 760, height: 520), styleMask: [.titled], backing: .buffered, defer: false), v = w.contentView!
        w.title = "Table"; w.level = .floating
        func label(_ y: CGFloat) -> NSTextField { let l = NSTextField(labelWithString: "-"); l.frame = NSRect(x: 10, y: y, width: 740, height: 18); v.addSubview(l); return l }
        let pads = label(495), items = label(475), slides = label(455), selected = label(435)
        pads.stringValue = "pad:"; items.stringValue = "tray:"
        let pad = Pad(frame: NSRect(x: 10, y: 300, width: 300, height: 120)), item = Item(frame: NSRect(x: 340, y: 340, width: 60, height: 60)), tray = Tray(frame: NSRect(x: 600, y: 320, width: 120, height: 100))
        pad.say = { pads.stringValue += " " + $0 }; item.say = { items.stringValue += " " + $0 }; tray.say = item.say; tray.registerForDraggedTypes([.string])
        if CommandLine.arguments.last == "aim" { tray.setAccessibilityHelp("Drop files here to upload") }
        let s = NSSlider(value: 10, minValue: 0, maxValue: 100, target: nil, action: nil); s.frame = NSRect(x: 10, y: 260, width: 300, height: 24); s.setAccessibilityLabel("Volume")
        let t = NSTextView(frame: NSRect(x: 340, y: 230, width: 400, height: 60)); t.string = "one two three four five six seven eight nine ten"; t.font = .systemFont(ofSize: 15); t.setAccessibilityLabel("Story")
        let web = WKWebView(frame: NSRect(x: 10, y: 10, width: 740, height: 200)); for x in [pad, item, tray, s, t, web] { v.addSubview(x) }
        let kind = CommandLine.arguments.last!
        if kind == "paint" { web.frame = NSRect(x: 10, y: 10, width: 740, height: 215) }
        web.loadHTMLString(kind == "paint" ? """
        <title>Sketch - draw and share</title><body style="margin:0;font:13px sans-serif"><p id=log style="margin:2px">strokes: 0</p><canvas id=c width=720 height=170 style="background:#fff;border:1px solid #888"></canvas>
        <script>const x=c.getContext('2d');let n=0,on=false,far=0;c.onmousedown=e=>{on=true;far=0;x.beginPath();x.moveTo(e.offsetX,e.offsetY)};c.onmousemove=e=>{if(on){far=Math.max(far,Math.abs(e.movementX)+far);x.lineTo(e.offsetX,e.offsetY);x.lineWidth=4;x.stroke()}};onmouseup=e=>{if(on){on=false;if(far>40)n++;log.textContent='strokes: '+n+' Basket'}};log.textContent='strokes: 0 Basket'</script>
        """ : kind == "said" ? """
        <title>Shop</title><body style="font:14px sans-serif"><h3 style="margin:2px">Blue vest, 100% wool <small>Basket</small></h3><img alt="Blue vest" width=220 height=140 src="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='220' height='140'%3E%3Crect width='220' height='140' fill='%23f4e3c1'/%3E%3Cpath d='M60 10h30l20 30 20-30h30v120H60z' fill='%23264fa3'/%3E%3C/svg%3E">
        """ : """
        <body style="font:14px sans-serif"><p id=log>page:</p><div style="display:flex;gap:260px"><div id=a draggable=true role=img aria-label="Leaf" style="width:70px;height:70px;background:#2e9e4f"></div><div id=b role=img aria-label="Basket" style="width:120px;height:90px;background:#c98"></div></div>
        <script>const L=t=>log.textContent+=' '+t;a.ondragstart=e=>{e.dataTransfer.setData('text','leaf');L('start')};b.ondragover=e=>e.preventDefault();b.ondrop=e=>{e.preventDefault();L('drop-'+e.dataTransfer.getData('text'))};a.ondragend=e=>L('end-'+e.dataTransfer.dropEffect)</script>
        """, baseURL: nil)
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in slides.stringValue = "volume \(Int(s.doubleValue))"; selected.stringValue = "selected: " + (t.string as NSString).substring(with: t.selectedRange()) }
        w.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 110) { exit(0) }
        app.run(); exit(0)
    }

    /// Dies in the middle of a drag, as in a crash: selftest dragcrash <pid of the page> <marker>
    static func dragCrash() -> Never {
        let a = CommandLine.arguments, e = Engine(); _ = NSApplication.shared; e.onlyPid = pid_t(a[3]); Hand.marker = URL(fileURLWithPath: a[4]); e.approve = { _ in true }; e.sense.glass = { [] }
        var n = 0; e.mouse.send = { ev in ev.post(tap: .cghidEventTap); if ev.type == .leftMouseDragged { n += 1; if n == 10 { usleep(20_000); kill(getpid(), SIGKILL) } } }
        Thread.detachNewThread { e.wished("Move it, please", new: true); print(e.run("act", ["steps": [["do": "drag", "from": ["text": "Pad", "fx": 0.2], "to": ["text": "Pad", "fx": 0.8]]]]).0.text); exit(1) }
        RunLoop.main.run(); exit(1)
    }

    /// Two pictures of the same place: how far apart they are, 0 to 255 on average.
    private static func apart(_ a: CGImage, _ b: CGImage) -> Double {
        func px(_ i: CGImage) -> [UInt8] {
            var d = [UInt8](repeating: 0, count: 120 * 80 * 4); let c = CGContext(data: &d, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 480, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: 120, height: 80)); return d
        }
        let x = px(a), y = px(b); return zip(x, y).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(120 * 80 * 3)
    }
    /// ⌘⇧4 for real, onto the clipboard. What the person has there is kept in memory and put back, whatever happens; if it cannot be, nothing is tried.
    private static func realAreas(_ group: String, _ watch: Lookout, _ e: Engine, _ page: pid_t, _ asked: () -> [String], _ touch: () -> Void, _ tidy: (@escaping () -> Void) -> Void) {
        guard (try? AreaTool.settings())?.folder == nil else { print("NOT RUN  screenshots do not go to the clipboard here"); return check("nothing to try", false) }
        guard let keep = ClipKeep() else { print("NOT RUN  what is on the clipboard could not be put back completely"); return check("the clipboard could be kept", false) }
        let first = NSPasteboard.general.changeCount; var mine = first, flying = false; let lock = NSLock(), folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("perch-real-\(getpid())")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); let to = Engine.saveTo; Engine.saveTo = { folder }
        func restore() -> Bool {
            lock.lock(); defer { lock.unlock() }; let p = NSPasteboard.general
            if flying { let end = nowMs() + 1500; while nowMs() < end, p.changeCount == mine { usleep(20_000) }; if p.changeCount == mine + 1, p.availableType(from: [.png, .tiff]) != nil { mine += 1 }; flying = false }
            return keep.back(mine)
        }
        tidy { print("clipboard put back: \(restore())"); try? FileManager.default.removeItem(at: folder) }
        defer { check("the clipboard is as it was", restore()); Engine.saveTo = to; try? FileManager.default.removeItem(at: folder) }
        func picture() -> CGImage? { NSPasteboard.general.data(forType: .png).flatMap { NSBitmapImageRep(data: $0)?.cgImage } ?? NSPasteboard.general.data(forType: .tiff).flatMap { NSBitmapImageRep(data: $0)?.cgImage } }
        var held: Bool { CGEventSource.buttonState(.combinedSessionState, button: .left) }
        func calm() { let end = nowMs() + 8000; while nowMs() < end, e.sense.panes().contains(where: AreaTool.isTool) { usleep(50_000) } }
        if group == "area" {
            e.wished("What's this?", new: true); let no = e.drive(["steps": [["do": "area_shot", "text": "Pad"]]]); check("not asked for: the tool stays closed", !no.1 && NSPasteboard.general.changeCount == first && !e.sense.panes().contains(where: AreaTool.isTool), no.0.text)
            let s = e.run("shot", [:]).0, k = Double(NSBitmapImageRep(data: s.jpeg ?? Data())?.pixelsWide ?? 1) / 760
            let areas: [(String, [String: Any])] = [("Pad", ["text": "Pad"]), ("Tray", ["text": "Tray"]), ("Leaf, in the page", ["text": "Leaf"]), ("Basket, in the page", ["text": "Basket"]), ("Story", ["text": "Story"])]
                + [(40, 40, 400, 200), (300, 120, 333, 211), (610, 30, 120, 460), (5, 300, 700, 90), (120.5, 77.25, 60, 45)].map { (x, y, w, h) in ("\(x),\(y) \(w)x\(h)", ["x": x * k, "y": y * k, "width": w * k, "height": h * k]) }
            var good = 0, last: CGImage?
            for (n, (name, a)) in areas.enumerated() where !watch.seen {
                e.wished("Save a picture of this", new: true); let ref = e.drive(["steps": [a.merging(["do": "save_shot"]) { $1 }]]), want = e.lastShot.flatMap { NSBitmapImageRep(data: (try? Data(contentsOf: $0)) ?? Data())?.cgImage }
                let was = NSPasteboard.general.changeCount; lock.lock(); mine = was; flying = true; lock.unlock(); let t0 = nowMs()
                e.wished(n % 2 == 0 ? "Press command shift 4 and select the picture" : "Fais commande maj 4 sur la photo", new: true); let (o, ok) = e.drive(["steps": [a.merging(["do": "area_shot"]) { $1 }]]), ms = nowMs() - t0
                lock.lock(); let now = NSPasteboard.general.changeCount; if now == was + 1 { mine = now }; flying = false; lock.unlock()
                let got = now != was ? picture() : nil, off = got.flatMap { g in want.map { apart(g, $0) } } ?? 999, other = got.flatMap { g in last.map { apart(g, $0) } }; last = want
                let right = ok && now == was + 1 && got != nil && want != nil && abs(got!.width - want!.width) <= 2 && abs(got!.height - want!.height) <= 2 && off < 9 && !held
                if right { good += 1 }
                check("⌘⇧4 \(n + 1), \(name)", right, "\(o.text) | \(ref.0.text) | \(got?.width ?? 0)x\(got?.height ?? 0) for \(want?.width ?? 0)x\(want?.height ?? 0), apart \(off), changes \(now - was), held \(held)")
                print(String(format: "info  %d %@: %dx%d, differs by %.1f (from the one before by %.1f), %.1f s", n + 1, name, got?.width ?? 0, got?.height ?? 0, off, other ?? -1, ms / 1000))
            }
            print("info  \(good) of \(areas.count) real selections worked"); if watch.seen { return }
            calm(); let was = NSPasteboard.general.changeCount; touch(); e.wished("Press command shift 4 and select the pad", new: true); let (o, ok) = e.drive(["steps": [["do": "area_shot", "text": "Pad"]]]); calm()
            check("taken over: no picture, tool closed, button up", !ok && o.text.contains("took the mouse") && NSPasteboard.general.changeCount == was && !held && !e.sense.panes().contains(where: AreaTool.isTool), o.text)
            return
        }
        // Real Claude, with the words a person would use.
        let sock = NSTemporaryDirectory() + "perch-\(getpid())/s", cc = ClaudeCode(config: Config(), socket: sock), lv = Live(engine: e), srv = Server(engine: e, path: sock) { _ in false }; lv.on = true; cc.live = lv; srv.trusted = cc.owns
        let l2 = NSLock(); var did: [String] = [], fine = true
        srv.live = { t, i, a in l2.lock(); did += t == "act" ? (a["steps"] as? [[String: Any]] ?? []).map { "\($0["do"] ?? "?")" } : [t]; l2.unlock(); let r = lv.call(t, i, a); if t == "act", let r { l2.lock(); fine = r.1; l2.unlock() }; return r }
        do { try srv.start() } catch { return check("socket", false) }; defer { cc.reset() }
        cc.warm(); usleep(4_000_000)
        for q in ["Press command shift 4 and select the picture", "Appuie sur commande majuscule 4 et sélectionne la photo"] where !watch.seen {
            calm(); let o = e.run("look", [:]).0; var m = Ask(text: q); (m.screen, m.app) = lv.follow.message(o.text, o.seen, app: "SelfTest"); lv.follow.on = true
            let was = NSPasteboard.general.changeCount; lock.lock(); mine = was; flying = true; lock.unlock(); l2.lock(); did = []; l2.unlock(); e.wished(q, new: true)
            var said = "", end = "timeout"; let done = DispatchSemaphore(value: 0), t0 = nowMs()
            Task.detached { [m] in await cc.send(m) { ev in l2.lock(); switch ev { case .text(let t): said += t; case .done: end = "done"; case .failed(let f): end = f; default: break }; l2.unlock() }; done.signal() }
            _ = done.wait(timeout: .now() + 40); lv.follow.on = false; lock.lock(); let now = NSPasteboard.general.changeCount; if now == was + 1 { mine = now }; flying = false; lock.unlock()
            let g = now != was ? picture() : nil; l2.lock(); let s = said.replacingOccurrences(of: "\n", with: " "), d = did, fin = end; l2.unlock()
            check(q, fin == "done" && fine && now == was + 1 && g.map { abs($0.width - 440) < 60 && abs($0.height - 280) < 60 } == true && s.lowercased().contains(q.hasPrefix("P") ? "clipboard" : "presse-papiers") && asked().isEmpty, "\(fin) \(asked())")
            print("info  clipboard changes \(now - was), step fine \(fine)"); print(String(format: "info  %.1f s, steps %@, picture %dx%d, “%@”", (nowMs() - t0) / 1000, d.joined(separator: ", "), g?.width ?? 0, g?.height ?? 0, s))
        }
    }

    /// `selftest dragging aim | hand | page | alone | crash | shot | paint | area | said`: the real mouse, for 10 to 30 seconds each. Needs Perch's own permissions and nobody at the Mac, so start it through `quietly`.
    static func dragging() {
        AX.onMain = false
        check("Perch has permission", AXIsProcessTrusted()); if !AXIsProcessTrusted() { return }
        guard let watch = DispatchQueue.main.sync(execute: { Lookout() }) else { return check("a hand on the mouse is noticed", false) }
        Hand.marker = heldFile
        let sign = DispatchQueue.main.sync { () -> NSPanel in
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 470, height: 46), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false), l = NSTextField(labelWithString: "Perch is about to test the mouse. Touch anything to stop it.")
            p.level = .statusBar; p.ignoresMouseEvents = true; p.backgroundColor = .black; p.hasShadow = true; l.textColor = .white; l.alignment = .center; l.frame = NSRect(x: 5, y: 13, width: 460, height: 20); p.contentView!.addSubview(l)
            let s = NSScreen.main!.visibleFrame; p.setFrameOrigin(NSPoint(x: s.midX - 235, y: s.maxY - 60)); p.orderFrontRegardless(); return p
        }
        for _ in 0..<40 where !watch.seen { usleep(100_000) }
        if !watch.seen { draggingOnce(watch, CommandLine.arguments.last!) }
        DispatchQueue.main.sync { sign.orderOut(nil) }
        if watch.seen { print("INTERRUPTED"); exit(75) }
    }
    private static func draggingOnce(_ watch: Lookout, _ group: String) {
        let p = Process(); p.executableURL = Bundle.main.executableURL; p.arguments = ["selftest", "dragpage", group]; try? p.run(); defer { p.terminate() }
        let e = Engine(); e.onlyPid = p.processIdentifier; var asked: [String] = [], answer = true; e.approve = { asked.append($0); return answer }
        watch.then = { e.interrupt(); p.terminate() }
        var tidy: () -> Void = {}
        signal(SIGTERM) { _ in }; let bye = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInteractive)); bye.setEventHandler { e.mouse.letGo(); p.terminate(); tidy(); exit(75) }; bye.resume(); defer { bye.cancel() }
        func look() -> String { e.run("look", [:]).0.text }
        let end = nowMs() + 9000; while nowMs() < end, !look().contains("Basket") { usleep(100_000) }; usleep(500_000)
        func line(_ w: String) -> String { if watch.seen { return "" }; usleep(350_000); return look().split(separator: "\n").first { $0.contains(w) }.map(String.init) ?? "" }
        // A cancelled item glides back in a window of its own; the next drag is not to begin on that one.
        func still() { let end = nowMs() + 3000; while nowMs() < end, e.sense.panes().filter({ $0.pid == p.processIdentifier }).count > 1 { usleep(50_000) } }
        func mine() -> String { e.sense.panes().filter { $0.pid == p.processIdentifier }.map { "\($0.id) layer \($0.layer) alpha \($0.alpha) \($0.frame)" }.joined(separator: "; ") }
        func act(_ a: [String: Any], _ b: [String: Any], _ steps: [[String: Any]] = []) -> (String, Bool) { asked = []; if watch.seen { return ("touched", false) }; still(); let had = mine(); e.wished("Move it, please", new: true); let (o, ok) = e.drive(["steps": [["do": "drag", "from": a, "to": b]] + steps]); if o.text.contains("went away") { print("info  before: \(had) | after: \(mine())") }; return (o.text, ok) }
        var held: Bool { CGEventSource.buttonState(.combinedSessionState, button: .left) }
        let home = e.mouse.place(); var r = ("", false), said = ""
        // How long the window is missing from the list, if ever
        let list = e.sense.panes; var since: Double?, most = 0.0; e.sense.panes = { let all = list(); if all.contains(where: { $0.pid == p.processIdentifier }) { since = nil } else { since = since ?? nowMs(); most = max(most, nowMs() - since!); if most == 0 { print("info  missing from the list of \(all.count), page runs: \(p.isRunning)") } }; return all }
        defer { if since != nil || most > 0 { print("info  the window was missing from the list for up to \(Int(most)) ms") } }
        if group == "aim" {
        r = act(["text": "Pad", "fx": 0.1, "fy": 0.5], ["text": "Pad", "fx": 0.9, "fy": 0.25]); said = line("pad:")
        let n = said.components(separatedBy: CharacterSet(charactersIn: "0123456789").inverted).compactMap(Double.init).suffix(4).map { $0 }
        check("lands where it should, to the point", r.1 && n.count == 4 && abs(n[0] - 31.6) <= 1.5 && abs(n[1] - 60) <= 1.5 && abs(n[2] - 268.4) <= 1.5 && abs(n[3] - 89) <= 1.5, "\(r.0) \(said)")
        let now = e.mouse.place(); check("the pointer is back, the button is up", hypot(now.x - home.x, now.y - home.y) < 2 && !held, "\(home) \(now)")
        r = act(["text": "Volume"], ["text": "Volume", "fx": 0.8]); said = line("volume "); check("a slider, without a question", r.1 && asked.isEmpty && (Int(said.components(separatedBy: "volume ").last?.prefix { $0.isNumber } ?? "") ?? 0) > 60, "\(asked) \(r.0) \(said)")
        r = act(["text": "Story", "fx": 0, "fy": 0.15], ["text": "Story", "fx": 0.5, "fy": 0.15]); said = line("selected:"); check("part of a text, without a question", r.1 && asked.isEmpty && said.contains("one two"), "\(asked) \(r.0) \(said)")
        r = act(["text": "Letter"], ["text": "Tray"]); said = line("tray:"); check("an item dropped where files go up, after a question", r.1 && asked.count == 1 && asked[0].contains("upload") && said.contains("dropped"), "\(asked) \(r.0) \(said)")
        r = act(["text": "Leaf"], ["text": "Basket"]); said = line("page:"); check("one moved to another place on a page, without one", r.1 && asked.isEmpty && said.contains("drop-leaf"), "\(asked) \(r.0) \(said)")
        answer = false; r = act(["text": "Letter"], ["text": "Tray"]); check("no is no", !r.1 && asked.count == 1 && !held, r.0); answer = true
        }
        // Somebody takes the mouse: events without Perch's mark, as from a hand.
        func hand(after ms: Int, _ f: @escaping () -> Void) { DispatchQueue.global(qos: .userInteractive).async { let end = nowMs() + 9000; while !e.mouse.holding { if nowMs() > end { return }; usleep(2000) }; usleep(UInt32(ms * 1000)); f() } }
        func nudge() { for i in 0..<3 where e.mouse.holding { let q = e.mouse.place(), x = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: CGPoint(x: q.x + 6, y: q.y + CGFloat(i)), mouseButton: .left)!; x.setIntegerValueField(.mouseEventDeltaX, value: 6); x.setIntegerValueField(.eventSourceUserData, value: 1); x.post(tap: .cghidEventTap); usleep(4000) } }
        for (name, from, to, word, drop) in [("a drag in an app", "Letter", "Tray", "tray:", "dropped"), ("a drag on a page", "Leaf", "Basket", "page:", "drop-leaf")] where group == (from == "Leaf" ? "page" : "hand") {
            for (when, ms) in [("start", 20), ("middle", 250), ("end", 560)] {
                let was = line(word); hand(after: ms, nudge); r = act(["text": from], ["text": to]); still(); usleep(500_000); said = line(word)
                // It must have been under way, except at the very start, and must have ended as cancelled.
                let new = String(said.dropFirst(was.count)), began = new.contains(from == "Leaf" ? "end-none" : "not dropped")
                print("info  \(name), \(when): \(new)")
                check("\(name), taken over at the \(when): not dropped, button up", !r.1 && r.0.contains("took the mouse") && !said.isEmpty && !new.replacingOccurrences(of: "not dropped", with: "").contains(drop) && (began || when == "start") && !held, "\(r.0) \(said)")
            }
        }
        if group == "hand" {
        hand(after: 200) { let x = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true)!, y = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: false)!; for k in [x, y] { k.setIntegerValueField(.eventSourceUserData, value: 1); k.post(tap: .cghidEventTap) } }
        r = act(["text": "Letter"], ["text": "Tray"]); check("Escape is noticed", !r.1 && r.0.contains("took the mouse") && !held, r.0)
        hand(after: 200) { e.interrupt() }; r = act(["text": "Letter"], ["text": "Tray"]); check("Stop lets go", !r.1 && !held, r.0)
        }
        // What Escape does by itself, when the button is let go right over the target.
        if group == "alone" {
        Hand.goesBack = false
        for (name, from, to, word, drop) in [("an app", "Letter", "Tray", "tray:", "dropped"), ("a page", "Leaf", "Basket", "page:", "drop-leaf")] {
            let was = line(word); hand(after: 560, nudge); r = act(["text": from], ["text": to]); still(); usleep(500_000); let new = String(line(word).dropFirst(was.count)), off = new.contains(from == "Leaf" ? "end-none" : "not dropped") && !new.replacingOccurrences(of: "not dropped", with: "").contains(drop)
            print("info  Escape alone, in \(name): \(off ? "cancels the drag" : "NOT shown to cancel") | \(new) | \(r.0.prefix(120))")
        }
        Hand.goesBack = true; check("both were tried", true)
        }
        // Perch crashes with the button down.
        if group == "crash", !watch.seen {
            let m = NSTemporaryDirectory() + "perch-held-\(getpid())", c = Process(); c.executableURL = Bundle.main.executableURL; c.arguments = ["selftest", "dragcrash", "\(p.processIdentifier)", m]; try? c.run(); c.waitUntilExit(); usleep(200_000)
            let stuck = held; print("info  after a crash in the middle of a drag the button is \(stuck ? "still DOWN" : "up"), on the hardware \(CGEventSource.buttonState(.hidSystemState, button: .left) ? "down" : "up")")
            check("the crash left its mark", c.terminationReason == .uncaughtSignal && FileManager.default.fileExists(atPath: m)); Hand.marker = URL(fileURLWithPath: m); let did = Hand.recover(); usleep(150_000); Hand.marker = heldFile
            check("the next launch lets go", did == stuck && !held && !FileManager.default.fileExists(atPath: m), "\(did) \(held)"); print("info  \(line("pad:").suffix(40))")
        }
        // Drawing, stroke after stroke, as in a paint app on the web.
        if group == "paint", !watch.seen {
            let s = e.run("shot", [:]).0, k = CGFloat(s.jpeg.flatMap { NSBitmapImageRep(data: $0)?.cgImage?.width } ?? 1) / 760, top = CGFloat(e.shot?.frame.height ?? 0)
            for i in 0..<5 where !watch.seen {
                asked = []; e.wished("Draw a house", new: true); let y = Double((top - 150 + CGFloat(i * 22)) * k)
                let (o, ok) = e.drive(["steps": [["do": "drag", "x": Double(60 * k), "y": y, "to_x": Double((300 + CGFloat(i * 60)) * k), "to_y": y + Double(10 * k)]]]); check("stroke \(i + 1): no question", ok && asked.isEmpty, "\(asked) \(o.text)")
            }
            said = line("strokes:"); check("the page got all five", said.contains("strokes: 5") && !held, said)
        }
        if ["area", "said"].contains(group), !watch.seen { realAreas(group, watch, e, p.processIdentifier, { asked }, { hand(after: 100, nudge) }) { tidy = $0 } }
        guard group == "shot", !watch.seen else { return }
        // The tool itself, cancelled before anything is selected: works whatever the person's screenshot settings are, and leaves no file and no clipboard behind.
        let real = e.sense.area, clip = NSPasteboard.general.changeCount; var tools = 0, seen: [String] = []
        let panes = e.sense.panes; e.sense.panes = { let all = panes(); if let w = all.first(where: AreaTool.isTool) { tools += 1; let d = "\(w.owner) \(w.bundle) layer \(w.layer) \(w.frame)"; if !seen.contains(d) { seen.append(d) } }; return all }
        e.sense.area = { let k = (CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any])?["30"] as? [String: Any], (c, f) = try AreaTool.shortcut(k); return AreaTool(code: c, flags: f, folder: URL(fileURLWithPath: NSTemporaryDirectory())) }
        hand(after: 100, nudge); e.wished("Take a screenshot of the pad", new: true); let (o3, ok3) = e.drive(["steps": [["do": "area_shot", "text": "Pad"]]]); 
        let t1 = nowMs(); while nowMs() - t1 < 4000, panes().contains(where: { AreaTool.isTool($0) && $0.frame.width > 600 }) { usleep(20_000) }
        print("info  the tool's windows: \(seen), gone after \(Int(nowMs() - t1)) ms, button down \(held), clipboard changed \(NSPasteboard.general.changeCount != clip)")
        check("the macOS tool is recognised, taken over while selecting, and closed", !ok3 && tools > 0 && o3.text.contains("took the mouse") && !held && !panes().contains { AreaTool.isTool($0) && $0.frame.width > 600 }, o3.text)
        check("nothing went to the clipboard", NSPasteboard.general.changeCount == clip); e.sense.area = real
        do { if try real().folder == nil { return } } catch { print("info  no file possible with this Mac's settings: \((error as? Fail)?.msg ?? "")"); return }

        // One real screenshot, of the test window. Only the file made here goes to the Trash.
        let t0 = Date(); e.wished("Take a screenshot of the pad", new: true); let (o, ok) = e.drive(["steps": [["do": "area_shot", "text": "Pad"]]])
        check("a real area screenshot, and it says where", ok && o.text.contains("saved as"), o.text)
        if let u = e.lastShot, let made = (try? u.resourceValues(forKeys: [.creationDateKey]))?.creationDate, made > t0.addingTimeInterval(-1) {
            let i = NSImageRep(contentsOf: u), k = NSScreen.main?.backingScaleFactor ?? 2
            check("of just that part, at full sharpness", i.map { abs(CGFloat($0.pixelsWide) - 300 * k) <= 4 && abs(CGFloat($0.pixelsHigh) - 120 * k) <= 4 } == true, "\(i?.pixelsWide ?? 0)x\(i?.pixelsHigh ?? 0)")
            check("its file is in the Trash", (try? FileManager.default.trashItem(at: u, resultingItemURL: nil)) != nil)
        }
        print(String(format: "time  area screenshot, until the file was there: %.1f s", Date().timeIntervalSince(t0)))
    }
}
