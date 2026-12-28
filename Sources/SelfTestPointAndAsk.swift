import AppKit
import AVFoundation

/// Point and ask. `pointask` uses Perch's own window, stand-ins for both Claudes and no sound; `pointing` asks the real ones about a small page of its own.
extension SelfTest {
    static func pointAndAsk(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        words()
        let e = Engine(); e.onlyPid = getpid(); var taken = 0; e.canSee = { true }; e.passwordTyped = { _ in false }; e.snap = { taken += 1; return try ownPicture($0, $1) }
        main { fx.name.stringValue = "Ada" }
        func frame(_ v: NSView) -> CGRect { main { let r = fx.w.convertToScreen(v.convert(v.bounds, to: nil)), top = NSScreen.screens[0].frame.height; return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) } }
        let win = main { let r = fx.w.frame; return CGRect(x: r.minX, y: NSScreen.screens[0].frame.height - r.maxY, width: r.width, height: r.height) }, pass = frame(fx.pass), greet = frame(fx.notes)
        func image(_ d: Data?) -> CGImage? { d.flatMap { NSBitmapImageRep(data: $0)?.cgImage } }
        func pink(_ i: CGImage, _ f: CGRect, _ p: CGPoint) -> Bool { stride(from: 20.0, through: 32, by: 0.5).contains { let c = pixel(i, f, CGPoint(x: p.x + $0, y: p.y)); return c.count == 3 && c[0] > 180 && c[1] < 110 && c[2] > 90 } }
        let g = CGPoint(x: greet.midX, y: greet.midY); var s = e.see(nil, pointAndAsk: true, spot: g); let part = Sight.around(g, win)
        if let c = image(s.crop), let o = image(s.over), let j = image(s.jpeg) {
            check("one picture taken, three made of it", taken == 1 && abs(CGFloat(c.width) / CGFloat(c.height) - 360 / 260) < 0.02 && o.width <= 448 && CGFloat(j.width) == win.width, "\(taken) \(c.width)x\(c.height) \(o.width) \(j.width)")
            check("the circle marks the pointer in each", pink(c, part, g) && pink(j, win, g)); check("Claude is told what it is", s.note.contains("pink circle"))
        } else { check("one picture taken, three made of it", false, s.note) }
        let p = CGPoint(x: pass.midX, y: pass.midY), near = Sight.around(p, win); s = e.see(nil, pointAndAsk: true, spot: p)
        if let c = image(s.crop), let o = image(s.over), let j = image(s.jpeg) {
            let at = [CGPoint(x: pass.midX - 60, y: p.y), CGPoint(x: pass.midX, y: p.y), CGPoint(x: pass.midX + 60, y: p.y), CGPoint(x: pass.minX + 4, y: p.y)]
            check("a password pointed at is covered in all three", at.allSatisfy { gray(pixel(c, near, $0)) && gray(pixel(o, win, $0)) && gray(pixel(j, win, $0)) }, "\(at.map { [pixel(c, near, $0), pixel(o, win, $0), pixel(j, win, $0)] })")
            check("and nothing is said about it in words", s.under == nil && s.note.contains("covered"), s.under ?? "")
        } else { check("a password pointed at is covered in all three", false, s.note) }
        main { fx.name.setAccessibilityLabel("Mot de passe") }; let n = frame(fx.name), np = CGPoint(x: n.midX, y: n.midY); s = e.see(nil, pointAndAsk: true, spot: np)
        check("one made visible as well", image(s.crop).map { gray(pixel($0, Sight.around(np, win), CGPoint(x: n.midX + 50, y: n.midY))) } == true && s.under == nil); main { fx.name.setAccessibilityLabel(nil) }
        s = e.see(nil, pointAndAsk: true, spot: CGPoint(x: win.maxX + 50, y: win.midY)); check("pointing elsewhere: the whole window, no cut-out, no circle", s.jpeg != nil && s.crop == nil && s.over == nil && !s.note.contains("circle"))
        s = e.see(nil); check("mode off: as before", s.jpeg != nil && s.crop == nil && s.over == nil && !s.note.contains("circle"))
        for t in [Tier.off, .prompt] { e.onlyTier = t; taken = 0; s = e.see(nil, pointAndAsk: true, spot: g); check("\(t): no picture of any kind", s.jpeg == nil && s.crop == nil && s.over == nil && s.under == nil && taken == 0 && PointAndAsk.ask("What's this?", s) == nil) }; e.onlyTier = .full
        e.passwordTyped = { _ in true }; main { fx.pass.isHidden = true }; s = e.see(nil, pointAndAsk: true, spot: g); check("a password typed out of sight: none either", s.jpeg == nil && s.crop == nil); main { fx.pass.isHidden = false }; e.passwordTyped = { _ in false }
        var long = Sight(); long.jpeg = Data([1]); long.text = String(repeating: "a", count: 9000); check("long text is cut for the quick one", (PointAndAsk.ask("?", long)?.screen?.count ?? 0) < 6100)

