import AppKit
import Carbon.HIToolbox

/// One window as the window server lists it, front to back.
struct Pane { let pid: pid_t, id: CGWindowID, owner: String, bundle: String, layer: Int, alpha: Double, frame: CGRect
    var name: String { owner.isEmpty ? "another app" : owner }
}

/// What dragging needs to know of the screen. Closures, so that the self-test can put a small world in its place.
struct Sense {
    var panes: () -> [Pane] = {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w -> Pane? in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, let id = w[kCGWindowNumber as String] as? CGWindowID, let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            let app = NSRunningApplication(processIdentifier: pid)
            return Pane(pid: pid, id: id, owner: app?.localizedName ?? w[kCGWindowOwnerName as String] as? String ?? "", bundle: app?.bundleIdentifier ?? "", layer: w[kCGWindowLayer as String] as? Int ?? 0, alpha: w[kCGWindowAlpha as String] as? Double ?? 1, frame: r)
        }
    }
    var hit: (CGPoint) -> AXUIElement? = { p in var e: AXUIElement?; AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e); return e }
    var displays: () -> [CGRect] = {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0; CGGetActiveDisplayList(16, &ids, &n); return ids.prefix(Int(n)).map { CGDisplayBounds($0) }
    }
    /// Perch's windows that let the mouse through, such as the feather.
    var glass: () -> Set<CGWindowID> = {
        let f = { () -> Set<CGWindowID> in Set(NSApp?.windows.filter(\.ignoresMouseEvents).compactMap { CGWindowID(exactly: $0.windowNumber) } ?? []) }
        return Thread.isMainThread ? f() : DispatchQueue.main.sync(execute: f)
    }
    var area: () throws -> AreaTool = AreaTool.settings
    var clip: () -> Clip = Clip.now, measured: () -> Clip = Clip.measured
    /// Self-test: a second process within reach, called "SelfTest 2".
    var other: pid_t?
}

/// How often the clipboard has changed, and whether a picture is on it. What it holds is never read: `size`, in pixels, only where macOS lets Perch look without asking the person.
struct Clip {
    var count: Int, picture = false, size: CGSize? = nil
    static func now() -> Clip {
        func f() -> Clip {
            let p = NSPasteboard.general; return Clip(count: p.changeCount, picture: p.availableType(from: [.png, .tiff]) != nil)
        }
        return Thread.isMainThread ? f() : DispatchQueue.main.sync(execute: f)
    }
    /// Only ever of a picture that has just come.
    static func measured() -> Clip {
        func f() -> Clip {
            let p = NSPasteboard.general; var c = Clip(count: p.changeCount); guard let kind = p.availableType(from: [.png, .tiff]) else { return c }
            c.picture = true
            if p.accessBehavior == .alwaysAllow, let r = p.data(forType: kind).flatMap(NSBitmapImageRep.init(data:)) { c.size = CGSize(width: r.pixelsWide, height: r.pixelsHigh) }
            return c
        }
        return Thread.isMainThread ? f() : DispatchQueue.main.sync(execute: f)
    }
}

