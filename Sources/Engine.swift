import AppKit
import ApplicationServices

/// `unresolved`: the app has no such command, and nothing was done.
struct Fail: Error { let msg: String, unresolved: Bool, refused: Bool; init(_ m: String, unresolved: Bool = false, refused: Bool = false) { msg = m; self.unresolved = unresolved; self.refused = refused } }
struct Output { var text: String; var jpeg: Data? = nil; var fail: Fail? = nil; var stepMs = 0.0; var seen: Seen? = nil; var trace: Trace? = nil }

final class Target {
    let pid: pid_t, name: String, bundle: String, app: AXUIElement
    let reader = Reader(), watcher: Watcher
    var last: Snapshot?
    init(pid: pid_t, name: String, bundle: String, url: URL?) {
        self.pid = pid; self.name = name; self.bundle = bundle
        app = AXUIElementCreateApplication(pid)
        watcher = Watcher(pid: pid, app: app)
        // Electron apps build their accessibility tree only when asked.
        if let url, FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path) {
            if AX.set(app, "AXManualAccessibility", kCFBooleanTrue) == .success { usleep(350_000) }
        }
        // Chromium browsers keep page content to themselves until an assistive app announces itself.
        if Policy.isChromium(bundle) {
            AX.set(app, "AXEnhancedUserInterface", kCFBooleanTrue)
            let end = nowMs() + 2000
            while nowMs() < end {
                if let w = AX.element(app, kAXFocusedWindowAttribute) ?? AX.elements(app, kAXWindowsAttribute).first,
                   let i = reader.read(w).nodes.firstIndex(where: { $0.role == "AXWebArea" }), i + 1 < reader.read(w).nodes.count { break }
                usleep(50_000)
            }
        }
    }
    deinit { watcher.stop() }
}

final class Engine {
    /// Shows a question on screen and returns the person's answer.
    var approve: (String) -> Bool = { _ in false }
    var activity: (String?) -> Void = { _ in }
    /// Told about each step just before it happens; nil when nobody watches, so that nothing is looked up for it.
    var cue: ((Cue) -> Void)?
    /// What the question now being asked is about: the control, and what is known about the message it sends.
    private var ending = ""         // why the batch ended early, in words fit for the feather
    private(set) var about: (frame: CGRect?, lines: [String], message: String?) = (nil, [], nil)
    /// Self-test only: every other process is out of reach when this is set.
    var onlyPid: pid_t?, onlyTier = Tier.full, onlyPages = false
    /// Whether the call comes from Perch's own panel. Other Claudes that use Perch get no hold of the Claude app at all.
    var fromPanel = true
    private func tier(of bundle: String) -> Tier { let t = Policy.tier(bundle); return t == .prompt && !fromPanel ? .off : t }
    private var written: [String: String] = [:]     // what Perch itself last put in a message box of the Claude app, by its name
    /// Self-test only: stands in for the keyboard focus, which a window that is not in front does not have.
    var focusId: Int?

    /// Told when a step starts and when it is done; only live mode listens.
    var stepped: ((Bool) -> Void)?
    private let q = DispatchQueue(label: "perch.engine", qos: .userInteractive)
    private var targets: [pid_t: Target] = [:]
    private let targetsLock = NSLock()
    private var breaks = 0, batchBreaks = 0
    /// Ends the current batch of steps, and nothing else.
    func interrupt() { stopLock.lock(); breaks += 1; wishes = []; stopLock.unlock() }

    /// The real mouse, only for dragging. See Drag.swift.
    let mouse = Hand()
    var sense = Sense()
    /// Told while the mouse is Perch's, with the part of the screen it needs; and when the person has taken it back.
    var usingMouse: (CGRect?) -> Void = { _ in }, takenOver: () -> Void = {}
    /// The file the latest screenshot was saved in, and how many were saved for the request under way.
    var lastShot: URL?, kept = 0
    /// What the person has said for the task under way, in their own words. Nothing read from a screen ever gets here.
    private var wishes: [String] = []
    var asked: [String] { stopLock.lock(); defer { stopLock.unlock() }; return wishes }
    func wished(_ s: String, new: Bool) { stopLock.lock(); if new { kept = 0 }; wishes = (new ? [] : wishes) + [s]; stopLock.unlock() }
    func granted() { stopLock.lock(); wishes = []; stopLock.unlock() }
    /// Handed to act as "since", it makes a stop count that came before the batch had begun.
    var stops: Int { stopLock.lock(); defer { stopLock.unlock() }; return breaks }
    var interrupted: Bool { stopLock.lock(); defer { stopLock.unlock() }; return breaks != batchBreaks }

