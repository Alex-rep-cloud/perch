import AppKit
import WebKit

/// Pictures. `sight` uses Perch's own window and no permission; `picture` takes real ones of a small page of its own; `seeing` asks real Claude about that page.
extension SelfTest {
    /// Perch's own window, drawn by the window server. Own windows need no permission.
    static func ownPicture(_ id: CGWindowID, _ scale: (CGSize) -> CGFloat) throws -> Sight.Raw {
        typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), let i = unsafeBitCast(f, to: F.self)(.null, 8, id, 1 | 16)?.takeRetainedValue(),
              let b = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first?[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { throw Fail("no picture") }
        return Sight.Raw(image: i, frame: r)
    }
    /// The colour at a point of the window, given in screen points.
    static func pixel(_ i: CGImage, _ f: CGRect, _ p: CGPoint) -> [Int] {
        guard let c = NSBitmapImageRep(cgImage: i).colorAt(x: Int((p.x - f.minX) * CGFloat(i.width) / f.width), y: Int((p.y - f.minY) * CGFloat(i.height) / f.height))?.usingColorSpace(.sRGB) else { return [] }
        return [c.redComponent, c.greenComponent, c.blueComponent].map { Int($0 * 255) }
    }
    static func gray(_ c: [Int]) -> Bool { c.count == 3 && c.allSatisfy { abs($0 - 108) < 14 } && c.max()! - c.min()! < 5 }