/// How the person has set up "save a picture of the selected area". Only read, never changed. No folder: the picture goes to the clipboard.
struct AreaTool {
    var code: CGKeyCode, flags: CGEventFlags, folder: URL?
    static func settings() throws -> AreaTool {
        func pref(_ k: String, _ app: String) -> Any? { CFPreferencesAppSynchronize(app as CFString); return CFPreferencesCopyAppValue(k as CFString, app as CFString) }
        let keys = pref("AppleSymbolicHotKeys", "com.apple.symbolichotkeys") as? [String: Any], (code, flags) = try shortcut(keys?["30"] as? [String: Any])
        let to = pref("target-screenshot", "com.apple.screencapture") as? String ?? pref("target", "com.apple.screencapture") as? String ?? "file"
        if to == "clipboard" { return AreaTool(code: code, flags: flags, folder: nil) }
        if to != "file" { throw Fail("macOS is set to send screenshots to \(to), so Perch could not tell whether one was taken. Nothing was taken. save_shot works all the same.") }
        let at = (pref("location", "com.apple.screencapture") as? String).map { ($0 as NSString).expandingTildeInPath }
        return AreaTool(code: code, flags: flags, folder: at.map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop"))
    }
    /// ⌘⇧4 unless the person has changed it. By the key's place, as macOS does.
    static func shortcut(_ set: [String: Any]?) throws -> (CGKeyCode, CGEventFlags) {
        guard let set else { return (21, [.maskCommand, .maskShift]) }
        if (set["enabled"] as? NSNumber)?.boolValue == false { throw Fail("the macOS shortcut for saving a picture of the selected area is turned off. Ask the user to turn it on in System Settings > Keyboard > Keyboard Shortcuts > Screenshots.") }
        guard let p = (set["value"] as? [String: Any])?["parameters"] as? [NSNumber] else { return (21, [.maskCommand, .maskShift]) }
        guard p.count == 3, p[1].intValue < 128 else { throw Fail("Perch cannot read which shortcut saves a picture of the selected area, so nothing was taken") }
        return (CGKeyCode(p[1].intValue), CGEventFlags(rawValue: p[2].uint64Value).intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]))
    }
    /// Screenshot shortcuts of macOS itself. It takes them from the keyboard; pressed inside one app they do nothing.
    static func isShortcut(_ code: CGKeyCode, _ flags: CGEventFlags, _ keys: [String: Any]? = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]) -> Bool {
        [("28", 20), ("30", 21), ("184", 23)].contains { id, usual in
            let set = keys?[id] as? [String: Any]; if (set?["enabled"] as? NSNumber)?.boolValue == false { return false }
            let code = [85: 20, 86: 21, 87: 23][Int(code)].map { CGKeyCode($0) } ?? code           // some keyboards have the digits only on the number pad, for one who looks them up
            guard let p = (set?["value"] as? [String: Any])?["parameters"] as? [NSNumber], p.count == 3 else { return code == usual && flags == [.maskCommand, .maskShift] }
            return Int(code) == p[1].intValue && flags == CGEventFlags(rawValue: p[2].uint64Value).intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
        }
    }
    static let apps: Set<String> = ["com.apple.screenshot.launcher", "com.apple.screencaptureui"]
    static let instead = "For cmd+shift+4, or a picture taken with the macOS tool, use the step area_shot with the id, text or pixels of the part: it presses the shortcut and selects the part. Otherwise use save_shot."
    static func isTool(_ w: Pane) -> Bool { w.bundle == "com.apple.screencaptureui" || (w.bundle.isEmpty && ["screencapture", "screencaptureui"].contains(w.owner)) }
    /// Files in the folder that macOS marked as screen captures.
    func shots() throws -> Set<String> {
        guard let folder else { return [] }
        do {
            return Set(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { n in
                !n.hasPrefix(".") && getxattr(folder.appendingPathComponent(n).path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
            })
        } catch { throw Fail("Perch may not look into \(folder.lastPathComponent), where macOS saves screenshots, so it could not tell whether one was saved. Nothing was taken.") }
    }
}

/// Dragging with the real mouse, and the area screenshot made with it. Both only for Perch's own panel, and only while something the person asked for is under way.
extension Engine {
    /// Steps that never start before the whole call has arrived, also in live mode.
    static let whole: Set<String> = ["drag", "area_shot", "save_shot"]
    static var fileWait = 12_000.0, toolWait = 7000.0
    private struct End { let p: CGPoint, el: AXUIElement, pane: Pane, says: String, frame: CGRect? }

    private func mayUseMouse() throws {
        guard fromPanel else { throw Fail("Only Perch's own panel may use the mouse. Do not work around this; tell the user.", refused: true) }
        guard !asked.isEmpty else { throw Fail("Perch uses the mouse only for something the user has just asked for", refused: true) }
    }
    /// Asked all the time while the mouse is Perch's.
    func going() throws { if stopped || interrupted { throw Fail("stopped by the user") }; if Self.locked { throw Fail("the Mac was locked") } }

    // MARK: what is where