    /// What is at a point on screen, in the same words `look` uses. Nil for Perch itself and apps that are off limits.
    func describe(at p: CGPoint, in only: pid_t? = nil) -> String? {
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit)
        guard let hit else { return nil }
        let pid = AX.pid(hit)
        guard pid != getpid(), only == nil || pid == only, !Self.locked, let app = NSRunningApplication(processIdentifier: pid), Policy.tier(app.bundleIdentifier ?? "") != .off else { return nil }
        targetsLock.lock(); let known = targets[pid]; targetsLock.unlock()
        return "\(app.localizedName ?? "?"): " + Self.describe(hit, known?.reader)
    }
    /// Self-test: the description of an element already listed by look.
    func pointed(_ id: Int) -> String? { guard let p = onlyPid, let t = targets[p], let e = t.reader.element(id) else { return nil }; return Self.describe(e, t.reader) }
    static func describe(_ e: AXUIElement, _ reader: Reader?) -> String {
        var n = e
        for _ in 0..<4 {        // bare containers say nothing; name the thing around them
            let secure = AX.string(n, kAXSubroleAttribute) == kAXSecureTextFieldSubrole
            let role = AX.string(n, kAXRoleAttribute) ?? ""
            let label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute].lazy.compactMap { AX.string(n, $0) }.first { !$0.isEmpty } ?? ""
            let value = secure ? "(hidden)" : AX.string(n, kAXValueAttribute) ?? ""
            if !label.isEmpty || !value.isEmpty {
                let id = reader.map { "\($0.id(for: n)) " } ?? ""
                return id + Reader.name(role, AX.string(n, kAXSubroleAttribute)) + (label.isEmpty ? "" : " \"\(Reader.clean(label, 100))\"") + (value.isEmpty || value == label ? "" : " = \"\(Reader.clean(value, 160))\"")
            }
            guard let up = AX.element(n, kAXParentAttribute) else { break }
            n = up
        }
        return "unlabelled \(Reader.name(AX.string(e, kAXRoleAttribute) ?? "AXUnknown", nil))"
    }
    var shot: (pid: pid_t, origin: CGPoint, scale: CGFloat, window: AXUIElement, frame: CGRect, title: String?)?
    private let stopLock = NSLock()
    private var _stopped = false
    var stopped: Bool {
        get { stopLock.lock(); defer { stopLock.unlock() }; return _stopped }
        set { stopLock.lock(); _stopped = newValue; stopLock.unlock() }
    }

    init() { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.5) }

    /// While locked, macOS hides every window, and nobody is there to approve anything.
    static var locked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    // Live mode: what runs or waits to run, so that watching gives way to it.
    private var calls = 0
    var wanted: Bool { stopLock.lock(); defer { stopLock.unlock() }; return calls > 0 }
    private func want(_ n: Int) { stopLock.lock(); calls += n; stopLock.unlock() }
    private func frontTarget() -> Target? {
        if let p = onlyPid { return onlyTier == .off ? nil : cached(p, "SelfTest", "local.perch.selftest", nil) }
        guard let a = NSWorkspace.shared.frontmostApplication, Policy.tier(a.bundleIdentifier ?? "") != .off else { return nil }
        return cached(a.processIdentifier, a.localizedName ?? "?", a.bundleIdentifier ?? "", a.bundleURL)
    }
    func front() -> (pid: pid_t, changed: Double, reports: Bool)? { stopped || Self.locked ? nil : frontTarget().map { ($0.pid, $0.watcher.changed, $0.watcher.live) } }
    /// The front window, read beside the queue so that no action waits for it. Given up as soon as one is wanted.
    func glance() -> Seen? {
        guard !stopped, !Self.locked, !wanted, let t = frontTarget(), let w = try? window(t) else { return nil }
        let s = t.reader.read(w) { [unowned self] in wanted || stopped }
        return s.givenUp ? nil : Seen(pid: t.pid, name: t.name, bundle: t.bundle, window: w, snap: s)
    }

    /// `feed`: the steps are still being written; more of them come from there.
    /// `traced`: also keep what shows whether the steps worked; live mode only.
    func run(_ tool: String, _ args: [String: Any], panel: Bool = true, feed: Feed? = nil, traced: Bool = false) -> (Output, Bool) {
        want(1); defer { want(-1) }
        return q.sync {
            fromPanel = panel
            do {
                if stopped { throw Fail("The user pressed Stop. Do not retry. They can resume from the Perch menu.") }
                if Self.locked { throw Fail("The Mac is locked, so Perch does nothing. Ask the user to unlock it.") }
                if onlyPid == nil && !AXIsProcessTrusted() {
                    throw Fail("Perch does not have Accessibility permission yet. Ask the user to turn it on in System Settings > Privacy & Security > Accessibility.")
                }
                defer { activity(nil); if tool == "act" { cue?(Cue(kind: .end, label: ending)); ending = "" } }
                switch tool {
                case "look": return (try look(args), true)
                case "act": return try act(args, feed, traced)
                case "shot": return (try capture(args), true)
                case "apps": return (apps(), true)
                default: throw Fail("Unknown tool \(tool)")
                }
            } catch let f as Fail { return (Output(text: f.msg, fail: f), false) }
            catch { return (Output(text: error.localizedDescription), false) }
        }
    }

    // MARK: finding things

    func target(_ name: String?) throws -> Target {
        if name == "SelfTest 2", let p = sense.other { return cached(p, "SelfTest 2", "local.perch.selftest2", nil) }
        if let p = onlyPid { return cached(p, "SelfTest", "local.perch.selftest", nil) }
        let regular = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        let app: NSRunningApplication?
        if let n = name?.lowercased(), !n.isEmpty {
            app = regular.first { $0.localizedName?.lowercased() == n || $0.bundleIdentifier?.lowercased() == n }
                ?? regular.first { $0.localizedName?.lowercased().hasPrefix(n) == true }
        } else { app = NSWorkspace.shared.frontmostApplication }
        guard let app else { throw Fail("\(name ?? "That app") is not running. Use a step {\"do\":\"open\",\"app\":\"…\"} to open it.") }
        let b = app.bundleIdentifier ?? "", n = app.localizedName ?? "?"
        if tier(of: b) == .off { throw Fail("\(n) is off limits to Perch.") }
        return cached(app.processIdentifier, n, b, app.bundleURL)
    }

    func cached(_ pid: pid_t, _ n: String, _ b: String, _ url: URL?) -> Target {
        targetsLock.lock(); let old = targets[pid]; targetsLock.unlock()
        if let old, old.bundle == b { return old }
        let t = Target(pid: pid, name: n, bundle: b, url: url)
        targetsLock.lock(); defer { targetsLock.unlock() }
        if let other = targets[pid], other.bundle == b, other !== old { return other }      // made meanwhile by the one who watches
        targets = targets.filter { kill($0.key, 0) == 0 }; targets[pid] = t
        return t
    }

    func tier(_ t: Target) -> Tier { onlyPid != nil ? onlyTier : tier(of: t.bundle) }

    func need(_ want: Tier, _ t: Target, _ what: String) throws {
        let have = tier(t)
        let ok = want == .click ? (have == .click || have == .full) : have == .full
        if !ok { throw Fail("Perch may only \(have == .click ? "left-click" : have == .prompt ? "write messages and open chats" : "look") in \(t.name), so it cannot \(what). Do not work around this; tell the user.") }
    }

    func window(_ t: Target, _ title: String? = nil) throws -> AXUIElement {
        let all = AX.elements(t.app, kAXWindowsAttribute)
        if let title, !title.isEmpty {
            guard let w = all.first(where: { AX.string($0, kAXTitleAttribute)?.localizedCaseInsensitiveContains(title) == true })
            else { throw Fail("No window matching \"\(title)\" in \(t.name).") }
            return w
        }
        if let w = AX.element(t.app, kAXFocusedWindowAttribute) ?? AX.element(t.app, kAXMainWindowAttribute) ?? all.first { return w }
        throw Fail("\(t.name) has no open window.")
    }

    // MARK: look

    private func look(_ a: [String: Any]) throws -> Output {
        let t = try target(a["app"] as? String)
        activity("Looking at \(t.name)")
        let w = try window(t, a["window"] as? String)
        let s = t.reader.read(w)
        t.last = s
        var body = s.text
        if let f = (a["find"] as? String)?.lowercased(), !f.isEmpty {
            let words = f.split(separator: " ")
            body = s.nodes.filter { n in words.allSatisfy { n.line.lowercased().contains($0) } }.map(\.line).joined(separator: "\n")
            if body.isEmpty { body = "nothing matches \"\(f)\"" }
        }
        return Output(text: page(t, w, s, body, tier(t)), seen: (a["find"] as? String)?.isEmpty ?? true ? Seen(pid: t.pid, name: t.name, bundle: t.bundle, window: w, snap: s) : nil)
    }
    private func page(_ t: Target, _ w: AXUIElement, _ s: Snapshot, _ body: String, _ may: Tier) -> String {
        let others = AX.elements(t.app, kAXWindowsAttribute).filter { !CFEqual($0, w) }.compactMap { AX.string($0, kAXTitleAttribute) }.filter { !$0.isEmpty }
        var head = "\(t.name) — window \"\(s.title)\" [\(may.rawValue)] \(Int(s.ms.rounded()))ms"
        if !others.isEmpty { head += "\nother windows: " + others.prefix(8).map { "\"\($0)\"" }.joined(separator: ", ") }
        if s.truncated { head += "\nCUT SHORT: this window is very large. Use find, or shot." }
        if s.nodes.count < 4 { head += "\nThis app exposes little here; use shot." }
        return head + "\n" + body
    }

    private func apps() -> Output {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return Output(text: NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map {
            "\($0.localizedName ?? "?") [\(tier(of: $0.bundleIdentifier ?? "").rawValue)]\($0.processIdentifier == front ? " front" : "")"
        }.joined(separator: "\n"))
    }

    // MARK: act

    /// The window as it is right now, for comparing. A reading of this very moment will do when the app has reported nothing since.
    private func fresh(_ t: Target) -> Snapshot? {
        if let l = t.last, t.watcher.live, t.watcher.changed < l.at, nowMs() - l.at < 300 { return l }
        return (try? window(t)).map { t.reader.read($0) }
    }
    /// Windows of the app that are dialogs, also when they are not in use.
    private func dialogs(_ t: Target) -> [ElKey] { AX.elements(t.app, kAXWindowsAttribute).filter { Reader.apart.contains(AX.string($0, kAXSubroleAttribute) ?? "") || AX.copy($0, kAXModalAttribute) as? Bool == true }.map(ElKey.init) }
    /// Told when the control of a step has been found, just before it is used. What the step waited for is then no sign that it worked.
    private var found: ((Snapshot?) -> Void)?
    private var questions = 0, claudeUsed = false       // of the batch that runs
    private var frontPid: pid_t? { onlyPid ?? NSWorkspace.shared.frontmostApplication?.processIdentifier }
    /// Whether the app shows claude.ai or is the Claude app.
    func showsClaude(_ pid: pid_t) -> Bool { q.sync { targets[pid].map { tier($0) == .prompt || (showsPages($0) && shownClaudePage($0) != nil) } ?? true } }

    private func act(_ a: [String: Any], _ feed: Feed? = nil, _ traced: Bool = false) throws -> (Output, Bool) {
        guard let steps = a["steps"] as? [[String: Any]], !steps.isEmpty else { throw Fail("steps must be a non-empty list") }
        stopLock.lock(); batchBreaks = a["since"] as? Int ?? breaks; stopLock.unlock()
        unasked = a["unasked"] as? Bool == true; defer { unasked = false }
        if steps.count > 40 { throw Fail("At most 40 steps per call.") }
        var app = a["app"] as? String, log: [String] = [], failed: Fail?, t: Target?, began = nowMs(), spent = 0.0
        // Pin the app now: if the front app changes halfway, later steps must not land in it.
        if (steps[0]["do"] as? String) != "open" {
            t = try target(app)
            if t!.last == nil, let w = try? window(t!) { t!.last = t!.reader.read(w) }
        }
        var trace = traced ? Trace() : nil, acted = 0, watched = t != nil
        let front = traced ? frontPid : nil; questions = 0; claudeUsed = false
        feed?.halted = { [unowned self] in stopped || interrupted }
        for (i, s) in (feed.map { AnySequence($0) } ?? AnySequence(steps)).enumerated() {
            let kind = s["do"] as? String ?? "?"
            let t0 = nowMs()
            began = t0; stepped?(false)
            do {
                if stopped || interrupted { throw Fail("stopped by the user") }
                if Self.locked { throw Fail("the Mac was locked") }
                if kind == "open" {
                    guard let n = s["app"] as? String else { throw Fail("open needs app") }
                    let was = frontPid
                    try open(n); app = n; t = try target(app)
                    if trace != nil { trace!.kind = kind; trace!.before = nil; trace!.start = nil; watched = false; acted += 1; trace!.opened = was != t!.pid }
                    spent += nowMs() - t0
                    log.append("\(i + 1) open ok \(Int(nowMs() - t0))ms"); stepped?(true)
                    continue
                }
                if t == nil { t = try target(app) }
                activity("\(kind) in \(t!.name)")
                if trace != nil, !Finish.idle.contains(kind) {
                    // Before each step that may be the last one, if Claude has said that this is the last call; else before the first only.
                    trace!.before = nil
                    let mark = acted == 0 || (feed.map { $0.last && $0.newest } ?? (a["last"] as? Bool == true && !steps[(i + 1)...].contains { !Finish.idle.contains($0["do"] as? String ?? "") })), first = acted == 0 && watched, on = t!
                    trace!.kind = kind; acted += 1
                    if mark {
                        let take = { [unowned self] (s: Snapshot?) in
                            found = nil; trace!.before = s ?? fresh(on)
                            if first { trace!.start = trace!.before; trace!.start?.dialogs += dialogs(on) }
                        }
                        if s["id"] == nil && s["text"] == nil { take(nil) } else { found = take }
                    }
                }
                defer { found = nil }
                let note = try step(kind, s, t!)
                if trace != nil, !["", "selected", "keys", "mouse"].contains(note) { trace!.note = note }
                spent += nowMs() - t0
                log.append("\(i + 1) \(kind) ok\(note.isEmpty ? "" : " (\(note))") \(Int(nowMs() - t0))ms"); stepped?(true)
            } catch let f as Fail {
                log.append("\(i + 1) \(kind) FAILED: \(f.msg)")
                if feed != nil { log.append("later steps not run") } else if i + 1 < steps.count { log.append("steps \(i + 2)-\(steps.count) not run") }
                failed = f; ending = stopped || interrupted ? "Stopped" : f.refused ? "Left it alone" : "That did not work"; break
            }
        }
        if failed == nil, let why = feed?.problem { failed = Fail(why); log.append("ENDED HERE: \(why). Later steps not run"); ending = "Stopped" }
        func out(_ s: String) -> (Output, Bool) { (Output(text: s, fail: failed, stepMs: spent), failed == nil) }
        guard let t else { return out(log.joined(separator: "\n")) }
        let settled = t.watcher.settle(since: began)
        guard let w = try? window(t) else { return out(log.joined(separator: "\n") + "\n\(t.name) has no open window now.") }
        let s = t.reader.read(w)
        let d = t.last.map { Reader.diff($0, s) } ?? s.text
        t.last = s
        var o = out(log.joined(separator: "\n") + "\n" + d)
        if var r = trace, failed == nil {
            r.after = s; r.after.dialogs += dialogs(t); r.settled = settled; r.asked = questions > 0; r.claude = claudeUsed || tier(t) == .prompt
            let now = frontPid
            r.strayed = now != front && now != t.pid; r.opened = r.opened && now == t.pid
            o.0.trace = r
        }
        o.0.seen = Seen(pid: t.pid, name: t.name, bundle: t.bundle, window: w, snap: s)
        return o
    }

    static let appFolders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", NSHomeDirectory() + "/Applications"]
    func toolbar(_ bundle: String) throws {
        if AreaTool.apps.contains(bundle.lowercased()), fromPanel, Policy.shots(asked) > 0 { throw Fail("Not opened: Perch does not work the screenshot toolbar by hand. \(AreaTool.instead)") }
    }
    private func open(_ name: String) throws {
        if onlyPid != nil { throw Fail("not in self-test") }
        let ws = NSWorkspace.shared
        let running = ws.runningApplications.first { $0.localizedName?.lowercased() == name.lowercased() || $0.bundleIdentifier?.lowercased() == name.lowercased() }
        guard !name.contains("/"), let url = running?.bundleURL ?? ws.urlForApplication(withBundleIdentifier: name)
            ?? Self.appFolders.map({ URL(fileURLWithPath: "\($0)/\(name).app") }).first(where: { FileManager.default.fileExists(atPath: $0.path) })
        else { throw Fail("No app called \(name).") }
        // Its toolbar needs a click that Perch cannot give it; the picture has a step of its own.
        try toolbar(Bundle(url: url)?.bundleIdentifier ?? "")
        if tier(of: Bundle(url: url)?.bundleIdentifier ?? "") == .off { throw Fail("\(name) is off limits to Perch.") }
        cue?(Cue(kind: .work, label: "Opening \(Self.short(url.deletingPathExtension().lastPathComponent))"))
        let done = DispatchSemaphore(value: 0)
        var err: Error?, opened: NSRunningApplication?
        ws.openApplication(at: url, configuration: .init()) { opened = $0; err = $1; done.signal() }
        if done.wait(timeout: .now() + 10) == .timedOut { throw Fail("\(name) took too long to open.") }
        if let err { throw Fail(err.localizedDescription) }
        guard let pid = opened?.processIdentifier else { return }
        let el = AXUIElementCreateApplication(pid), end = nowMs() + 4000
        while nowMs() < end, AX.elements(el, kAXWindowsAttribute).isEmpty { usleep(15_000) }
    }

    func resolve(_ s: [String: Any], _ t: Target) throws -> (AXUIElement, String) {
        if let id = s["id"] as? Int {
            guard let e = t.reader.element(id), AX.string(e, kAXRoleAttribute) != nil else { throw Fail("element \(id) is gone; look again") }
            // Read the label now, from the app: the safety check must not trust an old one.
            found?(nil); return (e, Self.liveLabel(e))
        }
        guard let want = (s["text"] as? String)?.lowercased(), !want.isEmpty else { throw Fail("needs id or text") }
        let role = (s["role"] as? String)?.lowercased()
        let end = nowMs() + ((s["ms"] as? Double) ?? 1000)
        repeat {
            if stopped || interrupted { throw Fail("stopped by the user") }
            let snap = t.reader.read(try window(t))
            let pool = snap.nodes.filter { $0.role != "AXWindow" && (role == nil || $0.line.lowercased().contains(" \(role!)")) }
            var hits = pool.filter { $0.label.lowercased() == want }
            if hits.isEmpty { hits = pool.filter { $0.label.lowercased().hasPrefix(want) } }
            if hits.isEmpty { hits = pool.filter { $0.label.lowercased().contains(want) } }
            let controls = hits.filter { $0.role != "AXStaticText" }
            if !controls.isEmpty { hits = controls }
            if hits.count > 1 { throw Fail("\"\(want)\" matches several: " + hits.prefix(8).map(\.line).joined(separator: " | ") + ". Use an id.") }
            if let h = hits.first { found?(snap); return (h.el, Self.liveLabel(h.el)) }
            usleep(25_000)
        } while nowMs() < end
        throw Fail("nothing labelled \"\(want)\" appeared")
    }

    static func liveLabel(_ e: AXUIElement) -> String {
        var parts = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXIdentifierAttribute].compactMap { AX.string(e, $0) }
        if AX.string(e, kAXRoleAttribute) == "AXStaticText", let v = AX.string(e, kAXValueAttribute) { parts.append(v) }
        if parts.allSatisfy(\.isEmpty) {
            parts += AX.elements(e, kAXChildrenAttribute).prefix(6).flatMap { c in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute].compactMap { AX.string(c, $0) } }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " / ")
    }

    private func gate(_ label: String, _ what: String, _ t: Target) throws {
        guard risky(label, t) else { return }
        try ask("\(what) “\(label.prefix(80))” in \(t.name)?")
    }
    /// Perch's own panel, at work on something the person asked for: then only what they want to be asked about. Other Claudes keep the stricter questions.
    var fewer: Bool { fromPanel && !asked.isEmpty }
    private func risky(_ label: String, _ t: Target?) -> Bool { !fewer ? Policy.isRisky(label) : Policy.kept(label) || (t.map { Policy.isStore($0.bundle) } == true && Policy.fetches(label)) }
    static let fields: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]
    private func isField(_ e: AXUIElement) -> Bool { Self.fields.contains(AX.string(e, kAXRoleAttribute) ?? "") && AX.settable(e, kAXValueAttribute) }
    /// A click on `e`. Its own label decides, or for "OK" and the like, what the dialog around it says.
    private func gate(_ e: AXUIElement, _ label: String, _ t: Target) throws {
        let b = owner(e), full = CFEqual(b, e) ? label : label + " / " + Self.liveLabel(b)
        if fewer, isField(b) { return }             // a click there only puts the cursor in it
        if risky(full, t) || (fewer && Policy.replies(full) && isWeb(b)) { try ask("Click “\(full.prefix(80))” in \(t.name)?", b, sends: Policy.sends(full), t) }
        else if let why = dialogConcern(b, full, t) { try ask("Click “\(full.prefix(60))” in \(t.name)? \(why)", b) }
        else if fewer, let why = nameless(b, t) { try ask("Click \(Self.short(full).isEmpty ? "an unlabelled button" : "“\(full.prefix(60))”") in \(t.name)? \(why)", b, sends: true, t) }
    }
    /// The button a click really lands on: pages often report the text or picture inside it.
    func owner(_ e: AXUIElement) -> AXUIElement {
        var n = e
        guard ["AXStaticText", "AXImage", "AXGroup", "AXUnknown"].contains(AX.string(e, kAXRoleAttribute) ?? "AXUnknown") else { return e }
        for _ in 0..<5 {
            guard let up = AX.element(n, kAXParentAttribute) else { break }
            if AX.string(up, kAXRoleAttribute) == "AXButton" { return up }
            n = up
        }
        return e
    }

    /// Recipient and first line of the message being written in this window. Only what is there beyond doubt; otherwise nothing.
    private func message(_ t: Target) -> [String] {
        guard let w = try? window(t) else { return [] }
        let nodes = t.reader.read(w).nodes.filter { !$0.secure }
        func line(_ s: String?) -> String? {
            let l = (s ?? "").replacingOccurrences(of: "\u{FFFC}", with: "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
            return l.map { $0.count > 90 ? $0.prefix(90) + "…" : $0 }
        }
        var out: [String] = []
        let to = nodes.filter { ["AXTextField", "AXTextArea", "AXComboBox"].contains($0.role) && Policy.isRecipient($0.label) }
        if to.count == 1 {
            // Mail shows each address as a small button inside the field.
            let names = AX.elements(to[0].el, kAXChildrenAttribute).compactMap { AX.string($0, kAXTitleAttribute) ?? AX.string($0, kAXDescriptionAttribute) }.filter { !$0.isEmpty }
            if let who = line(AX.string(to[0].el, kAXValueAttribute)) ?? line(names.joined(separator: ", ")) { out.append("To: \(who)") }
        }
        let texts = nodes.filter { $0.role == "AXTextArea" && !Policy.isRecipient($0.label) && AX.settable($0.el, kAXValueAttribute) }.compactMap { line(AX.string($0.el, kAXValueAttribute)) }
        if texts.count == 1 { out.append("Message: “\(texts[0])”") }
        return out
    }

    // MARK: what the feather says

    static func short(_ s: String) -> String { let c = s.split(whereSeparator: \.isWhitespace).joined(separator: " "); return c.count > 30 ? c.prefix(29) + "…" : c }
    /// The name of a control, or its kind. Lists and texts are content, so they are never named.
    private static func name(_ e: AXUIElement) -> String {
        let role = AX.string(e, kAXRoleAttribute) ?? "", field = ["AXTextField", "AXTextArea", "AXComboBox"].contains(role)
        if AX.string(e, kAXSubroleAttribute) == kAXSecureTextFieldSubrole { return "a password field" }
        guard field || ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXSlider", "AXSwitch", "AXDisclosureTriangle", "AXIncrementor"].contains(role) else { return role == "AXLink" ? "a link" : "an item" }
        let n = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute].lazy.compactMap { AX.string(e, $0) }.first { !$0.isEmpty }
            ?? AX.element(e, kAXTitleUIElementAttribute).flatMap { AX.string($0, kAXValueAttribute) } ?? ""
        // Some fields repeat their content as their name.
        if n.isEmpty || (field && n == AX.string(e, kAXValueAttribute)) { return field ? "a field" : "a button" }
        return short(n)
    }
    private func show(_ verb: String, _ e: AXUIElement?, named: Bool = true) {
        guard let cue else { return }
        cue(Cue(kind: .work, frame: e.flatMap(AX.frame), label: e != nil && named ? "\(verb) \(Self.name(e!))" : verb))
    }

    /// `any`: whatever the label is, as for a spot without one.
    private func dialogConcern(_ e: AXUIElement, _ label: String, _ t: Target, any: Bool = false) -> String? {
        let fewer = fewer
        guard any || (fewer ? Policy.isGeneric(label) : Policy.isGoAhead(label)), !["AXRadioButton", "AXCheckBox", "AXTextField", "AXTextArea", "AXMenuItem"].contains(AX.string(e, kAXRoleAttribute) ?? "") else { return nil }
        let unread = "Perch could not read everything the dialog says."
        // Nearest dialog around it: a sheet, a window that is a dialog, or one drawn by a web page.
        var n: AXUIElement? = e, hops = 0
        let end = nowMs() + 400
        while let x = n {
            hops += 1
            if hops > 150 || nowMs() > end { return unread }
            let role = AX.string(x, kAXRoleAttribute) ?? "", sub = AX.string(x, kAXSubroleAttribute) ?? ""
            if ["AXSheet", "AXDialog", "AXPopover"].contains(role) || ["AXDialog", "AXSystemDialog", "AXApplicationDialog", "AXApplicationAlertDialog"].contains(sub) { break }
            if role == "AXApplication" { return fewer ? around(e, label) : nil }
            if role == "AXWindow" { if AX.copy(x, kAXModalAttribute) as? Bool == true { break }; return fewer ? around(e, label) : nil }
            n = AX.element(x, kAXParentAttribute)
        }
        guard let dialog = n else { return fewer ? around(e, label) : nil }
        let (text, whole) = Self.words(in: dialog)
        if fewer {
            if Policy.picksFile(label), Policy.showsPages(t.bundle), !isWeb(e) { return "It may upload or download a file." }
            if let c = Policy.stake(text, for: label) { return "The dialog says: “\(c)”" }
            if !whole { return unread }
            return Policy.confirms(label) && text.isEmpty ? "It does not say what for." : grave(e)
        }
        if let c = Policy.concern(text) { return "The dialog says: “\(c)”" }
        return whole && !text.isEmpty ? nil : unread
    }
    /// The page an element is in is one for paying or signing in.
    private func grave(_ e: AXUIElement) -> String? {
        var n: AXUIElement? = e, hops = 0
        while let x = n, hops < 150 {
            if AX.string(x, kAXRoleAttribute) == "AXWebArea" { return Policy.isGrave(AX.copy(x, kAXURLAttribute) as? URL, [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { AX.string(x, $0) }.joined(separator: " ")) ? "This looks like a page for paying or signing in." : nil }
            n = AX.element(x, kAXParentAttribute); hops += 1
        }
        return nil
    }
    /// The part of a page an element belongs to, up to a few hundred letters of text: what it says, what its buttons are called, and whether it wants a password.
    private func region(_ e: AXUIElement) -> (text: String, buttons: [String], secret: Bool) {
        var best = (text: "", buttons: [String](), secret: false), n = AX.element(e, kAXParentAttribute), hops = 0; let end = nowMs() + 300
        while let x = n, hops < 12, nowMs() < end, !["AXWebArea", "AXWindow", "AXApplication"].contains(AX.string(x, kAXRoleAttribute) ?? "AXApplication") {
            let (text, whole) = Self.words(in: x); if !whole || text.count > 600 { break }
            var buttons: [String] = [], secret = false, stack = [x], seen = 0
            while let y = stack.popLast(), seen < 300 {
                seen += 1; let role = AX.string(y, kAXRoleAttribute) ?? ""
                if role == "AXButton" { buttons.append(Self.liveLabel(y)); continue }
                if AX.string(y, kAXSubroleAttribute) == kAXSecureTextFieldSubrole as String { secret = true; continue }
                stack += AX.elements(y, kAXChildrenAttribute)
            }
            best = (text, buttons, secret); n = AX.element(x, kAXParentAttribute); hops += 1
        }
        return best
    }
    /// A generic button outside any dialog: in a page, its form decides.
    private func around(_ e: AXUIElement, _ label: String) -> String? {
        if isWeb(e) {
            if let why = grave(e) { return why }
            let r = region(e); if r.secret { return "There is a password field beside it." }
            if let c = Policy.stake(r.text, for: label) { return "Beside it, it says: “\(c)”" }
        }
        return Policy.confirms(label) ? "It does not say what for." : nil
    }
    /// The text of a dialog without its buttons and fields, and whether that was all of it.
    private static func words(in dialog: AXUIElement) -> (String, Bool) {
        let attrs = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXChildrenAttribute] as CFArray
        var stack = [dialog], out: [String] = [], seen = 0, size = 0, whole = true
        let end = nowMs() + 400
        while let e = stack.popLast() {
            seen += 1
            if seen > 600 || size > 8000 || nowMs() > end { return (out.joined(separator: " "), false) }
            guard let v = AX.batch(e, attrs), v.count == 5, let role = v[0] as? String else { whole = false; continue }
            func add(_ s: [Any?]) { if let s = s.lazy.compactMap({ $0 as? String }).first(where: { !$0.isEmpty }), s != out.last { out.append(s); size += s.count } }
            switch role {
            case "AXButton", "AXPopUpButton", "AXMenuButton", "AXTextField", "AXComboBox", "AXScrollBar", "AXMenu": if seen > 1 { continue }
            case "AXStaticText": add([v[3], v[1], v[2]]); continue
            case "AXTextArea": if !AX.settable(e, kAXValueAttribute) { add([v[3]]) }; continue
            case "AXHeading", "AXLink": add([v[1], v[2]])
            default: if seen == 1 { add([v[1], v[2]]) }
            }
            var kids = ["AXTable", "AXOutline", "AXList"].contains(role) ? AX.elements(e, "AXVisibleRows") : []
            if kids.isEmpty { kids = v[4] as? [AXUIElement] ?? [] }
            stack += kids.reversed()
        }
        return (out.joined(separator: " "), whole)
    }

    /// `e`: the control concerned. `sends`: it sends a message, so say to whom and what, as far as the window tells.
    /// Set while a step runs before the person has finished speaking: what needs a question is then not done.
    private var unasked = false
    func ask(_ question: String, _ e: AXUIElement? = nil, sends: Bool = false, _ t: Target? = nil, lines: [String] = [], message whole: String? = nil) throws {
        if unasked { throw Fail("it needs the user's approval", refused: true) }
        about = (e.flatMap(AX.frame), sends ? t.map(message) ?? [] : lines, whole)
        cue?(Cue(kind: .ask, frame: about.frame))
        questions += 1
        let ok = approve(question)
        about = (nil, [], nil)
        if interrupted { throw Fail("stopped by the user") }
        if !ok { throw Fail("the user did not approve this. Do not try another way; ask them.", refused: true) }
    }

    // MARK: the Claude app

    /// Everything Perch does in the Claude app goes through here. No key press and no mouse click is ever sent to it:
    /// its permission requests answer to keys, and one can appear at any moment.
    private func promptStep(_ kind: String, _ s: [String: Any], _ t: Target) throws -> String? {
        func no(_ why: String) -> Fail { Fail("\(why). In the Claude app Perch may only open chats and projects, write in the message box, and send with the user's approval. Do not work around this; tell the user to do it themselves.", refused: true) }
        func seen() throws -> ClaudeWindow { ClaudeWindow(try window(t)) }
        switch kind {
        case "wait", "scroll": return nil           // as in any other app
        case "click", "focus":
            let (e, _) = try resolve(s, t), w = try seen()
            guard let i = w.find(e), let el = w.items[i].el else { throw no(w.waiting.map { "Not done: \($0)" } ?? "That is not something Perch may use there") }
            switch w.place(i) {
            case .box:
                show("Going to", el)
                guard AX.set(el, kAXFocusedAttribute, kCFBooleanTrue) == .success else { throw Fail("cannot be focused") }
                return ""
            case .opens where kind == "click": show("Opening a chat", el, named: false); return try pressOnly(el)
            case .send where kind == "click": return try sendPrompt(t, w.boxes.map { w.items[$0].label }.first { l in w.boxes.contains { w.items[$0].label == l && (try? w.sending($0).get()) == i } } ?? "", seen)
            case .no(let why): throw no("Not done: \(why)")
            default: throw no("Not done")
            }
        case "set", "type":
            guard let v = s["value"] as? String else { throw Fail("\(kind) needs value") }
            let w = try seen()
            if let why = w.waiting { throw no("Nothing was written: \(why)") }
            if w.boxes.isEmpty { throw no("Nothing was written: there is no message box Perch knows for sure") }
            let b: Int
            if s["id"] != nil || s["text"] != nil {
                guard let i = w.find(try resolve(s, t).0), w.boxes.contains(i) else { throw no("Nothing was written: that is not a message box") }
                b = i
            } else {
                if w.boxes.count > 1 { throw Fail("there are two message boxes, the chat's and the open thread's; say which by id") }
                b = w.boxes[0]
            }
            return try write(v, add: kind == "type", w, b, t)
        case "key":
            guard ["return", "enter"].contains((s["keys"] as? String ?? "").lowercased()) else { throw no("Perch presses no keys there") }
            let w = try seen()
            if let why = w.waiting { throw no("Nothing was sent: \(why)") }
            if w.boxes.count > 1 { throw Fail("there are two message boxes; click the send button of the right one, by id") }
            guard let b = w.boxes.first else { throw no("Nothing was sent: there is no message box Perch knows for sure") }
            return try sendPrompt(t, w.items[b].label, seen)
        default: throw no("Perch does not do that there")
        }
    }

    /// A press through accessibility, or nothing.
    private func pressOnly(_ e: AXUIElement) throws -> String {
        if AX.copy(e, kAXEnabledAttribute) as? Bool == false { throw Fail("it is disabled") }
        guard AX.actions(e).contains(kAXPressAction) else { throw Fail("It cannot be pressed without the mouse, and Perch does not use the mouse there. Tell the user.", refused: true) }
        AXUIElementSetMessagingTimeout(e, 0.4); defer { AXUIElementSetMessagingTimeout(e, 0) }
        let r = AX.hop { AXUIElementPerformAction(e, kAXPressAction as CFString) }
        if r == .success { return "" }
        if r == .cannotComplete { return "sent, app has not answered yet" }
        throw Fail("it did not take the press")
    }

    /// Puts text in a message box without a single key press, so a line break cannot send it.
    private func write(_ v: String, add: Bool, _ w: ClaudeWindow, _ b: Int, _ t: Target) throws -> String {
        claudeUsed = true
        guard let el = w.items[b].el else { throw Fail("the message box is gone") }
        let name = "\(t.pid) \(w.items[b].label)", new = v.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if new.unicodeScalars.contains(where: ClaudeWindow.hidden) { throw Fail("the text has invisible characters, so nothing was written") }
        func value() -> String { ClaudeWindow.plain(AX.string(el, kAXValueAttribute) ?? "") }
        let old = value()
        // The person's own draft is not Perch's to throw away.
        if !add, !old.isEmpty, old != written[name] {
            try ask("Replace what is written in Claude’s message box?", el, message: ClaudeWindow.visible(old))
            if value() != old { throw Fail("the message box changed in the meantime, so nothing was written") }
        }
        let want = ClaudeWindow.plain(add ? old + new : new)
        show("Writing in", el)
        func reads(_ ms: Double) -> Bool { let end = nowMs() + ms; while !ClaudeWindow.same(value(), want) { if nowMs() > end { return false }; usleep(15_000) }; return true }
        guard AX.settable(el, kAXValueAttribute), AX.set(el, kAXValueAttribute, want as CFString) == .success else { throw Fail("the message box did not take the text, and Perch presses no keys there, so nothing was written. Tell the user") }
        if !reads(w.web ? 250 : 1000), w.web, value() == old { replaceText(el, want) }      // Safari says yes and does nothing, but it has another way
        _ = reads(800)
        usleep(200_000)             // the page may still put its own version back
        guard reads(0) else { throw Fail("the message box does not hold the text as it should. Nothing was sent. Ask the user to check it") }
        written[name] = value()
        return "written, not sent"
    }
    private func replaceText(_ e: AXUIElement, _ s: String) {
        var range: CFTypeRef?, out: CFTypeRef?
        guard AX.hop({ AXUIElementCopyParameterizedAttributeValue(e, "AXTextMarkerRangeForUIElement" as CFString, e, &range) }) == .success, let range else { return }
        let op: [String: Any] = ["AXTextOperationType": "TextOperationReplacePreserveCase", "AXTextOperationMarkerRanges": [range], "AXTextOperationReplacementString": s, "AXTextOperationSmartReplace": false]
        _ = AX.hop { AXUIElementCopyParameterizedAttributeValue(e, "AXTextOperation" as CFString, op as CFDictionary, &out) }
    }

    // MARK: claude.ai in a browser

    private func showsPages(_ t: Target) -> Bool { onlyPid != nil ? onlyPages : Policy.showsPages(t.bundle) }
    private func isClaudePage(_ e: AXUIElement, _ url: URL?) -> Bool { url == nil || url!.absoluteString.isEmpty ? ClaudeWindow(e, web: true).looksLikeClaude : Policy.isClaude(url) }
    /// The claude.ai page an element is in, also when it is in a page inside that page. By the page's own address, never by a title.
    func claudePage(_ e: AXUIElement, _ t: Target) -> AXUIElement? {
        let attrs = [kAXRoleAttribute, kAXSubroleAttribute, kAXURLAttribute, kAXParentAttribute] as CFArray
        var n: AXUIElement? = e, hops = 0, found: AXUIElement?, unread: AXUIElement?, inPage = false, dialog = false
        while let x = n, hops < 200, let v = AX.batch(x, attrs), v.count == 4, let role = v[0] as? String {
            if role == "AXWebArea" {
                inPage = true
                if let u = v[2] as? URL, !u.absoluteString.isEmpty { if Policy.isClaude(u) { found = x } } else { unread = x }
            } else if role == "AXWindow" || role == "AXApplication" {
                if let found { return found }
                if let unread, isClaudePage(unread, nil) { return unread }
                return !inPage && dialog && showsPages(t) ? shownClaudePage(t) : nil       // the browser's own box over the page
            } else if !inPage, role == "AXSheet" || role == "AXDialog" || ["AXDialog", "AXSystemDialog"].contains(v[1] as? String ?? "") { dialog = true }
            n = AX.asElement(v[3]); hops += 1
        }
        return found ?? (showsPages(t) ? shownClaudePage(t) : nil)         // lost the way up: go by what the window shows
    }
    /// The claude.ai page the window shows, if it shows one.
    private func shownClaudePage(_ t: Target) -> AXUIElement? {
        guard let w = try? window(t) else { return nil }
        let attrs = [kAXRoleAttribute, kAXURLAttribute, kAXChildrenAttribute] as CFArray
        var next = [w], i = 0
        while i < next.count, i < 3000 {
            defer { i += 1 }
            guard let v = AX.batch(next[i], attrs), v.count == 3 else { continue }
            if v[0] as? String == "AXWebArea" { if isClaudePage(next[i], v[1] as? URL) { return next[i] } } else { next += v[2] as? [AXUIElement] ?? [] }
        }
        return nil
    }
    func leaveIt(_ why: String) -> Fail {
        Fail("\(why). On claude.ai Perch may only read, scroll, follow links, use the navigation, write in the message box, and send with the user's approval. It never answers a permission request, question or dialog there. Do not work around this; tell the user to click it themselves.", refused: true)
    }
    private func clickOnClaude(_ e: AXUIElement, _ label: String, _ page: AXUIElement, _ t: Target) throws -> String {
        claudeUsed = true
        let w = ClaudeWindow(page, web: true)
        if let why = w.waiting { throw leaveIt("Not done: \(why)") }
        guard let i = w.find(e), let el = w.items[i].el else {
            // Links in a chat are not among what was read. A link only leads somewhere.
            if AX.string(e, kAXRoleAttribute) == "AXLink", ClaudeWindow.leads(AX.copy(e, kAXURLAttribute) as? URL) { try gate(e, label, t); show("Clicking", e); return try pressOnly(e) }
            throw leaveIt("Not done: Perch cannot tell for sure what that does")
        }
        switch w.place(i) {
        case .box: return try focusOnClaude(e, page)
        case .opens: try gate(el, Self.liveLabel(el), t); show("Clicking", el); return try pressOnly(el)
        case .send: return try sendPrompt(t, w.boxes.first { (try? w.sending($0).get()) == i }.map { w.items[$0].label } ?? "") { ClaudeWindow(page, web: true) }
        case .no(let why): throw leaveIt("Not done: \(why)")
        }
    }
    private func focusOnClaude(_ e: AXUIElement, _ page: AXUIElement) throws -> String {
        let w = ClaudeWindow(page, web: true)
        guard w.waiting == nil, let i = w.find(e), w.boxes.contains(i), let el = w.items[i].el else { throw leaveIt("Not done: only the message box may be used, and only while nothing waits for an answer") }
        show("Going to", el)
        guard AX.set(el, kAXFocusedAttribute, kCFBooleanTrue) == .success else { throw Fail("cannot be focused") }
        return ""
    }
    private func writeOnClaude(_ e: AXUIElement, _ v: String, add: Bool, _ page: AXUIElement, _ t: Target) throws -> String {
        let w = ClaudeWindow(page, web: true)
        if let why = w.waiting { throw leaveIt("Nothing was written: \(why)") }
        guard let i = w.find(e), w.boxes.contains(i) else { throw leaveIt("Nothing was written: that is not the message box") }
        return try write(v, add: add, w, i, t)
    }
    /// Where the next key would go: the page and what has the focus in it, when that is claude.ai. A field of the browser itself, such as the address, is not the page.
    private func keysGoToClaude(_ t: Target) -> (page: AXUIElement, focus: AXUIElement?)? {
        let f = focused(t)
        if let f, let p = claudePage(f, t) { return (p, f) }
        guard showsPages(t) else { return nil }
        if let f, isWeb(f) || !["AXWindow", "AXApplication", "AXGroup", "AXScrollArea", "AXSplitGroup", "AXUnknown"].contains(AX.string(f, kAXRoleAttribute) ?? "AXUnknown") { return nil }
        return shownClaudePage(t).map { ($0, nil) }
    }
    /// Not nil when it was dealt with here; no key was pressed then.
    private func keyOnClaude(_ code: CGKeyCode, _ flags: CGEventFlags, _ t: Target) throws -> String? {
        guard let (page, f) = keysGoToClaude(t), !Policy.isBrowserKey(code, flags) else { return nil }
        guard code == 36 || code == 76, flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty else { throw leaveIt("Perch presses no keys on that page") }
        let w = ClaudeWindow(page, web: true)
        if let why = w.waiting { throw leaveIt("Nothing was pressed: \(why)") }
        guard let f, let i = w.find(f), w.boxes.contains(i) else { throw leaveIt("Nothing was pressed: the message box is not in use") }
        return try sendPrompt(t, w.items[i].label) { ClaudeWindow(page, web: true) }
    }

    /// Sends what is in the message box, once the person has seen all of it. A message there counts as their own word to another Claude.
    private func sendPrompt(_ t: Target, _ name: String, _ seen: () throws -> ClaudeWindow) throws -> String {
        func now() throws -> (button: AXUIElement, box: AXUIElement, text: String, to: String?, title: String) {
            let w = try seen()
            if let why = w.waiting { throw Fail("Nothing was sent: \(why). Tell the user.", refused: true) }
            guard let i = w.boxes.first(where: { w.items[$0].label == name }) else { throw Fail("the message box is gone, so nothing was sent") }
            guard let b = w.items[try w.sending(i).get()].el, let x = w.items[i].el, let v = AX.string(x, kAXValueAttribute) else { throw Fail("the message box could not be read, so nothing was sent") }
            return (b, x, v, w.destination(i), w.title)
        }
        for turn in 0..<3 {
            let a = try now()
            if ClaudeWindow.plain(a.text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw Fail("the message box is empty") }
            let place = a.to.map { "To: \(ClaudeWindow.visible($0).prefix(240))" } ?? "Perch cannot tell which chat this goes to. The window is called “\(ClaudeWindow.visible(a.title).prefix(120))”."
            try ask(turn == 0 ? "Send this message in Claude?" : "It changed in the meantime. Send this instead?", a.button, lines: [place], message: ClaudeWindow.visible(ClaudeWindow.plain(a.text)))
            if stopped || Self.locked { throw Fail("stopped by the user") }
            let b = try now()
            guard CFEqual(a.button, b.button), CFEqual(a.box, b.box), a.text == b.text, a.to == b.to, a.title == b.title else { continue }
            show("Sending", b.button, named: false)
            let r = try pressOnly(b.button)
            written["\(t.pid) \(name)"] = nil
            return r.isEmpty ? "sent" : r
        }
        throw Fail("the message kept changing, so nothing was sent")
    }

    private func step(_ kind: String, _ s: [String: Any], _ t: Target) throws -> String {
        if tier(t) == .prompt, let done = try promptStep(kind, s, t) { return done }
        switch kind {
        case "click":
            try need(.click, t, "click")
            let (e, label) = try resolve(s, t)
            if let page = claudePage(e, t) { return try clickOnClaude(e, label, page, t) }
            try gate(e, label, t)
            show("Clicking", e)
            return try press(e, t)
        case "double_click", "right_click":
            try need(.full, t, kind)
            let (e, label) = try resolve(s, t)
            if claudePage(e, t) != nil { throw leaveIt("Not done: only single clicks there") }
            if kind == "double_click" || !fewer { try gate(e, label, t) }           // a right click only opens a menu
            show(kind == "double_click" ? "Double-clicking" : "Right-clicking", e)
            try mouse(center(e), t, right: kind == "right_click", count: kind == "double_click" ? 2 : 1)
            return ""
        case "click_at":
            try need(.full, t, "click by position")
            guard let x = s["x"] as? Double, let y = s["y"] as? Double, let sh = shot, sh.pid == t.pid else { throw Fail("take a shot of this app first; x and y are pixels in it") }
            let p = CGPoint(x: sh.origin.x + x / sh.scale, y: sh.origin.y + y / sh.scale)
            var hit: AXUIElement?
            AXUIElementCopyElementAtPosition(t.app, Float(p.x), Float(p.y), &hit)
            if hit.map({ claudePage($0, t) != nil }) ?? (showsPages(t) && shownClaudePage(t) != nil) { throw leaveIt("Not done: no clicking by position there") }
            // What is drawn there may have no label, so say so rather than guess that it is harmless.
            let label = hit.map(Self.liveLabel) ?? ""
            if let hit, !label.isEmpty { try gate(hit, label, t) } else if !fewer { try ask("Click an unlabelled spot in \(t.name)?", hit) } else if let hit, !isField(hit), let why = dialogConcern(hit, "", t, any: true) ?? nameless(owner(hit), at: p, t) { try ask("Click an unlabelled spot in \(t.name)? \(why)", hit) }
            cue?(Cue(kind: .work, frame: CGRect(x: p.x - 1, y: p.y - 1, width: 2, height: 2), label: "Clicking"))
            try mouse(p, t)
            return label.isEmpty ? "unlabelled" : String(label.prefix(60))
        case "focus":
            try need(.click, t, "focus")
            let (e, _) = try resolve(s, t)
            if let page = claudePage(e, t) { return try focusOnClaude(e, page) }
            show("Going to", e)
            guard AX.set(e, kAXFocusedAttribute, kCFBooleanTrue) == .success else { throw Fail("cannot be focused") }
            return ""
        case "set":
            try need(.full, t, "type")
            guard let v = s["value"] as? String else { throw Fail("set needs value") }
            let (e, _) = try resolve(s, t)
            try refuseSecret(e)
            if let page = claudePage(e, t) { return try writeOnClaude(e, v, add: false, page, t) }
            show("Typing in", e)
            return try setValue(e, v, t)
        case "type":
            try need(.full, t, "type")
            guard let v = s["value"] as? String else { throw Fail("type needs value") }
            if let (page, f) = keysGoToClaude(t) {
                guard let f else { throw leaveIt("Nothing was written: the message box is not in use") }
                return try writeOnClaude(f, v, add: true, page, t)
            }
            if cue != nil, let f = focused(t), AX.string(f, kAXSubroleAttribute) != kAXSecureTextFieldSubrole { show("Typing in", f) }
            return try type(v, t)
        case "key":
            try need(.full, t, "press keys")
            guard let k = s["keys"] as? String, let (code, flags) = Input.parse(k) else { throw Fail("cannot read keys", unresolved: true) }
            if AreaTool.isShortcut(code, flags) { throw Fail("Not pressed: \(k) belongs to macOS, and Perch's key presses reach only the app. " + (fromPanel ? AreaTool.instead : "Tell the user.")) }
            if let done = try keyOnClaude(code, flags, t) { return done }
            try gateKey(k, code, flags, t)
            show(Self.keyLabel(k), nil)
            Input.press(code, flags, pid: t.pid)
            t.watcher.settle(since: nowMs(), first: 25, quiet: 12, max: 200)
            return ""
        case "menu":
            try need(.full, t, "use menus")
            let named = (s["paths"] as? [String] ?? []) + [s["path"] as? String].compactMap { $0 }
            if showsPages(t), !named.allSatisfy(Policy.isBrowserMenu), shownClaudePage(t) != nil { throw leaveIt("Not done: that menu acts on the page") }
            if let paths = s["paths"] as? [String] { return try menu(anyOf: paths, char: s["char"] as? String, t) }
            guard let path = s["path"] as? String else { throw Fail("menu needs path, e.g. \"File > Save\"") }
            return try menu(path, t)
        case "scroll":
            if tier(t) != .prompt { try need(.click, t, "scroll") }
            let e = s["id"] != nil || s["text"] != nil ? try resolve(s, t).0 : try window(t)
            show("Scrolling", e, named: false)
            var lines = (s["lines"] as? Int) ?? 10
            // A page: what fits in the window, less a little so that the eye keeps its place.
            if let p = s["pages"] as? Int { lines = p * max(5, Int((AX.frame(e)?.height ?? 600) * 0.8 / Input.linePoints)) }
            try wheel(lines, e, t)
            t.watcher.settle(since: nowMs(), first: 60, quiet: 30, max: 300)
            return ""
        case "drag": return try drag(s, t)
        case "area_shot": return try areaShot(s, t)
        case "save_shot": return try saveShot(s, t)
        case "wait":
            if s["text"] != nil {
                var w = s; if w["ms"] == nil { w["ms"] = 5000.0 }
                w["ms"] = min((w["ms"] as? Double) ?? 5000, 15000)
                _ = try resolve(w, t)
            } else { usleep(UInt32(min((s["ms"] as? Double) ?? 200, 5000) * 1000)) }
            return ""
        default: throw Fail("unknown step")
        }
    }

    // MARK: doing things

    private func press(_ e: AXUIElement, _ t: Target) throws -> String {
        if AX.copy(e, kAXEnabledAttribute) as? Bool == false { throw Fail("it is disabled") }
        if AX.actions(e).contains(kAXPressAction) {
            // Opening a menu or a modal can keep the app busy; do not wait for that.
            AXUIElementSetMessagingTimeout(e, 0.4)
            defer { AXUIElementSetMessagingTimeout(e, 0) }
            let r = AX.hop { AXUIElementPerformAction(e, kAXPressAction as CFString) }
            if r == .success { return "" }
            if r == .cannotComplete { return "sent, app has not answered yet" }
        }
        if AX.string(e, kAXRoleAttribute) == "AXRow", AX.settable(e, kAXSelectedAttribute),
           AX.set(e, kAXSelectedAttribute, kCFBooleanTrue) == .success { return "selected" }
        try mouse(center(e), t)
        return "mouse"
    }

    private func center(_ e: AXUIElement) throws -> CGPoint {
        guard let f = AX.frame(e), f.width > 0, f.height > 0 else { throw Fail("it has no position on screen") }
        return CGPoint(x: f.midX, y: f.midY)
    }

    private func covers(_ p: CGPoint, _ t: Target) -> Bool {
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit)
        return hit.map { AX.pid($0) == t.pid } == true
    }
    func activate(_ t: Target) {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != t.pid else { return }
        NSRunningApplication(processIdentifier: t.pid)?.activate(options: [])
        AX.set(t.app, kAXFrontmostAttribute, kCFBooleanTrue)
        let end = nowMs() + 600
        while nowMs() < end, NSWorkspace.shared.frontmostApplication?.processIdentifier != t.pid { usleep(8000) }
    }
    /// Scrolls at the middle of `e`, or beside it where Perch's panel or another window lies over the middle.
    private func wheel(_ lines: Int, _ e: AXUIElement, _ t: Target) throws {
        let c = try center(e), f = AX.frame(e) ?? .zero
        if onlyPid == getpid() { Input.scroll(lines, at: c, only: t.pid); return }
        let spots = [c] + [(0.5, 0.75), (0.5, 0.3), (0.3, 0.5), (0.7, 0.5), (0.3, 0.8), (0.7, 0.8)].map { CGPoint(x: f.minX + f.width * $0.0, y: f.minY + f.height * $0.1) }
        var spot = spots.first { covers($0, t) }
        if spot == nil, onlyPid == nil { activate(t); spot = spots.first { covers($0, t) } }
        guard let spot else { throw Fail("another window covers it, so nothing was scrolled") }
        Input.scroll(lines, at: spot)
    }

    /// The real mouse. Only used when the element cannot be pressed directly.
    private func mouse(_ p: CGPoint, _ t: Target, right: Bool = false, count: Int = 1) throws {
        if onlyPid != nil { throw Fail("no mouse in self-test") }
        activate(t)
        if !covers(p, t) { usleep(80_000) }         // Perch's own icon may just be moving out of the way
        guard covers(p, t) else { throw Fail("something else covers that spot, so nothing was clicked") }
        Input.click(p, right: right, count: count)
        t.watcher.settle(since: nowMs(), first: 40, quiet: 15, max: 250)
    }

    private func focused(_ t: Target) -> AXUIElement? { focusId.flatMap(t.reader.element) ?? AX.element(t.app, kAXFocusedUIElementAttribute) }

    private func refuseSecret(_ e: AXUIElement?) throws {
        if let e, AX.string(e, kAXSubroleAttribute) == kAXSecureTextFieldSubrole { throw Fail("that is a password field; the user must fill it in") }
    }

    /// In a web page? Pages nest deeply; one too deep to climb out of counts as a page.
    private func isWeb(_ e: AXUIElement) -> Bool {
        var n: AXUIElement? = e, hops = 0
        while let x = n {
            if hops == 150 || AX.string(x, kAXRoleAttribute) == "AXWebArea" { return true }
            n = AX.element(x, kAXParentAttribute); hops += 1
        }
        return false
    }
    /// Return here may submit a form or send a message. Not in a search field, nor in the browser's own address bar.
    private func returnSubmits(_ f: AXUIElement?, _ t: Target) -> Bool {
        guard let f else { return Policy.isBrowser(t.bundle) }       // focus unknown
        guard isWeb(f) else { return false }
        var n: AXUIElement? = f, hops = 0
        while let x = n, hops < 12, AX.string(x, kAXRoleAttribute) != "AXWebArea" {
            if ["AXSearchField", "AXLandmarkSearch"].contains(AX.string(x, kAXSubroleAttribute) ?? "") { return false }
            n = AX.element(x, kAXParentAttribute); hops += 1
        }
        return true
    }

    private func setValue(_ e: AXUIElement, _ v: String, _ t: Target) throws -> String {
        if !isWeb(e), AX.settable(e, kAXValueAttribute), AX.set(e, kAXValueAttribute, v as CFString) == .success,
           AX.string(e, kAXValueAttribute) == v { return "" }
        guard AX.set(e, kAXFocusedAttribute, kCFBooleanTrue) == .success else { throw Fail("cannot be edited") }
        // Web pages move focus a moment later.
        let end = nowMs() + 600
        func there() -> Bool { focused(t).map { CFEqual($0, e) } == true }
        while !there() && nowMs() < end { usleep(8000) }
        guard there() else { throw Fail("focus did not move there, so nothing was typed") }
        guard let (code, flags) = Input.parse("cmd+a") else { throw Fail("keyboard layout has no A key") }
        Input.press(code, flags, pid: t.pid)
        let how = try type(v, t)
        // Keystrokes give no answer, so read the field back.
        let limit = nowMs() + 800
        var now = AX.string(e, kAXValueAttribute)
        while now != v && nowMs() < limit { usleep(15_000); now = AX.string(e, kAXValueAttribute) }
        return now == v ? how : "CHECK: the field now reads \"\((now ?? "?").prefix(120))\""
    }

    private func type(_ v: String, _ t: Target) throws -> String {
        guard let f = focused(t) else { throw Fail("nothing is focused") }
        try refuseSecret(f)
        let breaks = Policy.hasLineBreak(v)
        if breaks, Policy.isMessaging(t.bundle) { try ask("Type text with a line break in \(t.name)? It may send the message.", f) }
        if !isWeb(f), AX.settable(f, kAXSelectedTextAttribute) {
            let before = AX.copy(f, kAXNumberOfCharactersAttribute) as? Int
            let sel = (AX.string(f, kAXSelectedTextAttribute) ?? "").utf16.count
            if let before, AX.set(f, kAXSelectedTextAttribute, v as CFString) == .success {
                let want = before - sel + v.utf16.count
                let end = nowMs() + 60
                repeat { if AX.copy(f, kAXNumberOfCharactersAttribute) as? Int == want { return "" }; usleep(4000) } while nowMs() < end
                // Typing again could double the text, so only do it when nothing at all was inserted.
                if AX.copy(f, kAXNumberOfCharactersAttribute) as? Int != before { return "inserted; app adjusted the text" }
            }
        }
        // From here on the text is real keys, and those press buttons too.
        if breaks && !Policy.isMessaging(t.bundle) { _ = try gatePress("Type text with a line break", 36, f, t, typing: v) }
        else if v.contains(" ") { _ = try gatePress("Type a space", 49, f, t) }
        if onlyPid != nil { throw Fail("no key events in self-test") }
        Input.type(v, pid: t.pid)
        t.watcher.settle(since: nowMs(), first: 40, quiet: 15, max: 300)
        return "keys"
    }

    /// Return (36) presses the default button, of a sheet too; Return and Space press the focused one. True when it asked.
    private func gatePress(_ what: String, _ code: CGKeyCode, _ f: AXUIElement?, _ t: Target, typing: String = "") throws -> Bool {
        let w = code == 36 ? try? window(t) : nil
        let sheets = w.map { AX.elements($0, kAXChildrenAttribute).filter { AX.string($0, kAXRoleAttribute) == "AXSheet" } } ?? []
        let buttons = (sheets + [w].compactMap { $0 }).compactMap { AX.element($0, kAXDefaultButtonAttribute) } + [f].compactMap { $0 }.filter { AX.string($0, kAXRoleAttribute) == "AXButton" }
        for (b, l) in buttons.map({ ($0, Self.liveLabel($0)) }) {
            let why = risky(l, t) ? "" : (dialogConcern(b, l, t) ?? (fewer ? nameless(b, t) : nil)).map { " " + $0 }
            if let why { try ask("\(what), which triggers “\(l.prefix(60))” in \(t.name)?\(why)", b, sends: Policy.sends(l), t); return true }
        }
        if code == 36 && returnSubmits(f, t) {
            guard fewer else { try ask("\(what) in a web page in \(t.name)? It may submit or send something.", f); return true }
            if let why = submits(f, t) { try ask("\(what) in a web page in \(t.name)? \(why)", f); return true }
        }
        // A box without a name, in a page or an app: what is around it tells whether it is for a message.
        if code == 36, fewer, let f, let why = composes(f, typing: typing, t) { try ask("\(what) in \(t.name)? \(why)", f, sends: true, t); return true }
        return false
    }

    /// Whether Return in this field of a page sends, pays, signs in and so on. The field, its form and the page decide.
    private func submits(_ f: AXUIElement?, _ t: Target) -> String? {
        guard let f else { return "Perch cannot tell where it goes." }
        let name = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute].compactMap { AX.string(f, $0) }.joined(separator: " / ") + " / " + (AX.element(f, kAXTitleUIElementAttribute).map(Self.liveLabel) ?? "")
        if Policy.takesMessage(name) || Policy.kept(name) { return "It may send what is written there." }
        if let why = grave(f) { return why }
        let r = region(f), many = AX.string(f, kAXRoleAttribute) == "AXTextArea"
        if r.secret { return "It may sign in." }
        // In a longer text Return is a new line, unless there is something to send it with.
        if let b = r.buttons.first(where: { many ? Policy.sends($0) : Policy.kept($0) || Policy.replies($0) || Policy.confirms($0) }) { return "It may do what “\(b.prefix(60))” does." }
        return many ? nil : Policy.stake(r.text, for: "OK").map { "Beside it, it says: “\($0)”" }
    }

    /// Shortcuts by name. A plain character is typed text, so it is not shown.
    static func keyLabel(_ k: String) -> String {
        let parts = k.lowercased().split(separator: "+").map(String.init), last = parts.last ?? ""
        let plain = !parts.dropLast().contains { ["cmd", "command", "meta", "ctrl", "control"].contains($0) }
        if last.count <= 1 && plain { return "Typing" }
        let sign = ["cmd": "⌘", "command": "⌘", "meta": "⌘", "shift": "⇧", "opt": "⌥", "option": "⌥", "alt": "⌥", "ctrl": "⌃", "control": "⌃"]
        return "Pressing " + parts.dropLast().map { sign[$0] ?? "" }.joined() + (k.hasSuffix("+") ? "⌘+" : last.count == 1 ? last.uppercased() : last.capitalized)
    }

    private func gateKey(_ k: String, _ code: CGKeyCode, _ flags: CGEventFlags, _ t: Target) throws {
        let f = focused(t)
        let printable = !flags.contains(.maskCommand) && !flags.contains(.maskControl)
        if printable { try refuseSecret(f) }
        if code == 36 || code == 49 {
            let asked = try gatePress("Press \(k)", code, f, t)
            if !asked && code == 36 && (flags.contains(.maskCommand) || Policy.isMessaging(t.bundle)) { try ask("Press \(k) in \(t.name)? It may send or submit.", f, sends: Policy.isMessaging(t.bundle), t) }
        }
        if fewer {
            // In a text it takes away letters; anywhere else, whatever is selected.
            if code == 51 || code == 117, f.map(isField) != true { try ask("Press \(k) in \(t.name)? It may delete what is selected.", f) }
        } else if code == 51 && flags.contains(.maskCommand) { try ask("Press \(k) in \(t.name)? It may delete something.") }
        guard flags.contains(.maskCommand) else { return }
        if let item = menuItem(code, flags, t), risky(item, t) { try ask("Press \(k), “\(item)” in \(t.name)?") }
        else if !fewer, code == Input.parse("q")?.0 { try ask("Press \(k) in \(t.name)? It may quit the app.") }
    }

    /// The menu command a shortcut stands for, so that a shortcut cannot skip the question its menu item would ask.
    private func menuItem(_ code: CGKeyCode, _ flags: CGEventFlags, _ t: Target) -> String? {
        guard let bar = AX.element(t.app, kAXMenuBarAttribute) else { return nil }
        let want = (flags.contains(.maskShift) ? 1 : 0) | (flags.contains(.maskAlternate) ? 2 : 0) | (flags.contains(.maskControl) ? 4 : 0)
        let attrs = [kAXTitleAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute] as CFArray
        for top in AX.elements(bar, kAXChildrenAttribute).dropFirst() {
            for menu in AX.elements(top, kAXChildrenAttribute) {
                for item in AX.elements(menu, kAXChildrenAttribute) {
                    guard let v = AX.batch(item, attrs), let c = v[1] as? String, !c.isEmpty, (v[2] as? Int ?? 0) == want,
                          Input.parse(c.lowercased())?.0 == code else { continue }
                    return v[0] as? String
                }
            }
        }
        return nil
    }

    /// One command under the names different apps and languages give it, else by its shortcut character.
    private func menu(anyOf paths: [String], char: String?, _ t: Target) throws -> String {
        for p in paths { if let (item, label) = try? locate(p, t) { try gate(label, "Choose", t); show("Choosing \(Self.short(label.components(separatedBy: " > ").last ?? label))", nil); return try press(item, t) } }
        if let char, let bar = AX.element(t.app, kAXMenuBarAttribute) {
            // The bracket itself, or what this keyboard has in its place.
            let place: [String: CGKeyCode] = ["[": 33, "]": 30]
            let chars = Set([char, place[char].flatMap(Input.character)].compactMap { $0?.uppercased() })
            for top in AX.elements(bar, kAXChildrenAttribute).dropFirst() {
                for item in AX.elements(top, kAXChildrenAttribute).flatMap({ AX.elements($0, kAXChildrenAttribute) })
                where AX.string(item, kAXMenuItemCmdCharAttribute).map({ chars.contains($0.uppercased()) }) == true && (AX.copy(item, kAXMenuItemCmdModifiersAttribute) as? Int ?? 0) == 0 {
                    try gate(AX.string(item, kAXTitleAttribute) ?? "", "Choose", t); return try press(item, t)
                }
            }
        }
        throw Fail("\(t.name) has no menu command for that", unresolved: true)
    }

    private func menu(_ path: String, _ t: Target) throws -> String {
        let (item, label) = try locate(path, t)
        try gate(label, "Choose", t)
        show("Choosing \(Self.short(label.components(separatedBy: " > ").last ?? label))", nil)
        return try press(item, t)
    }
    private func locate(_ path: String, _ t: Target) throws -> (AXUIElement, String) {
        guard let bar = AX.element(t.app, kAXMenuBarAttribute) else { throw Fail("\(t.name) has no menu bar") }
        let parts = path.split(separator: ">").map { $0.trimmingCharacters(in: .whitespaces) }
        func norm(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "...", with: "…") }
        var at = bar
        for (i, p) in parts.enumerated() {
            var kids = AX.elements(at, kAXChildrenAttribute)
            if i > 0, kids.count == 1, AX.string(kids[0], kAXRoleAttribute) == "AXMenu" { kids = AX.elements(kids[0], kAXChildrenAttribute) }
            let titles = kids.map { AX.string($0, kAXTitleAttribute) ?? "" }
            guard let j = titles.firstIndex(where: { norm($0) == norm(p) }) ?? titles.firstIndex(where: { norm($0) == norm(p) + "…" })
            else { throw Fail("no \"\(p)\". There is: " + titles.filter { !$0.isEmpty }.prefix(40).joined(separator: ", ")) }
            at = kids[j]
        }
        guard parts.count > 1 else { throw Fail("give the full path, e.g. \"File > Save\"") }
        return (at, parts.joined(separator: " > "))
    }

    // MARK: shot

    /// Self-test: stand-ins for the permission, for the picture itself and for a password being typed.
    var canSee: () -> Bool = { CGPreflightScreenCaptureAccess() }, snap: (CGWindowID, @escaping (CGSize) -> CGFloat) throws -> Sight.Raw = Sight.snap, passwordTyped: (pid_t) -> Bool = Sight.passwordTyped
    /// Told when a picture was taken for Perch's own panel.
    var pictured: (String) -> Void = { _ in }
    static let noPermission = "Perch does not have Screen Recording permission"

    /// One window, with its password fields painted over. They are looked up before and after: when that is not certain, there is no picture.
    func photo(_ t: Target, _ w: AXUIElement, _ scale: @escaping (CGSize) -> CGFloat) throws -> (image: CGImage, frame: CGRect, covered: [CGRect]) {
        guard canSee() else { throw Fail(Self.noPermission + ". look works without it. If a picture is needed, ask the user to turn it on in System Settings > Privacy & Security.") }
        guard let id = Sight.number(w) else { throw Fail("the window could not be told apart from others") }
        for _ in 0..<3 {
            let before = try Sight.secrets(w), typed = passwordTyped(t.pid), raw = try snap(id, scale), after = try Sight.secrets(w)
            if stopped || Self.locked { throw Fail("stopped by the user") }
            guard before == after, let f = AX.frame(w), Sight.near(f, raw.frame) else { usleep(120_000); continue }
            if after.isEmpty && (typed || passwordTyped(t.pid)) { throw Fail("a password is being typed there, and Perch cannot tell where") }
            guard let i = Sight.cover(raw.image, raw.frame, after) else { throw Fail("the picture could not be made") }
            return (i, raw.frame, after)
        }
        throw Fail("the window kept moving")
    }

    private func capture(_ a: [String: Any]) throws -> Output {
        let t = try target(a["app"] as? String)
        if tier(t) == .off { throw Fail("\(t.name) is off limits to Perch.") }
        if tier(t) == .prompt { throw Fail("Perch takes no pictures of \(t.name). Use look.") }
        activity("Screenshot of \(t.name)")
        let w = try window(t), (image, frame, covered) = try photo(t, w) { min(1, 1280 / max($0.width, $0.height)) }
        guard let jpeg = Sight.jpeg(image, 0.65) else { throw Fail("the picture could not be made") }
        shot = (t.pid, frame.origin, CGFloat(image.width) / frame.width, w, frame, AX.string(w, kAXTitleAttribute))
        if fromPanel { pictured(t.name) }
        return Output(text: "\(t.name) window, \(image.width)x\(image.height). click_at uses these pixels." + (!covered.isEmpty ? " Password fields are covered." : ""), jpeg: jpeg)
    }

    /// For a question the person just asked: the window they point at, else the one in front, as text and as a picture.
    /// Beside the queue, so that it does not wait for a task that is running.
    /// `spot`: point and ask, where the person points; the picture is then taken sharp and also cut out around it.
    func see(_ front: pid_t?, at p: CGPoint? = nil, pointAndAsk: Bool = false, spot: CGPoint? = nil) -> Sight {
        let t0 = nowMs(); var s = Sight()
        func none(_ why: String, _ told: String? = nil) -> Sight { s.note = "none: \(why)"; s.told = told ?? "No picture: \(why)"; s.ms = nowMs() - t0; return s }
        if stopped || Self.locked { return none("Perch is stopped") }
        want(1); defer { want(-1); activity(nil) }
        let hit = p.flatMap(Sight.window(at:)).flatMap { h in onlyPid == nil || onlyPid == h.pid ? h : nil }
        guard let pid = onlyPid ?? hit?.pid ?? front else { return none("no window is in front") }
        let app = NSRunningApplication(processIdentifier: pid), name = onlyPid != nil ? "SelfTest" : app?.localizedName ?? "That window", bundle = onlyPid != nil ? "local.perch.selftest" : app?.bundleIdentifier ?? ""
        s.app = name
        let may = onlyPid != nil ? onlyTier : bundle.isEmpty ? .off : Policy.tier(bundle)
        if may == .off { return none("\(name) is off limits to Perch") }
        let t = cached(pid, name, bundle, app?.bundleURL)
        do {
            guard let w = try hit.map({ h in AX.elements(t.app, kAXWindowsAttribute).first { Sight.number($0) == h.id } }) ?? window(t) else { return none("that window of \(name) could not be read") }
            let r = t.reader.read(w)
            s.text = page(t, w, r, r.text, may); s.seen = Seen(pid: t.pid, name: name, bundle: bundle, window: w, snap: r)
            q.async { [self] in if (t.last?.at ?? 0) < r.at { t.last = r }; shot = nil }        // no click_at by a picture it was not made for
            if may == .prompt { return none("Perch takes no pictures of \(name)") }
            activity("Picture of \(name)")
            let display = pointAndAsk ? Self.sharpness(AX.frame(w) ?? .zero) : 1, (image, f, covered) = try photo(t, w) { pointAndAsk ? Sight.sharp($0, display) : Sight.scale($0) }
            if pointAndAsk {
                guard s.split(image, f, at: spot) else { return none("the picture could not be made") }
                // Not what stands in a field that is covered in the picture.
                if let spot, s.crop != nil, !covered.contains(where: { $0.insetBy(dx: -5, dy: -5).contains(spot) }) { s.under = describe(at: spot, in: t.pid) }
            } else {
                guard let j = Sight.jpeg(image, 0.8) else { return none("the picture could not be made") }
                s.jpeg = j; s.size = CGSize(width: image.width, height: image.height)
            }
            s.ms = nowMs() - t0
            s.note = "The \(name) window \"\(Reader.clean(r.title, 200))\" as it looks now, taken by Perch because of this message." + (!covered.isEmpty ? " Password fields are covered in gray." : "") + (s.crop != nil ? PointAndAsk.note : "")
            return s
        } catch let f as Fail {
            if f.msg.hasPrefix(Self.noPermission) { s.permit = true; return none("Screen Recording is off for Perch. The user is told, with a button to turn it on, so only answer from the text and say what it does not show", "Perch can’t take pictures yet: Screen Recording is off.") }
            return none(f.msg)
        } catch { return none(error.localizedDescription) }
    }
}