        // MARK: the panel's own path
        let d = main { AppDelegate() }, full = FakeClaude(), quick = FakeClaude(); var spot = g
        main { d.rehearse(full); d.pretend = "test.one"; let q = d.parts.engine; q.canSee = { true }; q.passwordTyped = { _ in false }; q.snap = { try ownPicture($0, $1) } }
        func wait(_ ms: Double = 3000, _ ok: @escaping () -> Bool) -> Bool { let end = nowMs() + ms; while nowMs() < end { if main(ok) { return true }; usleep(4000) }; return false }
        main { d.said("What's this?") }; _ = wait { full.asks.count == 1 && d.idle }; check("off unless turned on: the quick one is not asked", quick.asks.isEmpty && Config().pointAndAsk == false && full.asks.first?.picture != nil)
        main { d.pair(quick, at: { spot }) }; full.lasting = true; main { d.said("What's this?") }
        check("both are asked at once", wait { quick.asks.count == 1 && full.asks.count == 2 } && quick.asks[0].picture != nil && quick.asks[0].closer != nil && full.asks[1].closer == nil && full.asks[1].picture != nil && full.asks[1].sight?.contains("aloud") == true)
        let kinds = Agent.userContent(quick.asks[0]).map { $0["type"] as? String ?? "" }; check("the quick one gets text, the tiny whole, the cut-out, the question", kinds.filter { $0 == "image" }.count == 2 && kinds.last == "text", "\(kinds)")
        check("spoken while the full answer is still on its way", wait { d.helper.mouth.said == ["ok"] } && !main { d.idle }); check("the ear is closed while it speaks, and open again after", wait { d.earMuted } && wait { !d.earMuted })
        main { full.end?(.done) }; _ = wait { d.idle }; full.lasting = false
        quick.lasting = true; let before = main { d.helper.mouth.said.count }; main { d.said("What's this?") }; _ = wait { quick.asks.count == 2 && quick.end != nil }
        let late = quick.end; main { d.stopNow() }; late?(.text("Too late. Really. ")); usleep(100_000); check("stop: silence, also for what comes after", main { d.helper.mouth.said.count == before && !d.helper.mouth.speaking } && quick.stopped > 0)
        main { d.said("What's this?") }; _ = wait { quick.asks.count == 3 && quick.end != nil }; main { d.said("Tell me a joke") }; usleep(150_000); check("a new request ends the old answer; small talk asks no quick one", quick.asks.count == 3 && main { !d.helper.mouth.speaking })
        main { d.said("What's this?") }; _ = wait { quick.asks.count == 4 && quick.end != nil }; let asksNow = full.asks.count; main { quick.end?(.failed("no such model")) }; check("the quick one fails: the full answer comes all the same", wait { d.idle } && full.asks.count == asksNow && main { d.helper.mouth.said.count == before }); quick.lasting = false
        main { d.said("Click Later") }; _ = wait { d.idle }; usleep(100_000); check("an action: no quick answer", quick.asks.count == 4)
        spot = CGPoint(x: -9000, y: -9000); main { d.said("What's this?") }; check("pointing at nothing: the whole window for the quick one", wait { quick.asks.count == 5 } && quick.asks[4].picture != nil && quick.asks[4].closer == nil && quick.asks[4].sight?.contains("whole window") == true); spot = g
        main { d.parts.engine.onlyTier = .off; d.said("What's this?") }; _ = wait { d.idle }; usleep(150_000); check("an app that is off: nothing goes to the quick one", quick.asks.count == 5)
    }

    /// `selftest quick [folder]`: what needs no window, so it also runs while the screen is locked. With a folder of pictures it asks the real quick one, without sound.
    static func words() {
        // MARK: what is said
        let a = Mouth.cut("It is 1,284.50 euros. Due on 3 March! And"); check("sentences as they come, numbers whole", a.0 == ["It is 1,284.50 euros.", "Due on 3 March!"] && a.1 == " And", "\(a)")
        check("nothing said of an unfinished one, a mark alone or nothing", Mouth.cut("It is a").0.isEmpty && Mouth.cut("… ").0.isEmpty && Mouth.cut("").0.isEmpty && Mouth.plain("**A `lock`**") == "A lock")
        check("the voice follows the words", Mouth.language("It's a padlock in the toolbar.") == "en-GB" && Mouth.language("C'est un cadenas dans la barre d'outils.") == "fr-FR" && Mouth.voice("en-GB") != nil && Mouth.voice("fr-FR") != nil)
        // MARK: the cut-out
        let f = CGRect(x: 100, y: 50, width: 1000, height: 700)
        check("around the pointer, inside the window", Sight.around(CGPoint(x: 600, y: 400), f) == CGRect(x: 420, y: 270, width: 360, height: 260) && Sight.around(CGPoint(x: 101, y: 51), f).origin == f.origin && Sight.around(CGPoint(x: 1099, y: 749), f).maxX == f.maxX && Sight.around(CGPoint(x: 5, y: 5), CGRect(x: 0, y: 0, width: 200, height: 100)) == CGRect(x: 0, y: 0, width: 200, height: 100))
        // An invented window of 1000 by 700 points at two pixels a point: gray, with a green spot
        let g = CGContext(data: nil, width: 2000, height: 1400, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        g.setFillColor(CGColor(gray: 0.8, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 2000, height: 1400)); g.setFillColor(CGColor(srgbRed: 0, green: 0.7, blue: 0, alpha: 1)); g.fill(CGRect(x: 980, y: 1400 - 720, width: 40, height: 40))
        var s = Sight(); let ok = s.split(g.makeImage()!, f, at: CGPoint(x: 600, y: 400)), c = s.crop.flatMap { NSBitmapImageRep(data: $0) }, o = s.over.flatMap { NSBitmapImageRep(data: $0) }, j = s.jpeg.flatMap { NSBitmapImageRep(data: $0) }
        check("three sizes from one sharp picture", ok && c?.pixelsWide == 720 && c?.pixelsHigh == 520 && o?.pixelsWide == 448 && j?.pixelsWide == 1000 && j?.pixelsHigh == 700, "\(c?.pixelsWide ?? 0) \(o?.pixelsWide ?? 0) \(j?.pixelsWide ?? 0)")
        if let c, let j { let m = pixel(c.cgImage!, CGRect(x: 0, y: 0, width: 720, height: 520), CGPoint(x: 360, y: 260)), w = pixel(j.cgImage!, f, CGPoint(x: 600, y: 400)), r = pixel(c.cgImage!, CGRect(x: 0, y: 0, width: 720, height: 520), CGPoint(x: 412, y: 260)); check("the spot under the pointer is in the middle, inside the circle", m[1] > 150 && m[0] < 60 && w[1] > 150 && w[0] < 60 && r[0] > 200 && r[1] < 90, "\(m) \(w) \(r)") }
    }
    static func quickOnly() -> Never {
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { print("FAIL  quick hung"); exit(3) }
        Thread.detachNewThread {
            words()
            if CommandLine.arguments.count > 3 {
                let dir = CommandLine.arguments[3] + "/", c = DispatchQueue.main.sync { PointAndAsk() }; c.mouth.unheard = true; DispatchQueue.main.sync { c.on = true; c.warm() }; usleep(4_000_000)
                for (n, q, want) in [("bar", "What's this?", "plum"), ("icon", "C'est quoi ça ?", "cadenas"), ("total", "How much is this?", "1,284"), ("error", "What went wrong here?", "disk"), ("animal", "What's this?", "fox")] {
                    var s = Sight(); s.jpeg = try? Data(contentsOf: URL(fileURLWithPath: dir + n + "-today.jpg")); s.crop = try? Data(contentsOf: URL(fileURLWithPath: dir + n + "-crop.jpg")); s.over = try? Data(contentsOf: URL(fileURLWithPath: dir + n + "-over.jpg")); s.text = "window \"Harvest report\""
                    let t0 = nowMs(), old = c.mouth.said.count; var first = 0.0; DispatchQueue.main.sync { c.answer(q, s, since: t0) }
                    while nowMs() < t0 + 9000 { let (n, on) = DispatchQueue.main.sync { (c.mouth.said.count, c.mouth.speaking) }; if n > old && first == 0 { first = nowMs() }; if first > 0 && !on { break }; usleep(4000) }
                    let said = DispatchQueue.main.sync { c.mouth.said.dropFirst(old).joined(separator: " ") }; check("the real quick one: \(q)", said.lowercased().contains(want), said); print(String(format: "time  first sentence complete after %.2f s   “%@”", (first - t0) / 1000, said))
                }
                c.quick.reset()
                // How long the voice takes to begin, into memory instead of the speaker
                let warm = DispatchQueue.main.sync { Mouth() }; DispatchQueue.main.sync { warm.warm() }; usleep(4_000_000)
                let v = AVSpeechSynthesizer(); for (i, t) in ["It's a padlock in the toolbar.", "C'est un cadenas dans la barre d'outils.", "The Mail backup failed."].enumerated() { let u = AVSpeechUtterance(string: t), d = DispatchSemaphore(value: 0), t0 = nowMs(); u.voice = Mouth.voice(Mouth.language(t)); var first = 0.0; v.write(u) { _ in if first == 0 { first = nowMs(); d.signal() } }; _ = d.wait(timeout: .now() + 5); print(String(format: "time  voice %d ready after %.2f s (%@)", i + 1, (first - t0) / 1000, u.voice?.name ?? "none")) }
            }
            print(failures == 0 ? "\nall passed" : "\n\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
        }
        NSApplication.shared.setActivationPolicy(.prohibited); NSApplication.shared.run(); exit(2)
    }

    /// `selftest pointing [aloud]`: six questions to the real ones about the page of `picture`. Needs Perch's own permissions: start it with `open -n`. Without `aloud` there is no sound.
    static func pointing() {
        check("Perch may record the screen", CGPreflightScreenCaptureAccess()); if !CGPreflightScreenCaptureAccess() { return }
        let (p, e) = openPage(); defer { p.terminate() }
        let c = DispatchQueue.main.sync { PointAndAsk() }; c.mouth.unheard = CommandLine.arguments.last != "aloud"; DispatchQueue.main.sync { c.on = true; c.warm() }; defer { c.quick.reset() }; usleep(4_000_000)
        guard let win = e.see(nil).seen.flatMap({ AX.frame($0.window) }) else { return check("the page", false) }
        let title = win.height - 640         // the page starts below the title bar
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: win.minX + x, y: win.minY + title + y) }
        // The chart begins some 100 points down the page.
        let all: [(String, CGPoint, [String])] = [("What's this?", at(468, 330), ["plum"]), ("What colour is this?", at(110, 380), ["green"]), ("What does this small print say?", at(130, 442), ["odile"]), ("C'est quoi ça ?", at(280, 350), ["pear", "poire"]), ("What's this?", at(80, 480), ["password", "covered", "gray", "grey", "hidden"]), ("Who was this page prepared for?", at(120, 78), ["garden"])]
        for (q, spot, want) in c.mouth.unheard ? all : Array(all.prefix(1)) {
            let t0 = nowMs(), s = e.see(nil, pointAndAsk: true, spot: spot); var heard = 0.0; let old = c.mouth.said.count
            if let dir = ProcessInfo.processInfo.environment["PERCH_PICTURES"], let j = s.crop { try? j.write(to: URL(fileURLWithPath: dir + "/crop-\(Int(spot.x))-\(Int(spot.y)).jpg")) }
            DispatchQueue.main.sync { c.answer(q, s, since: t0) }
            let end = nowMs() + 12_000; while nowMs() < end { if heard == 0 && DispatchQueue.main.sync(execute: { c.mouth.speaking }) { heard = nowMs() }; if heard > 0 && !DispatchQueue.main.sync(execute: { c.mouth.speaking }) { break }; usleep(5000) }
            let said = DispatchQueue.main.sync { c.mouth.said.dropFirst(old).joined(separator: " ") }; check(q, want.contains { said.lowercased().contains($0) } && !said.contains("hunter"), said)
            print(String(format: "time  first sentence after %.2f s, picture %.0f ms, %d KB   “%@”", (heard - t0) / 1000, s.ms, ((s.crop?.count ?? 0) + (s.over?.count ?? 0)) / 1024, said))
        }
        DispatchQueue.main.sync { c.lines.forEach { print("      " + $0) } }
    }
}