    private func tier(of w: Pane) -> Tier { onlyPid != nil && (w.pid == onlyPid || w.pid == sense.other) ? onlyTier : w.bundle.isEmpty ? .off : Policy.tier(w.bundle) }
    /// The Dock keeps an unseen window over the whole screen, as other tools do.
    private func unseen(_ w: Pane) -> Bool { w.layer > 8 && sense.displays().contains { w.frame.contains($0) } }
    private func belongs(_ e: AXUIElement, to w: Pane) -> Bool {
        if AX.pid(e) == w.pid { return true }
        return (AX.element(e, kAXWindowAttribute) ?? AX.element(e, kAXTopLevelUIElementAttribute)).flatMap(Sight.number) == w.id       // page content can live in a process of its own
    }
    /// An unseen window over the whole screen that what lies at the point is not in. An app keeps one of its own around while it drags, and for a moment after.
    private func through(_ w: Pane, _ hit: AXUIElement?) -> Bool {
        guard unseen(w), w.bundle.isEmpty || tier(of: w) != .off else { return false }
        guard let hit, belongs(hit, to: w) else { return true }
        return (AX.element(hit, kAXWindowAttribute) ?? AX.element(hit, kAXTopLevelUIElementAttribute)).flatMap(Sight.number).map { $0 != w.id } ?? false
    }
    /// The window a press at `p` would reach, and the control in it. Throws unless both are certain and Perch may drag there.
    private func top(_ p: CGPoint, _ want: Target) throws -> (Pane, AXUIElement) {
        guard sense.displays().contains(where: { $0.contains(p) }) else { throw Fail("that point is not on the screen") }
        let glass = sense.glass(), hit = sense.hit(p)
        for w in sense.panes() where w.frame.contains(p) && w.alpha > 0.05 && !glass.contains(w.id) {
            if through(w, hit) { continue }
            let may = tier(of: w)
            if w.pid == getpid(), w.pid != onlyPid { throw Fail("Perch's own window lies over that spot. Ask the user to close or move it.") }
            if !Policy.drags(may) { throw Fail("\(w.name) lies at that spot, and Perch may not drag there. Do not work around this; tell the user.", refused: true) }
            guard w.pid == want.pid else { throw Fail("\(w.name) lies over that spot, not \(want.name), so nothing was dragged") }
            guard let hit, belongs(hit, to: w) else { throw Fail("Perch cannot tell for sure what is at that spot, so nothing was dragged") }
            return (w, hit)
        }
        throw Fail("there is no window at that spot")
    }
    /// Perch's icon or a question may just be moving out of the way.
    private func settledTop(_ p: CGPoint, _ want: Target) throws -> (Pane, AXUIElement) {
        let end = nowMs() + 500
        while true { do { return try top(p, want) } catch { if nowMs() > end || (error as? Fail)?.refused == true { throw error }; try going(); usleep(40_000) } }
    }

    /// A point in a picture Perch took, as long as its window has not moved since.
    func spot(_ x: Double, _ y: Double, _ t: Target) throws -> CGPoint {
        guard let s = shot, s.pid == t.pid else { throw Fail("take a shot of \(t.name) first; x and y are pixels in it") }
        guard let f = AX.frame(s.window), Sight.near(f, s.frame) else { throw Fail("the window has moved, changed size or gone since the shot; take a new one") }
        guard AX.string(s.window, kAXTitleAttribute) == s.title else { throw Fail("the window shows something else since the shot; take a new one") }
        guard x >= 0, y >= 0, x <= s.frame.width * s.scale, y <= s.frame.height * s.scale else { throw Fail("that point is outside the shot") }
        return CGPoint(x: s.origin.x + x / s.scale, y: s.origin.y + y / s.scale)
    }
    /// {x, y} of the last shot; or {id} or {text}, in its middle or at fx, fy (0 to 1) of it. A slider is taken by its knob.
    private func point(_ s: [String: Any], _ t: Target, start: Bool) throws -> CGPoint {
        func n(_ k: String) -> Double? { (s[k] as? NSNumber)?.doubleValue }
        if let x = n("x"), let y = n("y") { return try spot(x, y, t) }
        var (e, _) = try resolve(s, t)
        if start, n("fx") == nil, AX.string(e, kAXRoleAttribute) == "AXSlider", let knob = AX.elements(e, kAXChildrenAttribute).first(where: { AX.string($0, kAXRoleAttribute) == "AXValueIndicator" }), AX.frame(knob).map({ $0.width > 1 }) == true { e = knob }
        guard let f = AX.frame(e), f.width > 0, f.height > 0 else { throw Fail("it has no position on screen") }
        func at(_ k: String, _ from: CGFloat, _ size: CGFloat) -> CGFloat { let i = min(2, size / 4); return from + i + (size - 2 * i) * CGFloat(min(1, max(0, n(k) ?? 0.5))) }
        return CGPoint(x: at("fx", f.minX, f.width), y: at("fy", f.minY, f.height))
    }
    /// Something in the Dock, by name. The Trash answers to its name in any language.
    private func dock(_ name: String) throws -> (CGPoint, Target) {
        guard onlyPid == nil, let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { throw Fail("the Dock is out of reach") }
        let t = cached(app.processIdentifier, app.localizedName ?? "Dock", "com.apple.dock", nil), want = name.lowercased()
        let items = AX.elements(t.app, kAXChildrenAttribute).flatMap { AX.elements($0, kAXChildrenAttribute) }
        let hits = items.filter { AX.string($0, kAXTitleAttribute)?.lowercased() == want || (["trash", "bin", "corbeille"].contains(want) && AX.string($0, kAXSubroleAttribute) == "AXTrashDockItem") }
        guard let e = hits.first, let f = AX.frame(e) else { throw Fail("there is no \"\(name)\" in the Dock") }
        return (CGPoint(x: f.midX, y: f.midY), t)
    }

