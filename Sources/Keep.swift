import AppKit

/// Saving part of a window as a picture file, from the same picture Perch takes to look at it: that window alone, passwords covered, and the mouse stays free.
/// Only for Perch's own panel, and only when the person asks for a picture to be kept.
extension Engine {
    static var saveTo: () -> URL = { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop") }
    /// Pixels to a point on the display a window is on; the sharpest when it lies on two.
    static var sharpness: (CGRect) -> CGFloat = { r in
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0; CGGetDisplaysWithRect(r, 16, &ids, &n)
        return ids.prefix(Int(n)).compactMap { CGDisplayCopyDisplayMode($0) }.map { CGFloat($0.pixelWidth) / CGFloat(max(1, $0.width)) }.max() ?? 1
    }

    /// The person's own words for it, and no more files than they asked for.
    func mayKeep() throws {
        guard fromPanel else { throw Fail("Only Perch's own panel may save pictures. Do not work around this; tell the user.", refused: true) }
        let may = Policy.shots(asked)
        if may == 0 { throw Fail("Perch saves a screenshot only when the user asks for one. To look at something yourself, use shot.", refused: true) }
        if kept >= may { throw Fail("the picture they asked for is saved already. Save another only when they ask for more.", refused: true) }
    }

    func saveShot(_ s: [String: Any], _ t: Target) throws -> String {
        try mayKeep()
        if tier(t) == .off || tier(t) == .prompt { throw Fail("Perch takes no pictures of \(t.name).", refused: true) }
        func n(_ k: String) -> Double? { (s[k] as? NSNumber)?.doubleValue }
        let w: AXUIElement, want: CGRect; var part: AXUIElement?
        if let x = n("x"), let y = n("y"), let ww = n("width"), let h = n("height") {
            guard ww > 0, h > 0 else { throw Fail("that area is empty") }
            _ = try spot(max(0, x), max(0, y), t)               // still the window of the last shot?
            let q = shot!; w = q.window
            want = CGRect(x: q.origin.x + x / q.scale, y: q.origin.y + y / q.scale, width: ww / q.scale, height: h / q.scale)
        } else {
            let (e, _) = try resolve(s, t); part = e; w = try AX.element(e, kAXWindowAttribute) ?? window(t); want = try shows(e)
        }
        guard let whole = AX.frame(w) else { throw Fail("the window is gone") }
        let r = want.intersection(whole)
        guard !r.isNull, r.width >= 8, r.height >= 8 else { throw Fail("that area is empty, out of sight or too small (at least 8 points each way)") }
        activity("Picture of part of \(t.name)"); cue?(Cue(kind: .work, frame: r, label: "Saving a picture"))
        let title = AX.string(w, kAXTitleAttribute), (image, f, covered) = try photo(t, w) { _ in Self.sharpness(whole) }
        // Things may have moved while the picture was taken.
        guard Sight.near(f, whole), AX.string(w, kAXTitleAttribute) == title, try part.map({ try Sight.near(shows($0), want) }) ?? true else { throw Fail("the window changed while the picture was taken, so nothing was saved. Look again.") }
        let px = CGFloat(image.width) / f.width, a = CGPoint(x: ((r.minX - f.minX) * px).rounded(), y: ((r.minY - f.minY) * px).rounded()), b = CGPoint(x: ((r.maxX - f.minX) * px).rounded(), y: ((r.maxY - f.minY) * px).rounded())
        guard let cut = image.cropping(to: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)) else { throw Fail("the picture could not be made") }
        let rep = NSBitmapImageRep(cgImage: cut); rep.size = r.size
        guard let png = rep.representation(using: .png, properties: [:]) else { throw Fail("the picture could not be made") }
        try going()
        let u = try put(png, Self.saveTo()); kept += 1; lastShot = u
        return "saved as \(u.path) (\(cut.width)x\(cut.height))" + (whole.insetBy(dx: -1, dy: -1).contains(want) ? "" : "; cut to what the window shows") + (!covered.isEmpty ? "; password fields are covered" : "")
    }
    /// Of an element, only what is scrolled into view.
    func shows(_ e: AXUIElement) throws -> CGRect {
        guard let f = AX.frame(e) else { throw Fail("it has no position on screen") }
        return climb(e, 40).dropFirst().filter { AX.string($0, kAXRoleAttribute) == "AXScrollArea" }.compactMap(AX.frame).reduce(f) { $0.intersection($1) }
    }

    /// A new file, never in the place of another. The first time macOS may ask the person about the Desktop; the answer is theirs, and Perch waits for it.
    private func put(_ d: Data, _ dir: URL) throws -> URL {
        let day = DateFormatter(); day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "Perch " + day.string(from: Self.clock()), place = dir.lastPathComponent, lock = NSLock(), done = DispatchSemaphore(value: 0)
        var out: Result<URL, Fail>?, late = false
        Thread.detachNewThread {
            var r: Result<URL, Fail> = .failure(Fail("there are too many pictures of this very second in \(place)"))
            for n in 1...99 {
                let u = dir.appendingPathComponent(name + (n == 1 ? "" : " \(n)") + ".png"), fd = Darwin.open(u.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
                if fd < 0 {
                    let e = errno; if e == EEXIST { continue }
                    r = .failure(Fail(e == EPERM || e == EACCES ? "macOS does not let Perch save to \(place). Nothing was saved. The user can allow it in System Settings > Privacy & Security > Files & Folders." : "the picture could not be saved to \(place): \(String(cString: strerror(e)))")); break
                }
                let whole = d.withUnsafeBytes { p -> Bool in
                    var at = 0; while at < p.count { let k = Darwin.write(fd, p.baseAddress! + at, p.count - at); if k <= 0 { return false }; at += k }; return true
                }
                Darwin.close(fd)
                lock.lock(); let drop = late; lock.unlock()
                if whole && !drop { r = .success(u) } else { unlink(u.path); r = .failure(Fail("the picture could not be written to \(place)")) }
                break
            }
            lock.lock(); if late, case .success(let u) = r { unlink(u.path) }; out = r; lock.unlock(); done.signal()
        }
        let t0 = nowMs(); var told = false
        while done.wait(timeout: .now() + 0.05) == .timedOut {
            if !told, nowMs() - t0 > 1200 { told = true; cue?(Cue(kind: .work, label: "macOS asks if Perch may save to your \(place)")) }
            var why: String?
            if stopped || interrupted { why = "stopped by the user" } else if nowMs() - t0 > 120_000 { why = "macOS asked whether Perch may save to \(place), and nobody answered, so nothing was saved" }
            if let why { lock.lock(); let there = out; if there == nil { late = true }; lock.unlock(); if there == nil { throw Fail(why) } }
        }
        lock.lock(); defer { lock.unlock() }
        return try out!.get()
    }
    static var clock: () -> Date = Date.init
}