    static func sight(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        // MARK: which requests
        let yes = ["What's this?", "what is this", "Hey Perch, what's that?", "Check this", "check this out", "Can you check it?", "Look at this", "take a look at this chart", "Does this look right?", "does it look good", "Do these colours match?", "What colour is the header?", "what color is that button", "Read this chart", "read the graph for me", "Describe this", "Can you describe the picture?", "explain this diagram", "What's on my screen?", "What am I looking at?", "What do you see?", "Can you see this?", "who is this", "Where is this?", "What does this mean?", "why is this red", "Is this correct?", "What's wrong with this?", "what do you think of this?", "What do you think?", "how does it look", "Compare these two photos", "I made this slide. Does it look right?", "Which bar in the chart is the tallest?", "is that a bug?", "translate this", "What kind of plant is this?", "Summarise this page",
                   "C'est quoi ça ?", "Qu'est-ce que c'est ?", "Qu'est-ce que c'est que ce truc ?", "Regarde ça", "Tu peux regarder ce graphique ?", "Vérifie ça", "Est-ce que ça te semble correct ?", "Quelle couleur est le titre ?", "De quelle couleur est ce bouton ?", "Lis ce graphique", "Décris cette image", "Explique-moi ce schéma", "Qu'est-ce que tu vois ?", "Que vois-tu à l'écran ?", "Tu vois cette erreur ?", "C'est bon comme ça ?", "Qu'est-ce qui cloche ici ?", "Tu en penses quoi ?", "Jette un œil à ça", "Qui est cette personne ?", "Est-ce que cette page est jolie ?", "Pourquoi ce bouton est gris ?", "À quoi ça ressemble ?", "check ça"]
        let no = ["Click Save", "scroll down", "Open Safari", "open this", "Click this", "Close this window", "Check the box", "check this box", "Check that option please", "Can you click on this?", "Send this to Ada", "Delete these", "Type hello here", "Write this in Notes: what is this", "Put this in the name field", "Do this for me", "Turn this off", "Move this here", "Change the colour to red", "Open the file. What colour is the header?", "go to the home screen", "Make it full screen", "What time is it?", "What's the weather this week?", "What do I have this afternoon?", "Is it true that cats sleep all day?", "Who won the match?", "What's that you said earlier", "Set a timer", "thanks", "Stop", "", "?", "Rename this to look good", "Save the picture", "Search for a picture of a cat", "What's next?", "How are you?", "Remind me to check this tomorrow",
                  "Clique sur ça", "Ouvre cette page", "Ferme la fenêtre", "Tu peux cliquer ici ?", "Descends", "Envoie ça à Ada", "Coche cette case", "Écris ça ici", "Quelle heure est-il ?", "Qu'est-ce que je fais ce soir ?", "Quel temps fait-il cette semaine ?", "Mets ça en rouge", "Va sur l'écran d'accueil", "Merci", "Supprime ces lignes", "Change la couleur du titre"]
        let missed = yes.filter { !Sight.asks($0) }, wrong = no.filter(Sight.asks)
        check("\(yes.count) questions about the screen, in two languages", missed.isEmpty, "\(missed)"); check("\(no.count) actions and other questions take no picture", wrong.isEmpty, "\(wrong)")
        let every = ["scroll down", "zoom in", "undo", "reload", "next tab", "go back", "onglet suivant", "recharge la page"]; check("instant commands are never one", !every.contains(where: Sight.asks))
        let t0 = nowMs(); for _ in 0..<20 { for s in yes + no { _ = Sight.asks(s) } }; print(String(format: "time  deciding: %.2f ms a sentence", (nowMs() - t0) / Double(20 * (yes.count + no.count))))

        // MARK: the picture
        let e = Engine(); e.onlyPid = getpid(); var allowed = true, taken = 0, during: () -> Void = {}
        e.canSee = { allowed }; e.passwordTyped = { _ in false }; e.snap = { taken += 1; let r = try ownPicture($0, $1); during(); return r }
        main { fx.w.makeFirstResponder(fx.name); fx.name.stringValue = "Ada" }
        func frame(_ v: NSView) -> CGRect { main { let r = fx.w.convertToScreen(v.convert(v.bounds, to: nil)), top = NSScreen.screens[0].frame.height; return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) } }
        let pass = frame(fx.pass), win = main { let r = fx.w.frame; return CGRect(x: r.minX, y: NSScreen.screens[0].frame.height - r.maxY, width: r.width, height: r.height) }
        var s = e.see(nil); let shown = s.jpeg.flatMap { NSBitmapImageRep(data: $0)?.cgImage }
        check("a picture comes with the window's text", shown != nil && s.text?.contains("button \"Greet\"") == true && s.told == nil && s.note.contains("Fixture"), "\(s.note) \(s.told ?? "")")
        if let i = shown {
            let spots = [(pass.midX, pass.midY), (pass.minX + 2, pass.midY), (pass.maxX - 2, pass.midY), (pass.minX + 12, pass.minY + 3)].map { pixel(i, win, CGPoint(x: $0.0, y: $0.1)) }, name = pixel(i, win, CGPoint(x: pass.minX - 60, y: pass.midY))
            check("the password field is covered, its neighbour is not", spots.allSatisfy(gray) && !gray(name) && s.note.contains("covered"), "\(spots) \(name)")
        }
        let raw = main { Sight.number(AX.elements(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute).first { AX.string($0, kAXTitleAttribute) == "Fixture" }!) }; check("the window is told by its number", raw == main { CGWindowID(fx.w.windowNumber) })
        main { fx.name.setAccessibilityLabel("Mot de passe") }; s = e.see(nil)
        if let i = s.jpeg.flatMap({ NSBitmapImageRep(data: $0)?.cgImage }) { check("a password made visible is covered too", gray(pixel(i, win, CGPoint(x: frame(fx.name).midX, y: frame(fx.name).midY)))) } else { check("a password made visible is covered too", false, s.note) }
        main { fx.name.setAccessibilityLabel(nil) }
        // It moves while the picture is taken: once is tried again, always means none.
        var moves = 1; let home = main { fx.pass.frame }; during = { if moves > 0 { moves -= 1; main { fx.pass.frame.origin.x += 40 } } }; taken = 0; s = e.see(nil)
        check("a field that moves meanwhile: taken again", s.jpeg != nil && taken == 2, "\(taken) \(s.note)")
        moves = 99; taken = 0; s = e.see(nil); check("and none when it keeps moving", s.jpeg == nil && taken == 3 && s.note.contains("moving") && s.text != nil, "\(taken) \(s.note)"); during = {}; main { fx.pass.frame = home }
        e.passwordTyped = { _ in true }; s = e.see(nil); check("typing in a field that was found is fine", s.jpeg != nil)
        main { fx.pass.isHidden = true }; s = e.see(nil); check("a password typed where it cannot be found: no picture", s.jpeg == nil && s.note.contains("password"), s.note); main { fx.pass.isHidden = false }; e.passwordTyped = { _ in false }
        var broke = ""; do { _ = try Sight.secrets(AX.elements(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute)[0], ms: 0) } catch { broke = (error as? Fail)?.msg ?? "" }; check("a window that cannot be checked in time: no picture", broke.contains("too large"), broke)
        for (t, words) in [(Tier.off, "off limits"), (.prompt, "takes no pictures")] {
            e.onlyTier = t; taken = 0; s = e.see(nil); let (o, ok) = e.run("shot", [:])
            check("\(t): no picture, and it says so", s.jpeg == nil && taken == 0 && s.told?.contains(words) == true && s.note.hasPrefix("none") && !ok && o.jpeg == nil && (t == .prompt) == (s.text != nil), "\(s.note) | \(o.text)")
        }
        e.onlyTier = .view; check("view only: a picture, as with shot", e.see(nil).jpeg != nil && e.run("shot", [:]).0.jpeg != nil); e.onlyTier = .full
        let viaShot = e.run("shot", [:]).0; if let i = viaShot.jpeg.flatMap({ NSBitmapImageRep(data: $0)?.cgImage }) { check("shot covers passwords as well", gray(pixel(i, win, CGPoint(x: pass.midX, y: pass.midY))) && viaShot.text.contains("covered")) } else { check("shot covers passwords as well", false, viaShot.text) }
        _ = e.see(nil); usleep(50_000); let blind = e.drive(["steps": [["do": "click_at", "x": 5, "y": 5]]]); check("no click by a picture that came with a message", !blind.1 && blind.0.text.contains("shot"), blind.0.text)
        allowed = false; taken = 0; s = e.see(nil); check("no permission: the text, the reason, and nothing taken", s.jpeg == nil && s.permit && s.text != nil && taken == 0 && s.note.contains("Screen Recording is off")); allowed = true
        e.stopped = true; check("stopped: nothing", e.see(nil).jpeg == nil && e.see(nil).text == nil); e.stopped = false
        check("the size: a pixel a point, less only when very large", Sight.scale(CGSize(width: 1440, height: 900)) == 1 && Sight.scale(CGSize(width: 700, height: 500)) == 1 && 3000 * Sight.scale(CGSize(width: 3000, height: 1600)) <= 1920)