    private func end(_ p: CGPoint, _ t: Target) throws -> End {
        let (w, el) = try settledTop(p, t)
        if climb(el, 8).contains(where: { AX.string($0, kAXSubroleAttribute) == kAXSecureTextFieldSubrole as String }) { throw Fail("that is a password field; Perch does not drag there", refused: true) }
        if t.bundle != "com.apple.dock", claudePage(el, t) != nil { throw leaveIt("Not done: Perch does not drag on that page") }
        return End(p: p, el: el, pane: w, says: Reader.clean(Self.describe(el, nil), 120), frame: AX.frame(el))
    }
    /// Is it still the same, after the person has answered?
    private func same(_ a: End, _ t: Target) throws {
        guard let b = try? end(a.p, t), b.pane.id == a.pane.id, Sight.near(b.pane.frame, a.pane.frame), CFEqual(a.el, b.el) || (a.says == b.says && b.frame == a.frame), b.frame == a.frame else { throw Fail("the screen changed in the meantime, so nothing was dragged. Look again.") }
    }

    // MARK: whether to ask

    func climb(_ e: AXUIElement, _ n: Int) -> [AXUIElement] { var out = [e]; while out.count < n, let up = AX.element(out.last!, kAXParentAttribute) { out.append(up) }; return out }
    /// Why the person is asked before this drag: by where it ends. Moving, drawing and resizing need no question.
    private func concern(_ a: End, _ b: End, _ t: Target, _ t2: Target) -> String? {
        let web = { (e: End) in self.climb(e.el, 200).contains { AX.string($0, kAXRoleAttribute) == "AXWebArea" } }
        /// The control and what it is in, but not the page or window as a whole: its title says nothing about this spot.
        func names(_ e: End, _ n: Int) -> [String] { climb(e.el, n).prefix { !["AXWebArea", "AXWindow", "AXApplication"].contains(AX.string($0, kAXRoleAttribute) ?? "AXApplication") }.map(Self.liveLabel) }
        let title = AX.element(b.el, kAXWindowAttribute).flatMap { AX.string($0, kAXTitleAttribute) } ?? ""
        if AX.string(b.el, kAXSubroleAttribute) == "AXTrashDockItem" { return "That deletes it." }
        if let why = names(b, 8).lazy.compactMap(Policy.landing).first { return why }
        if t2.bundle == "com.apple.finder", let why = Policy.landing(title) { return why }
        let near = a.pane.id == b.pane.id, writes = climb(b.el, 4).contains { Self.fields.contains(AX.string($0, kAXRoleAttribute) ?? "") }
        if Policy.isMessaging(t2.bundle), !near || writes { return "It may be sent." }
        if t2.bundle == "com.apple.dock", Policy.isMessaging(AX.string(b.el, kAXURLAttribute) ?? "") || (AX.copy(b.el, kAXURLAttribute) as? URL).flatMap({ Bundle(url: $0)?.bundleIdentifier }).map(Policy.isMessaging) == true { return "It may be sent." }
        if t2.pid != t.pid, web(b) { return "That may upload it." }
        if let i = climb(a.el, 4).firstIndex(where: { ["AXButton", "AXSlider"].contains(AX.string($0, kAXRoleAttribute) ?? "") }), names(a, i + 1).contains(where: Policy.kept) { return "It may do what it says there." }
        if names(a, 3).contains(where: Policy.hasGuests) { return "Its guests may be notified." }
        for e in [b, a] where web(e) { if let w = climb(e.el, 200).first(where: { AX.string($0, kAXRoleAttribute) == "AXWebArea" }), Policy.isGrave(AX.copy(w, kAXURLAttribute) as? URL, AX.string(w, kAXTitleAttribute) ?? "") { return "This looks like a page for paying or signing in." } }
        return nil
    }
    /// Whether this drag can only select text or set a slider or scroll bar.
    private func harmless(_ a: End, _ b: End, _ t: Target) -> Bool {
        guard a.pane.id == b.pane.id, t.bundle != "com.apple.finder" else { return false }
        let up = climb(a.el, 4), roles = up.map { AX.string($0, kAXRoleAttribute) ?? "" }
        // The knob, or the bar itself.
        if let i = roles.firstIndex(where: { ["AXSlider", "AXScrollBar"].contains($0) }), roles[..<i].allSatisfy({ $0 == "AXValueIndicator" }) {
            return roles[i] == "AXScrollBar" || !Policy.kept(up[...i].map(Self.liveLabel).joined(separator: " / "))
        }
        let texts = ["AXTextArea", "AXTextField", "AXComboBox"]
        guard let i = roles.firstIndex(where: texts.contains), roles[..<i].allSatisfy({ ["AXStaticText", "AXGroup"].contains($0) }) else { return false }
        let field = up[i]
        guard climb(b.el, 6).contains(where: { CFEqual($0, field) }), AX.settable(field, kAXSelectedTextRangeAttribute) else { return false }
        // Names in lists are text too, but what moves there is the row.
        if climb(field, 8).contains(where: { ["AXRow", "AXCell", "AXOutline", "AXTable", "AXList", "AXBrowser", "AXLink", "AXButton"].contains(AX.string($0, kAXRoleAttribute) ?? "") }) { return false }
        // Text that is selected already would move.
        guard let v = AX.copy(field, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return false }
        var r = CFRange(); guard AXValueGetValue(v as! AXValue, .cfRange, &r) else { return false }
        if r.length == 0 { return true }
        var out: CFTypeRef?, box = CGRect.zero
        guard AX.hop({ AXUIElementCopyParameterizedAttributeValue(field, kAXBoundsForRangeParameterizedAttribute as CFString, v, &out) }) == .success, let out, CFGetTypeID(out) == AXValueGetTypeID(), AXValueGetValue(out as! AXValue, .cgRect, &box) else { return false }
        return !box.insetBy(dx: -3, dy: -3).contains(a.p)
    }

