import AppKit

/// Saving part of a window. `keep` and `keep+` use Perch's own window, a picture made of known colours and a temporary folder; nothing is put on the Desktop.
extension SelfTest {
    /// Every cell of 10 by 10 points has a colour of its own, at any scale.
    static func cell(_ x: Int, _ y: Int) -> [Int] { [(x * 7) % 200 + 20, (y * 11) % 200 + 20, 60] }
    static func board(_ size: CGSize, _ k: CGFloat) -> CGImage {
        let w = Int(size.width * k), h = Int(size.height * k), g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for y in 0...Int(size.height / 10) { for x in 0...Int(size.width / 10) {
            let c = cell(x, y).map { CGFloat($0) / 255 }; g.setFillColor(CGColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)); g.fill(CGRect(x: CGFloat(x) * 10 * k, y: CGFloat(h) - CGFloat(y + 1) * 10 * k, width: 10 * k, height: 10 * k))
        } }
        return g.makeImage()!
    }

    static func keep(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        let yes = ["Get me a picture of the vest", "Can I have a picture of the vest on this page?", "Save the vest picture", "Save this part as a PNG", "I want a picture of that vest", "Take a photo of the chart", "Prends le gilet en photo", "Donne-moi une image du gilet", "Enregistre la photo du gilet"]
        let no = ["What's in this picture?", "Open the picture of the vest", "Save this file", "Send the photo to Ada", "Is this a picture of a vest?", "Don't save a picture", "Look at the image", "Regarde la photo du gilet"]
        check("\(yes.count) ways to ask for a picture to keep", yes.allSatisfy(Policy.wantsShot), "\(yes.filter { !Policy.wantsShot($0) })"); check("\(no.count) that are none", !no.contains(where: Policy.wantsShot), "\(no.filter(Policy.wantsShot))")

        let e = Engine(), me = getpid(); e.onlyPid = me; e.canSee = { true }; e.passwordTyped = { _ in false }; e.approve = { _ in check("no question for a picture", false); return false }
        let window = main { AX.elements(AXUIElementCreateApplication(me), kAXWindowsAttribute).first { AX.string($0, kAXTitleAttribute) == "Fixture" }! }, frame = AX.frame(window)!
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("perch-keep-\(me)"); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
        let home = Engine.saveTo, sharp = Engine.sharpness, clock = Engine.clock; Engine.saveTo = { folder }; Engine.sharpness = { _ in 2 }; Engine.clock = { Date(timeIntervalSince1970: 1_800_000_000) }; defer { Engine.saveTo = home; Engine.sharpness = sharp; Engine.clock = clock }
        var taken = 0, during: () -> Void = {}
        e.snap = { _, k in taken += 1; let i = board(frame.size, k(frame.size)); during(); return Sight.Raw(image: i, frame: frame) }
        var files: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()) ?? [] }
        func act(_ s: [String: Any], wish: String? = "Save a picture of the vest") -> (String, Bool) { taken = 0; if let wish { e.wished(wish, new: true) }; let (o, ok) = e.drive(["steps": [s.merging(["do": "save_shot"]) { $1 }]]); return (o.text, ok) }
        func area(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> [String: Any] { ["x": x, "y": y, "width": w, "height": h] }
        func saved() -> NSBitmapImageRep? { e.lastShot.flatMap { try? Data(contentsOf: $0) }.flatMap(NSBitmapImageRep.init) }
        func colour(_ i: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
            // As any other program would show the file, by the colours it says it has.
            var p = [UInt8](repeating: 0, count: 4)
            guard let one = i.cgImage?.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)), let g = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return [] }
            g.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1)); g.flush(); return p.prefix(3).map(Int.init)
        }
        func like(_ a: [Int], _ b: [Int]) -> Bool { a.count == 3 && zip(a, b).allSatisfy { abs($0 - $1) <= 3 } }

        var r = act(area(10, 10, 50, 50)); check("pixels need a shot first", !r.1 && r.0.contains("shot") && files.isEmpty, r.0)
        let px = e.run("shot", [:]).0.jpeg.flatMap { NSBitmapImageRep(data: $0) }.map { Double($0.pixelsWide) / Double(frame.width) } ?? 1
        func pts(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> [String: Any] { area(x * px, y * px, w * px, h * px) }
        r = act(pts(20, 30, 60, 40)); let i = saved()
        check("saved as a PNG, and the path comes back", r.1 && files.count == 1 && r.0.contains(folder.appendingPathComponent(files.first ?? "?").path) && e.lastShot?.pathExtension == "png" && files[0].hasPrefix("Perch 20"), "\(files) \(r.0)")
        check("at the full sharpness of the display", i?.pixelsWide == 120 && i?.pixelsHigh == 80, "\(i?.pixelsWide ?? 0)x\(i?.pixelsHigh ?? 0)")
        if let i { check("exactly that part: all four corners", like(colour(i, 1, 1), cell(2, 3)) && like(colour(i, 118, 1), cell(7, 3)) && like(colour(i, 1, 78), cell(2, 6)) && like(colour(i, 118, 78), cell(7, 6)), "\(colour(i, 1, 1)) \(cell(2, 3)) \(colour(i, 118, 78)) \(cell(7, 6))") }
        let first = e.lastShot.flatMap { try? Data(contentsOf: $0) }, one = e.lastShot
        r = act(pts(100, 100, 30, 30)); check("same second, same name: a new file, the first is untouched", r.1 && files.count == 2 && e.lastShot != one && one.flatMap { try? Data(contentsOf: $0) } == first, "\(files)")
        r = act(pts(5, 5, 20, 20), wish: nil); check("one file for one request", !r.1 && files.count == 2 && r.0.contains("saved already"), r.0)
        e.wished("and a picture of the hat, save that picture too", new: false); r = act(pts(5, 5, 20, 20), wish: nil); check("another when they ask again", r.1 && files.count == 3, r.0)
        _ = act(pts(5, 5, 20, 20), wish: "Save pictures of both vests"); r = act(pts(25, 5, 20, 20), wish: nil); check("several when they ask for several", r.1 && files.count == 5, r.0)
        r = act(["text": "Greet"]); let g = AX.frame(e.run("look", [:]).0.seen!.snap.nodes.first { $0.label == "Greet" }!.el)!
        check("one element, by its name", r.1 && saved()?.pixelsWide == Int(((g.maxX - frame.minX) * 2).rounded() - ((g.minX - frame.minX) * 2).rounded()), "\(saved()?.pixelsWide ?? 0) \(g)")
        r = act(pts(Double(frame.width) - 20, 50, 200, 40)); check("beyond the window: cut to it, and said", r.1 && saved()?.pixelsWide == 40 && r.0.contains("cut to what"), "\(saved()?.pixelsWide ?? 0) \(r.0)")

        // Passwords
        let pass = main { () -> CGRect in let q = fx.w.convertToScreen(fx.pass.convert(fx.pass.bounds, to: nil)); return CGRect(x: q.minX, y: NSScreen.screens[0].frame.height - q.maxY, width: q.width, height: q.height) }
        r = act(pts(Double(pass.minX - frame.minX), Double(pass.minY - frame.minY), Double(pass.width), Double(pass.height)))
        if let i = saved(), r.1 { check("a password field in it is covered", [(4, 4), (i.pixelsWide / 2, i.pixelsHigh / 2), (i.pixelsWide - 5, i.pixelsHigh - 5)].allSatisfy { like(colour(i, $0.0, $0.1), [89, 89, 89]) } && r.0.contains("covered"), r.0) } else { check("a password field in it is covered", false, r.0) }
        var n = files.count
        func none(_ what: String, _ s: [String: Any], _ words: String, wish: String? = "Save a picture of the vest", shots: Int = 0) { let r = act(s, wish: wish); check("\(what): nothing saved", !r.1 && files.count == n && taken <= shots && r.0.contains(words), "\(taken) \(r.0)") }
        main { fx.pass.isHidden = true }; e.passwordTyped = { _ in true }; none("a password typed where it cannot be found", pts(20, 30, 60, 40), "password", shots: 3); e.passwordTyped = { _ in false }; main { fx.pass.isHidden = false }

        // Refused
        none("only when they ask", pts(20, 30, 60, 40), "only when the user asks", wish: "What's this?"); e.granted(); none("nor without any request", pts(20, 30, 60, 40), "only when the user asks", wish: nil)
        for t in [Tier.off, .prompt] { e.onlyTier = t; none("\(t)", pts(20, 30, 60, 40), "Perch") }; e.onlyTier = .view; r = act(pts(20, 30, 60, 40)); check("view only is enough, as for shot", r.1, r.0); n = files.count; e.onlyTier = .full
        let bad = [("a password manager", "com.1password.1password"), ("a system prompt", "com.apple.securityagent"), ("the Claude app", ClaudeWindow.bundle)]
        check("the kinds of window that are never pictured", bad.allSatisfy { [.off, .prompt].contains(Policy.tier($0.1, changes: [:])) } && Policy.tier("com.apple.Notes", changes: ["com.apple.Notes": "off"]) == .off, "\(bad.map { "\($0.0) \(Policy.tier($0.1, changes: [:]))" })")
        e.wished("Save a picture of the vest", new: true); let other = e.run("act", ["steps": [pts(20, 30, 60, 40).merging(["do": "save_shot"]) { $1 }]], panel: false); check("not for other Claudes", !other.1 && files.count == n && other.0.text.contains("own panel"), other.0.text)
        let names = { (l: [[String: Any]]) in String(decoding: json(l), as: UTF8.self) }; check("which are not told of it", !names(Tools.list(live: true)).contains("save_shot") && names(Tools.list(live: true, panel: true)).contains("save_shot"))
        none("empty", pts(20, 30, 0, 0), "empty"); none("tiny", pts(20, 30, 3, 3), "too small"); none("outside", pts(5000, 30, 60, 40), "outside")
        e.canSee = { false }; none("no Screen Recording", pts(20, 30, 60, 40), "Screen Recording"); e.canSee = { true }
        e.stopped = true; none("stopped", pts(20, 30, 60, 40), "Stop"); e.stopped = false

        // A shot that is out of date
        func stale(_ what: String, _ change: @escaping () -> Void, _ back: @escaping () -> Void) {
            _ = e.run("shot", [:]); main(change); usleep(60_000); none("\(what) since the shot", pts(20, 30, 60, 40), "take a new one")
            e.wished("Move it", new: true); let d = e.drive(["steps": [["do": "drag", "x": 20 * px, "y": 30 * px, "to_x": 90 * px, "to_y": 80 * px]]]); check("\(what) since the shot: no drag either", !d.1 && d.0.text.contains("take a new one"), d.0.text); main(back); usleep(60_000)
        }
        let f0 = main { fx.w.frame }; e.mouse.watches = false; e.mouse.send = { _ in check("the mouse stays still", false) }
        stale("moved", { fx.w.setFrameOrigin(NSPoint(x: f0.minX + 25, y: f0.minY)) }, { fx.w.setFrame(f0, display: true) })
        stale("another size", { fx.w.setFrame(NSRect(x: f0.minX, y: f0.minY, width: f0.width - 30, height: f0.height), display: true) }, { fx.w.setFrame(f0, display: true) })
        stale("something else shown", { fx.w.title = "Another page" }, { fx.w.title = "Fixture" })
        _ = e.run("shot", [:]); during = { main { fx.w.title = "Another page" } }; none("changed while it was taken", pts(20, 30, 60, 40), "changed", shots: 3); during = {}; main { fx.w.title = "Fixture" }

        // The folder
        let inside = pts(20, 30, 60, 40); _ = e.run("shot", [:]); chmod(folder.path, 0o500); none("macOS refuses the folder", inside, "does not let Perch save", shots: 1); chmod(folder.path, 0o700)
        r = act(inside); check("and it works after all that", r.1 && files.count == n + 1 && files.allSatisfy { $0.hasSuffix(".png") }, r.0)
        if let one { check("only Perch's new files are there", FileManager.default.fileExists(atPath: one.path)) }

        // Live: not before the call is whole
        let early = Early(stops: { e.stops }) { e.run("act", $0, feed: $1) }, args: [String: Any] = ["app": "SelfTest", "steps": [inside.merging(["do": "save_shot"]) { $1 }]], w = Writer(early); n = files.count
        e.wished("Save a picture of the vest", new: true); w.start("k1"); w.write(args); w.stop(); usleep(400_000); check("live: nothing is saved while the call is being written", files.count == n)
        check("live: saved once it is made", early.call("k1", args)?.1 == true && files.count == n + 1)
    }
}