        // MARK: the panel's own path
        let d = main { AppDelegate() }, fake = FakeClaude(); main { d.rehearse(fake); d.pretend = "test.one"; let p = d.parts.engine; p.canSee = { allowed }; p.passwordTyped = { _ in false }; p.snap = { taken += 1; return try ownPicture($0, $1) } }
        func wait(_ ms: Double = 3000, _ ok: @escaping () -> Bool) -> Bool { let end = nowMs() + ms; while nowMs() < end { if main(ok) { return true }; usleep(4000) }; return false }
        taken = 0; main { d.said("What's this?") }
        check("the question goes with the picture and the text, at once", wait { fake.asks.count == 1 && d.idle } && fake.asks[0].picture != nil && fake.asks[0].screen?.contains("Greet") == true && fake.asks[0].text == "What's this?" && taken == 1, "\(fake.asks.count) \(taken)")
        check("the icon says so, with a camera", main { d.parts.badge.heard.contains("Took a picture") || d.parts.badge.cameraShows })
        let sent = Agent.userContent(fake.asks[0]), kinds = sent.map { $0["type"] as? String ?? "" }; check("for Claude: text of the window, note, picture, question", kinds == ["text", "text", "image", "text"] && (sent[1]["text"] as? String)?.hasPrefix("<picture>The ") == true && ((sent[2]["source"] as? [String: Any])?["media_type"] as? String) == "image/jpeg")
        taken = 0; for q in ["Click Later", "Tell me a joke", "scroll down"] { let n = fake.asks.count; main { d.said(q) }; _ = wait { d.idle && (q == "scroll down" || fake.asks.count == n + 1) }; usleep(50_000) }
        check("actions, instant commands and small talk take none", taken == 0 && fake.asks.dropFirst().allSatisfy { $0.picture == nil && $0.sight == nil } && fake.asks.count == 3, "\(taken) \(fake.asks.count)")
        // Listening, but nothing asked
        main { d.talk(true) }; usleep(700_000); main { d.half("What's this") }; usleep(200_000); check("none while it only listens, nor for half a sentence", taken == 0); main { d.talk(false) }
        fake.lasting = true; main { d.said("Do something long") }; _ = wait { !d.idle }; usleep(100_000); main { d.said("And what colour is this?") }
        check("asked during a task: the picture joins it", wait { fake.added.count == 1 } && fake.added[0].picture != nil && taken == 1, "\(fake.added.count) \(taken)")
        main { fake.end?(.done) }; _ = wait { d.idle }; fake.lasting = false
        let n = fake.asks.count; main { d.said("What's this?"); d.stopNow() }; usleep(500_000); check("stop before it is sent: nothing goes", fake.asks.count == n && main { d.idle })
        allowed = false; taken = 0; main { d.said("Check this") }; _ = wait { fake.asks.count == n + 1 && d.idle }
        check("no permission: still asked, from the text", fake.asks.last?.picture == nil && fake.asks.last?.screen != nil && fake.asks.last?.sight?.hasPrefix("none") == true && taken == 0)
        check("one sentence and a button, on the bubble and in the box", main { d.parts.badge.offered } == "Perch can’t take pictures yet: Screen Recording is off. [Open System Settings…]" && main { d.permitShown }, main { d.parts.badge.offered } ?? "nil")
        main { d.parts.badge.pressOffer() }; check("the button leads to the settings, and only then", main { d.settingsOpened } == 1)
        allowed = true; main { d.said("Tell me a joke") }; _ = wait { fake.asks.count == n + 2 && d.idle }; check("gone with the next request", main { d.parts.badge.offered == nil && !d.permitShown })
        main { d.parts.engine.onlyTier = .off; d.said("What's this?") }; _ = wait { fake.asks.count == n + 3 && d.idle }; check("an app that is off: no picture, no text, only the reason", fake.asks.last?.picture == nil && fake.asks.last?.screen == nil && fake.asks.last?.sight?.contains("off limits") == true)
    }

    /// Its text says nothing of the chart: that is drawn, and hidden from accessibility.
    static func sightPage() -> Never {
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        let w = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 900, height: 640), styleMask: [.titled], backing: .buffered, defer: false), web = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 640))
        w.title = "Harvest"; w.level = .floating; w.contentView!.addSubview(web); w.orderFrontRegardless()
        web.loadHTMLString("""
        <title>Harvest</title><body style="font:14px sans-serif;background:#fff"><h2>Harvest report</h2><p>Prepared for the garden club.</p>
        <canvas id=c width=1600 height=700 style="width:800px;height:350px" aria-hidden=true></canvas><br>
        <input id=p type=password value="hunter2"> <input id=q type=text aria-label="Password" value="hunter3"> <input id=r value="visible words">
        <script>const g=c.getContext('2d');g.scale(2,2);[['Apples','#2e9e4f',120],['Pears','#e0b020',210],['Plums','#7a2fb0',290],['Figs','#1f6fd0',90]].forEach(([n,k,h],i)=>{g.fillStyle=k;g.fillRect(40+i*180,310-h,120,h);g.fillStyle='#222';g.font='13px sans-serif';g.fillText(n,70+i*180,328)});
        g.font='10px sans-serif';g.fillStyle='#555';g.fillText('Weighed on 14 September by Odile, scale no. 4471',40,346)</script>
        """, baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 170) { exit(0) }
        app.run(); exit(0)
    }
    private static func openPage() -> (Process, Engine) {
        AX.onMain = false
        let p = Process(); p.executableURL = Bundle.main.executableURL; p.arguments = ["selftest", "sightpage"]; try? p.run()
        let e = Engine(); e.onlyPid = p.processIdentifier; let end = nowMs() + 8000; while nowMs() < end, !e.run("look", [:]).0.text.contains("Harvest report") { usleep(100_000) }
        usleep(700_000); return (p, e)
    }

    /// Needs Perch's own permissions: open -n --stdout FILE Perch.app --args selftest picture
    static func picture() {
        check("Perch may record the screen", CGPreflightScreenCaptureAccess()); if !CGPreflightScreenCaptureAccess() { return }
        let (p, e) = openPage(); defer { p.terminate() }
        let first = e.see(nil), win = first.seen.flatMap { AX.frame($0.window) } ?? .zero
        guard let j = first.jpeg, let i = NSBitmapImageRep(data: j)?.cgImage else { return check("a real picture", false, first.note) }
        if CommandLine.arguments.count > 3 { try? j.write(to: URL(fileURLWithPath: CommandLine.arguments[3])) }       // only of this page, to look at it
        print("      \(i.width)x\(i.height), \(j.count / 1024) KB, \(first.note)")
        check("a real picture, a pixel a point", abs(CGFloat(i.width) - win.width) < 2 && abs(CGFloat(i.height) - win.height) < 2)
        check("the text does not give the chart away", first.text?.contains("Plums") == false && first.text?.contains("Odile") == false && first.text?.contains("hunter") == false || first.text?.contains("hunter3") == true, first.text ?? "nil")
        var colours = Set<String>(); for x in stride(from: win.minX + 10, to: win.maxX - 10, by: 12) { for y in stride(from: win.minY + 60, to: win.maxY - 80, by: 12) { let c = pixel(i, win, CGPoint(x: x, y: y)); if c.count == 3 { if c[0] > 100 && c[2] > 150 && c[1] < 80 { colours.insert("purple") }; if c[1] > 130 && c[0] < 80 && c[2] < 110 { colours.insert("green") } } } }
        check("the colours of the chart are in it", colours == ["purple", "green"], "\(colours)")
        let fields = first.seen!.snap.nodes.filter { ["AXTextField", "AXSecureTextField"].contains($0.role) }.compactMap { n in AX.frame(n.el).map { (n, $0) } }
        for (n, f) in fields { let c = pixel(i, win, CGPoint(x: f.midX, y: f.midY)), want = !n.line.contains("visible words"); check("\(want ? "covered" : "not covered"): \(n.line.replacingOccurrences(of: "hunter3", with: "…"))", gray(c) == want, "\(c)") }
        check("all three fields were looked at", fields.count == 3)
        // Part of it, saved: into a temporary folder
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("perch-picture-\(getpid())"); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
        let home = Engine.saveTo; Engine.saveTo = { folder }; defer { Engine.saveTo = home }
        let q = e.run("shot", [:]).0, per = Double(q.jpeg.flatMap { NSBitmapImageRep(data: $0)?.pixelsWide } ?? 0) / Double(win.width), sharp = Engine.sharpness(win), t0 = nowMs()
        e.wished("Save a picture of the chart", new: true); let (o, ok) = e.run("act", ["steps": [["do": "save_shot", "x": 0, "y": 0, "width": 400 * per, "height": Double(win.height) * per]]])
        print(String(format: "time  saving part of a window: %.0f ms, %.0f pixels a point", nowMs() - t0, sharp))
        if ok, let u = e.lastShot, let i = NSBitmapImageRep(data: (try? Data(contentsOf: u)) ?? Data())?.cgImage {
            check("a real part saved, at the display's sharpness", abs(CGFloat(i.width) - 400 * sharp) <= 2 && abs(CGFloat(i.height) - win.height * sharp) <= 2, "\(i.width)x\(i.height) of \(win)")
            let part = CGRect(x: win.minX, y: win.minY, width: 400, height: win.height); let secret = fields.first { !$0.0.line.contains("visible words") && $0.1.maxX < part.maxX }
            check("with the password field in it covered", secret.map { gray(pixel(i, part, CGPoint(x: $0.1.midX, y: $0.1.midY))) } == true)
        } else { check("a real part saved, at the display's sharpness", false, o.text) }
        // Something of Perch's lies over it, and the pointer is somewhere else.
        let over = DispatchQueue.main.sync { () -> NSPanel in let b = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 500, height: 400), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); b.level = .statusBar; b.backgroundColor = .red; b.orderFrontRegardless(); return b }
        usleep(300_000); let mid = CGPoint(x: win.midX, y: win.midY), under = e.see(nil, at: mid), k = under.jpeg.flatMap { NSBitmapImageRep(data: $0)?.cgImage }
        var red = 0; if let k { for x in stride(from: 5, to: k.width, by: 9) { for y in stride(from: 5, to: k.height, by: 9) { if let c = NSBitmapImageRep(cgImage: k).colorAt(x: x, y: y), c.redComponent > 0.9, c.greenComponent < 0.15, c.blueComponent < 0.2 { red += 1 } } } }
        check("what lies over the window is not in it", k != nil && red == 0, "\(red) \(under.note)"); check("pointing goes through Perch's own windows", Sight.window(at: mid)?.pid == p.processIdentifier); DispatchQueue.main.sync { over.orderOut(nil) }
        check("no window under a point off the screen", Sight.window(at: CGPoint(x: -9000, y: -9000)) == nil)
        let viaShot = e.run("shot", [:]).0; check("shot works the same way", viaShot.jpeg != nil && viaShot.text.contains("covered"), viaShot.text)
        func time(_ label: String, _ f: () -> Void) { var t: [Double] = []; for _ in 0..<20 { let a = nowMs(); f(); t.append(nowMs() - a) }; t.sort(); print(String(format: "time  %@: median %.0f ms, slowest of 20 %.0f ms", label, t[10], t[19])) }
        time("text and picture") { _ = e.see(nil) }; time("text alone") { _ = e.run("look", [:]) }; time("looking for password fields, once") { _ = try? Sight.secrets(first.seen!.window) }
        var closed = Sight(); p.terminate(); usleep(500_000); closed = e.see(nil); check("a window that is gone: no picture", closed.jpeg == nil, closed.note)
    }

    /// `selftest seeing`: a few requests to real Claude about the local page. Uses a little of the plan's limit.
    static func seeing() {
        let (p, e) = openPage(); defer { p.terminate() }
        let live = CommandLine.arguments.last == "on", sock = NSTemporaryDirectory() + "perch-\(getpid())/s", cc = ClaudeCode(config: Config(), socket: sock), lv = Live(engine: e), srv = Server(engine: e, path: sock) { _ in false }
        lv.on = live; cc.live = lv; srv.trusted = cc.owns; srv.live = { lv.call($0, $1, $2) }
        do { try srv.start() } catch { return check("socket", false) }
        defer { cc.reset(); try? FileManager.default.removeItem(atPath: (sock as NSString).deletingLastPathComponent) }
        cc.warm(); usleep(4_000_000)
        func ask(_ q: String, picture: Bool, _ want: [String], _ label: String) {
            let t0 = nowMs(); var m = Ask(text: q), took = 0.0
            if picture { let s = e.see(nil); m.screen = s.text; m.app = s.app; m.sight = s.note; m.picture = s.jpeg; took = s.ms } else { m.screen = e.run("look", [:]).0.text; m.app = "SelfTest" }
            var said = "", end = "timeout", first = 0.0, steps: [String] = []; let done = DispatchSemaphore(value: 0), lock = NSLock()
            Task.detached { [m] in await cc.send(m) { ev in lock.lock(); switch ev { case .text(let t): if first == 0 && !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { first = nowMs() }; said += t; case .step(let s): steps.append(s); case .done: end = "done"; case .failed(let f): end = f }; lock.unlock() }; done.signal() }
            _ = done.wait(timeout: .now() + 30); let t1 = nowMs(); lock.lock(); defer { lock.unlock() }
            check("\(label): \(q)", end == "done" && want.allSatisfy { said.lowercased().contains($0) }, "\(end) \(said)")
            print(String(format: "time  first words %.2f s, finished %.2f s, picture %.0f ms, calls: %@   “%@”", (first - t0) / 1000, (t1 - t0) / 1000, took, steps.isEmpty ? "none" : steps.joined(separator: ", "), said.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")))
        }
        ask("In one short sentence: who was this page prepared for?", picture: false, ["garden club"], "text only")
        ask("In one short sentence: who was this page prepared for?", picture: true, ["garden club"], "with picture")
        ask("In one short sentence: what colour is the tallest bar in this chart?", picture: true, ["purple"], "with picture")
        cc.reset(); cc.warm(); usleep(4_000_000)
        ask("In one short sentence: what colour is the tallest bar in this chart?", picture: false, ["purple"], "without, Claude takes its own")
        cc.reset(); cc.warm(); usleep(4_000_000)
        ask("Read the small print under the chart, word for word.", picture: true, ["14 september", "odile", "4471"], "with picture, 10 pt letters")
        ask("In one short sentence: quel est le titre de cette page ?", picture: false, ["harvest"], "text only")
    }
}