    // MARK: the drag

    /// Holds the mouse for the length of `f`: the icon shows it, the pointer goes back, and a takeover ends the whole batch.
    private func withMouse(_ way: CGRect, _ f: (CGPoint) throws -> Void) throws {
        let back = mouse.place()
        mouse.onTakeover = { [weak self] in self?.interrupt(); self?.takenOver() }
        usingMouse(way)
        defer { mouse.finish(back); usingMouse(nil) }
        try mouse.begin(going)
        try f(back)
    }
    private static let yours = Hand.takenOver + ". Stop here, do nothing else and wait for their next message."

    func drag(_ s: [String: Any], _ t: Target) throws -> String {
        try mayUseMouse()
        try need(.full, t, "drag")
        if AreaTool.apps.contains(t.bundle.lowercased()) { throw Fail("Perch does not work the screenshot toolbar by hand. \(AreaTool.instead)") }
        var ends = (s["from"] as? [String: Any], s["to"] as? [String: Any])
        if ends.0 == nil, ends.1 == nil, let x = s["x"], let y = s["y"], let x2 = s["to_x"], let y2 = s["to_y"] { ends = (["x": x, "y": y], ["x": x2, "y": y2]) }
        guard let from = ends.0, let to = ends.1 else { throw Fail("drag needs from and to, or x, y, to_x and to_y") }
        var t2 = t
        if let n = to["app"] as? String { t2 = try target(n); try need(.full, t2, "drag there") }
        let raise = { [unowned self] in if onlyPid == nil { activate(t) } }
        raise()
        let a = try point(from, t, start: true), inDock = try (to["dock"] as? String).map(dock)
        if let inDock { t2 = inDock.1 }
        let b = try inDock?.0 ?? point(to, t2, start: false)
        guard hypot(a.x - b.x, a.y - b.y) >= 3 else { throw Fail("the two ends are the same spot") }
        let way = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).insetBy(dx: -12, dy: -12)
        usingMouse(way); defer { usingMouse(nil) }              // the icon makes room before Perch looks what is there
        let one = try end(a, t), two = try end(b, t2), free = harmless(one, two, t), why = free ? nil : concern(one, two, t, t2)
        // Pixels count only in the window they were read from, not in another one of that app in the same place.
        for (e, s) in [(one, from), (two, to)] where s["x"] != nil && s["y"] != nil { guard let q = shot, Sight.number(q.window) == e.pane.id else { throw Fail("another window is there since the shot; take a new one") } }
        if let why {
            let there = t2.pid == t.pid ? (one.pane.id == two.pane.id ? "" : " in another window of \(t.name)") : " in \(t2.name)"
            try ask("Drag \(one.says) in \(t.name) onto \(two.says)\(there)? \(why)", one.el)
            try going(); raise()
            try same(one, t); try same(two, t2)
        }
        cue?(Cue(kind: .work, label: "Dragging. Move the mouse to stop me"))
        var n = 0, gone: Double?
        do {
            try withMouse(way) { _ in
                try same(one, t)
                try mouse.drag(a, b, check: { [unowned self] in
                    try going(); n += 1
                    guard n % 6 == 0 || gone != nil else { return }
                    // While something is dragged, macOS now and then leaves a window out of its list for a moment.
                    if sense.panes().contains(where: { $0.id == one.pane.id }) { gone = nil } else if nowMs() - (gone ?? nowMs()) > 150 { throw Fail("the window went away, so the drag was cancelled") } else { gone = gone ?? nowMs() }
                }, last: { [unowned self] in
                    // What is being dragged may float under the pointer; the window below has to be the one that was approved, or the dragged window itself.
                    guard let w = landing(b), w.id == two.pane.id || (w.id == one.pane.id && !Sight.near(w.frame, one.pane.frame)) else { throw Fail("something else came up where it was to be let go, so the drag was cancelled") }
                })
            }
        } catch let f as Fail where f.msg == Hand.takenOver { throw Fail(Self.yours, refused: true) }
        t.watcher.settle(since: nowMs(), first: 60, quiet: 30, max: 500)
        if mouse.taken { throw Fail("it was let go there, and then the user took the mouse. Do nothing else and wait for their next message.", refused: true) }
        return free ? "dragged" : "dragged and let go; look whether it arrived"
    }
    /// The first window at `p` that is neither unseen nor the image under the pointer.
    private func landing(_ p: CGPoint) -> Pane? {
        let glass = sense.glass()
        for w in sense.panes() where w.frame.contains(p) && w.alpha > 0.05 && !glass.contains(w.id) {
            if tier(of: w) == .off && !w.bundle.isEmpty { return w }
            if w.bundle != "com.apple.dock" && (w.layer > 100 || unseen(w)) { continue }
            if w.bundle == "com.apple.dock", unseen(w), sense.hit(p).map({ belongs($0, to: w) }) != true { continue }
            return w
        }
        return nil
    }

    // MARK: the area screenshot

    /// What is left of `open` once `f` lies over it. The corners stay open: windows are round there.
    static func uncovered(_ open: [CGRect], by f: CGRect, corner: CGFloat = 26) -> [CGRect] {
        func less(_ r: CGRect, _ c: CGRect) -> [CGRect] {
            let i = r.intersection(c); if i.isNull || i.width <= 0 || i.height <= 0 { return [r] }
            return [CGRect(x: r.minX, y: r.minY, width: r.width, height: i.minY - r.minY), CGRect(x: r.minX, y: i.maxY, width: r.width, height: r.maxY - i.maxY),
                    CGRect(x: r.minX, y: i.minY, width: i.minX - r.minX, height: i.height), CGRect(x: i.maxX, y: i.minY, width: r.maxX - i.maxX, height: i.height)].filter { $0.width > 0.5 && $0.height > 0.5 }
        }
        return [f.insetBy(dx: corner, dy: 0), f.insetBy(dx: 0, dy: corner)].filter { !$0.isNull && $0.width > 0 && $0.height > 0 }.reduce(open) { o, c in o.flatMap { less($0, c) } }
    }
    /// macOS takes this picture, so Perch cannot cover anything in it: whatever shows in the area has to be fit to be seen.
    private func fit(_ r: CGRect, _ t: Target, _ window: CGWindowID) throws {
        var open = [r], found = false
        let glass = sense.glass()
        for w in sense.panes() where w.alpha > 0.05 {
            if open.isEmpty { break }
            let seen = open.map { $0.intersection(w.frame) }.filter { !$0.isNull && $0.width >= 1 && $0.height >= 1 }
            if seen.isEmpty || AreaTool.isTool(w) || glass.contains(w.id) || (w.pid == getpid() && w.pid != onlyPid) { continue }
            let may = tier(of: w)
            if !w.bundle.isEmpty, may == .off || may == .prompt { throw Fail("\(w.name) is in that area, and Perch takes no pictures of it. Nothing was taken. Do not work around this; tell the user.", refused: true) }
            // The desktop, the menu bar and the Dock have nothing to hide.
            if unseen(w) || w.layer < 0 || ["com.apple.dock", "com.apple.controlcenter", "com.apple.systemuiserver"].contains(w.bundle) || (w.bundle.isEmpty && w.owner == "Window Server") { continue }
            if w.bundle.isEmpty { throw Fail("\(w.name) is in that area, and Perch cannot check it, so nothing was taken") }
            if w.id == window { found = true } else if !found && w.pid != t.pid { throw Fail("\(w.name) lies over that area, so nothing was taken") }
            // One window that is not among the app's own, such as a pop-up, cannot be looked through.
            guard let el = AX.elements(AXUIElementCreateApplication(w.pid), kAXWindowsAttribute).first(where: { Sight.number($0) == w.id }) else { throw Fail("a window of \(w.name) in that area cannot be checked for passwords, so nothing was taken") }
            let secrets = try Sight.secrets(el)
            if secrets.contains(where: { s in seen.contains { $0.intersects(s.insetBy(dx: -5, dy: -5)) } }) { throw Fail("there is a password field in that area, so nothing was taken", refused: true) }
            if secrets.isEmpty && passwordTyped(w.pid) { throw Fail("a password is being typed in \(w.name), and Perch cannot tell where, so nothing was taken", refused: true) }
            if w.alpha >= 1 { open = Self.uncovered(open, by: w.frame) }
        }
        if !found { throw Fail("that window is not to be seen there, so nothing was taken") }
    }

    func areaShot(_ s: [String: Any], _ t: Target) throws -> String {
        try mayUseMouse()
        try mayKeep()
        if tier(t) == .off || tier(t) == .prompt { throw Fail("Perch takes no pictures of \(t.name).", refused: true) }
        let w = try window(t); guard let whole = AX.frame(w), let id = Sight.number(w) else { throw Fail("the window could not be told apart from others") }
        func n(_ k: String) -> Double? { (s[k] as? NSNumber)?.doubleValue }
        let want: CGRect
        if let x = n("x"), let y = n("y"), let ww = n("width"), let h = n("height") {
            guard ww > 0, h > 0 else { throw Fail("that area is empty") }
            guard let q = shot else { throw Fail("take a shot first; x, y, width and height are pixels in it") }
            guard CFEqual(q.window, w) else { throw Fail("another window is there since the shot; take a new one") }
            let o = try spot(max(0, x), max(0, y), t); want = CGRect(x: o.x, y: o.y, width: (x + ww) / q.scale - (o.x - q.origin.x), height: (y + h) / q.scale - (o.y - q.origin.y))
        } else {
            want = try shows(resolve(s, t).0)
        }
        let r = want.intersection(whole)
        guard !r.isNull, r.width >= 8, r.height >= 8 else { throw Fail("that area is empty, out of sight or too small (at least 8 points each way)") }
        guard sense.displays().contains(where: { $0.contains(r) }) else { throw Fail("that area is not wholly on one screen, so nothing was taken") }
        let tool = try sense.area(), before = try tool.shots(); var clip = sense.clip().count
        if onlyPid == nil { activate(t); AX.set(w, kAXMainAttribute, kCFBooleanTrue); usleep(80_000) }
        // The icon may step aside, but it is no matter if it is in the picture.
        let way = r.insetBy(dx: -12, dy: -12); usingMouse(way); defer { usingMouse(nil) }; usleep(120_000)
        try fit(r, t, id)
        // Its little preview of the last picture stays for some five seconds; that one is worth waiting for.
        let clear = nowMs() + Self.toolWait
        while sense.panes().contains(where: { AreaTool.isTool($0) && $0.frame.contains(r) }), nowMs() < clear { try going(); usleep(50_000) }
        if sense.panes().contains(where: { AreaTool.isTool($0) && $0.frame.contains(r) }) { throw Fail("the macOS screenshot tool is already open, so Perch leaves it to the user") }
        cue?(Cue(kind: .work, label: "Taking a screenshot"))
        func up() -> Bool { sense.panes().contains { AreaTool.isTool($0) && $0.alpha > 0 && $0.frame.contains(r) } }
        do {
            try withMouse(way) { _ in
                var seen = false
                do {
                    try mouse.openTool(tool.code, tool.flags)
                    let end = nowMs() + 3000
                    while !up() { try going(); if nowMs() > end { throw Fail("the macOS screenshot tool did not open, so nothing was dragged") }; usleep(20_000) }
                    seen = true; try mouse.toolIsOpen(); usleep(150_000)
                    try going(); try fit(r, t, id)              // once more, now that nothing else can come before it
                    guard AX.frame(w).map({ Sight.near($0, whole) }) == true else { throw Fail("the window moved, so nothing was taken") }
                    try mouse.drag(CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX - 1, y: r.maxY - 1), check: going, last: { [unowned self] in clip = sense.clip().count })
                } catch {
                    // Asked for but not wanted any more: it must not stay open behind the person's back.
                    // And an Escape in the middle of a selection only ends the selection: the tool needs one more.
                    let end = nowMs() + (seen ? 2500 : 1000); usleep(seen ? 200_000 : 0)
                    while nowMs() < end { if up() { mouse.closeTool(); usleep(300_000) } else if seen { break } else { usleep(50_000) } }
                    throw error
                }
            }
        } catch let f as Fail where f.msg == Hand.takenOver { throw Fail(Self.yours, refused: true) }
        // The clipboard has it at once. A file comes once the little preview of macOS is gone, some five seconds later.
        let t0 = nowMs(), limit = t0 + (tool.folder == nil ? min(5000, Self.fileWait) : Self.fileWait), cut = !whole.insetBy(dx: -1, dy: -1).contains(want) ? "; cut to what the window shows" : ""
        /// The tool is still waiting for a selection: then nothing was taken, and it must not stay open.
        func shut() { let end = nowMs() + 2000; while nowMs() < end, up() { mouse.closeTool(); usleep(300_000) } }
        while nowMs() < limit {
            if sense.clip().count != clip {
                let c = sense.measured(); if c.picture {
                    kept += 1
                    let k = Self.sharpness(r), size = c.size.map { " (\(Int($0.width))x\(Int($0.height)))" } ?? ""
                    if let z = c.size, abs(z.width - r.width * k) > 6 || abs(z.height - r.height * k) > 6 { throw Fail("a picture came onto the clipboard\(size), but it is not of the part that was selected. Tell the user; do not try again by yourself.") }
                    return "taken with the macOS tool\(size)\(cut). It is on the user's clipboard, not in a file: tell them it's on their clipboard, ready to paste"
                }
                // Emptied, and the picture is still on its way; or something else was copied.
            }
            if let folder = tool.folder, let new = try tool.shots().subtracting(before).sorted().last { kept += 1; lastShot = folder.appendingPathComponent(new); return "saved as \"\(new)\" in \(folder.lastPathComponent)\(cut)" }
            if stopped || interrupted { break }
            usleep(tool.folder == nil ? 40_000 : 150_000)
        }
        shut()
        throw Fail("no picture was taken: the area was dragged over, but \(tool.folder.map { "no new file has appeared in \($0.lastPathComponent)" } ?? "nothing new has come onto the clipboard"). Tell the user; do not try again by yourself.")
    }
}
