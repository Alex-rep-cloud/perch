import AppKit
import AVFoundation

/// Checks everything that works without permissions, against a window of its own. It cannot reach other apps (Engine.onlyPid).
enum SelfTest {
    static var failures = 0, count = 0, streamed = false
    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "ok    " : "FAIL  ") + name + (ok ? "" : "\n      " + detail().replacingOccurrences(of: "\n", with: "\n      ")))
        count += 1; if !ok { failures += 1 }
    }

    /// Stays where it is put, beyond the edge of the screen. macOS would pull an ordinary window back into view.
    final class Far: NSWindow { override func constrainFrameRect(_ r: NSRect, to _: NSScreen?) -> NSRect { r } }
    final class Fixture: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let w = Far(contentRect: NSRect(x: -4000, y: -4000, width: 700, height: 600), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let name = NSTextField(), pass = NSSecureTextField(), notes = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 80)), result = NSTextField(labelWithString: "idle")
        var sent = 0
        override init() {
            super.init()
            w.title = "Fixture"; w.isReleasedWhenClosed = false
            let v = w.contentView!
            func put(_ x: NSView, _ f: NSRect) { x.frame = f; v.addSubview(x) }
            func button(_ t: String, _ s: Selector, _ f: NSRect) { put(NSButton(title: t, target: self, action: s), f) }
            name.placeholderString = "Full name"
            put(name, NSRect(x: 10, y: 560, width: 200, height: 24)); put(pass, NSRect(x: 220, y: 560, width: 200, height: 24)); put(result, NSRect(x: 430, y: 560, width: 200, height: 24))
            pass.stringValue = "hunter2"
            button("Greet", #selector(greet), NSRect(x: 10, y: 520, width: 90, height: 30))
            button("Later", #selector(later), NSRect(x: 110, y: 520, width: 90, height: 30))
            button("Send", #selector(send), NSRect(x: 210, y: 520, width: 90, height: 30))
            put(notes, NSRect(x: 310, y: 470, width: 300, height: 80))
            if #available(macOS 15, *) { notes.writingToolsBehavior = .none }        // its button comes and goes as a window of its own, at its own time
            let t = NSTableView(), c = NSTableColumn(identifier: .init("c")); c.width = 600; t.addTableColumn(c); t.dataSource = self; t.delegate = self
            let s = NSScrollView(); s.documentView = t; put(s, NSRect(x: 10, y: 10, width: 680, height: 440)); t.reloadData()
            w.orderBack(nil)
        }
        @objc func greet() { result.stringValue = "hello " + name.stringValue }
        @objc func later() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [self] in let b = NSButton(title: "Arrived", target: self, action: #selector(greet)); b.frame = NSRect(x: 10, y: 480, width: 90, height: 30); w.contentView!.addSubview(b) } }
        @objc func send() { sent += 1 }
        func numberOfRows(in _: NSTableView) -> Int { 50_000 }
        func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? { NSTextField(labelWithString: "Row \(row)") }
    }

    /// Stands in for the Claude API; no request leaves the Mac.
    final class MockAPI: URLProtocol {
        static var bodies: [[String: Any]] = [], replies: [String] = []
        override class func canInit(with _: URLRequest) -> Bool { true }
        override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
        override func startLoading() {
            var d = Data()
            if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 65536); while true { let n = s.read(&b, maxLength: b.count); if n <= 0 { break }; d.append(contentsOf: b[0..<n]) } }
            Self.bodies.append(parseObj(d) ?? [:])
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(Self.replies.removeFirst().utf8)); client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    static func run(_ part: String) -> Never {
        if part == "page" { page() }
        if part == "claudepage" { claudePage(CommandLine.arguments[3]) }
        if part == "sightpage" { sightPage() }
        if part == "dragpage" { dragPage() }
        if part == "chatpage" { chatPage() }
        if part == "dragcrash" { dragCrash() }
        if part == "quietly" { quietly() }
        if part == "clipkinds" { print("access \(NSPasteboard.general.accessBehavior.rawValue), \(NSPasteboard.general.types?.map(\.rawValue) ?? [])"); exit(0) }
        if part == "letgo" { Hand.marker = heldFile; try? Data("\(Hand().place().x) \(Hand().place().y)".utf8).write(to: heldFile); print("let go: \(Hand.recover())"); usleep(200_000); print("still down: \(CGEventSource.buttonState(.combinedSessionState, button: .left))"); exit(0) }
        if part == "early" { early() }
        if part == "phrases" { phrases() }
        if part == "quick" { quickOnly() }
        if part == "saying" { saying() }
        if part == "finish" { finish() }
        if part == "finishcode" { finishCode() }
        let live = part.hasSuffix("+"), part = live ? String(part.dropLast()) : part; streamed = live       // "ui+": the same checks, each act call streamed in live mode
        if Engine.locked && part != "voice" && part != "wake" && part != "switch" {
            let (o, ok) = Engine().run("look", [:])
            print("NOT RUN  \(part): the screen is locked. Perch refuses while locked: \(!ok && o.text.contains("locked") ? "ok" : "FAIL")"); exit(4)
        }
        AX.onMain = true
        DispatchQueue.global().asyncAfter(deadline: .now() + (part == "live" ? 100 : ["timing", "seeing", "trying"].contains(part) ? 160 : part.hasPrefix("drag") ? 150 : ["picture", "pointing", "web", "webchat", "site", "claude"].contains(part) ? 55 : 30)) { print("FAIL  \(part) hung"); exit(3) }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let fx = Fixture()
        Thread.detachNewThread {
            usleep(300_000)
            if part == "pixels" { let d = DispatchQueue.main.sync { AppDelegate() }; d.render(to: CommandLine.arguments[3]); exit(0) }
            body(fx, part)
            if count == 0 && part != "bench" { print("FAIL  no such part: \(part)"); exit(1) }
            print(failures == 0 ? "\nall passed" : "\n\(failures) FAILED")
            exit(failures == 0 ? 0 : 1)
        }
        app.run()
        exit(2)
    }

    static func body(_ fx: Fixture, _ part: String) {
        let e = Engine(); e.onlyPid = getpid()
        var asked: [String] = [], answer = false
        e.approve = { asked.append($0); return answer }
        func act(_ s: String) -> (String, Bool) { let (o, ok) = e.drive(parseObj(Data("{\"steps\":\(s)}".utf8)) ?? [:]); return (o.text, ok) }
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }

        if part == "safety" { safety(fx) }
        if part == "follow" { follow(fx) }
        if part == "timing" { timing(fx) }
        if part == "ending" { ending(fx) }
        if part == "trying" { trying(fx) }
        if part == "instant" { instant(fx) }
        if part == "speaking" { speaking(fx) }
        if part == "claude" { claude(fx); browser(fx); twin() }
        if part == "site" { site() }
        if part == "feather" { feather(fx) }
        if part == "switch" { voiceSwitch() }
        if part == "box" { box(fx) }
        if part == "web" { web() }
        if part == "webchat" { webChat() }
        if part == "sight" { sight(fx) }
        if part == "drag" { drag(fx) }
        if part == "kept" { kept(fx) }
        if part == "keep" { keep(fx) }
        if part == "dragging" { dragging() }
        if part == "picture" { picture() }
        if part == "seeing" { seeing() }
        if part == "pointask" { pointAndAsk(fx) }
        if part == "pointing" { pointing() }
        if part == "ui" {
        let look = e.run("look", [:]).0.text
        check("look lists controls", look.contains("button \"Greet\"") && look.contains("\"Full name\""), look)
        check("password is hidden", look.contains("(hidden)") && !look.contains("hunter2"), look)
        check("only visible rows are read", look.contains("Row 3\"") && !look.contains("Row 4000\""), String(look.count))

        var r = act(#"[{"do":"set","text":"Full name","value":"Ada é 🙂"},{"do":"click","text":"Greet"}]"#)
        check("set + click in one call", r.1 && main { fx.result.stringValue } == "hello Ada é 🙂", r.0)
        check("act returns only the change", r.0.contains("hello Ada") && !r.0.contains("Row 3\""), r.0)
        r = act(#"[{"do":"click","text":"Later"},{"do":"wait","text":"Arrived"}]"#)
        check("wait catches late UI", r.1 && r.0.contains("Arrived"), r.0)
        r = act(#"[{"do":"click","text":"Nope","ms":50},{"do":"click","text":"Greet"}]"#)
        check("stops at first failure", !r.1 && r.0.contains("not run"), r.0)

        r = act(#"[{"do":"click","text":"Send"}]"#)
        check("Send is blocked when refused", !r.1 && asked.count == 1 && main { fx.sent } == 0, r.0)
        answer = true
        r = act(#"[{"do":"click","text":"Send"}]"#)
        check("Send works when approved", r.1 && main { fx.sent } == 1, r.0)
        let passId = look.split(separator: "\n").first { $0.contains("password") }?.split(separator: " ").first.flatMap { Int($0) } ?? -1
        r = act("[{\"do\":\"set\",\"id\":\(passId),\"value\":\"x\"}]")
        check("password cannot be filled", !r.1 && r.0.contains("password field"), r.0)
        e.stopped = true
        check("Stop blocks everything", !e.run("look", [:]).1); e.stopped = false

        func tier(_ b: String, _ c: [String: String] = [:]) -> Tier { Policy.tier(b, changes: c) }
        check("policy tiers", tier("com.apple.Safari") == .view && tier("com.apple.Terminal") == .click && tier("com.1password.1password") == .off && tier("com.apple.Notes") == .full)
        check("policy file changes one app only", tier("com.apple.Safari", ["com.apple.Safari": "full"]) == .full && tier("com.google.Chrome", ["com.apple.Safari": "full"]) == .view)
        check("policy file cannot unlock approvals", ["local.perch.app", "com.apple.SecurityAgent"].allSatisfy { b in ["full", "click", "prompt", "view"].allSatisfy { tier(b, [b: $0]) == .off } })
        check("name only at the start", Wake.strip("Hey Purge, open it") == "open it" && Wake.strip("Perch") == "" && Wake.strip("I like Perch") == nil && Wake.strip("Purchase it") == nil)
        check("stop and goodbye", Wake.isStop("Perch, stop!") && !Wake.isStop("stop after the third") && Wake.isGoodbye("Stop listening, Perch.") && Wake.isGoodbye("Stop. Stop listening.") && Wake.isGoodbye("That’s all.") && !Wake.isGoodbye("That's all wrong"))
        let greetEl = Int(look.split(separator: "\n").first { $0.contains("\"Greet\"") }!.split(separator: " ")[0])!
        check("pointing uses the same ids", e.pointed(greetEl) == "\(greetEl) button \"Greet\"", e.pointed(greetEl) ?? "nil")
        check("pointing hides passwords", e.pointed(passId)?.contains("(hidden)") == true && e.pointed(passId)?.contains("hunter2") == false, e.pointed(passId) ?? "nil")
        check("risky words", ["Send", "Move to Trash", "Supprimer", "Don’t Save", "Place Order"].allSatisfy(Policy.isRisky) && !["Sender", "Bold", "Open", "Orders list"].contains(where: Policy.isRisky))
        let a = Input.parse("a"), ca = Input.parse("cmd+a")
        check("keys follow the keyboard layout", a != nil && ca?.0 == a?.0 && ca?.1.contains(.maskCommand) == true)

        }
        if part == "bridge" || part == "bench" {
        // Bridge, socket, signature check and engine together, as Claude Code will use them.
        let sock = NSTemporaryDirectory() + "perch-\(getpid())/s", srv = Server(engine: e, path: sock) { _ in true }
        do { try srv.start() } catch { check("socket", false, "\((error as? Fail)?.msg ?? "")") }
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = Bundle.main.executableURL; p.arguments = ["mcp", "--socket", sock]; p.standardInput = i; p.standardOutput = o
        try? p.run()
        let rd = LineReader(o.fileHandleForReading.fileDescriptor); var n = 0
        func rpc(_ m: String, _ pr: [String: Any]) -> [String: Any] {
            n += 1; var d = json(["jsonrpc": "2.0", "id": n, "method": m, "params": pr]); d.append(10); i.fileHandleForWriting.write(d)
            return rd.next().flatMap(parseObj)?["result"] as? [String: Any] ?? [:]
        }
        check("mcp initialize", (rpc("initialize", ["protocolVersion": "2025-06-18"])["serverInfo"] as? [String: Any])?["name"] as? String == "perch")
        check("mcp lists 4 tools", (rpc("tools/list", [:])["tools"] as? [Any])?.count == 4)
        let viaMcp = rpc("tools/call", ["name": "look", "arguments": ["find": "greet"]])
        check("mcp look, signed peer accepted", viaMcp["isError"] as? Bool == false, "\(viaMcp)")

        // Live mode is for the panel's own Claude Code only, which also passes the id of the call.
        var taken: [String] = []; srv.live = { t, id, _ in taken.append(t + " " + (id ?? "no id")); return nil }
        _ = rpc("tools/call", ["name": "look", "arguments": ["find": "greet"], "_meta": ["claudecode/toolUseId": "t9"]]); check("live mode is not for other Claudes", taken.isEmpty, "\(taken)")
        srv.trusted = { _ in true }; let p2 = Process(), i2 = Pipe(), o2 = Pipe()
        p2.executableURL = p.executableURL; p2.arguments = p.arguments; p2.standardInput = i2; p2.standardOutput = o2; try? p2.run()
        i2.fileHandleForWriting.write(json(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "look", "arguments": ["find": "greet"], "_meta": ["claudecode/toolUseId": "t9"]]]) + Data([10]))
        _ = LineReader(o2.fileHandleForReading.fileDescriptor).next(); check("the panel's own is offered to it, with its id", taken == ["look t9"], "\(taken)"); p2.terminate(); srv.live = nil

        if part == "bench" {
        // Timing. In-process, so this measures our own work; a real app adds its reply time.
        func time(_ label: String, _ n: Int, _ f: () -> Void) {
            var t: [Double] = []; for _ in 0..<n { let s = nowMs(); f(); t.append(nowMs() - s) }; t.sort()
            print(String(format: "time  %@: median %.1f ms, slowest of %d %.1f ms", label, t[n / 2], n, t[n - 1]))
        }
        print("")
        time("look", 50) { _ = e.run("look", [:]) }
        var stepMs: [Double] = []
        for (say, what) in [("Scroll down, please.", "scroll"), ("Zoom in", "shortcut")] {
            stepMs = []
            time("instant \(what): text to result on screen", 30) { if let c = Instant.match(say, browser: true) { let t = nowMs(), o = e.drive(["steps": c.steps]).0; _ = t; stepMs.append(o.stepMs) } }
            stepMs.sort(); print(String(format: "      of which the step itself: median %.1f ms", stepMs[stepMs.count / 2]))
        }
        time("instant: recognising a phrase", 200) { _ = Instant.match("Peux-tu descendre un peu, s'il te plaît ?", browser: true) }
        time("look over mcp", 50) { _ = rpc("tools/call", ["name": "look", "arguments": [String: Any]()]) }
        var k = 0
        time("act: set + click + read change", 30) { k += 1; _ = act("[{\"do\":\"set\",\"text\":\"Full name\",\"value\":\"n\(k)\"},{\"do\":\"click\",\"text\":\"Greet\"}]") }
        // The same with the feather told about every step.
        let bird = main { () -> Feather in let f = Feather(); f.unseen = true; f.screens = { [CGRect(x: -5000, y: -5000, width: 9000, height: 9000)] }; return f }
        e.cue = { c in DispatchQueue.main.async { bird.take(c, busy: true) } }
        time("the same act, with the feather", 30) { k += 1; _ = act("[{\"do\":\"set\",\"text\":\"Full name\",\"value\":\"n\(k)\"},{\"do\":\"click\",\"text\":\"Greet\"}]") }
        time("instant shortcut, with the feather", 30) { if let c = Instant.match("Zoom in", browser: true) { _ = e.drive(["steps": c.steps]) } }
        }
        p.terminate(); try? FileManager.default.removeItem(atPath: (sock as NSString).deletingLastPathComponent)
        }
        if part == "point" {
        // Needs Perch's own permission, so start it with: open -n --stdout FILE Perch.app --args selftest point
        AX.onMain = false
        let live = Engine(), dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first!
        let list = AX.elements(AXUIElementCreateApplication(dock.processIdentifier), kAXChildrenAttribute).first
        let icon = list.flatMap { AX.elements($0, kAXChildrenAttribute).first }, f = icon.flatMap(AX.frame), name = icon.flatMap { AX.string($0, kAXTitleAttribute) } ?? "?"
        check("Perch has permission", AXIsProcessTrusted())
        let t0 = nowMs(), d = f.flatMap { live.describe(at: CGPoint(x: $0.midX, y: $0.midY)) }
        check("pointing at the Dock icon \(name)", d?.contains("\"\(name)\"") == true, d ?? "nil")
        print(String(format: "      %@  (%.0f ms)   microphone: %@", d ?? "nil", nowMs() - t0, ["not asked yet", "restricted", "denied", "allowed"][AVCaptureDevice.authorizationStatus(for: .audio).rawValue]))
        }
        if part == "wake" {
        // selftest wake <language> <file>: prints what the always-on ear makes of a recording
        let a = CommandLine.arguments, ear = Ear(), done = DispatchSemaphore(value: 0)
        guard let f = try? AVAudioFile(forReading: URL(fileURLWithPath: a[4])) else { return check("file", false) }
        let t0 = nowMs(); var log: [String] = []
        ear.emit = { ev in
            let at = String(format: "%.1fs ", (nowMs() - t0) / 1000)
            switch ev { case .wake: log.append(at + "WAKE"); case .sentence(let s): log.append(at + "said \"\(s)\""); case .failed(let m): log.append(at + "failed " + m); case .partial(let p): if Wake.isStop(p), log.last?.hasSuffix("stop word") != true { log.append(at + "stop word"); ear.cut() }; case .began: break }
        }
        if a.count > 5 { ear.trace = { t in log.append(String(format: "%.1f ", (nowMs() - t0) / 1000) + t) } }
        ear.configure(language: a[3], hints: ["Perch", "Hey Perch", "Safari"])
        let step = AVAudioFrameCount(f.processingFormat.sampleRate / 12); var quiet = 0
        Thread.detachNewThread {
            while quiet < 36 {
                let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: step)!
                if f.framePosition < f.length { try? f.read(into: b, frameCount: step) } else { b.frameLength = step; quiet += 1; memset(b.floatChannelData![0], 0, Int(step) * 4) }
                ear.take(b); usleep(83_000)
            }
            done.signal()
        }
        done.wait(); print("      " + (log.isEmpty ? "(nothing)" : log.joined(separator: " | "))); exit(0)
        }
        if part == "voice" {
        // Recorded speech through the same path as the microphone: selftest voice <language> <file> <expected words>
        let a = CommandLine.arguments, v = Voice(), done = DispatchSemaphore(value: 0), url = URL(fileURLWithPath: a[4]), t0 = nowMs()
        var got = "", firstWord = 0.0, end = 0.0
        v.start(language: a[3], hints: ["Safari", "TextEdit"], source: .file(url)) { ev in switch ev {
            case .text: if firstWord == 0 { firstWord = nowMs() - t0 }
            case .finished(let t): got = t; end = nowMs() - t0; done.signal()
            case .failed(let m): got = "FAILED: " + m; done.signal() } }
        if a.count > 6 { usleep(UInt32((Double(a[6]) ?? 0) * 1e6)); v.hold(); v.finish() }
        _ = done.wait(timeout: .now() + 20)
        let length = (try? AVAudioFile(forReading: url)).map { Double($0.length) / $0.processingFormat.sampleRate * 1000 } ?? 0
        func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0 == " " } }
        check("heard \"\(got)\"", plain(got) == plain(a[5]), "expected: \(a[5])")
        print(String(format: "time  first words after %.1f s; text ready %.2f s after the recording ended", firstWord / 1000, (end - length) / 1000))
        }
        if part == "live" {
        // Real Claude through Claude Code on the person's plan, against our own window. Uses a little of the plan's limit.
        let sock = NSTemporaryDirectory() + "perch-\(getpid())/s", cc = ClaudeCode(socket: sock)
        var questions = 0
        let srv = Server(engine: e, path: sock) { _ in questions += 1; return false }
        srv.trusted = cc.owns
        do { try srv.start() } catch { check("socket", false) }
        func ask(_ q: String) -> (String, String) {
            let screen = e.run("look", [:]).0.text, done = DispatchSemaphore(value: 0), t0 = nowMs()
            var said = "", end = "timeout", firstStep = 0.0
            Task.detached { await cc.send(Ask(text: q, screen: screen, app: "SelfTest")) { ev in switch ev {
                case .text(let t): said += t
                case .step(let s): if firstStep == 0 { firstStep = nowMs() - t0 }; print("      step: \(s)")
                case .done: end = "done"
                case .failed(let m): end = m } }; done.signal() }
            _ = done.wait(timeout: .now() + 25)
            print(String(format: "time  \"%@\": first action %.1f s, finished %.1f s", q, firstStep / 1000, (nowMs() - t0) / 1000))
            return (said.trimmingCharacters(in: .whitespacesAndNewlines), end)
        }
        cc.warm()
        var a = ask("Put Ada in the Full name field and press Greet.")
        check("real Claude did it", a.1 == "done" && main { fx.result.stringValue } == "hello Ada", "\(a)")
        a = ask("Now do the same for Bob.")
        check("it remembers, second question", a.1 == "done" && main { fx.result.stringValue } == "hello Bob", "\(a)")
        check("own connection needs no question", questions == 0)
        // Said while it works
        func during(_ q: String, _ then: @escaping () -> Void) -> (String, Double) {
            let done = DispatchSemaphore(value: 0); var end = "timeout", steps = 0, t0 = 0.0
            Task.detached { await cc.send(Ask(text: q)) { ev in switch ev {
                case .step(let s): steps += 1; print("      step: \(s)"); if steps == 1 { t0 = nowMs(); then() }
                case .done: end = "done"
                case .failed(let m): end = m
                case .text: break } }; done.signal() }
            _ = done.wait(timeout: .now() + 25)
            return (end, nowMs() - t0)
        }
        let slow = "Using one act call per name, waiting 1500 ms in each, greet One, then Two, then Three, then Four, then Five."
        let r1 = during(slow) { cc.say(Ask(text: "Change of plan: skip the others and greet Zoe instead.")) }
        check("new wish during a task is followed", r1.0 == "done" && main { fx.result.stringValue } == "hello Zoe", "\(r1) \(main { fx.result.stringValue })")
        let r2 = during(slow) { e.interrupt(); cc.interrupt() }
        check("stop works at once", r2.0 == "Stopped." && r2.1 < 1000, "\(r2)")
        print(String(format: "time  stop took %.2f s", r2.1 / 1000))
        a = ask("Greet the person I asked for in my change of plan, but in capital letters.")
        check("it still remembers after a stop", main { fx.result.stringValue } == "hello ZOE", "\(a)")
        cc.reset(); try? FileManager.default.removeItem(atPath: (sock as NSString).deletingLastPathComponent)
        }
        if part == "agent" {
        // The panel's Claude loop.
        func sse(_ ev: [[String: Any]]) -> String { ev.map { "event: \($0["type"]!)\ndata: \(String(decoding: json($0), as: UTF8.self))\n\n" }.joined() }
        func reply(_ blocks: [([String: Any], [[String: Any]])], _ stop: String) -> String {
            sse(blocks.enumerated().flatMap { k, b in [["type": "content_block_start", "index": k, "content_block": b.0]] + b.1.map { ["type": "content_block_delta", "index": k, "delta": $0] } + [["type": "content_block_stop", "index": k]] }
                + [["type": "message_delta", "delta": ["stop_reason": stop]], ["type": "message_stop"]])
        }
        MockAPI.replies = [
            reply([(["type": "thinking", "thinking": "", "signature": ""], [["type": "signature_delta", "signature": "sig1"]]),
                   (["type": "tool_use", "id": "t1", "name": "act", "input": [String: Any]()], [["type": "input_json_delta", "partial_json": #"{"steps":[{"do":"set","text":"Full na"#], ["type": "input_json_delta", "partial_json": #"me","value":"Bob"},{"do":"click","text":"Greet"}]}"#]])], "tool_use"),
            reply([(["type": "text", "text": ""], [["type": "text_delta", "text": "All "], ["type": "text_delta", "text": "done"]])], "end_turn"),
        ]
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [MockAPI.self]
        let ag = Agent(engine: e, config: Config(), session: URLSession(configuration: cfg), auth: { ("x-api-key", "test") })
        let done = DispatchSemaphore(value: 0); var said = "", end = ""
        Task.detached { await ag.send(Ask(text: "greet bob", screen: "s", app: "Fixture")) { ev in switch ev { case .text(let t): said += t; case .done: end = "done"; case .failed(let m): end = m; case .step: break } }; done.signal() }
        _ = done.wait(timeout: .now() + 10)
        check("panel loop runs a tool and answers", end == "done" && said == "All done" && main { fx.result.stringValue } == "hello Bob", "\(end) | \(said)")
        let sentBack = (MockAPI.bodies.last?["messages"] as? [[String: Any]]) ?? []
        let think = (sentBack.dropFirst().first?["content"] as? [[String: Any]])?.first
        check("thinking is sent back unchanged", sentBack.count == 3 && think?["signature"] as? String == "sig1", "\(sentBack)")
        }

    }
}
